#!/usr/bin/env bash
set -uo pipefail
mkdir -p artifacts
echo "== emulator_test start $(date -u) =="

adb_timeout() {
  timeout 60 adb "$@" >/dev/null 2>&1
}

adb wait-for-device || { echo "ERROR: device not reachable"; exit 1; }
adb root >/dev/null 2>&1 || true
adb wait-for-device || { echo "ERROR: device lost after adb root"; exit 1; }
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
  echo "ERROR: apk install failed (rc=$rc)"
  exit 1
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
  if ! do_login 3; then
    echo "ERROR: login failed after 3 attempts"
    exit 1
  fi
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
# Matchmaking in Caro zone: wait for invites in lobby, retry Quick play, leave empty tables
match_started() {
  adb logcat -d -v time 2>/dev/null | grep -q 'RECV START_MATCH'
}
engine_seen() {
  adb logcat -d -v time 2>/dev/null | grep -qE 'EmbryoX86.*(setBoard enter|nativeInit)'
}
screen_state() {
  adb exec-out screencap > /tmp/screen.raw 2>/dev/null || true
  python3 scripts/screen_state.py /tmp/screen.raw 2>/dev/null || echo 'ok=0 invite=0 board=0'
}
log_mm() {
  echo "$(date -u +%H:%M:%S) $*" | tee -a artifacts/matchmaking.log
}

: > artifacts/matchmaking.log
started=0
lobby_waits=0
iter=0
deadline=$((SECONDS + 500))
while [ $SECONDS -lt $deadline ] && [ $started = 0 ]; do
  iter=$((iter+1))
  if match_started; then started=1; break; fi
  st=$(screen_state)
  log_mm "iter=$iter state=$st"
  case "$st" in
    *ok=1*)
      log_mm "message dialog, tap OK"
      adb shell input tap 539 1352
      sleep 2
      continue
      ;;
    *invite=1*)
      log_mm "invite popup, tap Play"
      adb shell input tap 250 1534
      sleep 3
      for i in 1 2 3 4 5 6 7 8 9 10 11 12; do
        if match_started; then started=1; break; fi
        sleep 2
      done
      if [ "$started" = "1" ]; then break; fi
      st2=$(screen_state)
      log_mm "after Play state=$st2"
      case "$st2" in
        *ok=1*) adb shell input tap 539 1352; sleep 2 ;;
      esac
      continue
      ;;
    *board=1*)
      log_mm "at table, wait up to 30s for opponent"
      for i in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15; do
        if match_started; then started=1; break; fi
        sleep 2
        st2=$(screen_state)
        case "$st2" in
          *ok=1*|*invite=1*) break ;;
        esac
      done
      if [ "$started" = "1" ]; then break; fi
      st2=$(screen_state)
      if [ "$st2" = "$st" ]; then
        log_mm "no opponent, tap back to leave table"
        adb shell input tap 65 184
        sleep 3
        st3=$(screen_state)
        log_mm "after leave state=$st3"
        adb exec-out screencap -p > "artifacts/mm_leave_${iter}.png"
        case "$st3" in
          *ok=1*) adb shell input tap 539 1352; sleep 2 ;;
        esac
      else
        log_mm "table state changed: $st2"
      fi
      continue
      ;;
  esac
  lobby_waits=$((lobby_waits+1))
  wait_s=40
  if [ "$lobby_waits" = "1" ]; then wait_s=110; fi
  log_mm "in lobby, wait ${wait_s}s for invite"
  waited=0
  changed=0
  while [ "$waited" -lt "$wait_s" ]; do
    sleep 2
    waited=$((waited+2))
    if match_started; then started=1; changed=1; break; fi
    st2=$(screen_state)
    case "$st2" in
      *board=1*|*invite=1*|*ok=1*)
        log_mm "lobby wait saw state=$st2"
        changed=1
        break
        ;;
    esac
  done
  if [ "$started" = "1" ]; then break; fi
  if [ "$changed" = "1" ]; then continue; fi
  log_mm "no invite after ${wait_s}s, tap Quick play"
  adb shell input tap 796 515
  sleep 4
  adb exec-out screencap -p > "artifacts/mm_attempt${iter}.png"
done
log_mm "game_started=$started after $iter iters"
if [ "$started" = "1" ]; then
  for i in 1 2 3 4 5 6 7 8; do
    if engine_seen; then break; fi
    sleep 2
  done
fi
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
