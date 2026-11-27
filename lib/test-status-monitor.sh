#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
source "$SCRIPT_DIR/sway/.local/bin/monitor-status-events.sh"

fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
expect() { [[ "$1" == "$2" ]] || fail "$3 (expected $2, got $1)"; }

TEST_NOW=1000000
event_now_us() { REPLY="$TEST_NOW"; }
debounce_us=200000
LAST_EVENT_US=()
signals=()
invalidations=0
refresh_i3blocks() { signals+=("$1"); }
invalidate_public_ip() { invalidations=$((invalidations + 1)); }

network_event_relevant 'wlan0: scanning' && fail 'unrelated network scan was accepted'
handle_network_event 'wlan0: connected' || fail 'network connect event was rejected'
expect "${signals[*]}" 13 'network connect must target signal 13'
expect "$invalidations" 1 'network connect must invalidate the public IP cache'
TEST_NOW=$((TEST_NOW + 100000))
handle_network_event 'wlan0: connected' || fail 'duplicate connect should be harmless'
expect "${#signals[@]}" 1 'duplicate network event was not deduplicated'
TEST_NOW=$((TEST_NOW + 50000))
handle_network_event 'wlan0: disconnected' || fail 'rapid disconnect transition was suppressed'
expect "${signals[*]}" '13 13' 'connect/disconnect transition must refresh network twice'
expect "$invalidations" 2 'disconnect must invalidate public IP cache'
TEST_NOW=$((TEST_NOW + 300000))
handle_network_event "Connectivity is now 'full'" || fail 'connectivity change was rejected'
expect "${signals[*]}" '13 13 13' 'connectivity change must refresh network status'

signals=()
LAST_EVENT_US=()
TEST_NOW=$((TEST_NOW + 1000000))
bluetooth_connected=$'signal time=1 sender=:1.2 -> destination=(null destination) serial=2 path=/org/bluez/hci0/dev_A; interface=org.freedesktop.DBus.Properties; member=PropertiesChanged\n string "org.bluez.Device1"\n string "Connected"\n variant boolean true\n'
bluetooth_disconnected=$'signal time=2 sender=:1.2 -> destination=(null destination) serial=3 path=/org/bluez/hci0/dev_A; interface=org.freedesktop.DBus.Properties; member=PropertiesChanged\n string "org.bluez.Device1"\n string "Connected"\n variant boolean false\n'
bluetooth_irrelevant=$'signal time=3 path=/org/bluez/hci0/dev_A; interface=org.freedesktop.DBus.Properties; member=PropertiesChanged\n string "org.bluez.Device1"\n string "RSSI"\n variant int16 -50\n'
handle_bluetooth_event "$bluetooth_connected" || fail 'Bluetooth connect event was rejected'
handle_bluetooth_event "$bluetooth_connected" || fail 'duplicate Bluetooth event should be harmless'
TEST_NOW=$((TEST_NOW + 50000))
handle_bluetooth_event "$bluetooth_disconnected" || fail 'rapid Bluetooth disconnect was suppressed'
handle_bluetooth_event "$bluetooth_irrelevant" && fail 'irrelevant Bluetooth property change was accepted'
expect "${signals[*]}" '14 14' 'Bluetooth transitions must target signal 14'

signals=()
LAST_EVENT_US=()
TEST_NOW=$((TEST_NOW + 1000000))
handle_battery_event 'UDEV change /devices/platform/AC/power_supply/AC (power_supply) POWER_SUPPLY_ONLINE=1' || fail 'charger event was rejected'
handle_battery_event 'UDEV change /devices/platform/AC/power_supply/AC (power_supply) POWER_SUPPLY_ONLINE=1' || fail 'duplicate power event should be harmless'
TEST_NOW=$((TEST_NOW + 50000))
handle_battery_event 'UDEV change /devices/platform/BAT0/power_supply/BAT0 POWER_SUPPLY_STATUS=Discharging (power_supply)' || fail 'battery state transition was suppressed'
expect "${signals[*]}" '15 15' 'battery changes must target signal 15'

