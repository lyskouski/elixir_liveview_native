#!/usr/bin/env bash
# R-064 (docs/adr/R-064.md, D10): desktop hotkeys in native menus, on Linux.
#
# 1. `mix test --only wx`: the real wx menu gets "\tCtrl+O" for Mod+O and wx
#    accepts every accelerator the framework draws (R-064 W1-W3).
# 2. `mix test --only platform_e2e`: a real window titled "R-064 hotkeys"
#    with a native menu; xdotool presses Ctrl+O in it; the test asserts the
#    handler ran exactly once and the page reads "Calls: 1".
#
# Runs on a clean Ubuntu machine with Erlang/OTP (with :wx) and Elixir. It
# installs xdotool, xvfb, dbus and erlang-wx when missing, runs the tests in
# a D-Bus session (GTK needs one to start quickly), uses no secrets, and writes logs
# and screenshots to ci/output/. It exits non-zero when a check fails, when
# a targeted test was skipped, or when no targeted test ran.
set -euo pipefail

cd "$(dirname "$0")/../../.."
OUT="ci/output"
mkdir -p "$OUT"
export LVN_E2E_OUTPUT="$PWD/$OUT"
export MIX_ENV=test

have() { command -v "$1" >/dev/null 2>&1; }

wx_in_otp() {
  erl -noshell -eval \
    'halt(case code:which(wxWebView) of non_existing -> 1; _ -> 0 end).' >/dev/null 2>&1
}

