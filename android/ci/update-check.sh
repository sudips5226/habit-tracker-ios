#!/bin/bash
# The release build, as it goes on a phone: starts, saves, keeps its data over an update and its alarms over a restart.
# Use: update-check.sh <older.apk> <newer.apk> <folder for pictures>
set -eu
old=$1; new=$2; out=$3; mkdir -p "$out"
look() { adb shell uiautomator dump /sdcard/ui.xml >/dev/null 2>&1; adb shell cat /sdcard/ui.xml; }
tap() {  # taps the middle of the thing with this text or description
  for _ in $(seq 12); do
    spot=$(look | python3 -c "
import sys,re
for n in re.findall(r'<node [^>]*>',sys.stdin.read()):
    if 'text=\"$1\"' in n or 'content-desc=\"$1\"' in n:
        a=list(map(int,re.findall(r'\d+',re.search(r'bounds=\"([^\"]*)\"',n)[1]))); print((a[0]+a[2])//2,(a[1]+a[3])//2); break")
    if [ -n "$spot" ]; then adb shell input tap $spot; return; fi; sleep 1
  done
  echo "Not found: $1"; look | grep -oE '(text|content-desc)="[^"]+"' | head -40; exit 1
}
sees() { for _ in $(seq 12); do look | grep -qF "$1" && return 0; sleep 1; done; echo "Doesn't show: $1"; look | grep -oE '(text|content-desc)="[^"]+"' | head -40; exit 1; }
start() { adb shell am start -W -n app.tinystride/.MainActivity | grep -E "Status|TotalTime"; }

adb uninstall app.tinystride.test >/dev/null 2>&1 || true
adb uninstall app.tinystride >/dev/null 2>&1 || true
adb install "$old" | tail -1
start; sees "Welcome"; adb exec-out screencap -p > "$out/60-first-start.png"
tap "Start"; sees "DAILY LINE"
tap "Add a glass of water"; tap "Add a glass of water"; sees "Water, 2 of 8 glasses"
adb shell dumpsys package app.tinystride | grep -E "versionCode|INTERNET" || true
adb install -r "$new" | tail -1
start; sees "Water, 2 of 8 glasses"; echo "Data kept over the update"
adb shell dumpsys package app.tinystride | grep -E "versionCode"
adb shell am force-stop app.tinystride; start; sees "Water, 2 of 8 glasses"
adb exec-out screencap -p > "$out/61-after-update.png"

adb shell input keyevent HOME
adb reboot; sleep 5
timeout 300 adb wait-for-device shell 'while [ "$(getprop sys.boot_completed)" != 1 ]; do sleep 2; done'
for _ in $(seq 40); do adb shell dumpsys alarm | grep -q "app.tinystride" && { echo "Alarms are set again after a restart"; break; }; sleep 3; done
adb shell dumpsys alarm | grep -q "app.tinystride"
start; sees "Water, 2 of 8 glasses"
if adb logcat -d | grep -A12 "FATAL EXCEPTION" | grep -q "app.tinystride"; then adb logcat -d | grep -A30 "FATAL EXCEPTION"; exit 1; fi
echo "No crash"
