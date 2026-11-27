#!/usr/bin/env bash
# Event-driven refresh for network, Bluetooth, and power-supply i3blocks.
set -uo pipefail

uid="${UID:-$(id -u)}"
runtime="${XDG_RUNTIME_DIR:-/run/user/$uid}"

event_log() {
  # Never include event payloads: NetworkManager messages can contain SSIDs.
  if [[ -n "${JOURNAL_STREAM:-}" ]]; then
    printf 'neo-system-events: %s\n' "$1" >&2
  fi
}

event_now_us() {
  local stamp seconds fraction
  stamp="${EPOCHREALTIME:-}"
  if [[ "$stamp" == *.* ]]; then
    seconds="${stamp%%.*}"
    fraction="${stamp#*.}000000"
    fraction="${fraction:0:6}"
    REPLY=$((10#$seconds * 1000000 + 10#$fraction))
  else
    REPLY=$(($(date +%s) * 1000000))
  fi
}

debounce_accept() {
  local key="$1" window_us="$2" now previous
  event_now_us
  now="$REPLY"
  previous="${LAST_EVENT_US[$key]:-0}"
  if (( now - previous < window_us )); then
    return 1
  fi
  LAST_EVENT_US[$key]="$now"
  return 0
}

network_event_relevant() {
  local message="${1,,}"
  [[ "$message" =~ (connectivity|connected|disconnected|activated|deactivated|state[[:space:]]+change|device[[:space:]]+(added|removed)|wifi[[:space:]]+(enabled|disabled)) ]]
}

network_event_key() {
  local message="${1,,}"
  case "$message" in
    *disconnected*|*deactivated*) REPLY=network-disconnected ;;
    *connected*|*activated*) REPLY=network-connected ;;
    *connectivity*) REPLY=network-connectivity ;;
    *device*added*) REPLY=network-device-added ;;
    *device*removed*) REPLY=network-device-removed ;;
    *wifi*enabled*) REPLY=network-wifi-enabled ;;
    *wifi*disabled*) REPLY=network-wifi-disabled ;;
    *) REPLY=network-state-change ;;
  esac
}

handle_network_event() {
  local line="$1" event_key
  network_event_relevant "$line" || return 1
  network_event_key "$line"
  event_key="$REPLY"
  debounce_accept "$event_key" "$debounce_us" || return 0
  case "$event_key" in
    network-connected|network-disconnected|network-connectivity*) invalidate_public_ip ;;
  esac
  refresh_i3blocks 13
}

bluetooth_message_relevant() {
  local message="$1"
  [[ "$message" == *org.bluez.Device1* || "$message" == *org.bluez.Adapter1* ]] || return 1
  [[ "$message" == *InterfacesAdded* || "$message" == *InterfacesRemoved* ]] && return 0
  [[ "$message" == *PropertiesChanged* && ( "$message" == *Connected* || "$message" == *Powered* ) ]]
}

bluetooth_event_key() {
  local message="$1" property state
  case "$message" in
    *InterfacesAdded*) REPLY=bluetooth-interface-added ;;
    *InterfacesRemoved*) REPLY=bluetooth-interface-removed ;;
    *)
      property=''
      [[ "$message" == *Connected* ]] && property=connected
      [[ "$message" == *Powered* ]] && property="${property:+$property-}powered"
      case "$message" in
        *boolean\ true*) state=on ;;
        *boolean\ false*) state=off ;;
        *) state=changed ;;
      esac
      REPLY="bluetooth-${property:-property}-$state"
      ;;
  esac
}

handle_bluetooth_event() {
  local message="$1" event_key
  bluetooth_message_relevant "$message" || return 1
  bluetooth_event_key "$message"
  event_key="$REPLY"
  debounce_accept "$event_key" "$debounce_us" || return 0
  refresh_i3blocks 14
}

battery_event_relevant() {
  local message="$1"
  [[ "$message" == *power_supply* && "$message" =~ (change|add|remove|CHANGE|ADD|REMOVE) ]]
}

battery_event_key() {
  local message="${1,,}" status
  status=''
  [[ "$message" == *charging* ]] && status=charging
  [[ "$message" == *discharging* ]] && status=discharging
  [[ "$message" == *full* ]] && status=full
  [[ "$message" == *online=1* ]] && status=online
  [[ "$message" == *online=0* ]] && status=offline
  if [[ -n "$status" ]]; then
    REPLY="battery-status-$status"
  elif [[ "$message" =~ (change|add|remove)[[:space:]]+([^[:space:]]+) ]]; then
    REPLY="battery-${BASH_REMATCH[1]}-${BASH_REMATCH[2]}"
  else
    REPLY=battery-power-supply-change
  fi
}

handle_battery_event() {
  local message="$1" event_key
  battery_event_relevant "$message" || return 1
  battery_event_key "$message"
  event_key="$REPLY"
  debounce_accept "$event_key" "$debounce_us" || return 0
  refresh_i3blocks 15
}

refresh_i3blocks() {
  local signal="$1"
  pkill "-RTMIN+$signal" -u "$uid" -x i3blocks 9>&- 2>/dev/null || true
}

invalidate_public_ip() {
  local cache="$runtime/i3blocks_public_ip_$uid"
  [[ -e "$cache" ]] && rm -f -- "$cache" 2>/dev/null || true
}

declare -A LAST_EVENT_US=()
debounce_us="${STARTUP_EVENT_DEBOUNCE_MS:-200}"
[[ "$debounce_us" =~ ^[0-9]+$ ]] || debounce_us=200
(( debounce_us <= 2000 )) || debounce_us=2000
debounce_us=$((debounce_us * 1000))

