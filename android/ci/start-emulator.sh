#!/bin/bash
# Starts an emulator with the Moto G34's screen (6.5 inch, 720 x 1600). Use: start-emulator.sh 34
set -eu
api=$1
export ANDROID_AVD_HOME="$HOME/.android/avd"; mkdir -p "$ANDROID_AVD_HOME"
image="system-images;android-$api;google_apis;x86_64"
bin=$ANDROID_HOME/cmdline-tools/latest/bin
export PATH="$ANDROID_HOME/platform-tools:$PATH"
[ -z "${GITHUB_PATH:-}" ] || echo "$ANDROID_HOME/platform-tools" >> "$GITHUB_PATH"
echo 'KERNEL=="kvm", GROUP="kvm", MODE="0666", OPTIONS+="static_node=kvm"' | sudo tee /etc/udev/rules.d/99-kvm.rules >/dev/null
sudo udevadm control --reload-rules && sudo udevadm trigger --name-match=kvm
yes | $bin/sdkmanager --install "$image" emulator platform-tools >/dev/null
echo no | $bin/avdmanager create avd -n g34 -k "$image" --force >/dev/null
config=$ANDROID_AVD_HOME/g34.avd/config.ini
sed -i -E '/^(hw.lcd.|hw.ramSize|hw.cpu.ncore|disk.dataPartition.size|hw.keyboard|skin|hw.camera)/d' "$config"
cat >> "$config" <<C
hw.lcd.width=720
hw.lcd.height=1600
hw.lcd.density=280
hw.ramSize=4096
hw.cpu.ncore=4
disk.dataPartition.size=6G
hw.keyboard=yes
hw.camera.back=emulated
C
nohup "$ANDROID_HOME/emulator/emulator" -avd g34 -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect > emulator.log 2>&1 &
sleep 15; if ! pgrep -f "avd g34" >/dev/null; then echo "The emulator stopped:"; cat emulator.log; exit 1; fi
timeout 300 adb wait-for-device shell 'while [ "$(getprop sys.boot_completed)" != 1 ]; do sleep 2; done' || { echo "It didn't start:"; tail -40 emulator.log; adb devices; df -h / | tail -1; exit 1; }
adb shell 'wm density 270; settings put global window_animation_scale 0; settings put global transition_animation_scale 0; settings put global animator_duration_scale 0; settings put secure show_ime_with_hard_keyboard 0'
adb shell 'svc wifi disable; svc data disable'   # everything has to work with no connection
adb shell 'getprop ro.build.version.release; getprop ro.build.version.sdk; wm size'
