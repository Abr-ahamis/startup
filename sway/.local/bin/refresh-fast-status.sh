#!/usr/bin/env bash
# Keep measurement refresh separate from event-driven device notifications.
set -uo pipefail

uid="${UID:-$(id -u)}"
runtime="${XDG_RUNTIME_DIR:-/run/user/$uid}"
interval="${STARTUP_METRICS_INTERVAL:-1}"
[[ "$interval" =~ ^([0-9]+([.][0-9]+)?|[.][0-9]+)$ ]] || interval=1
awk -v value="$interval" 'BEGIN { exit !(value >= 0.2 && value <= 10) }' || interval=1

[[ "${STARTUP_SWAY_PREVIEW:-0}" != 1 ]] || exit 0
[[ -n "${SWAYSOCK:-}" && -S "$SWAYSOCK" ]] || exit 0
command -v swaymsg >/dev/null 2>&1 || exit 0
command -v pgrep >/dev/null 2>&1 || exit 0
command -v flock >/dev/null 2>&1 || exit 0
swaymsg -s "$SWAYSOCK" -t get_version >/dev/null 2>&1 || exit 0
[[ -d "$runtime" ]] || exit 0

exec 9>"$runtime/startup-fast-status-$uid.lock" || exit 0
flock -n 9 || exit 0

stopping=0
sleep_pid=''
session_pid=''
stop_metrics() {
  stopping=1
  if [[ -n "$sleep_pid" ]]; then
    kill -TERM "$sleep_pid" 2>/dev/null || true
    wait "$sleep_pid" 2>/dev/null || true
    sleep_pid=''
  fi
  if [[ -n "$session_pid" ]]; then
    kill -TERM "$session_pid" 2>/dev/null || true
    wait "$session_pid" 2>/dev/null || true
    session_pid=''
  fi
}
trap stop_metrics TERM INT HUP
declare -a i3blocks_pids=()
refresh_i3blocks_pids() {
  mapfile -t i3blocks_pids < <(pgrep -u "$uid" -x i3blocks 2>/dev/null || true)
}
send_metrics_signal() {
  local pid signaled=0
  for pid in "${i3blocks_pids[@]}"; do
    [[ -r "/proc/$pid/comm" && "$(</proc/$pid/comm)" == i3blocks ]] || continue
    kill -RTMIN+12 "$pid" 2>/dev/null && signaled=1 || true
  done
  if (( signaled == 0 )); then
    refresh_i3blocks_pids
    for pid in "${i3blocks_pids[@]}"; do
      [[ -r "/proc/$pid/comm" && "$(</proc/$pid/comm)" == i3blocks ]] || continue
      kill -RTMIN+12 "$pid" 2>/dev/null && signaled=1 || true
    done
  fi
}
refresh_i3blocks_pids
swaymsg -s "$SWAYSOCK" -m -t subscribe '["shutdown"]' 9>&- >/dev/null 2>&1 &
session_pid="$!"
while (( stopping == 0 )) && [[ -S "$SWAYSOCK" ]] && kill -0 "$session_pid" 2>/dev/null; do
  sleep "$interval" 9>&- &
  sleep_pid="$!"
  wait "$sleep_pid" || true
  sleep_pid=''
  (( stopping == 0 )) || break
  [[ -S "$SWAYSOCK" ]] || break
  send_metrics_signal
done
if [[ -n "$session_pid" ]]; then
  wait "$session_pid" 2>/dev/null || true
  session_pid=''
fi
