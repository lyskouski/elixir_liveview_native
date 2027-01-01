#!/usr/bin/env bash
# time limit: 30 minutes (two Mix envs of examples/counter are compiled)
# R-041 (docs/adr/R-041.md, D11): the unchanged examples/counter in a Linux
# desktop window with `mix ui.run linux`.
#
# 0. `mix test --only page_focus` in the root: a new window's page reports
#    document.hasFocus() without a key or pointer action (2.1.1, 2.4.3).
# 1. `mix test --only desktop` in examples/counter: the in-process smoke test
#    (window title and minimum size, connected LiveView mount, same HTML
#    through the guard, close event ends the wait, token never logged).
# 2. The real `MIX_ENV=dev mix ui.run linux` in the background, on one
#    virtual display shared with xdotool:
#      - a top-level X window named exactly "Counter" opens;
#      - the log shows the LiveView socket connected and never the token;
#      - keyboard focus is in that window without any pointer action;
#      - a screenshot is saved;
#      - Alt+Up and Alt+Down reach the page's hotkeys ("inc" and "dec");
#      - after SIGTERM the process exits within 15 s and its port is closed.
# 3. `MIX_ENV=dev mix ui.run linux --halt` exits with status 0 (the exit
#    guard of docs/adr/R-041.md, D7, with a real WebView).
#
# Runs on a clean Ubuntu machine with Erlang/OTP and Elixir. It installs
# xvfb, dbus, erlang-wx, xdotool and iproute2 when missing (ImageMagick when
# possible). Where xdotool or ImageMagick cannot be installed (no
# passwordless sudo), R-041-x11.py does the same X11 steps through Xlib and
# XTEST, still without any pointer action. It uses no secrets, and writes
# logs and a screenshot to
# ci/output/ with the prefix R-041-. It exits non-zero when a check fails,
# when a targeted test was skipped, or when no targeted test ran.
set -euo pipefail

cd "$(dirname "$0")/../../.."
ROOT="$PWD"
OUT="$ROOT/ci/output"
APP="$ROOT/examples/counter"
mkdir -p "$OUT"

have() { command -v "$1" >/dev/null 2>&1; }

wx_in_otp() {
  erl -noshell -eval \
    'halt(case code:which(wxWebView) of non_existing -> 1; _ -> 0 end).' >/dev/null 2>&1
}

install_missing() {
  local missing=()
  have xdotool || missing+=(xdotool)
  have dbus-run-session || missing+=(dbus)
  have dbus-daemon || missing+=(dbus)
  have Xvfb || missing+=(xvfb)
  have xvfb-run || missing+=(xvfb)
  have ss || missing+=(iproute2)
  wx_in_otp || missing+=(erlang-wx)
  if [ "${#missing[@]}" -gt 0 ]; then
    echo "R-041: installing ${missing[*]}"
    # -n: never prompt.
    if ! { sudo -n apt-get update -q && sudo -n apt-get install -y -q "${missing[@]}"; }; then
      echo "R-041: could not install ${missing[*]}"
    fi
  fi
  # The screenshot tool is optional for the install, not for the check.
  if ! have import; then
    sudo -n apt-get install -y -q imagemagick || echo "R-041: could not install imagemagick"
  fi
  local tool
  for tool in Xvfb ss; do
    have "$tool" || { echo "R-041: $tool is missing" >&2; exit 1; }
  done
  if ! have xdotool; then
    have python3 || { echo "R-041: neither xdotool nor python3 is available" >&2; exit 1; }
    echo "R-041: xdotool is missing; using $X11_HELPER (XTEST, no pointer action)"
  fi
}

# The X11 actions of step 2: xdotool and ImageMagick when they are there,
# otherwise R-041-x11.py, which does the same through Xlib and XTEST.
X11_HELPER="ci/platform/linux/R-041-x11.py"
x11() { python3 -I "$ROOT/$X11_HELPER" "$@"; }
x_display_ok() { if have xdotool; then xdotool getdisplaygeometry >/dev/null 2>&1; else x11 display 2>/dev/null; fi; }
x_wait_name() {
  if have xdotool; then
    timeout "$2" xdotool search --sync --name "^$1\$" | head -n 1
  else
    x11 wait-name "$1" "$2"
  fi
}
x_window_name() { if have xdotool; then xdotool getwindowname "$1"; else echo "$2"; fi; }
x_focus_name() { if have xdotool; then xdotool getwindowfocus getwindowname 2>/dev/null; else x11 focus-name; fi; }
x_key() { if have xdotool; then xdotool key --clearmodifiers "$1"; else x11 key "$1"; fi; }
x_screenshot() {
  if have import; then
    import -window root "$1"
  else
    x11 screenshot "$1"
  fi
}

