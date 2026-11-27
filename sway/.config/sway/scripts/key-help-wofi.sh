#!/usr/bin/env bash
set -u

STYLE="${XDG_CONFIG_HOME:-$HOME/.config}/wofi/style.css"

# ============================================================
# Neo Sway Keybinding Menu
# ============================================================

WIDTH=620
HEIGHT=820

entries=(
  "@ 01. Main menu and applications|"
  "Super + Space|Main application menu"
  "Super + Alt + Space|Four-column application grid"
  "Super + Escape|System / power menu"
  "Super + Ctrl + L|Lock screen"
  "Super + Enter|Preferred terminal"
  "Super + Alt + Enter|Secondary terminal"
  "Super + Shift + Enter|Preferred browser"
  "Super + Shift + F|File manager"
  "Super + Shift + N|Neovim"
  "Super + Shift + C|VS Code / VSCodium"
  "Super + Shift + O|Obsidian"
  "Super + Shift + T|Telegram"
  "Super + Shift + Slash|KeePassXC password manager"
  "Alt + Shift + M|Preferred editor"
  "Alt + Shift + S|Screenshot"
  "Print|Screenshot"
  "Super + K|Open this keybinding guide"
  "Shift + F1|Open this keybinding guide"

  "@ 02. Window management|"
  "Super + W|Close focused window"
  "Super + Q|Close focused window (alternative)"
  "Ctrl + Alt + Delete|Close all application windows"
  "Super + T|Toggle floating / tiled"
  "Super + O|Toggle sticky floating"
  "Super + F|Toggle fullscreen"
  "Super + A|Focus parent container"

  "@ 03. Window navigation|"
  "Super + Left|Focus left window"
  "Super + Down|Focus lower window"
  "Super + Up|Focus upper window"
  "Super + Right|Focus right window"
  "Super + Shift + Left|Move window left"
  "Super + Shift + Down|Move window down"
  "Super + Shift + Up|Move window up"
  "Super + Shift + Right|Move window right"
  "Super + Shift + Ctrl + Left|Move window to left output"
  "Super + Shift + Ctrl + Down|Move window to lower output"
  "Super + Shift + Ctrl + Up|Move window to upper output"
  "Super + Shift + Ctrl + Right|Move window to right output"
  "Alt + Tab|Focus next window"
  "Alt + Shift + Tab|Focus previous window"
  "Ctrl + Alt + Tab|Focus next output"
  "Ctrl + Alt + Shift + Tab|Focus previous output"

  "@ 04. Layout management|"
  "Super + J|Toggle horizontal / vertical split"
  "Super + L|Cycle split-horizontal, split-vertical, tabbed, stacking"
  "Super + Alt + L|Cycle layouts in reverse"

  "@ 05. Workspace management|"
  "Super + 1 … 9|Switch to workspace 1 … 9"
  "Super + 0|Switch to workspace 10"
  "Super + Shift + 1 … 9|Move window and switch to workspace 1 … 9"
  "Super + Shift + 0|Move window and switch to workspace 10"
  "Super + Shift + Alt + 1 … 9|Move window to workspace 1 … 9, stay here"
  "Super + Shift + Alt + 0|Move window to workspace 10, stay here"
  "Super + Tab|Next workspace"
  "Super + Shift + Tab|Previous workspace"
  "Super + Ctrl + Tab|Return to previous workspace"

  "@ 06. Scratchpad management|"
  "Super + S|Show scratchpad window"
  "Super + Alt + S|Send focused window to scratchpad"

  "@ 07. Window resizing|"
  "Super + R|Enter resize mode"
  "Resize mode: J|Shrink width by 4 px"
  "Resize mode: K|Grow height by 4 px"
  "Resize mode: L|Shrink height by 4 px"
  "Resize mode: Semicolon|Grow width by 4 px"
  "Resize mode: Arrows|Resize by 4 px"
  "Super + Minus / Equal|Expand / shrink width"
  "Super + Shift + Minus / Equal|Shrink / expand height"
  "Super + Alt + Minus / Equal|Resize by 5 px"
  "Super + Ctrl + Minus / Equal|Resize by 30 px"

  "@ 08. Monitor management|"
  "Super + Shift + Alt + Left|Move workspace to left output"
  "Super + Shift + Alt + Down|Move workspace to lower output"
  "Super + Shift + Alt + Up|Move workspace to upper output"
  "Super + Shift + Alt + Right|Move workspace to right output"

  "@ 09. System and power controls|"
  "Ctrl + Alt + R|Reload Sway configuration"
  "Ctrl + Alt + E|Log out to the GDM login screen"
  "Ctrl + Alt + T|Open system monitor"
  "Ctrl + Alt + Shift + P|Open terminal power menu"
  "Ctrl + Alt + Shift + Delete|Turn off display outputs"
  "Ctrl + Alt + N|Toggle night light"
  "Ctrl + Shift + Super + Q|Power off"
  "Ctrl + Shift + Super + A|Reboot"
  "Ctrl + Shift + Super + S|Suspend"

  "@ 10. Network and hardware menus|"
  "Super + Ctrl + A|Audio / volume-brightness menu"
  "Super + Ctrl + B|Bluetooth menu"
  "Super + Ctrl + N|Wi-Fi / network menu"
  "Super + Ctrl + P|Power panel"
  "XF86RFKill|Toggle Wi-Fi radio"

  "@ 11. Notifications and clipboard|"
  "Super + Ctrl + V|Clipboard history"
  "Ctrl + Alt + Comma|Dismiss latest notification"
  "Ctrl + Alt + Shift + Comma|Dismiss all notifications"
  "Ctrl + Alt + Period|Toggle notification pause"

  "@ 12. Audio and brightness|"
  "XF86AudioLowerVolume|Decrease volume by 5%"
  "XF86AudioRaiseVolume|Increase volume by 5%"
  "XF86AudioMute|Toggle audio mute"
  "Alt + XF86AudioLowerVolume|Decrease volume by 1%"
  "Alt + XF86AudioRaiseVolume|Increase volume by 1%"
  "XF86MonBrightnessDown|Decrease brightness by 2%"
  "XF86MonBrightnessUp|Increase brightness by 2%"
  "Shift + XF86MonBrightnessDown|Set brightness to minimum"
  "Shift + XF86MonBrightnessUp|Set brightness to maximum"
  "Alt + XF86MonBrightnessDown|Decrease brightness by 1%"
  "Alt + XF86MonBrightnessUp|Increase brightness by 1%"

  "@ 13. Screenshot and capture|"
  "Alt + Shift + S|Capture screenshot"
  "Print|Capture screenshot"

  "@ 14. Mouse controls|"
  "Super + Left Mouse|Drag window"
  "Super + Right Mouse|Resize window"
  "Super + Mouse Wheel Up|Previous workspace"
  "Super + Mouse Wheel Down|Next workspace"
)

