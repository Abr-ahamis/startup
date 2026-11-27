#!/usr/bin/env bash

set -euo pipefail

if ! command -v gsettings >/dev/null 2>&1 || ! gsettings list-schemas | grep -qx 'org.gnome.Terminal.Legacy.Settings'; then
    exit 0
fi

# Hide the GNOME Terminal menu bar when GNOME Terminal is installed.
gsettings set org.gnome.Terminal.Legacy.Settings default-show-menubar false || exit 0

# Get the default GNOME Terminal profile UUID
PROFILE=$(gsettings get org.gnome.Terminal.ProfilesList default 2>/dev/null | tr -d "'")
[[ -n "$PROFILE" ]] || exit 0

# Profile path
PROFILE_PATH="org.gnome.Terminal.Legacy.Profile:/org/gnome/terminal/legacy/profiles:/:${PROFILE}/"

echo "[+] Using profile: $PROFILE"

# Disable theme colors
gsettings set "$PROFILE_PATH" use-theme-colors false || exit 0

# GNOME Terminal profile colors
gsettings set "$PROFILE_PATH" foreground-color '#CDD6F4' || true
gsettings set "$PROFILE_PATH" background-color '#1E1E2E' || true
gsettings set "$PROFILE_PATH" bold-color '#F5E0DC' || true
gsettings set "$PROFILE_PATH" cursor-foreground-color '#1E1E2E' || true
gsettings set "$PROFILE_PATH" cursor-background-color '#F5E0DC' || true
gsettings set "$PROFILE_PATH" highlight-foreground-color '#F5E0DC' || true
gsettings set "$PROFILE_PATH" highlight-background-color '#45475A' || true

gsettings set "$PROFILE_PATH" palette \
"['#313244', '#F38BA8', '#A6E3A1', '#F9E2AF', '#89B4FA', '#CBA6F7', '#94E2D5', '#BAC2DE', '#6C7086', '#F38BA8', '#A6E3A1', '#F9E2AF', '#89B4FA', '#CBA6F7', '#94E2D5', '#A6ADC8']" || true

# Enable transparency
gsettings set "$PROFILE_PATH" use-transparent-background true || true

# Transparency amount
# 0 = fully transparent
# 100 = fully opaque
# 50 = 50% transparent
gsettings set "$PROFILE_PATH" background-transparency-percent 20 || true

if command -v systemctl >/dev/null 2>&1; then
    systemctl --user daemon-reload >/dev/null 2>&1 || true
fi

echo "[✓] GNOME Terminal configured successfully."