# Runs "$@" with a D-Bus session bus: the current one, or a new one.
with_bus() {
  if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && have dbus-run-session; then
    dbus-run-session -- "$@"
  else
    "$@"
  fi
}

# Runs "$@" with a display (the current one, or a virtual one) and a bus.
with_display() {
  if [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; then
    with_bus "$@"
  else
    xvfb-run -a -s "-screen 0 1280x1024x24" bash -c "$(declare -f have with_bus); with_bus \"\$@\"" _ "$@"
  fi
}

# check LOG MIN_RAN TEST_NAME...: the summary has no failure and no skipped
# test, at least MIN_RAN tests ran (total minus excluded and skipped), and
# every named test appears in the --trace output.
check() {
  local log="$1" min="$2"
  shift 2
  local summary doctests tests failures excluded skipped ran
  summary=$(grep -E '[0-9]+ tests?, [0-9]+ failures?' "$log" | tail -n 1 || true)
  if [ -z "$summary" ]; then
    echo "R-041: no ExUnit summary in $log" >&2
    return 1
  fi
  doctests=$(grep -oE '[0-9]+ doctests?' <<<"$summary" | grep -oE '[0-9]+' || echo 0)
  tests=$(grep -oE '(^|[^a-z])[0-9]+ tests?' <<<"$summary" | grep -oE '[0-9]+')
  tests=$((tests + doctests))
  failures=$(grep -oE '[0-9]+ failures?' <<<"$summary" | grep -oE '[0-9]+')
  excluded=$(grep -oE '[0-9]+ excluded' <<<"$summary" | grep -oE '[0-9]+' || echo 0)
  skipped=$(grep -oE '[0-9]+ skipped' <<<"$summary" | grep -oE '[0-9]+' || echo 0)
  ran=$((tests - excluded - skipped))
  echo "R-041: $log: $summary (ran $ran)"
  if [ "$failures" -ne 0 ] || [ "$skipped" -ne 0 ] || [ "$ran" -lt "$min" ]; then
    echo "R-041: FAILED: failures=$failures skipped=$skipped ran=$ran (need >= $min)" >&2
    grep -E '\(skipped\)' "$log" | head -n 5 >&2 || true
    return 1
  fi
  local name
  for name in "$@"; do
    if ! grep -F -- "$name" "$log" >/dev/null; then
      echo "R-041: FAILED: the test \"$name\" did not run" >&2
      return 1
    fi
  done
}

# show_failures LOG: repeats each ExUnit failure block at the end.
show_failures() {
  echo "R-041: failures in $1:" >&2
  grep -n -A 25 -E '^ +[0-9]+\) (test|doctest)' "$1" >&2 || echo "  (no failure block found)" >&2
}

RUN_LOG="$OUT/R-041-run.log"
RUN_PID=""
XVFB_PID=""
DBUS_PID=""

cleanup() {
  [ -n "$RUN_PID" ] && kill -KILL "$RUN_PID" 2>/dev/null || true
  [ -n "$XVFB_PID" ] && kill "$XVFB_PID" 2>/dev/null || true
  [ -n "$DBUS_PID" ] && kill "$DBUS_PID" 2>/dev/null || true
}
trap cleanup EXIT

# fail MESSAGE [LOG]: prints the message and the end of LOG, then exits 1.
fail() {
  echo "R-041: FAILED: $1" >&2
  if [ -n "${2:-}" ] && [ -f "$2" ]; then
    echo "R-041: last 50 lines of $2:" >&2
    tail -n 50 "$2" >&2
  fi
  exit 1
}

# wait_for_log PATTERN SECONDS: waits until the run log matches PATTERN.
wait_for_log() {
  local pattern="$1" seconds="$2" i
  for ((i = 0; i < seconds * 4; i++)); do
    grep -F -- "$pattern" "$RUN_LOG" >/dev/null 2>&1 && return 0
    if [ -n "$RUN_PID" ] && ! kill -0 "$RUN_PID" 2>/dev/null; then
      return 1
    fi
    sleep 0.25
  done
  return 1
}

# Starts one Xvfb display and one session bus for step 2, so that xdotool
# and the app see the same display.
start_display_and_bus() {
  if [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; then
    local n
    for n in $(seq 99 140); do
      [ -e "/tmp/.X11-unix/X$n" ] || [ -e "/tmp/.X$n-lock" ] || break
    done
    Xvfb ":$n" -screen 0 1280x1024x24 -nolisten tcp >"$OUT/R-041-xvfb.log" 2>&1 &
    XVFB_PID=$!
    export DISPLAY=":$n"
    local i
    for ((i = 0; i < 40; i++)); do
      x_display_ok && break
      sleep 0.25
    done
    x_display_ok || fail "Xvfb did not start on $DISPLAY" "$OUT/R-041-xvfb.log"
  fi
  if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && have dbus-daemon; then
    local lines
    lines=$(dbus-daemon --session --fork --print-address=1 --print-pid=1)
    DBUS_SESSION_BUS_ADDRESS=$(sed -n 1p <<<"$lines")
    DBUS_PID=$(sed -n 2p <<<"$lines")
    export DBUS_SESSION_BUS_ADDRESS
  fi
  echo "R-041: display $DISPLAY, bus ${DBUS_SESSION_BUS_ADDRESS:-none}"
}

# The loopback port the BEAM of RUN_PID listens on (the desktop runtime).
runtime_port() {
  ss -ltnpH 2>/dev/null |
    grep -E "pid=$RUN_PID," |
    grep -oE '127\.0\.0\.1:[0-9]+' |
    head -n 1 | cut -d: -f2
}

port_open() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }

install_missing

# -- 0. the page in a new window has the keyboard focus (root :page_focus) ----------
# The gate for this claim on Linux (docs/adr/R-041.md, fifth validation
# round); Windows runs it for information only until R-043.
mix deps.get
echo "R-041: root :page_focus test"
set +e
MIX_ENV=test with_display mix test --only page_focus --trace 2>&1 | tee "$OUT/R-041-page-focus.log"
status=${PIPESTATUS[0]}
set -e
[ "$status" -eq 0 ] || {
  show_failures "$OUT/R-041-page-focus.log"
  fail "mix test --only page_focus exited $status"
}
check "$OUT/R-041-page-focus.log" 1 "R-041: the page reports document.hasFocus()" ||
  fail "the :page_focus test did not run cleanly"

cd "$APP"
mix deps.get

# -- 1. the in-process smoke test ---------------------------------------------------

echo "R-041: desktop smoke test"
set +e
MIX_ENV=test with_display mix test --only desktop --trace 2>&1 | tee "$OUT/R-041-desktop.log"
status=${PIPESTATUS[0]}
set -e
[ "$status" -eq 0 ] || {
  show_failures "$OUT/R-041-desktop.log"
  fail "mix test --only desktop exited $status"
}
check "$OUT/R-041-desktop.log" 1 "R-041 runs the unchanged counter in a Linux desktop window" ||
  fail "the desktop smoke test did not run cleanly"

# -- 2. the real mix ui.run linux ---------------------------------------------------

echo "R-041: mix ui.run linux"
MIX_ENV=dev mix compile
start_display_and_bus

# exec: RUN_PID is the BEAM itself (mix -> elixir -> erl all exec), so
# SIGTERM reaches the VM.
MIX_ENV=dev mix ui.run linux >"$RUN_LOG" 2>&1 &
RUN_PID=$!

WID=$(x_wait_name Counter 120) ||
  fail "no X window named Counter within 120 s" "$RUN_LOG"
[ -n "$WID" ] || fail "no X window named Counter within 120 s" "$RUN_LOG"
echo "R-041: window $WID is named \"$(x_window_name "$WID" Counter)\""

wait_for_log "CONNECTED TO Phoenix.LiveView.Socket" 60 ||
  fail "the LiveView socket did not connect within 60 s" "$RUN_LOG"
echo "R-041: the LiveView socket connected"

if grep -E 'lvn_desktop_token=[A-Za-z0-9_-]{16,}' "$RUN_LOG" >/dev/null; then
  fail "the log holds the launch token"
fi
echo "R-041: the log holds no token"

# The screenshot comes first, so that it is there for diagnosis even when a
# later check fails.
x_screenshot "$OUT/R-041-counter.png" || true
[ -s "$OUT/R-041-counter.png" ] || fail "no screenshot at $OUT/R-041-counter.png"
echo "R-041: screenshot saved"

# Focus without any pointer action (2.1.1, 2.4.3). The window asks for the
# system focus when the page has loaded, so this waits up to 10 s.
FOCUSED=""
for ((i = 0; i < 40; i++)); do
  FOCUSED=$(x_focus_name || true)
  [ "$FOCUSED" = "Counter" ] && break
  sleep 0.25
done
if [ "$FOCUSED" != "Counter" ]; then
  if have xdotool; then
    echo "R-041: xdotool getwindowfocus -> $(xdotool getwindowfocus 2>&1 || true); Counter is $WID" >&2
  fi
  fail "keyboard focus is in \"$FOCUSED\", not in Counter" "$RUN_LOG"
fi
echo "R-041: keyboard focus is in Counter"

# The keys go to the focused window through XTEST; events sent to a window
# with XSendEvent (xdotool key --window) are ignored by WebKitGTK.
# The X input focus (checked above) is in the window at once, but on wxGTK
# the page gets the toolkit focus only from WxBackend's focus step, 200 ms
# after the load (`:wxWindow.navigate/1`, docs/adr/R-041.md, validation note
# on keyboard focus). A key sent before that is lost, as it would be for a
# user who types before the page has loaded (R-041 fifth validation round:
# the key came about 0.3 s after the load and was lost). So the keys are sent
# 2 s after the focus check, once; each must lead to its event within 10 s.
sleep 2
x_key alt+Up
wait_for_log 'HANDLE EVENT "inc"' 10 || fail 'Alt+Up did not lead to HANDLE EVENT "inc"' "$RUN_LOG"
echo 'R-041: Alt+Up -> HANDLE EVENT "inc"'
x_key alt+Down
wait_for_log 'HANDLE EVENT "dec"' 10 || fail 'Alt+Down did not lead to HANDLE EVENT "dec"' "$RUN_LOG"
echo 'R-041: Alt+Down -> HANDLE EVENT "dec"'

PORT=$(runtime_port)
[ -n "$PORT" ] || fail "cannot find the runtime's loopback port of pid $RUN_PID" "$RUN_LOG"
port_open "$PORT" || fail "the runtime port $PORT is not open while the window is"
echo "R-041: the runtime listens on 127.0.0.1:$PORT"

kill -TERM "$RUN_PID"
for ((i = 0; i < 60; i++)); do
  kill -0 "$RUN_PID" 2>/dev/null || break
  sleep 0.25
done
if kill -0 "$RUN_PID" 2>/dev/null; then
  fail "mix ui.run linux did not exit within 15 s of SIGTERM" "$RUN_LOG"
fi
set +e
wait "$RUN_PID"
echo "R-041: mix ui.run linux exited with status $? after SIGTERM"
set -e
RUN_PID=""

# WebKitGTK's helper processes inherit the listening socket; they exit with
# the VM. Give them the rest of the 15 s.
for ((i = 0; i < 60; i++)); do
  port_open "$PORT" || break
  sleep 0.25
done
if port_open "$PORT"; then
  ss -ltnpH | grep -F ":$PORT " >&2 || true
  fail "port $PORT still accepts connections after the process exited"
fi
echo "R-041: port $PORT is closed"

# -- 3. --halt exits with status 0 --------------------------------------------------

echo "R-041: mix ui.run linux --halt"
set +e
MIX_ENV=dev timeout 120 mix ui.run linux --halt >"$OUT/R-041-halt.log" 2>&1
status=$?
set -e
[ "$status" -eq 0 ] || fail "mix ui.run linux --halt exited $status" "$OUT/R-041-halt.log"
grep -F 'Opened window "Counter"' "$OUT/R-041-halt.log" >/dev/null ||
  fail "mix ui.run linux --halt did not open the window" "$OUT/R-041-halt.log"
echo "R-041: mix ui.run linux --halt exited 0"

echo "R-041: linux checks passed; output in ci/output/"
ls -l "$OUT"