# ------------------------------------------------------------
# Markup helpers
# ------------------------------------------------------------

escape_markup() {
    REPLY="$1"
    REPLY="${REPLY//&/\&amp;}"
    REPLY="${REPLY//</\&lt;}"
    REPLY="${REPLY//>/\&gt;}"
}

keycap() {
    escape_markup "$1"
    REPLY="<span background=\"#315273\" foreground=\"#f2f8ff\"><b> $REPLY </b></span>"
}

combo_markup() {
    local combo="$1"
    local output=""
    local part
    local -a parts=()

    combo="${combo// + /+}"

    IFS='+' read -ra parts <<< "$combo"

    for part in "${parts[@]}"; do
        part="${part#"${part%%[![:space:]]*}"}"
        part="${part%"${part##*[![:space:]]}"}"

        [[ -z "$part" ]] && continue

        [[ -n "$output" ]] &&
            output+=' <span foreground="#a9bed4"><b>+</b></span> '

        keycap "$part"
        output+="$REPLY"
    done

    REPLY="$output"
}

# ------------------------------------------------------------
# Build entries
# ------------------------------------------------------------

build_menu() {
    local entry combo action combo_rendered action_rendered

    for entry in "${entries[@]}"; do
        IFS='|' read -r combo action <<< "$entry"

        # Section header
        if [[ "$combo" == @* ]]; then
            printf \
                '<span foreground="#a6d5ff"><b> 󰘳  %s</b></span>\n' \
                "${combo#@ }"
            continue
        fi

        combo_markup "$combo"
        combo_rendered="$REPLY"
        escape_markup "$action"
        action_rendered="$REPLY"

        printf \
            '%s <span foreground="#b2c6da">→</span> <span foreground="#f1f5f9">%s</span>\n' \
            "$combo_rendered" "$action_rendered"
    done
}

# ------------------------------------------------------------
# Wofi
# ------------------------------------------------------------

build_menu |
"$HOME/.local/bin/wofi-popup.sh" \
    --dmenu \
    --show dmenu \
    --location top right \
    --allow-images \
    --allow-markup \
    --insensitive \
    --matching contains \
    --sort-order default \
    --gtk-dark \
    --prompt "󰍉  Search keybindings" \
    --style "$STYLE" \
    --width "$WIDTH" \
    --height "$HEIGHT" \
    --term foot \
    --xoffset 0 \
    --yoffset 0 \
    --hide-scroll \
    --cache-file /dev/null \
    --define layer=overlay \
    --define image_size=22 \
    >/dev/null
