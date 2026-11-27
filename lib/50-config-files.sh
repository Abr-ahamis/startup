#!/usr/bin/env bash
# Installs managed resources without deleting unrelated user files.

if [[ -n "${__SETUP_CONFIG_FILES_LOADED:-}" ]]; then return 0; fi
__SETUP_CONFIG_FILES_LOADED=1

validate_managed_tree() {
  local path="${1:-}" label="${2:-configuration}" file manifest
  case "$label" in
    Sway*)
      [[ -s "$path/config" ]] || { warn "$label is missing its config file: $path/config"; return 1; }
      # `sway -C` launches a Wayland backend and is not reliable from sudo,
      # a chroot, or a non-Sway desktop.  Validate the managed contract here;
      # the service stage reloads a real Sway session when one exists.
      grep -q '^bar[[:space:]]*{' "$path/config" || { warn "$label has no bar block: $path/config"; return 1; }
      grep -q 'status_command[[:space:]].*i3blocks' "$path/config" || { warn "$label has no i3blocks status command: $path/config"; return 1; }
      _setup_log_write INFO "$label native validation deferred to the Sway session"
      ;;
    User\ systemd*)
      manifest="$SETUP_RUNTIME_DIR/systemd-units.$$"
      find "$path" -type f \( -name '*.service' -o -name '*.timer' \) -print0 >"$manifest" 2>/dev/null || return 1
      while IFS= read -r -d '' file; do
        grep -q '^\[Unit\]' "$file" && grep -q '^\[Service\]' "$file" && grep -q '^ExecStart=' "$file" || { rm -f -- "$manifest"; warn "$label has an invalid unit structure: $file"; return 1; }
        [[ "$file" != *.timer ]] || grep -q '^\[Timer\]' "$file" || { rm -f -- "$manifest"; warn "$label has an invalid timer structure: $file"; return 1; }
      done <"$manifest"
      rm -f -- "$manifest"
      ;;
    GTK*)
      [[ -d "$path" ]] || return 1
      ;;
  esac
}

verify_i3blocks_runtime() {
  local config="$TARGET_HOME/.config/i3blocks/config" output rc
  command -v i3blocks >/dev/null 2>&1 || { required_failure 'i3blocks executable is missing'; return 1; }
  [[ -r "$config" ]] || { required_failure "i3blocks config is missing: $config"; return 1; }
  find "$TARGET_HOME/.config/i3blocks/scripts" -type f -name '*.sh' -perm -u+x -print -quit | grep -q . || {
    required_failure 'i3blocks has no executable block scripts'; return 1; }
  output="$TARGET_HOME/.cache/neo-startup/i3blocks-startup-check.log"
  run_as_target install -d -m 700 "$(dirname -- "$output")" || return 1
  run_as_target sh -c 'timeout --foreground 4s i3blocks -c "$1" > "$2" 2>&1; exit $?' sh "$config" "$output"
  rc=$?
  # i3blocks is expected to remain running; timeout exit 124 proves it started.
  [[ "$rc" == 124 ]] || { required_failure "i3blocks exited during startup check (exit $rc; see $output)"; return 1; }
  [[ -s "$output" ]] || { required_failure 'i3blocks started but emitted no bar data'; return 1; }
  record_verification i3blocks OK "config=$config output=$output"
  ok_indented 'i3blocks started and emitted bar data'
}

build_install_battery_monitor() {
  local source_dir="$SCRIPT_DIR/battery-monitor"
  local build_dir="$SETUP_RUNTIME_DIR/neo-battery-monitor-build"
  local binary="$TARGET_HOME/.local/bin/neo-battery-monitor"
  [[ -f "$source_dir/CMakeLists.txt" && -f "$source_dir/src/main.cpp" ]] || {
    required_failure 'NEO Battery Monitor C++ source is missing.'
    return 1
  }
  command -v cmake >/dev/null 2>&1 || {
    required_failure 'CMake is unavailable; install the battery monitor build dependencies for this OS.'
    return 1
  }
  run_as_target install -d -m 700 "$build_dir" || return 1
  run_as_target cmake -S "$source_dir" -B "$build_dir" -DCMAKE_BUILD_TYPE=Release >>"$SETUP_LOG_FILE" 2>&1 || {
    required_failure "NEO Battery Monitor CMake configuration failed; see $SETUP_LOG_FILE."
    return 1
  }
  run_as_target cmake --build "$build_dir" --parallel >>"$SETUP_LOG_FILE" 2>&1 || {
    required_failure "NEO Battery Monitor compilation failed; see $SETUP_LOG_FILE."
    return 1
  }
  run_as_target install -D -m 755 -- "$build_dir/neo-battery-monitor" "$binary" || {
    required_failure "Could not install NEO Battery Monitor for $TARGET_USER."
    return 1
  }
  run_as_target "$binary" --help >/dev/null 2>&1 || {
    required_failure 'Installed NEO Battery Monitor failed its help smoke check.'
    return 1
  }
  ok_indented 'NEO Battery Monitor compiled and installed; it starts only inside Sway.'
}

