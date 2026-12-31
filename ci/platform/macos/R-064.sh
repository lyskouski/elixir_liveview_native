#!/usr/bin/env bash
# R-064 (docs/adr/R-064.md, D10): desktop hotkeys in native menus, on macOS.
#
# `mix test --only wx`: on a macOS host the target is :macos, so Mod+O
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

mix deps.get

echo "R-064: wx tests"
set +e
mix test --only wx --trace 2>&1 | tee "$OUT/R-064-macos-wx.log"
status=${PIPESTATUS[0]}
set -e
[ "$status" -eq 0 ] || { echo "R-064: mix test --only wx exited $status" >&2; exit 1; }
check "$OUT/R-064-macos-wx.log" 10 "R-064 W1" "R-064 W2" "R-064 W3"

echo "R-064: macos checks passed; output in $OUT/"
ls -l "$OUT"
