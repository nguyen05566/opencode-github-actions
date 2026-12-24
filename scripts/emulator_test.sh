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
# Let post-boot background work settle
sleep 15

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
sleep 25
adb exec-out screencap -p > artifacts/01_login.png

type_slow() {
  local str="$1" delay="$2" i c
  for ((i=0; i<${#str}; i++)); do
    c="${str:$i:1}"
    adb shell input text "$c"
    sleep "$delay"
  done
}

app_foreground() {
  adb shell dumpsys activity activities 2>/dev/null | grep -E 'mResumedActivity|topResumedActivity' | grep -q 'net.vh2017'
}

do_login() {
  local attempt="$1"
  echo "== login attempt $attempt =="
  adb shell input tap 500 795
  sleep 2
  type_slow 'hoahoa' 0.6
  sleep 3
  adb shell input tap 500 948
  sleep 2
  type_slow 'nhat123456' 0.55
  sleep 3
  adb exec-out screencap -p > "artifacts/02_typed_attempt${attempt}.png"
  adb shell input tap 500 1190
  sleep 15
  adb exec-out screencap -p > "artifacts/03_after_login_attempt${attempt}.png"
  sz=$(stat -c %s "artifacts/03_after_login_attempt${attempt}.png" 2>/dev/null || echo 0)
  echo "after login size=$sz foreground=$(app_foreground && echo yes || echo no)"
  if app_foreground && [ "$sz" -gt 1500000 ]; then
    return 0
  fi
  return 1
}

echo "== login =="
ok=0
for attempt in 1 2; do
  if do_login "$attempt"; then
    ok=1
    break
  fi
done
adb shell dumpsys activity activities > artifacts/activities.txt 2>&1 || true
if [ "$ok" = "0" ]; then
  echo "login failed, relaunching app"
  adb shell am start -W -n net.vh2017/com.ftl.game.android.AndroidLauncher >/dev/null 2>&1 || true
  sleep 20
  do_login 3 || true
fi

adb logcat -d -v time > artifacts/logcat_login.txt 2>&1 || true

echo "== close lucky wheel and capture lobby =="
# Close Lucky wheel popup via top-left back button
adb shell input tap 75 216
sleep 5
adb exec-out screencap -p > artifacts/04_lobby.png
# Open Caro zone (row 3, middle column icon on 1080x2340)
adb shell input tap 531 1594
sleep 8
adb exec-out screencap -p > artifacts/05_caro.png
# Quick play in Caro zone, retrying if the table is locked or an invite appears
game_started() {
  adb logcat -d -v time 2>/dev/null | grep -qE 'EmbryoX86.*setBoard enter|AUTOBOT.*computed pos'
}

started=0
for attempt in 1 2 3 4 5; do
  if game_started; then started=1; break; fi
  adb exec-out screencap > /tmp/screen.raw 2>/dev/null || true
  ok_green=$(python3 scripts/screen_px.py /tmp/screen.raw 539 1352 2>/dev/null || echo 0)
  if [ "$ok_green" = "1" ]; then
    echo "attempt $attempt: message dialog visible, tapping OK"
    adb shell input tap 539 1352
    sleep 2
  fi
  adb exec-out screencap > /tmp/screen.raw 2>/dev/null || true
  play_green=$(python3 scripts/screen_px.py /tmp/screen.raw 250 1534 2>/dev/null || echo 0)
  if [ "$play_green" = "1" ]; then
    echo "attempt $attempt: match invite visible, tapping Play"
    adb shell input tap 250 1534
    sleep 5
    if game_started; then started=1; break; fi
  fi
  echo "attempt $attempt: tapping Quick play"
  adb shell input tap 796 515
  for i in 1 2 3 4 5 6 7 8; do
    sleep 2
    if game_started; then started=1; break; fi
  done
  adb exec-out screencap -p > "artifacts/06_quickplay_attempt${attempt}.png"
  if [ "$started" = "1" ]; then break; fi
done
echo "game_started=$started"
adb exec-out screencap -p > artifacts/06_quickplay.png
sleep 10
adb exec-out screencap -p > artifacts/07_play10.png
sleep 20
adb exec-out screencap -p > artifacts/08_play30.png
sleep 20
adb exec-out screencap -p > artifacts/09_play50.png
sleep 20
adb exec-out screencap -p > artifacts/10_play70.png
adb logcat -d -v time > artifacts/logcat_lobby.txt 2>&1 || true
adb shell dumpsys activity activities > artifacts/activities_after.txt 2>&1 || true
adb shell dmesg > artifacts/dmesg.txt 2>&1 || true
{
  echo "-- logcat EmbryoX86/AUTOBOT/AutoPlay --"
  adb logcat -d -v time | grep -E 'EmbryoX86|AUTOBOT|AutoPlay|nativeInit|nativeMove|libgomoku|SIGSYS|seccomp' | tail -400
  echo "-- processes --"
  adb shell 'ps -A -o PID,PPID,USER,NAME,ARGS 2>&1 | grep -E "vh2017|libxld|libembryo|libgomoku|xsig|libxguard" || true'
  echo "-- external media --"
  adb shell 'ls -la /storage/emulated/0/Android/media/net.vh2017/ 2>&1; echo ---; cat /storage/emulated/0/Android/media/net.vh2017/embryo_debug.log 2>&1; echo ---; cat /storage/emulated/0/Android/media/net.vh2017/embryo_stderr.log 2>&1'
  echo "-- data dir --"
  adb shell 'ls -la /data/user/0/net.vh2017/ /data/user/0/net.vh2017/cache/ 2>&1; echo ---; cat /data/user/0/net.vh2017/cache/embryo_stderr.log 2>&1'
  echo "-- app lib dir --"
  adb shell 'ls -la /data/app/*/net.vh2017-*/lib/x86_64/ 2>&1'
} > artifacts/embryo_logs_login.txt 2>&1 || true
echo "== emulator_test done =="
