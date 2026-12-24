#!/usr/bin/env bash
# Emulator test cho APK da patch: showCreationForm -> tu tao ban betId=7 (4000 xu)
# Toa do UI duoc do tu screenshot (scripts/ui_find.py), khong hardcode.
set -uo pipefail
mkdir -p artifacts
echo "== emulator_test start $(date -u) =="

GVH_USER_VAL="${GVH_EMU_USER:-${GVH_USER:-hoahoa}}"
GVH_PASS_VAL="${GVH_EMU_PASS:-${GVH_PASS:-nhat123456}}"
TAP_CREATE="${TAP_CREATE:-}"     # "x,y": nut Tao ban trong zone (neu biet)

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
sleep 8

echo "== install =="
adb install -r -t apk/gamevh-x86_64.apk > artifacts/install.log 2>&1
rc=$?; cat artifacts/install.log
if [ $rc -ne 0 ]; then echo "ERROR: install rc=$rc"; exit 1; fi

echo "== launch =="
adb shell am start -W -n net.vh2017/com.ftl.game.android.AndroidLauncher > artifacts/start.log 2>&1 || true
sleep 25

shot() { adb exec-out screencap -p > "$1"; }
hide_ime() { adb shell input keyevent 4 >/dev/null 2>&1 || true; sleep 1; }
tap() { adb shell input tap "$1" "$2"; }

# Tat overlay he thong "Viewing full screen / GOT IT" neu co
dismiss_overlay() {
  local png="$1"
  if python3 scripts/has_overlay.py "$png" 2>/dev/null; then
    echo "co overlay he thong -> bam GOT IT"
    tap 760 465; sleep 2
    python3 scripts/has_overlay.py "$png" >/dev/null 2>&1 && { tap 760 465; sleep 2; }
  fi
}

type_slow() { local s="$1" d="$2" i c; for ((i=0;i<${#s};i++)); do c="${s:$i:1}"; adb shell input text "$c"; sleep "$d"; done; }

zone_of_caro() { python3 scripts/ui_find.py caro "$1" 2>/dev/null; }

do_login() {
  local n="$1" coords ux uy px py lx ly typed
  shot "artifacts/login_$n.png"
  dismiss_overlay "artifacts/login_$n.png"; shot "artifacts/login_$n.png"
  coords=$(python3 scripts/ui_find.py login "artifacts/login_$n.png" 2>/dev/null)
  if [ -z "$coords" ] || [ "$coords" = "ERR" ]; then echo "khong thay form login (co the da dang nhap)"; return 2; fi
  set -- $coords; ux=$1; uy=$2; px=$3; py=$4; lx=$5; ly=$6
  echo "login form: user=($ux,$uy) pass=($px,$py) login=($lx,$ly)"

  tap "$ux" "$uy"; sleep 3
  for i in $(seq 1 18); do adb shell input keyevent 67; done
  type_slow "$GVH_USER_VAL" 0.35; sleep 1; hide_ime
  shot "artifacts/login_${n}_user.png"

  tap "$px" "$py"; sleep 3
  for i in $(seq 1 18); do adb shell input keyevent 67; done
  type_slow "$GVH_PASS_VAL" 0.3; sleep 1; hide_ime
  shot "artifacts/login_${n}_filled.png"

  typed=$(python3 scripts/ui_find.py typed "artifacts/login_${n}_filled.png" 2>/dev/null)
  echo "typed=$typed"

  tap "$lx" "$ly"; sleep 18
  shot "artifacts/login_${n}_after.png"
  echo "pid=$(adb shell pidof net.vh2017 2>/dev/null | tr -d '\r')"
  return 0
}

echo "== cho auto-login (APK da nhung tai khoan + tu bam Login) =="
lobby=0; CZ=""
for i in $(seq 1 15); do
  shot artifacts/now.png
  dismiss_overlay artifacts/now.png; shot artifacts/now.png
  if CZ=$(zone_of_caro artifacts/now.png); then lobby=1; echo "lobby OK (i=$i) caro=$CZ"; break; fi
  echo "chua thay lobby (i=$i) $(date -u +%H:%M:%S)"; sleep 10
done
if [ "$lobby" = "0" ]; then
  echo "ERROR: khong vao duoc lobby (auto-login that bai)"
  cp artifacts/now.png artifacts/error_no_lobby.png
  exit 1
fi
shot artifacts/02_lobby.png

echo "== open Caro zone =="
adb logcat -c >/dev/null 2>&1 || true
set -- $CZ; echo "tap Caro ($1,$2)"; tap "$1" "$2"; sleep 10
shot artifacts/03_caro_zone.png

if [ -z "$TAP_CREATE" ]; then
  TAP_CREATE=$(python3 scripts/ui_find.py zone_create artifacts/03_caro_zone.png 2>/dev/null)
  echo "tu do duoc nut Create table: $TAP_CREATE"
fi
if [ -z "$TAP_CREATE" ] || [ "$TAP_CREATE" = "ERR" ]; then
  echo "ERROR: khong thay nut Create table trong zone"
  exit 1
fi

echo "== tap Tao ban ($TAP_CREATE) -> APK auto betId=7 (4000 xu) =="
set -- ${TAP_CREATE/,/ }
tap "$1" "$2"; sleep 8
shot artifacts/04_after_create.png

started=0
for i in $(seq 1 60); do
  if adb logcat -d -v time 2>/dev/null | grep -q 'START_MATCH'; then started=1; break; fi
  echo "$(date -u +%H:%M:%S) waiting START_MATCH ($i)"; sleep 5
done
echo "started=$started"
shot artifacts/05_after_wait.png

if [ "$started" = "1" ]; then
  for i in $(seq 1 60); do
    sleep 10
    if adb logcat -d -v time 2>/dev/null | grep -qE 'GAMEOVER|GAME_OVER|GAME_END'; then break; fi
  done
  shot artifacts/06_game_end.png
fi

adb logcat -d -v time > artifacts/logcat.txt 2>&1 || true
{ echo "-- embryo --"; adb shell 'cat /storage/emulated/0/Android/media/net.vh2017/embryo_debug.log 2>&1; echo ---; cat /storage/emulated/0/Android/media/net.vh2017/embryo_stderr.log 2>&1'; } > artifacts/embryo_logs.txt 2>&1 || true
echo "== emulator_test done =="
[ "$started" = "1" ] || { echo "ERROR: no match started"; exit 1; }
exit 0