# Run the actual supervisor against mocked event sources and a local IPC
# socket. This validates routing, cache invalidation, listener recovery, and
# orderly session shutdown without touching the live desktop.
test_tmp="$(mktemp -d)"
test_cleanup() {
  [[ -z "${monitor_pid:-}" ]] || kill -TERM "$monitor_pid" 2>/dev/null || true
  [[ -z "${metrics_pid:-}" ]] || kill -TERM "$metrics_pid" 2>/dev/null || true
  [[ -z "${socket_pid:-}" ]] || kill "$socket_pid" 2>/dev/null || true
  [[ -z "${session_fd_open:-}" ]] || exec 8>&- 2>/dev/null || true
  [[ -z "${original_comm:-}" ]] || printf '%s\n' "$original_comm" >"/proc/$$/comm" 2>/dev/null || true
  rm -rf -- "$test_tmp"
}
trap test_cleanup EXIT
mkdir -p "$test_tmp/bin" "$test_tmp/runtime"
python3 -c 'import socket,sys,time; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); time.sleep(30)' "$test_tmp/sway.sock" >/dev/null 2>&1 &
socket_pid=$!
for _ in {1..100}; do [[ -S "$test_tmp/sway.sock" ]] && break; sleep 0.01; done
if [[ ! -S "$test_tmp/sway.sock" ]]; then
  kill "$socket_pid" 2>/dev/null || true
  socket_pid=''
  printf '%s\n' 'SKIP: supervisor integration requires local Unix-socket creation (the isolated parser tests passed)'
  exit 0
fi

cat >"$test_tmp/bin/swaymsg" <<'MOCK'
#!/usr/bin/env bash
case " $* " in
  *' -m '*) printf '%s\n' "$BASHPID" >>"$MOCK_SWAYMSG_PIDS"; exec cat "$MOCK_SESSION_FIFO" ;;
  *) exit 0 ;;
esac
MOCK
cat >"$test_tmp/bin/nmcli" <<'MOCK'
#!/usr/bin/env bash
count=0
[[ ! -r "$MOCK_NMCLI_COUNT" ]] || read -r count <"$MOCK_NMCLI_COUNT"
count=$((count + 1))
printf '%s\n' "$count" >"$MOCK_NMCLI_COUNT"
printf '%s\n' 'wlan0: connected'
if (( count == 1 )); then exit 1; fi
printf '%s\n' "$BASHPID" >>"$MOCK_SOURCE_PIDS"
exec sleep 600
MOCK
cat >"$test_tmp/bin/dbus-monitor" <<'MOCK'
#!/usr/bin/env bash
count=0
[[ ! -r "$MOCK_DBUS_COUNT" ]] || read -r count <"$MOCK_DBUS_COUNT"
count=$((count + 1))
printf '%s\n' "$count" >"$MOCK_DBUS_COUNT"
printf '%s\n' 'signal path=/org/bluez/hci0/dev_A; interface=org.freedesktop.DBus.Properties; member=PropertiesChanged' ' string "org.bluez.Device1"' ' string "Connected"' ' variant boolean true' ''
if (( count == 1 )); then exit 1; fi
printf '%s\n' "$BASHPID" >>"$MOCK_SOURCE_PIDS"
exec sleep 600
MOCK
cat >"$test_tmp/bin/udevadm" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' 'UDEV [1.0] change /devices/platform/AC/power_supply/AC (power_supply)' 'ACTION=change' 'SUBSYSTEM=power_supply' 'POWER_SUPPLY_ONLINE=1' ''
printf '%s\n' "$BASHPID" >>"$MOCK_SOURCE_PIDS"
exec sleep 600
MOCK
cat >"$test_tmp/bin/pkill" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$MOCK_SIGNAL_LOG"
MOCK
cat >"$test_tmp/bin/pgrep" <<'MOCK'
#!/usr/bin/env bash
printf '%s\n' "$MOCK_METRICS_TARGET_PID"
MOCK
chmod 755 "$test_tmp/bin/"*
mkfifo "$test_tmp/session.fifo"
export PATH="$test_tmp/bin:$PATH" MOCK_SESSION_FIFO="$test_tmp/session.fifo"
export MOCK_NMCLI_COUNT="$test_tmp/nmcli-count" MOCK_SIGNAL_LOG="$test_tmp/signals"
export MOCK_DBUS_COUNT="$test_tmp/dbus-count"
export MOCK_SWAYMSG_PIDS="$test_tmp/swaymsg-pids"
export MOCK_SOURCE_PIDS="$test_tmp/source-pids"
export MOCK_METRICS_TARGET_PID="$$"
export HOME="$test_tmp/home" XDG_RUNTIME_DIR="$test_tmp/runtime" SWAYSOCK="$test_tmp/sway.sock"
mkdir -p "$HOME/.cache"
printf cached >"$XDG_RUNTIME_DIR/i3blocks_public_ip_$UID"
"$SCRIPT_DIR/sway/.local/bin/monitor-status-events.sh" &
monitor_pid=$!
# Opening the writer confirms the supervisor's Sway subscription is listening.
exec 8>"$MOCK_SESSION_FIFO"
session_fd_open=1
for _ in {1..400}; do
  [[ -s "$MOCK_SIGNAL_LOG" ]] && [[ "$(wc -l <"$MOCK_SIGNAL_LOG")" -ge 3 ]] && break
  sleep 0.025
