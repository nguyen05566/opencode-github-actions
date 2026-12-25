#!/usr/bin/env bash
# Emulator bot: APK mod (auto-login + Create table = betId 7 = 4000 xu).
# Nguoi choi NGOI 1 BAN choi lien tiep; sau moi van ket thuc -> tao ban moi.
set -uo pipefail
mkdir -p artifacts
echo "== emulator_test start $(date -u) =="

GVH_USER_VAL="${GVH_EMU_USER:-${GVH_USER:-dung012}}"
GVH_PASS_VAL="${GVH_EMU_PASS:-${GVH_PASS:-dung123456}}"
RUN_SECONDS="${RUN_SECONDS:-21600}"     # 6h
IDLE_NEW_TABLE_SECONDS="${IDLE_NEW_TABLE_SECONDS:-600}"   # 10p khong co van moi tren ban nay -> bo ban
TABLE_DURATION_SECONDS="${TABLE_DURATION_SECONDS:-7200}"  # 120p moi ban, sau do tao ban moi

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
[ $rc -ne 0 ] && { echo "ERROR: install rc=$rc"; exit 1; }

echo "== launch =="
adb shell am start -W -n net.vh2017/com.ftl.game.android.AndroidLauncher > artifacts/start.log 2>&1 || true
sleep 25

shot() { adb exec-out screencap -p > "$1"; }
tap() { adb shell input tap "$1" "$2"; }
log() { echo "$(date -u +%H:%M:%S) $*" | tee -a artifacts/run.log; }
app_alive() { [ -n "$(adb shell pidof net.vh2017 2>/dev/null | tr -d '\r')" ]; }
has() { adb logcat -d -v time 2>/dev/null | grep -q "$1"; }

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

# --- ham tao ban (APK auto betId=7 = 4000 xu) ---
create_table() {
  local i cz
  for i in $(seq 1 8); do
    shot "artifacts/create_$i.png"
    dismiss_overlay "artifacts/create_$i.png"
    cz=$(python3 scripts/ui_find.py zone_create "artifacts/create_$i.png" 2>/dev/null)
    if [ -n "$cz" ] && [ "$cz" != "ERR" ]; then
      set -- $cz
      log "bam Create table ($1,$2) -> ban 4000 xu"
      tap "$1" "$2"; sleep 6
      return 0
    fi
    # Neu dang o lobby (thay tile Caro) -> mo lai zone Caro
    local caro
    caro=$(python3 scripts/ui_find.py caro "artifacts/create_$i.png" 2>/dev/null)
    if [ -n "$caro" ] && [ "$caro" != "ERR" ]; then
      set -- $caro
      log "dang o lobby -> mo Caro ($1,$2)"
      tap "$1" "$2"; sleep 8
      continue
    fi
    # nguoc lai: back arrow ra zone
    tap 110 120; sleep 4
  done
  return 1
}

# --- kiem tra thanh cong: vao duoc lobby, tim nut Caro ---
echo "== cho auto-login (APK da nhung tai khoan + tu bam Login) =="
lobby=0; CZ=""
for i in $(seq 1 15); do
  shot artifacts/now.png
  dismiss_overlay artifacts/now.png; shot artifacts/now.png
  # neu van con form login (o user/pass + nut Login) thi chua vao duoc lobby
  if python3 scripts/ui_find.py login artifacts/now.png >/dev/null 2>&1; then
    echo "van o man login (i=$i) $(date -u +%H:%M:%S)"; sleep 10; continue
  fi
  if CZ=$(python3 scripts/ui_find.py caro artifacts/now.png 2>/dev/null); then lobby=1; log "lobby OK (i=$i) caro=$CZ"; break; fi
  echo "chua thay lobby (i=$i) $(date -u +%H:%M:%S)"; sleep 10
done
[ "$lobby" = "1" ] || { echo "ERROR: khong vao duoc lobby (auto-login that bai)"; cp artifacts/now.png artifacts/error_no_lobby.png; exit 1; }
shot artifacts/02_lobby.png

# --- mo Caro zone ---
adb logcat -c >/dev/null 2>&1 || true
set -- $CZ; log "tap Caro ($1,$2)"; tap "$1" "$2"; sleep 10
shot artifacts/03_caro_zone.png

# --- tim nut Create table trong zone (co retry) ---
TAP_CREATE=$(python3 scripts/ui_find.py zone_create artifacts/03_caro_zone.png 2>/dev/null)
log "tu do duoc nut Create table: $TAP_CREATE"
if [ -n "$TAP_CREATE" ] && [ "$TAP_CREATE" != "ERR" ]; then
  set -- $TAP_CREATE
  log "bam Create table ($1,$2) -> ban 4000 xu"
  tap "$1" "$2"; sleep 6
  at_table=1