restore_battery_monitor_execute_permission() {
  local binary="$TARGET_HOME/.local/bin/neo-battery-monitor"
  [[ -f "$binary" ]] || return 0
  run_as_root chmod 755 -- "$binary"
}

configure_backlight_access() {
  local rule_file="/etc/udev/rules.d/90-startup-backlight.rules"
  local sudoers_file="/etc/sudoers.d/startup-brightness"
  local temp_file sudoers_temp brightnessctl_path visudo_path group="video"

  # `sudo ./main.sh` can retain a user PATH without /usr/sbin.  Resolve the
  # standard system locations explicitly before relying on PATH.
  brightnessctl_path="$(command -v brightnessctl 2>/dev/null || true)"
  [[ -x /usr/bin/brightnessctl ]] && brightnessctl_path=/usr/bin/brightnessctl
  visudo_path="$(command -v visudo 2>/dev/null || true)"
  [[ -x /usr/sbin/visudo ]] && visudo_path=/usr/sbin/visudo
  if [[ -z "$brightnessctl_path" || -z "$visudo_path" ]]; then
    info "Installing brightness permission prerequisites."
    install_packages brightnessctl sudo || warn "Could not install brightnessctl and sudo; brightness permissions were skipped."
  fi
  brightnessctl_path="$(command -v brightnessctl 2>/dev/null || true)"
  [[ -x /usr/bin/brightnessctl ]] && brightnessctl_path=/usr/bin/brightnessctl
  visudo_path="$(command -v visudo 2>/dev/null || true)"
  [[ -x /usr/sbin/visudo ]] && visudo_path=/usr/sbin/visudo
  if [[ -z "$brightnessctl_path" || -z "$visudo_path" ]]; then
    warn "brightnessctl or visudo is unavailable; passwordless brightness control was not configured."
    return 1
  fi
  getent group "$group" >/dev/null 2>&1 || {
    warn "The video group is unavailable; brightness permissions were not configured."
    return 1
  }

  if ! id -nG "$TARGET_USER" 2>/dev/null | tr ' ' '\n' | grep -qx "$group"; then
    run_as_root usermod -aG "$group" "$TARGET_USER" || {
      warn "Could not add $TARGET_USER to the video group; brightness changes may require sudo."
      return 1
    }
    SETUP_RELOGIN_REQUIRED=1
    info "$TARGET_USER added to video; log out and back in for the group change to apply."
  fi

  temp_file="$(run_as_root mktemp /etc/udev/rules.d/.startup-backlight.XXXXXX)" || {
    warn "Could not prepare the backlight udev rule."
    return 1
  }
  if ! printf '%s\n' \
    'SUBSYSTEM=="backlight", ACTION=="add", TAG+="uaccess", GROUP="video", MODE="0664"' \
    'SUBSYSTEM=="leds", KERNEL=="*kbd_backlight*", ACTION=="add", TAG+="uaccess", GROUP="video", MODE="0664"' \
    | run_as_root tee "$temp_file" >/dev/null; then
    run_as_root rm -f -- "$temp_file"
    warn "Could not write the backlight udev rule."
    return 1
  fi
  run_as_root chmod 644 "$temp_file" && run_as_root mv -f -- "$temp_file" "$rule_file" || {
    run_as_root rm -f -- "$temp_file"
    warn "Could not install $rule_file."
    return 1
  }
  if command -v udevadm >/dev/null 2>&1; then
    run_as_root udevadm control --reload-rules >>"$SETUP_LOG_FILE" 2>&1 || warn "Could not reload udev rules."
    run_as_root udevadm trigger --subsystem-match=backlight >>"$SETUP_LOG_FILE" 2>&1 || true
    run_as_root udevadm trigger --subsystem-match=leds >>"$SETUP_LOG_FILE" 2>&1 || true
  fi

  # Sway keybindings cannot answer an invisible sudo password prompt.  Allow
  # only the brightnessctl binary for this user, and validate the rule before
  # installing it.  Volume and other session controls remain unprivileged.
  if [[ -n "$visudo_path" && -n "$brightnessctl_path" ]]; then
    run_as_root install -d -m 755 /etc/sudoers.d || {
      warn "Could not create /etc/sudoers.d for the brightness rule."
      return 1
    }
    sudoers_temp="$(run_as_root mktemp /etc/sudoers.d/.startup-brightness.XXXXXX)" || {
      warn "Could not prepare the brightness sudoers rule."
      return 1
    }
    if ! printf '%s ALL=(root) NOPASSWD: %s\n' "$TARGET_USER" "$brightnessctl_path" | run_as_root tee "$sudoers_temp" >/dev/null; then
      run_as_root rm -f -- "$sudoers_temp"
      warn "Could not write the brightness sudoers rule."
      return 1
    fi
    run_as_root chmod 440 "$sudoers_temp"
    if run_as_root "$visudo_path" -cf "$sudoers_temp" >>"$SETUP_LOG_FILE" 2>&1; then
      run_as_root mv -f -- "$sudoers_temp" "$sudoers_file"
    else
      run_as_root rm -f -- "$sudoers_temp"
      warn "The generated brightness sudoers rule failed validation."
      return 1
    fi
  fi
  ok "Brightness device permissions configured"
}

