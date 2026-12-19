# Helpers for driving an app on the emulator by what's on screen.
# Source it: . .github/scripts/ui.sh

SHOTS=${SHOTS:-shots}
mkdir -p "$SHOTS"
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

log() { echo "[$(date +%H:%M:%S)] $*"; }

dump() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 && adb exec-out cat /sdcard/ui.xml; }

# find TEXT: prints "x y" of the element, or fails.
find() { dump | python3 "$HERE/ui_find.py" "$1"; }

# wait_for TEXT [SECONDS]: waits until TEXT is on screen.
wait_for() {
  local text=$1 timeout=${2:-30} i
  for ((i = 0; i < timeout; i += 2)); do
    if find "$text" >/dev/null; then log "on screen: $text"; return 0; fi
    sleep 2
  done
  log "NOT on screen after ${timeout}s: $text"
  return 1
}

# tap TEXT [SECONDS]: waits for TEXT, then taps its centre.
tap() {
  local text=$1 timeout=${2:-30} pos
  wait_for "$text" "$timeout" || return 1
  pos=$(find "$text") || return 1
  adb shell input tap $pos
  log "tapped: $text"
  sleep 1
}

# shot NAME: saves a screenshot.
shot() { adb exec-out screencap -p > "$SHOTS/$1.png"; log "screenshot: $1"; }
