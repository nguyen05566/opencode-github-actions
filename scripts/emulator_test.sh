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
  type_slow 'dung012' 0.6
  sleep 3
  adb shell input tap 500 948
  sleep 2
  type_slow 'dung123456' 0.55
  sleep 3
  adb exec-out screencap -p > "artifacts/02_typed_attempt${attempt}.png"
  adb shell input tap 500 1190
  sleep 15
  adb exec-out screencap -p > "artifacts/03_after_login_attempt${attempt}.png"
  sz=$(stat -c %s "artifacts/03_after_login_attempt${attempt}.png" 2>/dev/null || echo 0)
  # Also check screen state: login=1 means still on login screen
  adb exec-out screencap > /tmp/screen.raw 2>/dev/null || true
  st=$(python3 scripts/screen_state.py /tmp/screen.raw 2>/dev/null || echo 'ok=0 invite=0 board=0 login=0')
  echo "after login size=$sz foreground=$(app_foreground && echo yes || echo no) state=$st"
  # Login OK if NOT on login screen (login=0) AND app is foreground.
  # Prefer screen state; fall back to size if screen_state unavailable.
  if app_foreground; then
    case "$st" in
      *login=1*) return 1 ;;
    esac
    return 0
  fi
  return 1
}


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

echo "== close lucky wheel (only if shown) and capture lobby =="
screen_state() {
  adb exec-out screencap > /tmp/screen.raw 2>/dev/null || true
  python3 scripts/screen_state.py /tmp/screen.raw 2>/dev/null || echo 'ok=0 invite=0 board=0 login=0'
}
# The top-left big button in the lobby logs out; only tap it when the Lucky wheel
# popup (which covers that button) was actually shown after login.
if adb logcat -d -v time 2>/dev/null | grep -q 'RECV SHOW_LUCKY_WHEEL'; then
  echo "Lucky wheel shown, tap close (75,216)"
  adb shell input tap 75 216
  sleep 5
else
  echo "No Lucky wheel after login, skip tap (75,216)"
fi
adb exec-out screencap -p > artifacts/04_lobby.png
st=$(screen_state)
echo "state after lobby prep: $st"
case "$st" in
  *login=1*)
    echo "on login screen, tap Login again"
    adb shell input tap 500 1190
    sleep 15
    adb exec-out screencap -p > artifacts/04_lobby_relogin.png
    st=$(screen_state)
    echo "state after relogin: $st"
    ;;
esac
# Open Caro zone (row 3, middle column icon on 1080x2340)
adb shell input tap 531 1594
sleep 8
adb exec-out screencap -p > artifacts/05_caro.png
st=$(screen_state)
echo "state after Caro tap: $st"
case "$st" in
  *login=1*)
    echo "back on login screen, relogin and open Caro again"
    adb shell input tap 500 1190
    sleep 15
    adb exec-out screencap -p > artifacts/05_card_login_retry.png
    adb shell input tap 531 1594
    sleep 8
    adb exec-out screencap -p > artifacts/05_caro.png
    ;;
esac
# Matchmaking in Caro zone: Quick Play, accept invites, leave empty tables, wait for match
match_started() {
  adb logcat -d -v time 2>/dev/null | grep -q 'RECV START_MATCH'
}
engine_seen() {
  adb logcat -d -v time 2>/dev/null | grep -qE 'EmbryoX86.*(setBoard enter|nativeInit)'
}
log_mm() {
  echo "$(date -u +%H:%M:%S) $*" | tee -a artifacts/matchmaking.log
}
count_log() {
  grep -ac "$1" "$2" 2>/dev/null || true
}
wait_for_match() {
  local left="$1"
  while [ "$left" -gt 0 ]; do
    sleep 2
    left=$((left - 2))
    if match_started; then return 0; fi
  done
  return 1
}

# Keep only matchmaking/play logs from this point on; login log is already saved.
adb logcat -c || true
: > artifacts/matchmaking.log
started=0
end_detected=0
iter=0
match_deadline=$((SECONDS + 480))
while [ $SECONDS -lt $match_deadline ] && [ "$started" = 0 ]; do
  if match_started; then started=1; break; fi
  iter=$((iter + 1))
  st=$(screen_state)
  log_mm "iter=$iter t=${SECONDS} state=$st"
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
      if wait_for_match 20; then started=1; break; fi
      continue
      ;;
    *board=1*)
      log_mm "at table, wait up to 42s for opponent/match (log poll only)"
      if wait_for_match 42; then started=1; break; fi
      st2=$(screen_state)
      log_mm "after table wait state=$st2"
      case "$st2" in
        *board=1*)
          log_mm "no match at table, tap back to leave"
          adb shell input tap 65 184
          sleep 3
          ;;
      esac
      continue
      ;;
  esac
  log_mm "in lobby (no invite/dialog), tap Quick Play"
  adb shell input tap 796 515
  sleep 4
  adb exec-out screencap -p > "artifacts/mm_attempt${iter}.png"
  if wait_for_match 6; then started=1; break; fi
done
if [ "$started" = "0" ]; then
  log_mm "matchmaking deadline reached, brief last check"
  if wait_for_match 8; then started=1; fi
