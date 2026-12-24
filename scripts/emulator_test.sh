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

# Suppress system immersive cling and ANR/crash dialogs during automation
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
adb exec-out screencap -p > artifacts/01_after_launch.png

dismiss_dialogs() {
  local i tap
  for i in 1 2 3 4; do
    adb shell uiautomator dump /sdcard/window.xml >/dev/null 2>&1 || true
    adb pull /sdcard/window.xml /tmp/window.xml >/dev/null 2>&1 || true
    tap=$(python3 - <<'PY'
import re, xml.etree.ElementTree as ET
try:
    root = ET.parse('/tmp/window.xml').getroot()
except Exception:
    print('')
    raise SystemExit
prefs = ['Wait', 'Got it', 'Close app']
found = {}
for node in root.iter('node'):
    t = (node.get('text') or '').strip()
    if t in prefs and t not in found:
        m = re.match(r'\[(\d+),(\d+)\]\[(\d+),(\d+)\]', node.get('bounds', ''))
        if m:
            found[t] = ((int(m.group(1)) + int(m.group(3))) // 2,
                        (int(m.group(2)) + int(m.group(4))) // 2)
for p in prefs:
    if p in found:
        print(found[p][0], found[p][1])
        break
PY
)
    if [ -n "$tap" ]; then
      echo "tap dialog target: $tap"
      adb shell input tap $tap
      sleep 2
    else
      break
    fi
  done
}
dismiss_dialogs

sleep 2
adb exec-out screencap -p > artifacts/02_login.png
adb shell uiautomator dump /sdcard/window.xml > artifacts/ui_dump.log 2>&1 || true
adb pull /sdcard/window.xml artifacts/window_login.xml > /dev/null 2>&1 || true
adb shell dumpsys activity activities > artifacts/activities.txt 2>&1 || true
adb shell dumpsys window windows > artifacts/windows.txt 2>&1 || true
adb logcat -d -v time > artifacts/logcat_launch.txt 2>&1 || true
{
  echo "-- logcat EmbryoX86/AUTOBOT/AutoPlay --"
  adb logcat -d -v time | grep -E 'EmbryoX86|AUTOBOT|AutoPlay|nativeInit|nativeMove|libgomoku|SIGSYS|seccomp' | tail -200
  echo "-- external media --"
  adb shell 'ls -la /storage/emulated/0/Android/media/net.vh2017/ 2>&1; echo ---; cat /storage/emulated/0/Android/media/net.vh2017/embryo_debug.log 2>&1; echo ---; cat /storage/emulated/0/Android/media/net.vh2017/embryo_stderr.log 2>&1'
  echo "-- data dir --"
  adb shell 'ls -la /data/user/0/net.vh2017/ /data/user/0/net.vh2017/cache/ 2>&1; echo ---; cat /data/user/0/net.vh2017/cache/embryo_stderr.log 2>&1; echo ---; ls -la /data/user/0/net.vh2017/files/ 2>&1'
} > artifacts/embryo_logs_login.txt 2>&1 || true
echo "== emulator_test done =="
