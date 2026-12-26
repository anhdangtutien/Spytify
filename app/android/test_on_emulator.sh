#!/bin/bash
# Cài APK lên máy ảo đang chạy, mở app và kiểm tra app không tự thoát.
set -euo pipefail
APK="$1"
PKG=stream.spytify.app
mkdir -p emulator-test
trap 'adb logcat -d > emulator-test/logcat.txt || true' EXIT

adb install -r "$APK"
adb logcat -c
adb shell am start -W -n "$PKG/.MainActivity"
sleep 25
adb exec-out screencap -p > emulator-test/home.png
pid=$(adb shell pidof "$PKG" || true)
[ -n "$pid" ] || { echo '::error::Spytify exited early'; adb logcat -d -b crash | tail -40; exit 1; }

# Link mời khi app đang chạy, rồi nút quay lại: app phải còn sống.
adb shell am start -W -a android.intent.action.VIEW -d 'spytify://join/test' "$PKG"
sleep 5
adb exec-out screencap -p > emulator-test/link.png
adb shell input keyevent KEYCODE_HOME
sleep 3
[ "$(adb shell pidof "$PKG" || true)" = "$pid" ] || { echo '::error::Spytify died in the background'; exit 1; }
