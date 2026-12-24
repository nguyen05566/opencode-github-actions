#!/usr/bin/env bash
# Emulator test: APK da patch showCreationForm -> tu tao ban betId=7 (4000 xu)
# Script chi lam 3 viec: login -> vao zone Caro -> bam "Tao ban" (APK tu tao 4000)
set -uo pipefail
mkdir -p artifacts
echo "== emulator_test start $(date -u) =="

GVH_USER_VAL="${GVH_EMU_USER:-${GVH_USER:-hoahoa}}"
GVH_PASS_VAL="${GVH_EMU_PASS:-${GVH_PASS:-nhat123456}}"
TAP_CREATE="${TAP_CREATE:-}"       # "x,y" nut Tao ban trong zone (set qua env/workflow input)
TAP_ZONE="${TAP_ZONE:-531,1594}"   # tile Caro trong lobby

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

# Tat IME de ban phim ao khong che/lam lech layout khi nhap tai khoan
for ime in $(adb shell ime list -s 2>/dev/null | tr -d '\r'); do
  adb shell ime disable "$ime" >/dev/null 2>&1 || true
done

echo "== install =="
adb install -r -t apk/gamevh-x86_64.apk > artifacts/install.log 2>&1
rc=$?; cat artifacts/install.log
if [ $rc -ne 0 ]; then echo "ERROR: install rc=$rc"; exit 1; fi

echo "== launch =="
adb shell am start -W -n net.vh2017/com.ftl.game.android.AndroidLauncher > artifacts/start.log 2>&1 || true
sleep 25
adb exec-out screencap -p > artifacts/01_login.png

hide_ime() { adb shell input keyevent 111 >/dev/null 2>&1 || true; sleep 1; }

screen_state() {
  adb exec-out screencap > /tmp/screen.raw 2>/dev/null || true
  python3 scripts/screen_state.py /tmp/screen.raw 2>/dev/null || echo 'ok=0 invite=0 board=0 login=0'
}

on_login_screen() {
  case "$(screen_state)" in *login=1*) return 0 ;; esac
  return 1
}

do_login() {
  echo "== login attempt $1 =="
  # 1) Neu app da nho tai khoan (Remember me) thi chi can bam Login
  adb shell input tap 500 1190; sleep 18
  adb exec-out screencap -p > "artifacts/login_try_${1}_a.png"
  on_login_screen || { echo "login ok (remembered)"; return 0; }

  # 2) Nhap tay: tap field -> go ca chuoi -> an IME -> next
  adb shell input tap 500 795; sleep 2
  for i in $(seq 1 16); do adb shell input keyevent 67; done
  adb shell input text "$GVH_USER_VAL"; sleep 2
  hide_ime
  adb shell input tap 500 948; sleep 2
  for i in $(seq 1 16); do adb shell input keyevent 67; done
  adb shell input text "$GVH_PASS_VAL"; sleep 2
  hide_ime
  adb exec-out screencap -p > "artifacts/login_typed_$1.png"
  adb logcat -c >/dev/null 2>&1 || true
  adb shell input tap 500 1190; sleep 18
  adb exec-out screencap -p > "artifacts/login_after_$1.png"
  adb shell pidof net.vh2017 > artifacts/pid_after_$1.txt 2>&1 || true
  adb logcat -b crash -d -v time > "artifacts/crash_$1.txt" 2>&1 || true
  adb logcat -d -v time > "artifacts/logcat_after_$1.txt" 2>&1 || true
  echo "pid=$(cat artifacts/pid_after_$1.txt | tr -d '\r')"
  on_login_screen && { echo "still on login screen"; return 1; }
  echo "login ok (typed)"
  return 0
}

echo "== login =="
logged=0
for a in 1 2 3; do
  if ! on_login_screen; then logged=1; echo "already logged in"; break; fi
  if do_login "$a"; then logged=1; break; fi
  sleep 3
done
if [ "$logged" = "0" ]; then
  echo "ERROR: login failed"
  adb exec-out screencap -p > artifacts/error_login.png
  exit 1
fi
adb exec-out screencap -p > artifacts/02_lobby.png

echo "== open Caro zone =="
adb logcat -c || true
adb shell input tap ${TAP_ZONE/,/ }; sleep 8
adb exec-out screencap -p > artifacts/03_caro_zone.png

if [ -z "$TAP_CREATE" ]; then
  echo "TAP_CREATE chua set -> chi chup anh zone. Set TAP_CREATE=x,y de bam 'Tao ban'."
  adb shell dumpsys activity activities > artifacts/activities.txt 2>&1 || true
  exit 2
fi

echo "== tap Tao ban at $TAP_CREATE (APK auto betId=7 = 4000 xu) =="
for r in 1 2 3; do
  adb shell input tap ${TAP_CREATE/,/ }; sleep 6
  adb exec-out screencap -p > "artifacts/04_create_$r.png"
  if adb logcat -d -v time 2>/dev/null | grep -q 'START_MATCH'; then break; fi
done

echo "== wait match =="
started=0
for i in $(seq 1 40); do
  if adb logcat -d -v time 2>/dev/null | grep -q 'START_MATCH'; then started=1; break; fi
  echo "$(date -u +%H:%M:%S) waiting start (i=$i)"
  sleep 5
done
echo "started=$started"
adb exec-out screencap -p > artifacts/05_after_create.png

if [ "$started" = "1" ]; then
  for i in $(seq 1 40); do
    sleep 10
    if adb logcat -d -v time 2>/dev/null | grep -qE 'GAMEOVER|GAME_OVER|GAME_END'; then break; fi
  done
  adb exec-out screencap -p > artifacts/06_game_end.png
fi

adb logcat -d -v time > artifacts/logcat.txt 2>&1 || true
{ echo "-- embryo --"; adb shell 'cat /storage/emulated/0/Android/media/net.vh2017/embryo_debug.log 2>&1; echo ---; cat /storage/emulated/0/Android/media/net.vh2017/embryo_stderr.log 2>&1'; } > artifacts/embryo_logs.txt 2>&1 || true
echo "== emulator_test done =="
[ "$started" = "1" ] || { echo "ERROR: no match started"; exit 1; }
exit 0