configure_gdm_logout_access() {
  local dm helper_src helper_dest sudo_path visudo_path sudoers_file sudoers_temp sudoers_rule systemctl_rule
  dm="$(readlink -f /etc/systemd/system/display-manager.service 2>/dev/null || true)"
  case "$dm" in
    */gdm.service|*/gdm3.service) ;;
    *) info 'GDM logout integration skipped because GDM is not the selected display manager.'; return 0 ;;
  esac
  helper_src="$SCRIPT_DIR/scr/gdm/startup-gdm-logout"
  helper_dest=/usr/local/libexec/startup-gdm-logout
  systemctl_rule="$TARGET_USER ALL=(root) NOPASSWD: /usr/bin/systemctl start display-manager.service"
  sudo_path="$(command -v sudo 2>/dev/null || true)"
  visudo_path="$(command -v visudo 2>/dev/null || true)"
  [[ -x /usr/bin/sudo ]] && sudo_path=/usr/bin/sudo
  [[ -x /usr/sbin/visudo ]] && visudo_path=/usr/sbin/visudo
  [[ -x "$helper_src" && -n "$sudo_path" && -n "$visudo_path" ]] || {
    warn 'GDM password-free logout could not be configured; sudo, visudo, or its helper is unavailable.'
    return 1
  }

  run_as_root install -d -m 755 /usr/local/libexec /etc/sudoers.d || return 1
  if [[ -e "$helper_dest" ]] && ! run_as_root cmp -s "$helper_src" "$helper_dest"; then
    run_as_root install -d -m 700 "$SETUP_BACKUP_DIR/gdm-logout" || return 1
    run_as_root cp -a "$helper_dest" "$SETUP_BACKUP_DIR/gdm-logout/startup-gdm-logout.bak" || return 1
  fi
  run_as_root install -o root -g root -m 755 "$helper_src" "$helper_dest" || return 1

  sudoers_file=/etc/sudoers.d/startup-gdm-logout
  sudoers_rule="$TARGET_USER ALL=(root) NOPASSWD: $helper_dest"
  if ! run_as_root grep -qxF "$sudoers_rule" "$sudoers_file" 2>/dev/null || ! run_as_root grep -qxF "$systemctl_rule" "$sudoers_file" 2>/dev/null; then
    if [[ -e "$sudoers_file" ]]; then
      run_as_root install -d -m 700 "$SETUP_BACKUP_DIR/gdm-logout" || return 1
      run_as_root cp -a "$sudoers_file" "$SETUP_BACKUP_DIR/gdm-logout/startup-gdm-logout.sudoers.bak" || return 1
    fi
    sudoers_temp="$(run_as_root mktemp /etc/sudoers.d/.startup-gdm-logout.XXXXXX)" || return 1
    if [[ -e "$sudoers_file" ]] && ! run_as_root cat "$sudoers_file" | run_as_root tee "$sudoers_temp" >/dev/null; then
      run_as_root rm -f -- "$sudoers_temp"
      return 1
    fi
    {
      run_as_root grep -qxF "$sudoers_rule" "$sudoers_file" 2>/dev/null || printf '%s\n' "$sudoers_rule"
      run_as_root grep -qxF "$systemctl_rule" "$sudoers_file" 2>/dev/null || printf '%s\n' "$systemctl_rule"
    } | run_as_root tee -a "$sudoers_temp" >/dev/null || {
      run_as_root rm -f -- "$sudoers_temp"
      return 1
    }
    run_as_root chmod 440 "$sudoers_temp" || return 1
    if run_as_root "$visudo_path" -cf "$sudoers_temp" >>"$SETUP_LOG_FILE" 2>&1; then
      run_as_root mv -f -- "$sudoers_temp" "$sudoers_file" || return 1
    else
      run_as_root rm -f -- "$sudoers_temp"
      warn 'Generated GDM logout sudoers rule failed validation.'
      return 1
    fi
  fi
  ok 'Password-free Sway-to-GDM logout configured with a restricted helper'
}

