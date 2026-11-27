#!/usr/bin/env bash
# Shared palette for i3blocks.  Source this file; it deliberately prints nothing.
PRIMARY_TEXT='#CDD6F4'; SECONDARY_TEXT='#A6ADC8'; DISABLED='#6C7086'
ACCENT='#89B4FA'; HEALTHY='#A6E3A1'; ATTENTION='#F9E2AF'; WARNING='#FAB387'
CRITICAL='#F38BA8'; MEDIA='#CBA6F7'; NOTIFICATIONS='#F38BA8'; NETWORK='#89B4FA'
STABLE_ICON="$ACCENT"
percentage_color() {
  local value="${1:-0}"
  [[ "$value" =~ ^-?[0-9]+$ ]] || value=0
  (( value < 0 )) && value=0; (( value > 100 )) && value=100
  if (( value >= 85 )); then
    printf '%s\n' "$CRITICAL"
  elif (( value >= 75 )); then
    printf '%s\n' "$WARNING"
  elif (( value >= 40 )); then
    printf '%s\n' "$ATTENTION"
  else
    printf '%s\n' "$ACCENT"
  fi
}