worker_should_run=1
source_pid=''
recovery_sleep_pid=''
worker_cleanup() {
  worker_should_run=0
  if [[ -n "$recovery_sleep_pid" ]]; then
    kill -TERM "$recovery_sleep_pid" 2>/dev/null || true
    wait "$recovery_sleep_pid" 2>/dev/null || true
    recovery_sleep_pid=''
  fi
  if [[ -n "$source_pid" ]]; then
    kill -TERM "$source_pid" 2>/dev/null || true
    wait "$source_pid" 2>/dev/null || true
  fi
}

backoff_sleep() {
  sleep "$1" &
  recovery_sleep_pid="$!"
  wait "$recovery_sleep_pid" 2>/dev/null || true
  recovery_sleep_pid=''
}

run_network_listener() {
  local delay=1 line
  command -v nmcli >/dev/null 2>&1 || { event_log 'NetworkManager listener unavailable (nmcli missing)'; return 0; }
  trap worker_cleanup TERM INT HUP
  while (( worker_should_run )); do
    local fd=''
    exec {fd}< <(nmcli monitor 2>/dev/null)
    source_pid="$!"
    if [[ -z "$source_pid" || ! "$fd" =~ ^[0-9]+$ ]]; then
      event_log 'NetworkManager event stream could not start'
    else
      while (( worker_should_run )) && IFS= read -r -u "$fd" line; do
        handle_network_event "$line" && delay=1 || true
      done
      exec {fd}<&- 2>/dev/null || true
      wait "$source_pid" 2>/dev/null || true
      source_pid=''
    fi
    (( worker_should_run )) || break
    backoff_sleep "$delay"
    (( delay < 16 )) && delay=$((delay * 2))
  done
}

run_bluetooth_listener() {
  local delay=1 line message=''
  command -v dbus-monitor >/dev/null 2>&1 || { event_log 'BlueZ listener unavailable (dbus-monitor missing)'; return 0; }
  trap worker_cleanup TERM INT HUP
  while (( worker_should_run )); do
    local fd=''
    exec {fd}< <(dbus-monitor --system "type='signal',sender='org.bluez'" 2>/dev/null)
    source_pid="$!"
    if [[ -z "$source_pid" || ! "$fd" =~ ^[0-9]+$ ]]; then
      event_log 'BlueZ event stream could not start'
    else
      message=''
      while (( worker_should_run )) && IFS= read -r -u "$fd" line; do
        if [[ -z "$line" ]]; then
          handle_bluetooth_event "$message" && delay=1 || true
          message=''
        else
          message+="$line"$'\n'
        fi
      done
      exec {fd}<&- 2>/dev/null || true
      wait "$source_pid" 2>/dev/null || true
      source_pid=''
    fi
    (( worker_should_run )) || break
    backoff_sleep "$delay"
    (( delay < 16 )) && delay=$((delay * 2))
  done
}

run_battery_listener() {
  local delay=1 line message=''
  command -v udevadm >/dev/null 2>&1 || { event_log 'power-supply listener unavailable (udevadm missing)'; return 0; }
  trap worker_cleanup TERM INT HUP
  while (( worker_should_run )); do
    local fd=''
    exec {fd}< <(udevadm monitor --kernel --udev --subsystem-match=power_supply 2>/dev/null)
    source_pid="$!"
    if [[ -z "$source_pid" || ! "$fd" =~ ^[0-9]+$ ]]; then
      event_log 'power-supply event stream could not start'
    else
      while (( worker_should_run )) && IFS= read -r -u "$fd" line; do
        handle_battery_event "$line" && delay=1 || true
      done
      exec {fd}<&- 2>/dev/null || true
      wait "$source_pid" 2>/dev/null || true
      source_pid=''
    fi
    (( worker_should_run )) || break
    backoff_sleep "$delay"
    (( delay < 16 )) && delay=$((delay * 2))
  done
}

session_pid=''
stop_workers() {
  local pid
  trap - TERM INT HUP
  if [[ -n "$session_pid" ]]; then
    kill -TERM "$session_pid" 2>/dev/null || true
    wait "$session_pid" 2>/dev/null || true
    session_pid=''
  fi
  for pid in "${worker_pids[@]:-}"; do kill -TERM "$pid" 2>/dev/null || true; done
  for pid in "${worker_pids[@]:-}"; do wait "$pid" 2>/dev/null || true; done
}

main() {
  [[ "${STARTUP_SWAY_PREVIEW:-0}" != 1 ]] || exit 0
  [[ -n "${SWAYSOCK:-}" && -S "$SWAYSOCK" ]] || exit 0
  command -v swaymsg >/dev/null 2>&1 || { event_log 'Sway IPC unavailable'; exit 0; }
  command -v flock >/dev/null 2>&1 || { event_log 'flock is unavailable'; exit 0; }
  command -v pkill >/dev/null 2>&1 || { event_log 'pkill is unavailable'; exit 0; }
  swaymsg -s "$SWAYSOCK" -t get_version >/dev/null 2>&1 || exit 0
  [[ -d "$runtime" ]] || { event_log 'runtime directory unavailable'; exit 0; }
  exec 9>"$runtime/startup-status-events-$uid.lock" || exit 0
  flock -n 9 || exit 0

  trap 'stop_workers; exit 0' TERM INT HUP
  local -a worker_pids=()
  run_network_listener 9>&- & worker_pids+=("$!")
  run_bluetooth_listener 9>&- & worker_pids+=("$!")
  run_battery_listener 9>&- & worker_pids+=("$!")

  # A blocking Sway IPC subscription is the session lifetime signal; no timer
  # loop is needed to notice when the compositor exits.
  swaymsg -s "$SWAYSOCK" -m -t subscribe '["shutdown"]' 9>&- >/dev/null 2>&1 &
  session_pid="$!"
  wait "$session_pid" 2>/dev/null || true
  session_pid=''
  stop_workers
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  main "$@"
fi