else
  # khong thay nut Create table -> co the o man hinh ban co san, thu create_table (back ve zone neu can)
  log "khong thay nut Create table lan dau -> thu create_table()"
  if create_table; then at_table=1; else
    log "khong tao duoc ban -> gan at_table=1, cho van tren ban cu"; at_table=1
  fi
fi

# --- vong lap chinh: tao ban, cho van, ket thuc -> tao ban moi ---
DEADLINE=$((SECONDS + RUN_SECONDS))
games=0; tables=0; last_match_at=0; reconnect_count=0
# GIU at_table tu khoi tao ban o tren (khong reset ve 0)
[ -z "${at_table:-}" ] && at_table=0
adb logcat -c >/dev/null 2>&1 || true

while [ $SECONDS -lt $DEADLINE ]; do
  if ! app_alive; then log "app chet -> relaunch"; adb shell am start -W -n net.vh2017/com.ftl.game.android.AndroidLauncher >/dev/null 2>&1 || true; sleep 15; at_table=0; continue; fi

  # neu chua ngoi ban -> tao ban moi
  if [ "$at_table" = "0" ]; then
    tables=$((tables+1))
    log "== tao ban #$tables =="
    create_table || { log "khong tao duoc ban"; sleep 15; continue; }
    at_table=1; last_match_at=$SECONDS
    adb logcat -c >/dev/null 2>&1 || true
  fi

  # dang ngoi ban: cho doi thu / van moi
  if has 'START_MATCH'; then
    last_match_at=$SECONDS
    log "START_MATCH (ban #$tables)"
    adb logcat -c >/dev/null 2>&1 || true
  fi

  if has 'GAMEOVER'; then
    games=$((games+1))
    log "van #$games ket thuc (ban #$tables) -> cho van tiep theo tren cung ban"
    sleep 3
    shot "artifacts/end_${games}.png"
    c=$(python3 scripts/ui_find.py dialog_cancel "artifacts/end_${games}.png" 2>/dev/null)
    if [ -n "$c" ] && [ "$c" != "ERR" ]; then set -- $c; tap "$1" "$2"; sleep 2; fi
    adb shell input keyevent 4 >/dev/null 2>&1   # dong dialog phu
    sleep 3
    adb logcat -c >/dev/null 2>&1 || true
    # tiep tuc cho tren cung ban, KHONG tao ban moi ngay
    last_match_at=$SECONDS
    reconnect_count=0
    continue
  fi

  # mat ket noi?
  shot artifacts/probe.png
  dismiss_overlay artifacts/probe.png
  c=$(python3 scripts/ui_find.py reconnect artifacts/probe.png 2>/dev/null)
  if [ -n "$c" ] && [ "$c" != "ERR" ] && [ "$c" != "unknown cmd" ]; then
    reconnect_count=$((reconnect_count+1))
    if [ $reconnect_count -le 3 ]; then
      set -- $c; log "mat ket noi -> Reconnect ($1,$2) lan $reconnect_count/3"; tap "$1" "$2"; sleep 12; continue
    fi
    log "Reconnect het 3 lan -> bo ban, tao ban moi"
    reconnect_count=0
    tap 110 120; sleep 4   # back arrow ra zone
    at_table=0; last_match_at=$SECONDS; continue
  fi
  reconnect_count=0

  # da cho 120p tren ban nay -> tao ban moi
  if [ $((SECONDS - last_match_at)) -gt "$TABLE_DURATION_SECONDS" ]; then
    log "da cho $TABLE_DURATION_SECONDS s tren ban #$tables -> tao ban moi"
    shot "artifacts/table_timeout_${tables}.png"
    tap 110 120; sleep 4   # back arrow ra zone
    at_table=0; last_match_at=$SECONDS
    continue
  fi

  # khong co ai qua IDLE -> bo ban, tao ban moi
  if [ $((SECONDS - last_match_at)) -gt "$IDLE_NEW_TABLE_SECONDS" ]; then
    log "khong co doi thu $IDLE_NEW_TABLE_SECONDS s -> bo ban, tao ban moi"
    shot "artifacts/idle_${tables}.png"
    tap 110 120; sleep 4       # back arrow ra zone
    at_table=0; last_match_at=$SECONDS
    continue
  fi

  sleep 5
done

log "HET GIO: van=$games ban=$tables"
shot artifacts/final.png
adb logcat -d -v time > artifacts/logcat_final.txt 2>&1 || true
{ echo "-- embryo --"; adb shell 'cat /storage/emulated/0/Android/media/net.vh2017/embryo_debug.log 2>&1' | tail -1500; } > artifacts/embryo_logs.txt 2>&1 || true
echo "== emulator_test done =="
[ "$games" -ge 1 ] || { echo "ERROR: khong danh duoc van nao"; exit 1; }
exit 0
