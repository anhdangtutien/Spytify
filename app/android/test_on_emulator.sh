#!/bin/bash
# Cài APK lên máy ảo đang chạy, mở app và kiểm tra app không tự thoát.
set -euo pipefail
APK="$1"
PKG=stream.spytify.app
mkdir -p emulator-test
trap 'adb logcat -d > emulator-test/logcat.txt || true' EXIT

# In ảnh thu nhỏ ra log để xem được mà không cần tải file.
show() {
  adb exec-out screencap -p > "emulator-test/$1.png"
  command -v convert >/dev/null || return 0
  echo "SCREENSHOT $1 $(convert "emulator-test/$1.png" -resize 432x -quality 70 jpg:- | base64 -w0)"
}

adb install -r "$APK"
adb logcat -c
adb shell am start -W -n "$PKG/.MainActivity"
sleep 25
show home
pid=$(adb shell pidof "$PKG" || true)
[ -n "$pid" ] || { echo '::error::Spytify exited early'; adb logcat -d -b crash | tail -40; exit 1; }

# Link mời khi app đang chạy, rồi nút quay lại: app phải còn sống.
adb shell am start -W -a android.intent.action.VIEW -d 'spytify://join/test' "$PKG"
sleep 5
show link
adb shell input keyevent KEYCODE_HOME
sleep 3
[ "$(adb shell pidof "$PKG" || true)" = "$pid" ] || { echo '::error::Spytify died in the background'; exit 1; }
