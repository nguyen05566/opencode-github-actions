#!/usr/bin/env bash
set -u
mkdir -p artifacts
echo "== emulator_test start $(date -u) =="
adb wait-for-device
{
  echo "release=$(adb shell getprop ro.build.version.release | tr -d '\r')"
  echo "sdk=$(adb shell getprop ro.build.version.sdk | tr -d '\r')"
  echo "abi=$(adb shell getprop ro.product.cpu.abi | tr -d '\r')"
  echo "abi2=$(adb shell getprop ro.product.cpu.abi2 | tr -d '\r')"
  adb shell wm size
  adb shell wm density
} > artifacts/device_info.txt 2>&1

echo "== install =="
adb install -r -t apk/gamevh-x86_64.apk > artifacts/install.log 2>&1
rc=$?
echo "install rc=$rc"
if [ $rc -ne 0 ]; then
  cat artifacts/install.log
  exit 0
fi

echo "== launch =="
adb logcat -c || true
adb shell am start -W -n net.vh2017/com.ftl.game.android.AndroidLauncher > artifacts/start.log 2>&1 || true
cat artifacts/start.log
sleep 25
adb exec-out screencap -p > artifacts/01_launch.png
adb shell uiautomator dump /sdcard/window.xml > artifacts/ui_dump.log 2>&1 || true
adb pull /sdcard/window.xml artifacts/window_launch.xml > /dev/null 2>&1 || true
adb shell dumpsys activity activities > artifacts/activities.txt 2>&1 || true
adb shell dumpsys window windows > artifacts/windows.txt 2>&1 || true
adb logcat -d -v time > artifacts/logcat_launch.txt 2>&1 || true
{
  echo "-- external media --"
  adb shell 'ls -la /storage/emulated/0/Android/media/net.vh2017/ 2>&1; echo ---; cat /storage/emulated/0/Android/media/net.vh2017/embryo_debug.log 2>&1; echo ---; cat /storage/emulated/0/Android/media/net.vh2017/embryo_stderr.log 2>&1'
  echo "-- internal cache via run-as --"
  adb shell 'run-as net.vh2017 ls -la cache 2>&1; echo ---; run-as net.vh2017 cat cache/embryo_stderr.log 2>&1'
} > artifacts/embryo_logs_launch.txt 2>&1 || true
echo "== emulator_test done =="
