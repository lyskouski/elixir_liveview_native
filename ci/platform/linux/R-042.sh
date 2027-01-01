#!/usr/bin/env bash
# time limit: 35 minutes (the counter is compiled in test and prod, and two
# releases are built)
# R-042 (docs/adr/R-042.md, D11): `mix ui.package linux` turns the unchanged
# examples/counter into a self-contained tarball with a .desktop entry, and
# the unpacked package starts headless with no Erlang, Elixir or Mix on PATH.
#
# 1. Unit tests in the root (build plan, .desktop renderer, arch mapping,
#    launcher ordering and error lines with the mock window backend, guard,
#    task messages), then `mix test --only ui_task` in examples/counter
#    (the end-to-end `MIX_ENV=prod mix ui.package linux` test).
# 2. `MIX_ENV=prod mix ui.package linux` in examples/counter: exit 0, the
#    last line is the tarball path, and the file exists.
# 3. `tar -tzf`: every path is under counter-0.1.0/, with the release
#    scripts, ERTS, wx, the .desktop file and the icon.
# 4. Unpacks into a fresh temporary directory outside the repository; the
#    icon is byte-identical to the manifest icon.
# 5. Reads releases/0.1.0/sys.config with the bundled erl: target linux,
#    name "Counter", and no runtime config provider.
# 6. desktop-file-validate: no error and no warning.
# 7. Starts the .desktop Exec command under `env -i` with only DISPLAY,
#    DBUS_SESSION_BUS_ADDRESS, PATH, HOME and LVN_LOG_LEVEL (and XAUTHORITY
#    when an existing display needs it), on one display shared with xdotool:
#      - erl, elixir and mix cannot be found on that PATH, which is the
#        package's bin/ and a copy of /usr/bin and /bin without Erlang,
#        Elixir and Mix (Ubuntu's erlang-wx puts erl into /usr/bin);
#      - a top-level X window named exactly "Counter" opens (accessible name);
#      - the log shows the LiveView socket connected and never the token;
#      - keyboard focus is in that window without any pointer action;
#      - a screenshot is saved;
#      - Alt+Up and Alt+Down reach the page's hotkeys ("inc" and "dec");
#      - after SIGTERM the process exits within 15 s and its port is closed.
# 8. The same after the unpacked directory is moved, and through a symlink
#    to bin/counter-desktop in another directory.
#
# Runs on a clean Ubuntu machine with Erlang/OTP and Elixir. It installs
# xvfb, dbus, erlang-wx, xdotool, iproute2 and desktop-file-utils when
# missing (ImageMagick when possible). Where xdotool or ImageMagick cannot be
# installed, R-041-x11.py does the same X11 steps through Xlib and XTEST,
# still without any pointer action. It uses no secrets, and writes logs and
# a screenshot to ci/output/ with the prefix R-042-. It exits non-zero when
# a check fails, when a targeted test was skipped or excluded, or when fewer
# targeted tests ran than expected.
set -Eeuo pipefail
# A command that fails outside a check ends the script under set -e with no
# message; this names it, so the CI log shows where the script stopped.
trap 'echo "R-042: FAILED: line $LINENO: $BASH_COMMAND exited $?" >&2' ERR

cd "$(dirname "$0")/../../.."
ROOT="$PWD"
OUT="$ROOT/ci/output"
APP="$ROOT/examples/counter"
mkdir -p "$OUT"

TOP="counter-0.1.0"
ICON_ID="dev.livien.counter"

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
  have desktop-file-validate || missing+=(desktop-file-utils)
  wx_in_otp || missing+=(erlang-wx)
  if [ "${#missing[@]}" -gt 0 ]; then
    echo "R-042: installing ${missing[*]}"
    # -n: never prompt.
    if ! { sudo -n apt-get update -q && sudo -n apt-get install -y -q "${missing[@]}"; }; then
      echo "R-042: could not install ${missing[*]}"
    fi
  fi
  # The screenshot tool is optional for the install, not for the check.
  if ! have import; then
    sudo -n apt-get install -y -q imagemagick || echo "R-042: could not install imagemagick"
  fi
  local tool
  for tool in Xvfb ss desktop-file-validate tar cmp; do
    have "$tool" || { echo "R-042: $tool is missing" >&2; exit 1; }
  done
  if ! have xdotool; then
    have python3 || { echo "R-042: neither xdotool nor python3 is available" >&2; exit 1; }
    echo "R-042: xdotool is missing; using $X11_HELPER (XTEST, no pointer action)"
  fi
}

