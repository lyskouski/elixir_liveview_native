#!/usr/bin/env bash
# R-064 (docs/adr/R-064.md, D10): desktop hotkeys in native menus, on macOS.
#
# `mix test --only wx` on the native menu tests
# (test/live_view_native/ui/desktop/services/wx_backend_test.exs, 10 tests):
# on a macOS host the target is :macos, so Mod+O
# resolves to Meta+O and the real wx menu item gets "\tCtrl+O" (wx's name
# for Command); wx accepts every accelerator the framework draws, including
# RawCtrl for the Control key (R-064 W1-W3).
#
# A synthetic key press is not checked here: on macOS it needs an
# Accessibility (TCC) permission that a clean CI machine does not grant, so
# the real Cmd+O press stays a check for a person (see the PR description).
#
# Runs on a clean macOS machine. It installs Elixir with Homebrew when mix
# is missing, uses no secrets, and writes logs to ci/output/. It exits
# non-zero when a check fails, when a targeted test was skipped, or when no
# targeted test ran.
set -euo pipefail

cd "$(dirname "$0")/../../.."
OUT="ci/output"
mkdir -p "$OUT"
export MIX_ENV=test

have() { command -v "$1" >/dev/null 2>&1; }

if ! have mix; then
  echo "R-064: installing Erlang and Elixir"
  brew install elixir
fi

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

mix deps.get

# The gate: the R-064 wx tests of the native menu (docs/adr/R-064.md, D10).
# The R-039 window tests in test/live_view_native/ui/window/wx_backend_test.exs
# are not part of R-064 and are run below for information only.
SERVICES_WX="test/live_view_native/ui/desktop/services/wx_backend_test.exs"
WINDOW_WX="test/live_view_native/ui/window/wx_backend_test.exs"

echo "R-064: wx tests of the native menu"
set +e
mix test --only wx --trace "$SERVICES_WX" 2>&1 | tee "$OUT/R-064-macos-wx.log"
status=${PIPESTATUS[0]}
set -e
if [ "$status" -ne 0 ]; then
  show_failures "$OUT/R-064-macos-wx.log"
  echo "R-064: mix test --only wx exited $status" >&2
  exit 1
fi
check "$OUT/R-064-macos-wx.log" 10 "R-064 W1" "R-064 W2" "R-064 W3"

# Information only, never the exit status: the R-039 window tests on macOS
# (title, size, style, focus of the WKWebView). No macOS script claims them
# yet; their result is logged for the person who owns R-039 on macOS.
echo "R-064: (information only) R-039 window wx tests on macOS"
set +e
mix test --only wx --trace "$WINDOW_WX" >"$OUT/R-064-macos-window-wx.log" 2>&1
window_status=$?
set -e
grep -E '[0-9]+ tests?, [0-9]+ failures?' "$OUT/R-064-macos-window-wx.log" | tail -n 1 || true
if [ "$window_status" -ne 0 ]; then
  echo "R-064: (information only) the R-039 window tests exited $window_status on macOS;" \
    "this does not affect R-064. Details:"
  grep -A 25 -E '^ +[0-9]+\) (test|doctest)' "$OUT/R-064-macos-window-wx.log" || true
fi

echo "R-064: macos checks passed; output in $OUT/"
ls -l "$OUT"
