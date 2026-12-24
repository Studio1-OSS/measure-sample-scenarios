#!/usr/bin/env bash
# Replays the Rush Rider proof-of-delivery bug on the emulator, so Measure
# gets real sessions. Usage: rider-demo.sh <version name> <path to apk>
#
# The rider server runs with NETWORK=basement, so every proof upload is on a
# weak signal (320 kbps, dropped 15-35 s in).
set -u
VERSION=$1
APK=$2
PKG=dev.rushdemo.rider
APP_NAME="Rush Rider"
. "$(dirname "$0")/ui.sh"

# Needed for the kill further down. It restarts adbd, which would end a
# running logcat, so do it before anything else.
adb root >/dev/null 2>&1
adb wait-for-device
sleep 3

adb logcat -c
adb logcat > "$SHOTS/logcat.txt" 2>&1 &
adb install -r -g "$APK"
# Let the freshly booted emulator settle, and clear any pop-up.
sleep 20
dismiss_anr || true
adb shell pm grant $PKG android.permission.ACCESS_FINE_LOCATION || true
adb shell pm grant $PKG android.permission.POST_NOTIFICATIONS || true
adb emu geo fix 77.6412 12.9719
adb shell am start -n $PKG/.MainActivity
sleep 8
shot "$VERSION-01-launch"

# Go online and take an order.
must_tap "Go online" 60
must_tap "Accept order" 60
shot "$VERSION-02-accepted"
adb emu geo fix 77.6420 12.9725
must_tap "Arrived at restaurant"
must_tap "Picked up the order"
adb emu geo fix 77.6455 12.9762
must_tap "Arrived at customer"
shot "$VERSION-03-at-customer"

# Proof of delivery with a 12 MP photo.
must_tap "Take proof photo"
must_tap "Use 12 MP test photo (emulator)"
sleep 5
shot "$VERSION-04-photo"

if [ "$VERSION" = "1.0.0" ]; then
  # The upload fails; the rider tries again, twice, and can't deliver.
  for attempt in 2 3; do
    wait_for "Try again" 90 || die "the upload didn't fail, so the bug wasn't replayed"
    shot "$VERSION-05-failed-$attempt"
    must_tap "Try again" 10
    sleep 3
  done
  wait_for "Try again" 90 || die "the third upload didn't fail"
  shot "$VERSION-06-still-stuck"
else
  # Deliver at once; the photo uploads in the background.
  sleep 3
  shot "$VERSION-05-uploading"
  must_tap "Mark delivered" 30
  sleep 20
  shot "$VERSION-06-delivered"
fi

# A mid-shift kill: go to the home screen and kill the process. Android
# records it as "signaled", not "low_memory", because it wasn't Android that
# ran out of memory. Tracking starts again when Android restarts the service or,
# if it can't, when the app is reopened. Either way the first fix after a gap
# of over 2 minutes is reported as location_gap.
adb shell input keyevent KEYCODE_HOME
sleep 5
PID=$(adb shell pidof $PKG | tr -d '\r')
if [ -n "$PID" ]; then
  log "killing $PKG (pid $PID)"
  adb shell kill -9 "$PID"
else
  log "WARNING: $PKG isn't running, so there's nothing to kill; app_killed won't be reported"
fi
for i in 1 2 3 4 5; do adb emu geo fix 77.6455 12.9762; sleep 30; done

# Reopen: the app reports how the last process ended (app_killed).
adb shell am start -n $PKG/.MainActivity
sleep 10
shot "$VERSION-07-reopened"

# Background the app and give Measure time to send what it has.
adb shell input keyevent KEYCODE_HOME
measure_queue "before waiting"
log "waiting for Measure to upload"
sleep 90
adb shell am start -n $PKG/.MainActivity
sleep 5
adb shell input keyevent KEYCODE_HOME
sleep 30
measure_queue "at the end"
summary
log "done"
