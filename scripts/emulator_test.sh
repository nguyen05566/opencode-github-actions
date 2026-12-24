#!/usr/bin/env bash
set -u
mkdir -p artifacts
echo "== emulator_test start $(date -u) =="
adb wait-for-device
adb root >/dev/null 2>&1 || true
adb wait-for-device
{
  echo "release=$(adb shell getprop ro.build.version.release | tr -d '\r')"
  echo "sdk=$(adb shell getprop ro.build.version.sdk | tr -d '\r')"
  echo "abi=$(adb shell getprop ro.product.cpu.abi | tr -d '\r')"
  echo "adb_user=$(adb shell id | tr -d '\r')"
  adb shell wm size
  adb shell wm density
} > artifacts/device_info.txt 2>&1

adb shell settings put secure immersive_mode_confirmations confirmed || true
adb shell settings put global hide_error_dialogs 1 || true
adb shell settings put global window_animation_scale 0 || true
adb shell settings put global transition_animation_scale 0 || true
adb shell settings put global animator_duration_scale 0 || true
adb shell settings put system screen_off_timeout 2147483647 || true
adb shell svc power stayon true || true

echo "== install =="
adb install -r -t apk/gamevh-x86_64.apk > artifacts/install.log 2>&1
rc=$?
echo "install rc=$rc"
cat artifacts/install.log
if [ $rc -ne 0 ]; then
  exit 0
fi

echo "== launch =="
adb logcat -c || true
adb shell am start -W -n net.vh2017/com.ftl.game.android.AndroidLauncher > artifacts/start.log 2>&1 || true
cat artifacts/start.log
sleep 20
adb exec-out screencap -p > artifacts/01_login.png

echo "== login =="
type_slow() {
  local str="$1" delay="$2" i c
  for ((i=0; i<${#str}; i++)); do
    c="${str:$i:1}"
    adb shell input text "$c"
    sleep "$delay"
  done
}
# Login name field
adb shell input tap 500 795
sleep 2
type_slow 'hoahoa' 0.7
sleep 2
adb exec-out screencap -p > artifacts/02_typed_user.png
# Password field (keyboard overlay does not shift layout)
adb shell input tap 500 948
sleep 2
type_slow 'nhat123456' 0.6
sleep 2
adb exec-out screencap -p > artifacts/03_typed_pass.png
# Login button
adb shell input tap 500 1190
sleep 12
adb exec-out screencap -p > artifacts/04_after_login.png
# Close Lucky wheel popup via top-left back button
adb shell input tap 75 216
sleep 4
adb exec-out screencap -p > artifacts/05_lobby.png
sleep 1
adb logcat -d -v time > artifacts/logcat_login.txt 2>&1 || true
{
  echo "-- logcat EmbryoX86/AUTOBOT/AutoPlay --"
  adb logcat -d -v time | grep -E 'EmbryoX86|AUTOBOT|AutoPlay|nativeInit|nativeMove|libgomoku|SIGSYS|seccomp' | tail -200
  echo "-- external media --"
  adb shell 'ls -la /storage/emulated/0/Android/media/net.vh2017/ 2>&1; echo ---; cat /storage/emulated/0/Android/media/net.vh2017/embryo_debug.log 2>&1; echo ---; cat /storage/emulated/0/Android/media/net.vh2017/embryo_stderr.log 2>&1'
  echo "-- data dir --"
  adb shell 'ls -la /data/user/0/net.vh2017/ /data/user/0/net.vh2017/cache/ 2>&1; echo ---; cat /data/user/0/net.vh2017/cache/embryo_stderr.log 2>&1'
} > artifacts/embryo_logs_login.txt 2>&1 || true
echo "== emulator_test done =="
