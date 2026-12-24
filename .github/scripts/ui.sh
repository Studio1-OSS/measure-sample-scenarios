# Helpers for driving an app on the emulator by what's on screen.
# Source it: . .github/scripts/ui.sh

SHOTS=${SHOTS:-shots}
mkdir -p "$SHOTS"
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

log() { echo "[$(date +%H:%M:%S)] $*"; }

dump() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1 && adb exec-out cat /sdcard/ui.xml; }

# find TEXT: prints "x y" of the element, or fails.
find() { dump | python3 "$HERE/ui_find.py" "$1"; }

# dismiss_anr: the emulator is slow, so Android sometimes says an app "isn't
# responding", over whatever is on screen. Logs which app it was. Closes other
# apps, because their pop-up comes back; waits for the sample ($APP_NAME).
dismiss_anr() {
  local xml pos title button="Close app"
  xml=$(dump)
  title=$(printf '%s' "$xml" | grep -oE 'text="[^"]*t responding"' | head -1 | cut -d'"' -f2)
  [ -n "$title" ] || return 1
  case "$title" in "${APP_NAME:?}"*) button="Wait" ;; esac
  pos=$(printf '%s' "$xml" | python3 "$HERE/ui_find.py" "$button") || return 1
  adb shell input tap $pos
  log "dismissed ($button): $title"
}

# wait_for TEXT [SECONDS]: waits until TEXT is on screen.
wait_for() {
  local text=$1 timeout=${2:-30} i
  for ((i = 0; i < timeout; i += 2)); do
    dismiss_anr && sleep 2
    if find "$text" >/dev/null; then log "on screen: $text"; return 0; fi
    sleep 2
  done
  log "NOT on screen after ${timeout}s: $text"
  log "what is on screen: $(on_screen)"
  return 1
}

# on_screen: the texts on screen, on one line, for the log.
on_screen() {
  local xml; xml=$(dump)
  [ -n "$xml" ] || { echo "(couldn't read the screen)"; return; }
  printf '%s' "$xml" | grep -oE ' (text|content-desc)="[^"]+"' | cut -d'"' -f2 | paste -sd'|' -
}

# die MESSAGE: the demo can't go on. Fails the job, so a run that didn't
# replay the bug never looks like one that did.
die() { shot "failed"; log "FAILED: $*"; echo "::error::$*"; summary; exit 1; }

# tap TEXT [SECONDS]: waits for TEXT, then taps its centre.
tap() {
  local text=$1 timeout=${2:-30} pos try
  for try in 1 2 3; do
    wait_for "$text" "$timeout" || return 1
    # A pop-up can appear in between, so look again if it's gone.
    if pos=$(find "$text"); then
      adb shell input tap $pos
      log "tapped: $text"
      sleep 1
      return 0
    fi
  done
  return 1
}

# must_tap TEXT [SECONDS]: tap, or fail the job.
must_tap() { tap "$@" || die "couldn't tap \"$1\""; }

# summary: crashes, player errors and Measure's own lines from the device log.
summary() {
  echo "::group::Device log: crashes, kills, player errors and Measure"
  grep -E "E AndroidRuntime|ANR in|Process ${PKG:?} .*has died| [EWI] Measure|ExoPlayer|BehindLiveWindow" "$SHOTS/logcat.txt" | tail -80
  echo "::endgroup::"
}

# measure_queue: how much Measure's SDK still has on the phone. It deletes what
# it has sent, so a falling count means the data is reaching Measure.
measure_queue() {
  local n
  n=$(adb shell "for t in events spans batches; do echo \$t=\$(sqlite3 /data/data/$PKG/databases/measure.db \"select count(*) from \$t\" 2>&1); done" | tr -d '\r' | paste -sd' ' -)
  log "Measure queue ($1): ${n:-unknown}"
}

# shot NAME: saves a screenshot.
shot() { adb exec-out screencap -p > "$SHOTS/$1.png"; log "screenshot: $1"; }