copy_tree_with_backup() {
  local src dest label announce backup relative stage source_count destination_count
  src="${1:-}"; dest="${2:-}"; label="${3:-configuration}"; announce="${4:-1}"
  if [[ -z "$src" || -z "$dest" ]]; then warn "$label copy requested with a missing source or destination"; return 1; fi
  if [[ "$dest" != "$TARGET_HOME"/* || "$dest" == "$TARGET_HOME" ]]; then warn "$label destination is outside the target home and was refused: $dest"; return 1; fi
  if [[ ! -d "$src" ]]; then required_failure "$label source is missing: $src"; return 1; fi
  if find "$src" -xtype l -print -quit | grep -q .; then required_failure "$label contains broken symbolic links"; return 1; fi
  if find "$src" -type l -print -quit | grep -q .; then required_failure "$label contains symbolic links; managed trees may not redirect deployment"; return 1; fi
  relative="${dest#"$TARGET_HOME"/}"; backup="$SETUP_BACKUP_DIR/files/$relative"
  if [[ -L "$dest" ]]; then required_failure "$label destination is a symlink and was refused: $dest"; return 1; fi
  if [[ -e "$dest" ]]; then
    if ! run_as_root install -d -m 700 "$(dirname "$backup")" || ! run_as_root cp -a "$dest" "$backup"; then warn "$label could not be backed up; leaving it unchanged"; return 1; fi
  fi
  # Validate the source before removing the current installation.  A parser
  # failure must never leave the user with an empty configuration directory.
  if ! validate_managed_tree "$src" "$label"; then warn "$label source failed validation; target was not changed"; return 1; fi
  run_as_root install -d -m 755 "$(dirname -- "$dest")" || return 1
  stage="$(run_as_root mktemp -d "$(dirname -- "$dest")/.startup-stage.XXXXXX")" || return 1
  if ! run_as_root cp -a "$src/." "$stage/" || ! run_as_root chown -R "$TARGET_USER:$TARGET_GROUP" "$stage" || ! fix_tree_permissions "$stage" 644 || ! diff -qr --no-dereference "$src" "$stage" >/dev/null; then
    run_as_root rm -rf -- "$stage"; required_failure "$label staging copy or verification failed"; return 1
  fi
  if [[ -e "$dest" ]] && ! run_as_root rm -rf --one-file-system "$dest"; then run_as_root rm -rf -- "$stage"; required_failure "$label old target could not be removed"; return 1; fi
  if ! run_as_root mv -- "$stage" "$dest"; then required_failure "$label staged target could not be activated"; return 1; fi
  if ! validate_managed_tree "$dest" "$label" || ! diff -qr --no-dereference "$src" "$dest" >/dev/null || [[ "$(stat -c '%u:%g' "$dest")" != "$TARGET_UID:$(id -g "$TARGET_USER")" ]]; then
    warn "$label failed validation after installation; restoring its backup"
    run_as_root rm -rf --one-file-system "$dest"
    [[ -e "$backup" ]] && run_as_root cp -a "$backup" "$dest"
    required_failure "$label failed post-install content/ownership verification"; return 1
  fi
  source_count="$(find "$src" -mindepth 1 -printf . | wc -c)"
  destination_count="$(find "$dest" -mindepth 1 -printf . | wc -c)"
  [[ "$source_count" == "$destination_count" ]] || { required_failure "$label entry count mismatch ($source_count source, $destination_count destination)"; return 1; }
  record_verification "$label" OK "source=$src destination=$dest entries=$destination_count"
  printf '  %s[ OK ]%s verified %s: %s managed entries at %s\n' "$SETUP_COLOR_OK" "$SETUP_COLOR_RST" "$label" "$destination_count" "$dest"
  [[ "$announce" == "0" ]] || ok "$label installed"
}

install_status_monitor_units() {
  local source_dir="$SCRIPT_DIR/sway/.config/systemd/user"
  local target_dir="$TARGET_HOME/.config/systemd/user"
  local backup_dir="$SETUP_BACKUP_DIR/files/.config/systemd/user"
  local unit source target
  local -a units=(neo-system-events.service neo-system-metrics.service)

  validate_managed_tree "$source_dir" 'User systemd status monitor units' || return 1
  run_as_root install -d -o "$TARGET_USER" -g "$TARGET_GROUP" -m 755 "$target_dir" || return 1
  for unit in "${units[@]}"; do
    source="$source_dir/$unit"
    target="$target_dir/$unit"
    [[ -f "$source" ]] || { required_failure "Status monitor unit is missing: $source"; return 1; }
    [[ ! -L "$target" ]] || { required_failure "Refusing to replace a symlinked user unit: $target"; return 1; }
    if [[ -e "$target" ]] && ! cmp -s -- "$source" "$target"; then
      run_as_root install -d -m 700 "$backup_dir" || return 1
      run_as_root cp -a -- "$target" "$backup_dir/$unit" || return 1
    fi
    run_as_root install -o "$TARGET_USER" -g "$TARGET_GROUP" -m 644 -- "$source" "$target" || return 1
  done
  record_verification 'Sway status monitor user units' OK "destination=$target_dir"
}

# Foot 1.21 (Debian 13) uses the single [colors] section, while newer releases
# use [colors-dark]. Keep the repository config on the modern format and adapt
# only the staged deployment when the installed Foot parser requires it.
prepare_foot_config_source() {
  local source="$SCRIPT_DIR/sway/.config/foot" config temp_dir
  FOOT_CONFIG_SOURCE="$source"
  command -v foot >/dev/null 2>&1 || return 0
  config="$source/foot.ini"
  [[ -r "$config" ]] || return 1
  foot --check-config --config "$config" >/dev/null 2>&1 && return 0

  temp_dir="$(mktemp -d "$SETUP_RUNTIME_DIR/foot-config.XXXXXX")" || return 1
  cp -a "$source/." "$temp_dir/" || return 1
  sed -i 's/^\[colors-dark\]$/[colors]/' "$temp_dir/foot.ini" || return 1
  if ! foot --check-config --config "$temp_dir/foot.ini" >/dev/null 2>&1; then
    rm -rf -- "$temp_dir"
    warn 'Foot rejected both supported color section formats; configuration was not deployed.'
    return 1
  fi
  FOOT_CONFIG_SOURCE="$temp_dir"
  if declare -F _setup_log_write >/dev/null; then
    _setup_log_write INFO 'Adapted Foot colors-dark section to legacy colors format for installed Foot parser.'
  fi
}

# Legacy fallback used only when the managed sway/.config/startup tree is
# absent from the project checkout: aliases only, no prompt or shell
# settings. Normal installs deploy the full tree instead (see
# install_shell_configuration below).
shell_shared_features_content() {
  cat <<'EOF'
# Managed by startup: aliases only.

if command -v eza >/dev/null 2>&1; then
  alias ls='eza -lh --header --group-directories-first --icons=auto --color=auto'
  alias ll='eza -lah --header --group-directories-first --icons=auto --color=auto'
  alias la='eza -lah --header --group-directories-first --icons=auto --color=auto'
  alias l='eza -lh --header --group-directories-first --icons=auto --color=auto'
else
  if command -v eza >/dev/null 2>&1; then
    _EZA_BASE=(--long --header --icons=always --group-directories-first --color=always '--time-style=+%d %b %H:%M')
    unalias ls 2>/dev/null || true
    ls() {
      local show_all=false arg
      local paths=()
      for arg in "$@"; do
        case "$arg" in
          -*) [[ "$arg" == *a* || "$arg" == *A* ]] && show_all=true ;;
          *) paths+=("$arg") ;;
        esac
      done
      if $show_all; then
        eza "${_EZA_BASE[@]}" --all "${paths[@]}"
      else
        eza "${_EZA_BASE[@]}" "${paths[@]}"
      fi
    }
    alias ll='eza --long --header --icons=always --group-directories-first --color=always --time-style="+%d %b %H:%M"'
    alias la='eza --long --header --icons=always --group-directories-first --color=always --all --time-style="+%d %b %H:%M"'
    alias lt='eza --tree --icons=always --group-directories-first --color=always'
    alias l='eza --long --header --icons=always --group-directories-first --color=always --time-style="+%d %b %H:%M"'
  else
    alias ll='ls -lah --color=auto'
    alias la='ls -A --color=auto'
    alias l='ls -CF --color=auto'
  fi
fi
alias c='clear'
alias ..='cd ..'
alias ...='cd ../..'
alias ....='cd ../../..'
# Project convenience aliases.
alias startpro='mkdir -p ~/pro/{ctf/{htb/{challenges,machines,sherlocks,start,vpn},{thm/{vpn,machines}}},proje,repo}'
alias pro='cd ~/pro'
alias ctf='cd ~/pro/ctf'
alias htb='cd ~/pro/ctf/htb'
alias htbvpn='cd ~/pro/ctf/htb/vpn'
alias thm='cd ~/pro/ctf/thm'
alias thmvpn='cd ~/pro/ctf/thm/vpn'
alias proje='cd ~/pro/proje'
alias repo='cd ~/pro/repo'
alias by='systemctl poweroff'
alias zz='systemctl suspend'
alias rb='systemctl reboot'

# Do not write legacy helper functions below into the generated alias file.
return

doomnow_state_dir() {
  printf '%s\n' "${XDG_STATE_HOME:-$HOME/.local/state}/neo"
}

doomnow_state_file() {
  printf '%s/doomnow-processes.tsv\n' "$(doomnow_state_dir)"
}

# Only executable names in this allow-list are selected.  Deliberately do not
# match shells, terminal emulators, compositors, NetworkManager, or services.
doomnow_list_processes() {
  command ps -u "$(id -u)" -o pid= -o comm= -o args= 2>/dev/null |
    awk -v self="$$" -v parent="${PPID:-0}" '
      $1 != self && $1 != parent &&
      $2 ~ /^(python|python[0-9.]*|node|npm|npx|yarn|pnpm|perl|ruby|cargo|go|pip|pip[0-9.]*|pipx|uv|poetry|pytest|flask|django|uvicorn|gunicorn|php|java|gradle|mvn|dotnet)$/ {
        pid=$1
        $1=""; $2=""
        sub(/^[[:space:]]+/, "")
        print pid "\t" $0
      }
    '
}

doomnow() {
  doom_state_dir="$(doomnow_state_dir)"
  doom_state_file="$(doomnow_state_file)"
  doom_candidates=""
  doom_state_tmp=""
  mkdir -p "$doom_state_dir" 2>/dev/null || {
    printf '[DOOMNOW] Cannot create state directory: %s\n' "$doom_state_dir" >&2
    return 1
  }
  doom_candidates="$(mktemp "$doom_state_dir/.doomnow-candidates.XXXXXX")" || return 1
  doom_state_tmp="$(mktemp "$doom_state_dir/.doomnow-state.XXXXXX")" || {
    rm -f -- "$doom_candidates"
    return 1
  }

  printf '[DOOMNOW] Emergency development-session shutdown initiated...\n'
  doomnow_list_processes >"$doom_candidates"
  printf '# doomnow state; development processes require manual restart\n' >"$doom_state_tmp"
  while IFS="$(printf '\t')" read -r doom_pid doom_command; do
    [ -n "$doom_pid" ] || continue
    doom_cwd="$(readlink "/proc/$doom_pid/cwd" 2>/dev/null || printf 'unknown')"
    printf '%s\t%s\t%s\n' "$doom_pid" "$doom_cwd" "$doom_command" >>"$doom_state_tmp"
  done <"$doom_candidates"
  mv -f -- "$doom_state_tmp" "$doom_state_file"

  doom_count="$(wc -l <"$doom_candidates" | tr -d '[:space:]')"
  if [ "$doom_count" -gt 0 ] 2>/dev/null; then
    printf '[KILL] Found %s development/runtime process(es):\n' "$doom_count"
    while IFS="$(printf '\t')" read -r doom_pid doom_command; do
      printf '  PID %s %s\n' "$doom_pid" "$doom_command"
    done <"$doom_candidates"
    printf '[TERM] Sending SIGTERM...\n'
    while IFS="$(printf '\t')" read -r doom_pid doom_command; do
      kill -TERM "$doom_pid" 2>/dev/null || true
    done <"$doom_candidates"
    sleep 2
    doomnow_list_processes >"$doom_candidates"
    doom_count="$(wc -l <"$doom_candidates" | tr -d '[:space:]')"
    if [ "$doom_count" -gt 0 ] 2>/dev/null; then
      printf '[KILL] Force-killing %s remaining survivor(s)...\n' "$doom_count"
      while IFS="$(printf '\t')" read -r doom_pid doom_command; do
        kill -KILL "$doom_pid" 2>/dev/null || true
      done <"$doom_candidates"
      sleep 1
    fi
  else
    printf '[KILL] No matching development/runtime processes found.\n'
  fi
  doomnow_list_processes >"$doom_candidates"
  doom_count="$(wc -l <"$doom_candidates" | tr -d '[:space:]')"
  rm -f -- "$doom_candidates"
  if [ "$doom_count" -gt 0 ] 2>/dev/null; then
    printf '[WARN] %s matching process(es) remain; inspect %s\n' "$doom_count" "$doom_state_file" >&2
  else
    printf '[OK] Development processes terminated.\n'
  fi
  DOOMNOW_ACTIVE=1
  export DOOMNOW_ACTIVE
  printf '[DOOMNOW] Emergency shutdown is active. Selected user processes are stopped.\n'
}

doomup() {
  doom_state_file="$(doomnow_state_file)"
  printf '[DOOMUP] Restoring safe user services...\n'
  if command -v systemctl >/dev/null 2>&1; then
    for doom_unit in pipewire.service pipewire-pulse.service wireplumber.service; do
      doom_load_state="$(systemctl --user show --property=LoadState --value "$doom_unit" 2>/dev/null || true)"
      [ "$doom_load_state" = loaded ] || continue
      if systemctl --user try-restart "$doom_unit" >/dev/null 2>&1; then
        printf '[SERVICE] Checked %s\n' "$doom_unit"
      else
        printf '[WARN] Could not restart %s; it may not have an active user session.\n' "$doom_unit" >&2
      fi
    done
  else
    printf '[SERVICE] systemctl is unavailable; user services were not changed.\n'
  fi
  unset DOOMNOW_ACTIVE
  if [ -s "$doom_state_file" ]; then
    printf '[INFO] Captured process details are in %s\n' "$doom_state_file"
    printf '[INFO] Development processes are not restarted automatically; their original launch context cannot be reconstructed safely.\n'
  fi
  printf '[DOOMUP] User service restoration complete.\n'
}
EOF
}

shell_bash_loader_content() {
  cat <<'EOF'
# >>> startup shell features >>>
# Loaded by both Bash and Zsh; shell-common.sh dispatches on the running shell.
[ -r "${XDG_CONFIG_HOME:-$HOME/.config}/startup/shell-common.sh" ] && . "${XDG_CONFIG_HOME:-$HOME/.config}/startup/shell-common.sh"
# <<< startup shell features <<<
EOF
}

shell_zsh_loader_content() {
  # Zsh uses the same loader pointer as Bash: shell-common.sh dispatches on
  # the running shell, so aliases, the terminal gate and the prompt stay in
  # sync from a single source of truth without duplicating any configuration.
  shell_bash_loader_content
}

install_shell_loader() {
  local rc_file="$1" shell_name="$2" temp source_temp backup_dir
  temp="$SETUP_RUNTIME_DIR/${shell_name}rc.$$"
  source_temp="$SETUP_RUNTIME_DIR/${shell_name}rc-source.$$"
  if [[ -f "$rc_file" ]]; then
    run_as_root cat -- "$rc_file" >"$source_temp" || return 1
  else
    : >"$source_temp"
  fi
  # Remove our previous managed block and the exact legacy project fragment;
  # unrelated user configuration remains byte-for-byte in place.
  awk '
    /^# >>> startup shell features >>>$/ { managed=1; next }
    /^# <<< startup shell features <<<$/ { managed=0; next }
    /^alias startpro='\''mkdir -p ~\/pro\/\{ctf\// { legacy=1; next }
    legacy && /^doomnow\(\) \{/ { legacy_doom=1; next }
    legacy && legacy_doom && /^}$/ { legacy=0; legacy_doom=0; next }
    managed || legacy { next }
    { print }
  ' "$source_temp" >"$temp" || { rm -f -- "$temp" "$source_temp"; return 1; }
  if [[ -s "$temp" ]] && [[ "$(tail -c 1 "$temp" 2>/dev/null || true)" != $'\n' ]]; then printf '\n' >>"$temp"; fi
  if [[ "$shell_name" == bash ]]; then shell_bash_loader_content >>"$temp"; else shell_zsh_loader_content >>"$temp"; fi
  backup_dir="$SETUP_BACKUP_DIR/shell-config"
  if [[ -f "$rc_file" ]] && ! cmp -s "$temp" "$rc_file"; then
    run_as_root install -d -m 700 "$backup_dir" || return 1
    run_as_root cp -a -- "$rc_file" "$backup_dir/$(basename "$rc_file").bak" || return 1
    _setup_log_write INFO "Backed up $rc_file to $backup_dir"
  fi
  if ! cmp -s "$temp" "$rc_file" 2>/dev/null; then
    run_as_root install -o "$TARGET_USER" -g "$TARGET_GROUP" -m 644 "$temp" "$rc_file" || { rm -f -- "$temp" "$source_temp"; return 1; }
    _setup_log_write INFO "Installed managed $shell_name loader in $rc_file"
  fi
  rm -f -- "$temp" "$source_temp"
}

install_shell_configuration() {
  local tree="$SCRIPT_DIR/sway/.config/startup"
  local config_home="$TARGET_HOME/.config"
  local shared_file="$config_home/startup/shell-common.sh"
  local temp
  if [[ -d "$tree" ]]; then
    # Deploy the managed shell tree (env, aliases, terminal gate + prompt,
    # inputrc) through the same backup/validate/replace path as every other
    # managed tree, then install the loader pointers into .bashrc and .zshrc.
    copy_tree_with_backup "$tree" "$TARGET_HOME/.config/startup" "Startup shell configuration" 0 || return 1
  else
    # Legacy fallback for checkouts without the managed shell tree: install
    # the aliases-only features file only when no shared file exists yet, so
    # an existing deployment is never downgraded to aliases-only.
    if [[ ! -f "$shared_file" ]]; then
      temp="$SETUP_RUNTIME_DIR/shell-common.$$"
      shell_shared_features_content >"$temp" || return 1
      run_as_root install -d -o "$TARGET_USER" -g "$TARGET_GROUP" -m 755 "$config_home/startup" || return 1
      run_as_root install -o "$TARGET_USER" -g "$TARGET_GROUP" -m 644 "$temp" "$shared_file" || { rm -f -- "$temp"; return 1; }
      _setup_log_write INFO "Installed legacy shared shell features: $shared_file"
      rm -f -- "$temp"
    fi
  fi
  install_shell_loader "$TARGET_HOME/.bashrc" bash || return 1
  install_shell_loader "$TARGET_HOME/.zshrc" zsh || return 1
  ok 'Managed Bash and Zsh configuration installed (loaders in .bashrc and .zshrc)'
}

run_config_files() {
  printf '────────────────────────────────────────────────────────────\n'
  printf ' ▶  Configuration   COPY, REPLACE, CHANGE  \n'
  printf '───────────────────────────────────────────────────────────────\n'
  ok_indented 'Existing managed files are backed up before replacement'
  printf '\n'
  [[ -d "$SCRIPT_DIR/sway" ]] || { warn "sway resource directory is missing; skipping configuration."; return 0; }
  fix_project_script_permissions "$SCRIPT_DIR"

  local failed=0 target battery_monitor_built=0
  if prepare_foot_config_source; then
    copy_tree_with_backup "$FOOT_CONFIG_SOURCE" "$TARGET_HOME/.config/foot" "Foot configuration" 0 || failed=1
  else
    failed=1
  fi
  copy_tree_with_backup "$SCRIPT_DIR/sway/.config/i3blocks" "$TARGET_HOME/.config/i3blocks" "i3blocks configuration" 0 || failed=1
  copy_tree_with_backup "$SCRIPT_DIR/sway/.config/sway" "$TARGET_HOME/.config/sway" "Sway configuration" 0 || failed=1
  copy_tree_with_backup "$SCRIPT_DIR/sway/.config/flameshot" "$TARGET_HOME/.config/flameshot" "Flameshot configuration" 0 || failed=1
  copy_tree_with_backup "$SCRIPT_DIR/sway/.config/wofi" "$TARGET_HOME/.config/wofi" "Wofi configuration" 0 || failed=1
  install_status_monitor_units || failed=1
  (( failed == 0 )) && ok_indented 'Copied .config files' || warn "Some .config resources were not copied; existing files were preserved."
  copy_tree_with_backup "$SCRIPT_DIR/sway/.local/bin" "$TARGET_HOME/.local/bin" "User commands" 0 || failed=1
  configure_backlight_access || warn 'Brightness device access could not be configured; brightness changes may need administrator setup.'
  configure_gdm_logout_access || warn 'Password-free Sway-to-GDM logout could not be configured.'
  (( failed == 0 )) && ok_indented 'Copied .local/bin files' || warn "Some user commands were not copied."
  if build_install_battery_monitor; then
    battery_monitor_built=1
  else
    failed=1
  fi
  if [[ -x "$TARGET_HOME/.local/bin/setup-neovim.sh" ]]; then
    if run_as_target env HOME="$TARGET_HOME" PATH="$TARGET_HOME/.local/bin:$PATH" "$TARGET_HOME/.local/bin/setup-neovim.sh" >>"$SETUP_LOG_FILE" 2>&1; then
      ok_indented 'Neovim version checked and LazyVim configuration prepared'
    else
      warn 'Neovim could not be upgraded/configured automatically; see the setup log and run setup-neovim.sh as the target user.'
    fi
  fi
  if [[ -x "$TARGET_HOME/.local/bin/setup-gtklock.sh" ]]; then
    if run_as_target env HOME="$TARGET_HOME" XDG_CONFIG_HOME="$TARGET_HOME/.config" \
      "$TARGET_HOME/.local/bin/setup-gtklock.sh" >>"$SETUP_LOG_FILE" 2>&1; then
      ok_indented 'gtklock dark theme, clock, date, and style defaults prepared (existing customization preserved)'
    else
      warn 'gtklock defaults could not be prepared; run setup-gtklock.sh as the target user.'
    fi
  fi
  if [[ -x "$TARGET_HOME/.local/bin/setup-gdm-scale.sh" ]] && [[ "$(readlink -f /etc/systemd/system/display-manager.service 2>/dev/null || true)" == */gdm.service || "$(readlink -f /etc/systemd/system/display-manager.service 2>/dev/null || true)" == */gdm3.service ]]; then
    if run_as_root "$TARGET_HOME/.local/bin/setup-gdm-scale.sh" >>"$SETUP_LOG_FILE" 2>&1; then
      ok_indented 'GDM greeter text scale set to 80% (overall monitor scale remains compositor-managed)'
    else
      warn 'GDM greeter text scaling could not be configured; run setup-gdm-scale.sh to retry.'
    fi
  fi
  if [[ -x "$TARGET_HOME/.local/bin/setup-shell-intelligence.sh" ]]; then
    if run_as_target env HOME="$TARGET_HOME" PATH="$TARGET_HOME/.local/bin:$PATH" "$TARGET_HOME/.local/bin/setup-shell-intelligence.sh" >>"$SETUP_LOG_FILE" 2>&1; then
      ok_indented 'Optional Bash inline suggestions installed (opt-in to limit memory use)'
    else
      warn 'Optional Bash suggestions could not be installed; run setup-shell-intelligence.sh as the target user when network access is available.'
    fi
  fi
  copy_tree_with_backup "$SCRIPT_DIR/sway/.local/share/fonts" "$TARGET_HOME/.local/share/fonts" "Fonts" 0 || failed=1
  if [[ -d "$SCRIPT_DIR/sway/.local/share/fonts" ]]; then
    run_as_target fc-cache -f "$TARGET_HOME/.local/share/fonts" >/dev/null 2>&1 || warn "Font cache refresh failed; it will refresh on next login."
  fi
  (( failed == 0 )) && ok_indented 'Copied fonts and refreshed the cache' || warn "Some fonts or managed configuration files were not installed."
  for target in "$TARGET_HOME/.config/foot" "$TARGET_HOME/.config/i3blocks" "$TARGET_HOME/.config/sway" "$TARGET_HOME/.config/flameshot" "$TARGET_HOME/.config/wofi" "$TARGET_HOME/.local/bin" "$TARGET_HOME/.local/share/fonts"; do
    [[ -d "$target" ]] || continue
    run_as_root chown -R "$TARGET_USER:$TARGET_GROUP" "$target" || warn "Could not fix ownership under $target"
    fix_tree_permissions "$target" 644 || warn "Could not fix permissions under $target"
  done
  if (( battery_monitor_built )); then
    restore_battery_monitor_execute_permission || failed=1
  fi
  verify_i3blocks_runtime || failed=1
  install_shell_configuration || warn 'Could not install shell configuration in .bashrc and .zshrc.'
  (( failed == 0 ))
}
