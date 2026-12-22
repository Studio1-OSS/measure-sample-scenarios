#!/usr/bin/env bash
# Watches the final on Boundary for about 3 minutes during the traffic spike,
# so Measure gets real playback.rebuffer, js.stall and stream_health data.
# Usage: boundary-demo.sh <version name> <path to apk>
set -u
VERSION=$1
APK=$2
PKG=dev.boundarydemo.live
APP_NAME="Boundary"
. "$(dirname "$0")/ui.sh"

# Lets measure_queue read the app's data. It restarts adbd, so do it first.
adb root >/dev/null 2>&1
adb wait-for-device
sleep 3

adb logcat -c
adb logcat > "$SHOTS/logcat.txt" 2>&1 &
adb install -r -g "$APK"
# Let the freshly booted emulator settle, and clear any pop-up.
sleep 20
dismiss_anr || true
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null
sleep 15
shot "$VERSION-01-home"

must_tap "Watch live" 60
for i in 1 2 3 4 5 6; do
  sleep 30
  shot "$VERSION-02-watching-$i"
  log "what is on screen: $(on_screen)"
done
tap "Scorecard" 10 && sleep 5 && shot "$VERSION-03-scorecard"
tap "Win chance" 10 && sleep 5 && shot "$VERSION-04-win-chance"

# Leave the Watch screen (ends watch.session and sends watch_ended), then
# background the app and give Measure time to send what it has.
adb shell input keyevent KEYCODE_BACK
sleep 5
adb shell input keyevent KEYCODE_HOME
measure_queue "before waiting"
log "waiting for Measure to upload"
sleep 90
adb shell monkey -p $PKG -c android.intent.category.LAUNCHER 1 >/dev/null
sleep 5
adb shell input keyevent KEYCODE_HOME
sleep 30
measure_queue "at the end"
summary
log "done"
