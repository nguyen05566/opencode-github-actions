#!/usr/bin/env bash
# Test emulator: APK da patch showCreationForm -> tu tao ban betId=7 (4000 xu)
set -uo pipefail
mkdir -p artifacts
echo "== emulator_test start $(date -u) =="

GVH_USER_VAL="${GVH_EMU_USER:-${GVH_USER:-hoahoa}}"
GVH_PASS_VAL="${GVH_EMU_PASS:-${GVH_PASS:-nhat123456}}"

adb wait-for-device || { echo "ERROR: device not reachable"; exit 1; }
adb root >/dev/null 2>&1 || true
adb wait-for-device || { echo "ERROR: device lost after adb root"; exit 1; }
{ echo "release=$(adb shell getprop ro.build.version.release | tr -d '\r')"
  adb shell wm size; adb shell wm density; } > artifacts/device_info.txt 2>&1

adb shell settings put secure immersive_mode_confirmations confirmed || true
adb shell settings put global hide_error_dialogs 1 || true
adb shell settings put global window_animation_scale 0 || true
adb shell settings put global transition_animation_scale 0 || true
adb shell settings put system screen_off_timeout 2147483647 || true
adb shell svc power stayon true || true
sleep 10

echo "== install =="
adb install -r -t apk/gamevh-x86_64.apk > artifacts/install.log 2>&1
rc=$?; cat artifacts/install.log
[ $rc -ne 0 ] && { echo "ERROR: install rc=$rc"; exit 1; }
adb shell pm clear net.vh2017 >/dev/null 2>&1 || true

echo "== launch =="
adb shell am start -W -n net.vh2017/com.ftl.game.android.AndroidLauncher > artifacts/start.log 2>&1 || true
sleep 25
adb exec-out screencap -p > artifacts/01_login.png

type_slow() { local s="$1" d="$2" i c; for ((i=0;i<${#s};i++)); do c="${s:$i:1}"; [ "$c" = "@" ] && adb shell input text '%s' || adb shell input text "$c"; sleep "$d"; done; }

login() {
  adb shell input tap 500 795; sleep 2
  for i in $(seq 1 14); do adb shell input keyevent 67; done
  type_slow "$GVH_USER_VAL" 0.35; sleep 1
  adb shell input tap 500 948; sleep 2
  for i in $(seq 1 14); do adb shell input keyevent 67; done
  type_slow "$GVH_PASS_VAL" 0.3; sleep 1
  adb shell input tap 500 1190; sleep 15
  adb exec-out screencap -p > artifacts/02_after_login.png
}

echo "== login =="
login

echo "== open Caro zone + Quick play (APK tu tao ban 4000) =="
adb logcat -c || true
adb shell input tap 531 1594; sleep 8
adb exec-out screencap -p > artifacts/03_caro_zone.png
adb shell input tap 796 515; sleep 6
adb exec-out screencap -p > artifacts/04_after_quickplay.png

# Vong lap don gian: cho START_MATCH, danh xong thi tao ban lai
started=0; round=0
deadline=$((SECONDS + 5400))
while [ $SECONDS -lt $deadline ]; do
  if adb logcat -d -v time 2>/dev/null | grep -q 'START_MATCH'; then
    started=$((started+1)); round=$((round+1))
    echo "$(date -u +%H:%M:%S) round=$round START_MATCH"
    adb exec-out screencap -p > "artifacts/round${round}_start.png"
    # cho van ket thuc (toi da 300s)
    for i in $(seq 1 60); do
      if adb logcat -d -v time 2>/dev/null | grep -qE 'GAMEOVER|GAME_OVER|RECV GAME_END'; then break; fi
      sleep 5
    done
    echo "$(date -u +%H:%M:%S) round=$round finished"
    adb exec-out screencap -p > "artifacts/round${round}_end.png"
    sleep 5
    adb logcat -c || true
    adb shell input tap 796 515; sleep 6   # tao ban moi (APK auto 4000)
    continue
  fi
  st=$(adb shell dumpsys activity activities 2>/dev/null | grep -E 'mResumedActivity' | grep -c 'net.vh2017')
  echo "$(date -u +%H:%M:%S) waiting match st=$st"
  sleep 15
  adb shell input tap 796 515; sleep 5
done
echo "$(date -u +%H:%M:%S) matches=$started"

adb exec-out screencap -p > artifacts/09_final.png
adb logcat -d -v time > artifacts/logcat.txt 2>&1 || true
{ echo "-- embryo --"; adb shell 'cat /storage/emulated/0/Android/media/net.vh2017/embryo_debug.log 2>&1; echo ---; cat /storage/emulated/0/Android/media/net.vh2017/embryo_stderr.log 2>&1'; } > artifacts/embryo_logs.txt 2>&1 || true

echo "== emulator_test done =="
[ "$started" -ge 1 ] || { echo "ERROR: no match started"; exit 1; }
exit 0