# The X11 actions: xdotool and ImageMagick when they are there, otherwise
# R-041-x11.py, which does the same through Xlib and XTEST.
X11_HELPER="ci/platform/linux/R-041-x11.py"
x11() { python3 -I "$ROOT/$X11_HELPER" "$@"; }
x_display_ok() { if have xdotool; then xdotool getdisplaygeometry >/dev/null 2>&1; else x11 display 2>/dev/null; fi; }
x_wait_name() {
  if have xdotool; then
    timeout "$2" xdotool search --sync --name "^$1\$" | head -n 1
  else
    # The helper's own deadline is checked only between window-tree walks;
    # the outer timeout bounds a walk that blocks.
    timeout -k 5 "$(($2 + 10))" python3 -I "$ROOT/$X11_HELPER" wait-name "$1" "$2"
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

# check LOG MIN_RAN TEST_NAME...: the summary has no failure, no skipped and
# no excluded test, at least MIN_RAN tests ran (total minus excluded and
# skipped), and every named test appears in the --trace output. With
# ALLOW_EXCLUDED=1 (a `mix test --only TAG` run, which excludes every other
# test of the suite) excluded tests do not fail the check but still do not
# count as run.
check() {
  local log="$1" min="$2"
  shift 2
  local summary doctests tests failures excluded skipped ran
  summary=$(grep -E '[0-9]+ tests?, [0-9]+ failures?' "$log" | tail -n 1 || true)
  if [ -z "$summary" ]; then
    echo "R-042: no ExUnit summary in $log" >&2
    return 1
  fi
  doctests=$(grep -oE '[0-9]+ doctests?' <<<"$summary" | grep -oE '[0-9]+' || echo 0)
  tests=$(grep -oE '(^|[^a-z])[0-9]+ tests?' <<<"$summary" | grep -oE '[0-9]+')
  tests=$((tests + doctests))
  failures=$(grep -oE '[0-9]+ failures?' <<<"$summary" | grep -oE '[0-9]+')
  excluded=$(grep -oE '[0-9]+ excluded' <<<"$summary" | grep -oE '[0-9]+' || echo 0)
  skipped=$(grep -oE '[0-9]+ skipped' <<<"$summary" | grep -oE '[0-9]+' || echo 0)
  ran=$((tests - excluded - skipped))
  echo "R-042: $log: $summary (ran $ran)"
  local excluded_bad="$excluded"
  [ "${ALLOW_EXCLUDED:-0}" = 1 ] && excluded_bad=0
  if [ "$failures" -ne 0 ] || [ "$skipped" -ne 0 ] || [ "$excluded_bad" -ne 0 ] || [ "$ran" -lt "$min" ]; then
    echo "R-042: FAILED: failures=$failures skipped=$skipped excluded=$excluded ran=$ran (need >= $min)" >&2
    grep -E '\(skipped\)|\(excluded\)' "$log" | head -n 5 >&2 || true
    return 1
  fi
  local name
  for name in "$@"; do
    if ! grep -F -- "$name" "$log" | grep -vE '\((excluded|skipped)\)' >/dev/null; then
      echo "R-042: FAILED: the test \"$name\" did not run" >&2
      return 1
    fi
  done
}

# show_failures LOG: repeats each ExUnit failure block at the end.
show_failures() {
  echo "R-042: failures in $1:" >&2
  grep -n -A 25 -E '^ +[0-9]+\) (test|doctest)' "$1" >&2 || echo "  (no failure block found)" >&2
}

RUN_LOG=""
RUN_PID=""
XVFB_PID=""
DBUS_PID=""
TMPS=()

cleanup() {
  [ -n "$RUN_PID" ] && kill -KILL "$RUN_PID" 2>/dev/null || true
  [ -n "$XVFB_PID" ] && kill "$XVFB_PID" 2>/dev/null || true
  [ -n "$DBUS_PID" ] && kill "$DBUS_PID" 2>/dev/null || true
  local dir
  for dir in "${TMPS[@]}"; do rm -rf "$dir"; done
}
trap cleanup EXIT

# newtmp VAR: a new temporary directory in VAR, removed on exit. Not called
# in a command substitution, so that TMPS is kept.
newtmp() {
  local dir
  dir=$(mktemp -d "${TMPDIR:-/tmp}/r042.XXXXXX")
  TMPS+=("$dir")
  printf -v "$1" '%s' "$dir"
}

# fail MESSAGE [LOG]: prints the message and the end of LOG, then exits 1.
fail() {
  echo "R-042: FAILED: $1" >&2
  if [ -n "${2:-}" ] && [ -f "$2" ]; then
    echo "R-042: last 50 lines of $2:" >&2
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

# Starts one Xvfb display and one session bus, so that xdotool and the app
# see the same display.
start_display_and_bus() {
  if [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; then
    local n
    for n in $(seq 99 140); do
      [ -e "/tmp/.X11-unix/X$n" ] || [ -e "/tmp/.X$n-lock" ] || break
    done
    Xvfb ":$n" -screen 0 1280x1024x24 -nolisten tcp >"$OUT/R-042-xvfb.log" 2>&1 &
    XVFB_PID=$!
    export DISPLAY=":$n"
    local i
    for ((i = 0; i < 40; i++)); do
      x_display_ok && break
      sleep 0.25
    done
    x_display_ok || fail "Xvfb did not start on $DISPLAY" "$OUT/R-042-xvfb.log"
  fi
  if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ] && have dbus-daemon; then
    local lines
    lines=$(dbus-daemon --session --fork --print-address=1 --print-pid=1)
    DBUS_SESSION_BUS_ADDRESS=$(sed -n 1p <<<"$lines")
    DBUS_PID=$(sed -n 2p <<<"$lines")
    export DBUS_SESSION_BUS_ADDRESS
  fi
  [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ] || fail "no D-Bus session bus"
  echo "R-042: display $DISPLAY, bus $DBUS_SESSION_BUS_ADDRESS"
}

# The loopback port the BEAM of RUN_PID listens on (the desktop runtime).
# RUN_PID is the BEAM itself: env, the launcher script, bin/counter, the
# release's elixir script and erl all exec.
runtime_port() {
  ss -ltnpH 2>/dev/null |
    grep -E "pid=$RUN_PID," |
    grep -oE '127\.0\.0\.1:[0-9]+' |
    head -n 1 | cut -d: -f2
}

port_open() { (exec 3<>"/dev/tcp/127.0.0.1/$1") 2>/dev/null; }

# sysbin DIR: a copy of /usr/bin and /bin as symlinks, without Erlang, Elixir
# and Mix. An Ubuntu machine with erlang-wx has /usr/bin/erl, so the plain
# /usr/bin:/bin of the ticket would hold it; this keeps every other system
# tool and proves the package uses only its own ERTS.
make_sysbin() {
  local dir="$1" src entry name
  mkdir -p "$dir"
  for src in /usr/bin /bin; do
    [ -d "$src" ] || continue
    for entry in "$src"/*; do
      name=$(basename "$entry")
      case $name in
        erl | erlc | escript | epmd | run_erl | to_erl | ct_run | dialyzer | typer | erl_call | \
          elixir | elixirc | iex | mix) continue ;;
      esac
      # -h too: a dangling symlink in /usr/bin is not -e, and /bin is often
      # a link to /usr/bin, so the second pass would meet it again and
      # `ln -s` would fail under set -e.
      [ -e "$dir/$name" ] || [ -h "$dir/$name" ] || ln -s "$entry" "$dir/$name"
    done
  done
}

# stop_run SECONDS: SIGTERM to RUN_PID; it must exit within SECONDS.
stop_run() {
  local seconds="$1" i
  kill -TERM "$RUN_PID"
  for ((i = 0; i < seconds * 4; i++)); do
    kill -0 "$RUN_PID" 2>/dev/null || break
    sleep 0.25
  done
  if kill -0 "$RUN_PID" 2>/dev/null; then
    fail "the packaged app did not exit within $seconds s of SIGTERM" "$RUN_LOG"
  fi
  set +e
  wait "$RUN_PID"
  echo "R-042: the packaged app exited with status $? after SIGTERM"
  set -e
  RUN_PID=""
}

# start_packaged LOG PATH_DIR...: runs the .desktop Exec command under env -i.
start_packaged() {
  RUN_LOG="$1"
  local path="$2"
  # XAUTHORITY is part of the X session when the display needs it (an
  # existing desktop session); the script's own Xvfb needs none.
  local xauth=()
  [ -n "${XAUTHORITY:-}" ] && xauth=("XAUTHORITY=$XAUTHORITY")
  env -i \
    "${xauth[@]}" \
    DISPLAY="$DISPLAY" \
    DBUS_SESSION_BUS_ADDRESS="$DBUS_SESSION_BUS_ADDRESS" \
    PATH="$path" \
    HOME="$RUN_HOME" \
    LVN_LOG_LEVEL=debug \
    "$EXEC" >"$RUN_LOG" 2>&1 &
  RUN_PID=$!
}

install_missing

# -- 1. unit tests ----------------------------------------------------------------

mix deps.get
echo "R-042: root unit tests"
UNIT_FILES=(
  test/live_view_native/ui/build_test.exs
  test/live_view_native/ui/build_desktop_test.exs
  test/live_view_native/ui/package/linux_test.exs
  test/live_view_native/ui/desktop_launcher_test.exs
  test/live_view_native/ui/desktop_test.exs
  test/mix/tasks/ui_tasks_test.exs
)
set +e
MIX_ENV=test with_display mix test "${UNIT_FILES[@]}" --trace 2>&1 | tee "$OUT/R-042-unit.log"
status=${PIPESTATUS[0]}
set -e
[ "$status" -eq 0 ] || {
  show_failures "$OUT/R-042-unit.log"
  fail "the root unit tests exited $status"
}
# 3 doctests and 114 tests when this script was written.
check "$OUT/R-042-unit.log" 117 \
  "mode: :package returns the desktop package steps in order" \
  "no error message names R-042 any more, and Windows and macOS still name R-043 and R-044" \
  "the counter manifest gives exactly the nine lines, ending with a newline" \
  "a backslash, tab, newline and carriage return in the name are escaped" \
  "maps the system architecture to x86_64 or aarch64" \
  "starts the runtime before the app, titles the window, and halts with 0 after the close" \
  "an app without an endpoint prints the mix ui.run line and halts with 1" \
  "an app with two endpoints prints one line naming both and halts with 1" \
  "the launcher and the modules it runs call no Mix module" \
  "linux on a host that is not Linux raises one line naming the task" \
  "linux outside MIX_ENV=prod raises one line naming the task, and builds nothing" \
  "an accepted request reaches the endpoint as localhost" ||
  fail "the root unit tests did not run cleanly"

cd "$APP"
mix deps.get

echo "R-042: examples/counter ui_task tests (web run, web and linux packages)"
set +e
MIX_ENV=test mix test --only ui_task --trace 2>&1 | tee "$OUT/R-042-ui-task.log"
status=${PIPESTATUS[0]}
set -e
[ "$status" -eq 0 ] || {
  show_failures "$OUT/R-042-ui-task.log"
  fail "mix test --only ui_task exited $status"
}
# --only excludes every other test of the suite. The three ui_task tests
# (web run, web package, linux package) must all run; none may be skipped.
ALLOW_EXCLUDED=1 check "$OUT/R-042-ui-task.log" 3 \
  "mix ui.run web starts the endpoint and serves the start path" \
  "MIX_ENV=prod mix ui.package web builds a release with the target and manifest" \
  "MIX_ENV=prod mix ui.package linux writes the tarball" ||
  fail "the ui_task tests did not run cleanly"

# -- 2. the package ---------------------------------------------------------------

echo "R-042: MIX_ENV=prod mix ui.package linux"
set +e
MIX_ENV=prod mix ui.package linux >"$OUT/R-042-package.log" 2>&1
status=$?
set -e
[ "$status" -eq 0 ] || fail "mix ui.package linux exited $status" "$OUT/R-042-package.log"
LAST=$(grep -v '^[[:space:]]*$' "$OUT/R-042-package.log" | tail -n 1)
EXPECTED="_build/prod/ui/linux/$TOP-linux-x86_64.tar.gz"
[ "$LAST" = "$EXPECTED" ] ||
  fail "the last line is \"$LAST\", not \"$EXPECTED\"" "$OUT/R-042-package.log"
TARBALL="$APP/$EXPECTED"
[ -f "$TARBALL" ] || fail "$TARBALL does not exist"
echo "R-042: $EXPECTED written ($(du -h "$TARBALL" | cut -f1))"

# -- 3. the listing ---------------------------------------------------------------

tar -tzf "$TARBALL" >"$OUT/R-042-tar.log"
OUTSIDE=$(grep -v -E "^$TOP(/|\$)" "$OUT/R-042-tar.log" || true)
[ -z "$OUTSIDE" ] || fail "paths outside $TOP/: $(head -n 3 <<<"$OUTSIDE")"
for path in \
  "$TOP/bin/counter" \
  "$TOP/bin/counter-desktop" \
  "$TOP/share/applications/$ICON_ID.desktop" \
  "$TOP/share/icons/hicolor/scalable/apps/$ICON_ID.svg"; do
  grep -qxF "$path" "$OUT/R-042-tar.log" || fail "the tarball has no $path"
done
BEAMS=$(grep -cE "^$TOP/erts-[^/]+/bin/beam\.smp\$" "$OUT/R-042-tar.log" || true)
[ "$BEAMS" -eq 1 ] || fail "the tarball has $BEAMS erts-*/bin/beam.smp files, not 1"
grep -qE "^$TOP/lib/wx-[^/]+/" "$OUT/R-042-tar.log" || fail "the tarball has no lib/wx-*/ directory"
echo "R-042: the tarball holds the release, ERTS, wx, the script, the .desktop file and the icon"

# -- 4. unpack --------------------------------------------------------------------

newtmp U
case "$U" in "$ROOT"/*) fail "the temporary directory $U is inside the repository" ;; esac
tar -xzf "$TARBALL" -C "$U"
R="$U/$TOP"
cmp "$R/share/icons/hicolor/scalable/apps/$ICON_ID.svg" "$APP/assets/icon.svg" ||
  fail "the packaged icon differs from examples/counter/assets/icon.svg"
[ -x "$R/bin/counter-desktop" ] || fail "bin/counter-desktop is not executable after unpacking"
[ -x "$R/bin/counter" ] || fail "bin/counter is not executable after unpacking"
# shellcheck disable=SC2086
[ -x "$(echo $R/erts-*/bin/beam.smp)" ] || fail "beam.smp is not executable after unpacking"
echo "R-042: unpacked into $U; the icon is byte-identical; modes are kept"

newtmp SYSBIN_PARENT
SYSBIN="$SYSBIN_PARENT/sysbin"
make_sysbin "$SYSBIN"

# -- 5. sys.config, read with the bundled erl -------------------------------------

# shellcheck disable=SC2086
ERL=$(echo $R/erts-*/bin/erl)
set +e
env -i PATH="$SYSBIN" HOME="$U" "$ERL" -noshell \
  -boot "$R/releases/0.1.0/start_clean" -boot_var RELEASE_LIB "$R/lib" \
  -eval '
    {ok, [Config]} = file:consult("'"$R"'/releases/0.1.0/sys.config"),
    Lvn = proplists:get_value(live_view_native, Config),
    Elixir = proplists:get_value(elixir, Config, []),
    Project = proplists:get_value(project, Lvn),
    io:format("target=~p~nname=~ts~nprovider=~p~n",
              [proplists:get_value(target, Lvn),
               proplists:get_value(name, Project),
               proplists:is_defined(config_provider_init, Elixir)]),
    halt(0).' >"$OUT/R-042-sys-config.log" 2>&1
status=$?
set -e
[ "$status" -eq 0 ] || fail "the bundled erl could not read sys.config" "$OUT/R-042-sys-config.log"
grep -qx "target=linux" "$OUT/R-042-sys-config.log" || fail "sys.config has no {target, linux}" "$OUT/R-042-sys-config.log"
grep -qx "name=Counter" "$OUT/R-042-sys-config.log" || fail "sys.config has no name \"Counter\"" "$OUT/R-042-sys-config.log"
grep -qx "provider=false" "$OUT/R-042-sys-config.log" ||
  fail "sys.config still has the runtime config provider" "$OUT/R-042-sys-config.log"
[ ! -e "$R/releases/0.1.0/runtime.exs" ] || fail "releases/0.1.0/runtime.exs is still in the package"
echo "R-042: sys.config has {target, linux} and the manifest named Counter, and no runtime config"

# -- 6. desktop-file-validate -----------------------------------------------------

DESKTOP_FILE="$R/share/applications/$ICON_ID.desktop"
set +e
desktop-file-validate "$DESKTOP_FILE" >"$OUT/R-042-desktop-file-validate.log" 2>&1
status=$?
set -e
cp "$DESKTOP_FILE" "$OUT/R-042-$ICON_ID.desktop"
[ "$status" -eq 0 ] || fail "desktop-file-validate exited $status" "$OUT/R-042-desktop-file-validate.log"
[ ! -s "$OUT/R-042-desktop-file-validate.log" ] ||
  fail "desktop-file-validate reported a warning or error" "$OUT/R-042-desktop-file-validate.log"
echo "R-042: desktop-file-validate reports nothing"

# -- 7. start the package headless -------------------------------------------------

EXEC=$(sed -n 's/^Exec=//p' "$DESKTOP_FILE")
[ "$EXEC" = "counter-desktop" ] || fail "Exec is \"$EXEC\", not counter-desktop"

start_display_and_bus
newtmp RUN_HOME
PKG_PATH="$R/bin:$SYSBIN"

for tool in erl elixir mix; do
  if env -i PATH="$PKG_PATH" sh -c "command -v $tool" >/dev/null 2>&1; then
    fail "$tool is on the PATH of the packaged app"
  fi
done
env -i PATH="$PKG_PATH" sh -c 'command -v counter-desktop' >/dev/null ||
  fail "counter-desktop is not found through PATH"
echo "R-042: erl, elixir and mix are not on PATH=$PKG_PATH"

echo "R-042: starting $EXEC from $R"
start_packaged "$OUT/R-042-run.log" "$PKG_PATH"

WID=$(x_wait_name Counter 120) ||
  fail "no X window named Counter within 120 s" "$RUN_LOG"
[ -n "$WID" ] || fail "no X window named Counter within 120 s" "$RUN_LOG"
echo "R-042: window $WID is named \"$(x_window_name "$WID" Counter)\""

wait_for_log "CONNECTED TO Phoenix.LiveView.Socket" 60 ||
  fail "the LiveView socket did not connect within 60 s" "$RUN_LOG"
echo "R-042: the LiveView socket connected"

# The screenshot comes first, so that it is there for diagnosis even when a
# later check fails.
x_screenshot "$OUT/R-042-counter.png" || true
[ -s "$OUT/R-042-counter.png" ] || fail "no screenshot at $OUT/R-042-counter.png"
echo "R-042: screenshot saved"

# Focus without any pointer action (2.1.1, 2.4.3).
FOCUSED=""
for ((i = 0; i < 40; i++)); do
  FOCUSED=$(x_focus_name || true)
  [ "$FOCUSED" = "Counter" ] && break
  sleep 0.25
done
[ "$FOCUSED" = "Counter" ] || fail "keyboard focus is in \"$FOCUSED\", not in Counter" "$RUN_LOG"
echo "R-042: keyboard focus is in Counter"

# As in R-041: the page gets the toolkit focus shortly after the load, so
# the keys are sent 2 s after the focus check, once; each must lead to its
# event within 10 s. XTEST, because WebKitGTK ignores XSendEvent.
sleep 2
x_key alt+Up
wait_for_log 'HANDLE EVENT "inc"' 10 || fail 'Alt+Up did not lead to HANDLE EVENT "inc"' "$RUN_LOG"
echo 'R-042: Alt+Up -> HANDLE EVENT "inc"'
x_key alt+Down
wait_for_log 'HANDLE EVENT "dec"' 10 || fail 'Alt+Down did not lead to HANDLE EVENT "dec"' "$RUN_LOG"
echo 'R-042: Alt+Down -> HANDLE EVENT "dec"'

PORT=$(runtime_port)
[ -n "$PORT" ] || fail "cannot find the loopback port of pid $RUN_PID (is it the BEAM?)" "$RUN_LOG"
port_open "$PORT" || fail "the runtime port $PORT is not open while the window is"
echo "R-042: the runtime listens on 127.0.0.1:$PORT"

stop_run 15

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
echo "R-042: port $PORT is closed"

# Checked after the run, over the whole log.
if grep -E 'lvn_desktop_token=[A-Za-z0-9_-]{16,}' "$OUT/R-042-run.log" >/dev/null; then
  fail "the log holds the launch token"
fi
echo "R-042: the log holds no token"

# -- 8. moved, and through a symlink ------------------------------------------------

newtmp U2
mv "$R" "$U2/moved"
R2="$U2/moved"
echo "R-042: moved the package to $R2"
start_packaged "$OUT/R-042-run-moved.log" "$R2/bin:$SYSBIN"
WID=$(x_wait_name Counter 120) || fail "the moved package opened no window named Counter" "$RUN_LOG"
[ -n "$WID" ] || fail "the moved package opened no window named Counter" "$RUN_LOG"
wait_for_log "CONNECTED TO Phoenix.LiveView.Socket" 60 ||
  fail "the moved package's socket did not connect" "$RUN_LOG"
echo "R-042: the moved package opened its window"
stop_run 15

newtmp L
ln -s "$R2/bin/counter-desktop" "$L/counter-desktop"
echo "R-042: starting through the symlink $L/counter-desktop"
start_packaged "$OUT/R-042-run-symlink.log" "$L:$SYSBIN"
WID=$(x_wait_name Counter 120) || fail "the symlinked script opened no window named Counter" "$RUN_LOG"
[ -n "$WID" ] || fail "the symlinked script opened no window named Counter" "$RUN_LOG"
wait_for_log "CONNECTED TO Phoenix.LiveView.Socket" 60 ||
  fail "the symlinked script's socket did not connect" "$RUN_LOG"
echo "R-042: the symlinked script opened its window"
stop_run 15

for log in "$OUT/R-042-run-moved.log" "$OUT/R-042-run-symlink.log"; do
  if grep -E 'lvn_desktop_token=[A-Za-z0-9_-]{16,}' "$log" >/dev/null; then
    fail "$log holds the launch token"
  fi
done

echo "R-042: linux package checks passed; output in ci/output/"
ls -l "$OUT"
