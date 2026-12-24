#!/usr/bin/env bash
# Emulator bot: APK mod (auto-login + Create table = betId 6 = 2000 xu).
# Nguoi choi NGOI 1 BAN choi lien tiep; chi tao ban moi khi het doi thu / mat ban.
set -uo pipefail
mkdir -p artifacts
echo "== emulator_test start $(date -u) =="

export GVH_EMU_USER="${GVH_EMU_USER:-${GVH_USER:-hoahoa}}"
export GVH_EMU_PASS="${GVH_EMU_PASS:-${GVH_PASS:-nhat123456}}"
RUN_SECONDS="${RUN_SECONDS:-13800}"     # ~3h50m
IDLE_NEW_TABLE_SECONDS="${IDLE_NEW_TABLE_SECONDS:-180}"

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

launch_app() {
  adb shell am start -W -n net.vh2017/com.ftl.game.android.AndroidLauncher >/dev/null 2>&1 || true
  sleep 15
}

shot() { adb exec-out screencap -p > "$1"; }
tap() { adb shell input tap "$1" "$2"; }
log() { echo "$(date -u +%H:%M:%S) $*" | tee -a artifacts/run.log; }
app_alive() { [ -n "$(adb shell pidof net.vh2017 2>/dev/null | tr -d '\r')" ]; }
has() { adb logcat -d -v time 2>/dev/null | grep -q "$1"; }

echo "== launch =="
launch_app

dismiss_overlay() {
  if python3 scripts/has_overlay.py "$1" 2>/dev/null; then tap 760 465; sleep 2; fi
}

# --- recovery: mat ket noi / mat app ---
recover() {
  local i c
  for i in 1 2 3 4 5; do
    if ! app_alive; then log "app chet -> relaunch"; launch_app; continue; fi
    shot artifacts/recover.png
    dismiss_overlay artifacts/recover.png
    c=$(python3 scripts/ui_find.py reconnect artifacts/recover.png 2>/dev/null)
    if [ -n "$c" ] && [ "$c" != "ERR" ]; then
      set -- $c
      log "mat ket noi server -> Reconnect ($1,$2)"
      tap "$1" "$2"; sleep 12
      continue
    fi
    c=$(python3 scripts/ui_find.py caro artifacts/recover.png 2>/dev/null)
    if [ -n "$c" ] && [ "$c" != "ERR" ]; then
      set -- $c
      log "dang o lobby -> mo Caro ($1,$2)"
      tap "$1" "$2"; sleep 6
      continue
    fi
    c=$(python3 scripts/ui_find.py zone_create artifacts/recover.png 2>/dev/null)
    if [ -n "$c" ] && [ "$c" != "ERR" ]; then
      log "da ve zone"; return 0
    fi
    log "recover: man la khac -> back arrow"
    tap 110 120; sleep 4
  done
  return 0
}

# --- tao ban (APK tu chon 2000 xu) ---
create_table() {
  local i cz
  for i in 1 2 3 4 5 6 7 8; do
    shot "artifacts/create_$i.png"
    dismiss_overlay "artifacts/create_$i.png"
    cz=$(python3 scripts/ui_find.py zone_create "artifacts/create_$i.png" 2>/dev/null)
    if [ -n "$cz" ] && [ "$cz" != "ERR" ]; then
      set -- $cz
      log "bam Create table ($1,$2) -> ban 2000 xu"
      tap "$1" "$2"; sleep 6
      return 0
    fi
    recover
  done
  return 1
}

DEADLINE=$((SECONDS + RUN_SECONDS))
games=0; tables=0; at_table=0; last_match_at=0; reconnect_count=0
adb logcat -c >/dev/null 2>&1 || true

while [ $SECONDS -lt $DEADLINE ]; do
  if ! app_alive; then log "app chet"; recover; at_table=0; continue; fi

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
    log "van #$games ket thuc (ban #$tables) -> tao ban luon"
    sleep 3
    shot "artifacts/end_${games}.png"
    c=$(python3 scripts/ui_find.py dialog_cancel "artifacts/end_${games}.png" 2>/dev/null)
    if [ -n "$c" ] && [ "$c" != "ERR" ]; then set -- $c; tap "$1" "$2"; sleep 2; fi
    adb shell input keyevent 4 >/dev/null 2>&1   # dong dialog phu
    sleep 3
    adb logcat -c >/dev/null 2>&1 || true
    at_table=0        # buoc tao ban moi ngay lan lap ke tiep
    last_match_at=$SECONDS
    continue
  fi

  # mat ket noi?
  shot artifacts/probe.png
  dismiss_overlay artifacts/probe.png
  c=$(python3 scripts/ui_find.py reconnect artifacts/probe.png 2>/dev/null)
  if [ -n "$c" ] && [ "$c" != "ERR" ]; then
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

  # khong co ai 3 phut -> bo ban, tao ban moi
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