done
grep -q -- '-RTMIN+13' "$MOCK_SIGNAL_LOG" || fail 'mock network event did not send signal 13'
grep -q -- '-RTMIN+14' "$MOCK_SIGNAL_LOG" || fail 'mock BlueZ event did not send signal 14'
grep -q -- '-RTMIN+15' "$MOCK_SIGNAL_LOG" || fail 'mock power-supply event did not send signal 15'
[[ ! -e "$XDG_RUNTIME_DIR/i3blocks_public_ip_$UID" ]] || fail 'mock network event did not invalidate the public-IP cache'
for _ in {1..120}; do
  [[ -r "$MOCK_NMCLI_COUNT" ]] && [[ "$(cat "$MOCK_NMCLI_COUNT")" -ge 2 ]] && break
  sleep 0.025
done
[[ "$(cat "$MOCK_NMCLI_COUNT")" -ge 2 ]] || fail 'failed NetworkManager stream did not recover'
[[ "$(cat "$MOCK_DBUS_COUNT")" -ge 2 ]] || fail 'failed BlueZ stream did not recover independently'
exec 8>&-
session_fd_open=''
for _ in {1..200}; do kill -0 "$monitor_pid" 2>/dev/null || break; sleep 0.025; done
if kill -0 "$monitor_pid" 2>/dev/null; then fail 'event monitor did not stop when the Sway stream closed'; fi
wait "$monitor_pid" || fail 'event monitor returned failure during clean Sway shutdown'
monitor_pid=''

original_comm="$(</proc/$$/comm)"
printf '%s\n' i3blocks >"/proc/$$/comm"
trap 'printf "%s\n" "-RTMIN+12" >>"$MOCK_SIGNAL_LOG"' RTMIN+12
mkfifo "$test_tmp/metrics.fifo"
MOCK_SESSION_FIFO="$test_tmp/metrics.fifo" STARTUP_METRICS_INTERVAL=0.2 \
  "$SCRIPT_DIR/sway/.local/bin/refresh-fast-status.sh" &
metrics_pid=$!
exec 8>"$test_tmp/metrics.fifo"
session_fd_open=1
for _ in {1..200}; do
  grep -q -- '-RTMIN+12' "$MOCK_SIGNAL_LOG" 2>/dev/null && break
  sleep 0.025
done
grep -q -- '-RTMIN+12' "$MOCK_SIGNAL_LOG" || fail 'metrics service did not send signal 12'
kill -TERM "$metrics_pid" 2>/dev/null || true
for _ in {1..100}; do kill -0 "$metrics_pid" 2>/dev/null || break; sleep 0.025; done
if kill -0 "$metrics_pid" 2>/dev/null; then fail 'metrics service did not stop cleanly on SIGTERM'; fi
wait "$metrics_pid" || fail 'metrics service returned failure during SIGTERM'
metrics_pid=''
exec 8>&-
session_fd_open=''
while IFS= read -r child_pid; do
  kill -0 "$child_pid" 2>/dev/null && fail "Sway IPC child $child_pid was orphaned after service shutdown"
done <"$MOCK_SWAYMSG_PIDS"
while IFS= read -r child_pid; do
  kill -0 "$child_pid" 2>/dev/null && fail "event source child $child_pid was orphaned after service shutdown"
done <"$MOCK_SOURCE_PIDS"

printf '%s\n' 'PASS: event routing, state deduplication, cache invalidation, listener recovery, metrics signal, and clean shutdown'
