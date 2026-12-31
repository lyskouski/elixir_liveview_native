#!/usr/bin/env bash
# R-064 (docs/adr/R-064.md, D10): desktop hotkeys in native menus, on Windows.
#
# 1. `mix test --only wx`: the real wx menu gets "\tCtrl+O" for Mod+O and wx
#    accepts every accelerator the framework draws (R-064 W1-W3).
# 2. `mix test --only platform_e2e`: a real window titled "R-064 hotkeys"
#    with a native menu; PowerShell (WScript.Shell.SendKeys) presses Ctrl+O
#    in it; the test asserts the handler ran exactly once and the page reads
#    "Calls: 1".
#
# Runs in Git Bash on a clean Windows machine. It installs Elixir with
# Chocolatey when mix is missing, uses no secrets, and writes logs and
# screenshots to ci/output/. It exits non-zero when a check fails, when a
# targeted test was skipped, or when no targeted test ran.
set -euo pipefail

cd "$(dirname "$0")/../../.."
OUT="ci/output"
mkdir -p "$OUT"
export LVN_E2E_OUTPUT="$PWD/$OUT"
export MIX_ENV=test

have() { command -v "$1" >/dev/null 2>&1; }

if ! have mix; then
  echo "R-064: installing Erlang and Elixir"
  choco install -y --no-progress elixir
  export PATH="/c/ProgramData/chocolatey/lib/Elixir/tools/bin:/c/ProgramData/chocolatey/lib/Elixir/bin:$PATH"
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

echo "R-064: wx tests"
set +e
mix test --only wx --trace 2>&1 | tee "$OUT/R-064-windows-wx.log"
status=${PIPESTATUS[0]}
set -e
[ "$status" -eq 0 ] || {
  show_failures "$OUT/R-064-windows-wx.log"
  echo "R-064: mix test --only wx exited $status" >&2
  exit 1
}
check "$OUT/R-064-windows-wx.log" 10 "R-064 W1" "R-064 W2" "R-064 W3"

echo "R-064: end-to-end key press"
# Brings the window titled "R-064 hotkeys" to the front and sends Ctrl+O.
cat >"$OUT/R-064-sendkeys.ps1" <<'PS1'
$ErrorActionPreference = 'Stop'
$shell = New-Object -ComObject WScript.Shell
$deadline = (Get-Date).AddSeconds(20)
while (-not $shell.AppActivate('R-064 hotkeys')) {
  if ((Get-Date) -gt $deadline) { Write-Error 'no window titled R-064 hotkeys'; exit 1 }
  Start-Sleep -Milliseconds 200
}
Start-Sleep -Milliseconds 500
$shell.SendKeys('^o')
Write-Output 'R-064 sendkeys: pressed Ctrl+O'
PS1
ps1="$(cygpath -w "$PWD/$OUT/R-064-sendkeys.ps1" 2>/dev/null || echo "$PWD/$OUT/R-064-sendkeys.ps1")"
# Unquoted: quotes would be escaped on their way through System.cmd to cmd /c,
# and the runner's checkout path (D:\a\<repo>\<repo>) has no spaces.
case "$ps1" in
  *" "*) echo "R-064: the checkout path must not contain spaces: $ps1" >&2; exit 1 ;;
esac
export LVN_E2E_SEND_KEYS="powershell -NoProfile -ExecutionPolicy Bypass -File $ps1"
echo "R-064: key command: $LVN_E2E_SEND_KEYS"

set +e
mix test --only platform_e2e --trace 2>&1 | tee "$OUT/R-064-windows-e2e.log"
status=${PIPESTATUS[0]}
set -e
[ "$status" -eq 0 ] || {
  show_failures "$OUT/R-064-windows-e2e.log"
  echo "R-064: mix test --only platform_e2e exited $status" >&2
  exit 1
}
check "$OUT/R-064-windows-e2e.log" 1 "runs the Open handler exactly once"

echo "R-064: windows checks passed; output in $OUT/"
ls -l "$OUT"
