#!/usr/bin/env bash
# Emulator bot: APK da mod (auto-login + tu tao ban betId=7 = 4000 xu).
# Cho: 5 van / 1 ban -> tao ban moi. Chay toi khi het gio (workflow 4h).
set -uo pipefail
mkdir -p artifacts
echo "== emulator_test start $(date -u) =="

GVH_USER_VAL="${GVH_EMU_USER:-${GVH_USER:-hoahoa}}"
GVH_PASS_VAL="${GVH_EMU_PASS:-${GVH_PASS:-nhat123456}}"
export GVH_EMU_USER="$GVH_USER_VAL" GVH_EMU_PASS="$GVH_PASS_VAL"
RUN_SECONDS="${RUN_SECONDS:-13800}"      # ~3h50m, workflow timeout 4h
GAMES_PER_TABLE="${GAMES_PER_TABLE:-5}"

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
tap() { adb shell input tap "$1" "$2"; }
hide_ime() { adb shell input keyevent 4 >/dev/null 2>&1 || true; sleep 1; }

dismiss_overlay() {
  local png="$1"
  if python3 scripts/has_overlay.py "$png" 2>/dev/null; then
    echo "  overlay he thong -> GOT IT"
    tap 760 465; sleep 2
  fi
}

log() { echo "$(date -u +%H:%M:%S) $*" | tee -a artifacts/run.log; }

# --- cho lobby (auto-login trong APK) ---
lobby=0; CARO=""
for i in $(seq 1 18); do
  shot artifacts/now.png
  dismiss_overlay artifacts/now.png; shot artifacts/now.png
  if CARO=$(python3 scripts/ui_find.py caro artifacts/now.png 2>/dev/null); then lobby=1; break; fi
  log "cho lobby ($i)"; sleep 10
done
if [ "$lobby" = "0" ]; then echo "ERROR: khong vao duoc lobby"; cp artifacts/now.png artifacts/error_no_lobby.png; exit 1; fi
log "lobby OK, caro=$CARO"

# --- mo zone Caro ---
set -- $CARO; tap "$1" "$2"; sleep 10
shot artifacts/zone.png
dismiss_overlay artifacts/zone.png

# --- tao ban: do nut "Create table" va bam ---
create_table() {
  local n="$1" i cz caro
  for i in 1 2 3 4 5 6 7 8; do
    shot artifacts/create_try${n}_$i.png
    cz=$(python3 scripts/ui_find.py zone_create artifacts/create_try${n}_$i.png 2>/dev/null)
    if [ -n "$cz" ] && [ "$cz" != "ERR" ]; then
      set -- $cz
      log "create_table#$n: bam Create table ($1,$2)"
      tap "$1" "$2"; sleep 6
      return 0
    fi
    caro=$(python3 scripts/ui_find.py caro artifacts/create_try${n}_$i.png 2>/dev/null)
    if [ -n "$caro" ] && [ "$caro" != "ERR" ]; then
      set -- $caro
      log "  dang o lobby -> bam Caro ($1,$2)"
      tap "$1" "$2"; sleep 10
      continue
    fi
    # dang o ban cho / man khac -> bam back arrow 1 lan
    log "  chua thay zone (i=$i) -> back arrow"
    tap 110 120; sleep 4
  done
  return 1
}

# --- dong dialog ket qua van (Share/Cancel) ---
dismiss_result() {
  local png="$1" c
  c=$(python3 scripts/ui_find.py dialog_cancel "$png" 2>/dev/null)
  if [ -n "$c" ] && [ "$c" != "ERR" ]; then
    set -- $c
    log "  dong dialog ket qua (Cancel $1,$2)"
    tap "$1" "$2"; sleep 2
    return 0
  fi
  hide_ime
  return 1
}

DEADLINE=$((SECONDS + RUN_SECONDS))
games=0; tables=0; in_table=0
adb logcat -c >/dev/null 2>&1 || true

while [ $SECONDS -lt $DEADLINE ]; do
  if [ "$in_table" = "0" ]; then
    tables=$((tables+1))
    if ! create_table "$tables"; then
      log "khong tao duoc ban #$tables -> kiem tra app con song?"
      if [ -z "$(adb shell pidof net.vh2017 2>/dev/null | tr -d '\r')" ]; then
        log "app da tat -> khoi dong lai"
        adb shell am start -n net.vh2017/com.ftl.game.android.AndroidLauncher >/dev/null 2>&1 || true
        sleep 25
      fi
      shot artifacts/fail_create.png
      sleep 10
      continue
    fi
    in_table=1
    adb logcat -c >/dev/null 2>&1 || true
  fi

  # cho START_MATCH (toi da 120s)
  st=0
  for i in $(seq 1 24); do
    if adb logcat -d -v time 2>/dev/null | grep -q 'START_MATCH'; then st=1; break; fi
    sleep 5
  done
  if [ "$st" = "0" ]; then
    log "khong co doi thu (120s) -> tao ban moi"
    in_table=0
    continue
  fi
  log "match bat dau (table #$tables, van #$((games+1)))"
  shot "artifacts/match_${tables}_$((games+1)).png"

  # cho het van (toi da 8 phut)
  ge=0
  for i in $(seq 1 48); do
    if adb logcat -d -v time 2>/dev/null | grep -q 'GAMEOVER'; then ge=1; break; fi
    sleep 10
  done
  if [ "$ge" = "0" ]; then
    log "van khong ket thuc trong 8 phut -> tao ban moi"
    shot "artifacts/stuck_${tables}.png"
    in_table=0
    adb logcat -c >/dev/null 2>&1 || true
    continue
  fi

  games=$((games+1))
  log "van #$games ket thuc"
  sleep 3
  shot "artifacts/end_${games}.png"
  dismiss_result "artifacts/end_${games}.png"

  # du 5 van -> tao ban moi
  if [ $((games % GAMES_PER_TABLE)) -eq 0 ]; then
    log "du $GAMES_PER_TABLE van -> tao ban moi"
    in_table=0
    sleep 5
  fi
  adb logcat -c >/dev/null 2>&1 || true
done

log "HET GIO: tong van=$games, ban=$tables"
shot artifacts/final.png
adb logcat -d -v time > artifacts/logcat_final.txt 2>&1 || true
{ echo "-- embryo --"; adb shell 'cat /storage/emulated/0/Android/media/net.vh2017/embryo_debug.log 2>&1; echo ---; cat /storage/emulated/0/Android/media/net.vh2017/embryo_stderr.log 2>&1' | tail -2000; } > artifacts/embryo_logs.txt 2>&1 || true
echo "== emulator_test done =="
[ "$games" -ge 1 ] || { echo "ERROR: khong danh duoc van nao"; exit 1; }
exit 0