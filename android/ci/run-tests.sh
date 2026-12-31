#!/bin/bash
# Installs the test build and runs the tests in the running emulator, then fetches the pictures.
# Use: run-tests.sh <folder with APKs> <folder for pictures> <test class> [<test class> ...]
set -u
apks=$1; out=$2; shift 2
adb install -r -g "$apks/app-sideload-debug.apk" | tail -1
adb install -r "$apks/app-sideload-debug-androidTest.apk" | tail -1
bad=0
for class in "$@"; do
  # -g above allows everything; the app itself has to cope without, so take these back.
  adb shell pm revoke app.tinystride android.permission.ACTIVITY_RECOGNITION
  if [ "$class" = HealthSwitchTest ]; then
    for p in READ_STEPS READ_EXERCISE READ_SLEEP READ_HEALTH_DATA_IN_BACKGROUND; do
      adb shell pm revoke app.tinystride android.permission.health.$p
    done
  fi
  timeout 600 adb shell am instrument -w -e class "app.tinystride.$class" app.tinystride.test/androidx.test.runner.AndroidJUnitRunner | tee result.txt
  grep -q "^OK (" result.txt || { bad=1; adb logcat -d -t 400 AndroidRuntime:E System.err:W '*:S' | tail -60; }
done
mkdir -p "$out"
adb pull /sdcard/Android/data/app.tinystride/files/pictures/. "$out" | tail -1
exit $bad