install_missing() {
  local missing=()
  have xdotool || missing+=(xdotool)
  # GTK connects to the accessibility bus over the D-Bus session bus. With no
  # session bus (a fresh CI runner) it can stall long enough for the 5 s wx
  # probe of LiveViewNative.UI.Window.available?/0 to give up, and every wx
  # test is then skipped. dbus-run-session gives the tests a session bus.
  have dbus-run-session || missing+=(dbus)
  wx_in_otp || missing+=(erlang-wx)
  if [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; then
    have xvfb-run || missing+=(xvfb)
  fi
  if [ "${#missing[@]}" -gt 0 ]; then
    echo "R-064: installing ${missing[*]}"
    # -n: never prompt. A machine without passwordless sudo falls back to
    # R-064-sendkeys.py for the key press (python3 and libXtst only).
    if ! { sudo -n apt-get update -q && sudo -n apt-get install -y -q "${missing[@]}"; }; then
      echo "R-064: could not install ${missing[*]}"
    fi
  fi
  if ! have xvfb-run && [ -z "${DISPLAY:-}" ] && [ -z "${WAYLAND_DISPLAY:-}" ]; then
    echo "R-064: no display and no xvfb-run" >&2
    exit 1
  fi
}

# The command the e2e test runs to press Ctrl+O in the "R-064 hotkeys" window.
send_keys_command() {
  if have xdotool; then
    echo "xdotool search --sync --onlyvisible --name 'R-064 hotkeys' windowfocus && sleep 0.5 && xdotool key --clearmodifiers ctrl+o"
  elif have python3; then
    echo "python3 -I '$PWD/ci/platform/linux/R-064-sendkeys.py' 'R-064 hotkeys'"
  else
    echo "R-064: neither xdotool nor python3 is available to press a key" >&2
    exit 1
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

# Starts wx once without the 5 s limit of Window.available?/0, so that
# first-start work (font cache, GTK modules) is done before the tests, and
# logs what the tests will see. Never fails by itself: the test counts do.
wx_probe() {
  with_display timeout 120 mix run --no-start -e '
    t = System.monotonic_time(:millisecond)
    wx = Code.ensure_loaded?(:wx)
    web = Code.ensure_loaded?(:wxWebView)
    ok = wx and web and LiveViewNative.UI.Window.WxBackend.webview_available?()
    ms = System.monotonic_time(:millisecond) - t
    IO.puts("R-064: wx probe: wx=#{wx} wxWebView=#{web} webview_backend=#{ok} in #{ms} ms")
  ' 2>&1 | tee "$OUT/R-064-linux-wx-probe.log" || true
}

# check LOG MIN_RAN TEST_NAME...: the summary has no failure and no skipped
# test, at least MIN_RAN tests ran (total minus excluded), and every named
# test appears in the --trace output.
check() {
  local log="$1" min="$2"
  shift 2
  local summary doctests tests failures excluded skipped ran
  summary=$(grep -E '[0-9]+ tests?, [0-9]+ failures?' "$log" | tail -n 1 || true)
  if [ -z "$summary" ]; then
    echo "R-064: no ExUnit summary in $log" >&2
    return 1
  fi
  # "N doctests" is counted apart from "M tests", and excluded covers both.
  doctests=$(grep -oE '[0-9]+ doctests?' <<<"$summary" | grep -oE '[0-9]+' || echo 0)
  tests=$(grep -oE '(^|[^a-z])[0-9]+ tests?' <<<"$summary" | grep -oE '[0-9]+')
  tests=$((tests + doctests))
  failures=$(grep -oE '[0-9]+ failures?' <<<"$summary" | grep -oE '[0-9]+')
  excluded=$(grep -oE '[0-9]+ excluded' <<<"$summary" | grep -oE '[0-9]+' || echo 0)
  skipped=$(grep -oE '[0-9]+ skipped' <<<"$summary" | grep -oE '[0-9]+' || echo 0)
  ran=$((tests - excluded - skipped))
  echo "R-064: $log: $summary (ran $ran)"
  if [ "$failures" -ne 0 ] || [ "$skipped" -ne 0 ] || [ "$ran" -lt "$min" ]; then
    echo "R-064: FAILED: failures=$failures skipped=$skipped ran=$ran (need >= $min)" >&2
    # The reason test/test_helper.exs gives for skipping the wx tests.
    grep -E '^Excluding :wx tests' "$log" >&2 || true
    grep -E '\(skipped\)' "$log" | head -n 5 >&2 || true
    return 1
  fi
  local name
  for name in "$@"; do
    if ! grep -F -- "$name" "$log" >/dev/null; then
      echo "R-064: FAILED: the test \"$name\" did not run" >&2
      return 1
    fi
  done
}

# show_failures LOG: repeats each ExUnit failure block at the end of the
# output, so a CI log cut to its last lines still names the failing test.
show_failures() {
  echo "R-064: failures in $1:" >&2
  grep -n -A 25 -E '^ +[0-9]+\) (test|doctest)' "$1" >&2 || echo "  (no failure block found)" >&2
}

install_missing
mix deps.get

wx_probe

echo "R-064: wx tests"
set +e
with_display mix test --only wx --trace 2>&1 | tee "$OUT/R-064-linux-wx.log"
status=${PIPESTATUS[0]}
set -e
[ "$status" -eq 0 ] || {
  show_failures "$OUT/R-064-linux-wx.log"
  echo "R-064: mix test --only wx exited $status" >&2
  exit 1
}
check "$OUT/R-064-linux-wx.log" 10 "R-064 W1" "R-064 W2" "R-064 W3"

echo "R-064: end-to-end key press"
LVN_E2E_SEND_KEYS="$(send_keys_command)"
export LVN_E2E_SEND_KEYS
echo "R-064: key command: $LVN_E2E_SEND_KEYS"
set +e
with_display mix test --only platform_e2e --trace 2>&1 | tee "$OUT/R-064-linux-e2e.log"
status=${PIPESTATUS[0]}
set -e
[ "$status" -eq 0 ] || {
  show_failures "$OUT/R-064-linux-e2e.log"
  echo "R-064: mix test --only platform_e2e exited $status" >&2
  exit 1
}
check "$OUT/R-064-linux-e2e.log" 1 "runs the Open handler exactly once"

echo "R-064: linux checks passed; output in $OUT/"
ls -l "$OUT"