fi
log_mm "game_started=$started after $iter iters t=${SECONDS}"
if [ "$started" = "1" ]; then
  adb logcat -d -v time > artifacts/logcat_matchstart.txt 2>&1 || true
  for i in 1 2 3 4 5 6 7 8 9 10; do
    if engine_seen; then break; fi
    sleep 2
  done
  sleep 4
  adb exec-out screencap -p > artifacts/play_00_match_start.png
  adb logcat -d -v time > /tmp/play_log.txt 2>/dev/null || true
  base_moves=$(count_log 'RECV MOVE' /tmp/play_log.txt)
  base_bot=$(count_log 'AUTOBOT.*native move idx=' /tmp/play_log.txt)
  base_play=$(count_log 'AUTOBOT.*sent PLAY' /tmp/play_log.txt)
  base_gameover=$(count_log 'RECV GAMEOVER' /tmp/play_log.txt)
  base_ready=$(count_log 'AUTOBOT\] ready armed' /tmp/play_log.txt)
  base_start=$(count_log 'RECV START_MATCH' /tmp/play_log.txt)
  log_mm "play start: RECV_MOVE=$base_moves bot_moves=$base_bot play_sent=$base_play gameover=$base_gameover ready=$base_ready starts=$base_start"
  play_start=$SECONDS
  piter=0
  play_deadline=$((SECONDS + 3600))
  while [ $SECONDS -lt $play_deadline ]; do
    sleep 8
    piter=$((piter + 1))
    adb exec-out screencap -p > "artifacts/play_$(printf '%02d' $piter).png"
    adb logcat -d -v time > /tmp/play_log.txt 2>/dev/null || true
    cur_moves=$(count_log 'RECV MOVE' /tmp/play_log.txt)
    cur_bot=$(count_log 'AUTOBOT.*native move idx=' /tmp/play_log.txt)
    cur_neg=$(count_log 'native move idx=-1' /tmp/play_log.txt)
    cur_eof=$(count_log 'engine EOF' /tmp/play_log.txt)
    cur_go=$(count_log 'RECV GAMEOVER' /tmp/play_log.txt)
    cur_start=$(count_log 'RECV START_MATCH' /tmp/play_log.txt)
    cur_ready=$(count_log 'AUTOBOT\] ready armed' /tmp/play_log.txt)
    log_mm "play t=$piter elapsed=$((SECONDS - play_start))s RECV_MOVE=$cur_moves bot=$cur_bot neg=$cur_neg eof=$cur_eof gameover=$cur_go start=$cur_start ready=$cur_ready"
    if [ "$cur_go" -gt "$base_gameover" ]; then
      end_detected=1
      log_mm "GAMEOVER detected at t=$piter elapsed=$((SECONDS - play_start))s - rematching"
      base_gameover=$cur_go
      base_moves=$cur_moves
      base_bot=$cur_bot
      sleep 5
      adb exec-out screencap -p > "artifacts/play_gameover_${piter}.png"
    fi
  done
  log_mm "play observation done detected_gameover=$end_detected captures=$piter elapsed=$((SECONDS - play_start))s"
  if [ "$end_detected" = "1" ]; then
    sleep 5
    adb exec-out screencap -p > artifacts/play_after_gameover_1.png
    sleep 12
    adb exec-out screencap -p > artifacts/play_after_gameover_2.png
  fi
fi

adb exec-out screencap -p > artifacts/11_final.png
adb logcat -d -v time > artifacts/logcat_lobby.txt 2>&1 || true
adb shell dumpsys activity activities > artifacts/activities_after.txt 2>&1 || true
adb shell dmesg > artifacts/dmesg.txt 2>&1 || true
{
  echo "== play summary =="
  cat artifacts/matchmaking.log
  echo "-- counts --"
  printf 'start_match=%s\n' "$(count_log 'RECV START_MATCH' artifacts/logcat_lobby.txt)"
  printf 'gameover=%s\n' "$(count_log 'RECV GAMEOVER' artifacts/logcat_lobby.txt)"
  printf 'recv_move=%s\n' "$(count_log 'RECV MOVE' artifacts/logcat_lobby.txt)"
  printf 'bot_move=%s\n' "$(count_log 'EmbryoX86.*move [0-9].*idx=' artifacts/logcat_lobby.txt)"
  printf 'play_sent=%s\n' "$(count_log 'AUTOBOT.*sent PLAY' artifacts/logcat_lobby.txt)"
  printf 'ready_armed=%s\n' "$(count_log 'AUTOBOT\] ready armed' artifacts/logcat_lobby.txt)"
  printf 'native_move_neg=%s\n' "$(count_log 'native move idx=-1' artifacts/logcat_lobby.txt)"
  printf 'engine_eof=%s\n' "$(count_log 'engine EOF' artifacts/logcat_lobby.txt)"
  printf 'matchstart_snapshot_start=%s\n' "$(count_log 'RECV START_MATCH' artifacts/logcat_matchstart.txt)"
  echo "-- last EmbryoX86/AUTOBOT/NW events --"
  grep -aE 'EmbryoX86|AUTOBOT|RECV (START_MATCH|GAMEOVER|MOVE|PLAY|GAME|WIN|LOSE|DRAW|RESULT|OVER)|SENT (PLAY|SET_READY)' artifacts/logcat_lobby.txt | tail -600
} > artifacts/play_summary.txt 2>&1 || true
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
