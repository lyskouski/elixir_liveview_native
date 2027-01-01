#!/usr/bin/env bash
# R-043 (docs/adr/R-043.md, D11): `mix ui.package windows` on a real Windows
# machine. The unchanged examples/counter becomes a zip, which is unpacked
# outside the repository and started with no Erlang, Elixir or Mix on PATH.
#
# time limit: 40 minutes
#
# Steps (each gate prints "R-043: PASS <name>", "R-043: FAIL <name>" or, for
# the keyboard step only, "R-043: NOT PROVED <name>"):
#   1. root unit tests of R-043 (no failure, no skip, at least 109 run);
#   2. `mix test --only ui_task:windows` in examples/counter (1 test);
#   3. `MIX_ENV=prod mix ui.package windows`: exit 0 and the zip path as the
#      last line;
#   4. the zip listing;
#   5. unpack into a new temporary folder, the icon is byte-identical;
#   6. sys.config read with the bundled erl.exe, no runtime.exs;
#   7-9. R-043-run.ps1: minimal environment, start, the "Counter" window,
#      the log, WebView2 (msedgewebview2.exe, no wxWebViewIE, the data
#      folder), the screenshot, UI Automation, the frame style, the keyboard
#      without a pointer, WM_CLOSE, nothing written into the package, and the
#      start after a move;
#  10. no per-launch token in any log, and a summary.
#
# Runs in Git Bash on a clean Windows machine. It installs Elixir (and with
# it Erlang/OTP) with Chocolatey when mix is missing, uses no secrets, and
# writes logs, listings and the screenshot to ci/output/ with the prefix
# R-043-. It exits non-zero when a check fails, when a targeted test was
# skipped or excluded where it must run, or when fewer tests ran than
# expected. The keyboard step is the only one that may end as NOT PROVED, and
# only when the runner never lets the window into the foreground; it is then
# never counted as passed (docs/platform_support.md).
set -euo pipefail

cd "$(dirname "$0")/../../.."
ROOT="$PWD"
OUT="ci/output"
mkdir -p "$OUT"
APP="examples/counter"
TOP="counter-0.1.0"
ZIP_REL="_build/prod/ui/windows/$TOP-windows-x86_64.zip"

have() { command -v "$1" >/dev/null 2>&1; }

if ! have mix; then
  echo "R-043: installing Erlang and Elixir"
  choco install -y --no-progress elixir
  export PATH="/c/ProgramData/chocolatey/lib/Elixir/tools/bin:/c/ProgramData/chocolatey/lib/Elixir/bin:$PATH"
fi

winpath() { cygpath -w "$1" 2>/dev/null || echo "$1"; }
mixpath() { cygpath -m "$1" 2>/dev/null || echo "$1"; }

PASSED=()
NOT_PROVED=()
TMPS=()

pass() {
  echo "R-043: PASS $1"
  PASSED+=("$1")
}

cleanup() {
  # Every erl.exe started from an unpacked package (the temporary folders are
  # named r043.*), also after a failure.
  powershell -NoProfile -Command \
    "Get-Process erl -ErrorAction SilentlyContinue | Where-Object { \$_.Path -like '*\\r043.*' } | Stop-Process -Force -ErrorAction SilentlyContinue" \
    >/dev/null 2>&1 || true
  local dir
  for dir in "${TMPS[@]}"; do rm -rf "$dir" 2>/dev/null || true; done
}
trap cleanup EXIT

# newtmp VAR: a new temporary folder outside the repository, removed on exit.
newtmp() {
  local dir
  dir=$(mktemp -d "${TMPDIR:-/tmp}/r043.XXXXXX")
  TMPS+=("$dir")
  printf -v "$1" '%s' "$dir"
}

# fail NAME [LOG]: prints FAIL, the end of LOG, then exits 1.
fail() {
  echo "R-043: FAIL $1" >&2
  if [ -n "${2:-}" ] && [ -f "$2" ]; then
    echo "R-043: last 50 lines of $2:" >&2
    tail -n 50 "$2" >&2
  fi
  exit 1
}

# check LOG MIN_RAN TEST_NAME...: the summary has no failure, no skipped and
# no excluded test, at least MIN_RAN tests ran (total minus excluded and
# skipped), and every named test appears in the --trace output and was not
# skipped or excluded. With ALLOW_EXCLUDED=1 (a run with --only or
# --exclude) excluded tests do not fail the check but do not count as run.
check() {
  local log="$1" min="$2"
  shift 2
  local summary doctests tests failures excluded skipped ran
  summary=$(tr -d '\r' <"$log" | grep -E '[0-9]+ tests?, [0-9]+ failures?' | tail -n 1 || true)
  if [ -z "$summary" ]; then
    echo "R-043: no ExUnit summary in $log" >&2
    return 1
  fi
  doctests=$(grep -oE '[0-9]+ doctests?' <<<"$summary" | grep -oE '[0-9]+' || echo 0)
  tests=$(grep -oE '(^|[^a-z])[0-9]+ tests?' <<<"$summary" | grep -oE '[0-9]+')
  tests=$((tests + doctests))
  failures=$(grep -oE '[0-9]+ failures?' <<<"$summary" | grep -oE '[0-9]+')
  excluded=$(grep -oE '[0-9]+ excluded' <<<"$summary" | grep -oE '[0-9]+' || echo 0)
  skipped=$(grep -oE '[0-9]+ skipped' <<<"$summary" | grep -oE '[0-9]+' || echo 0)
  ran=$((tests - excluded - skipped))
  echo "R-043: $log: $summary (ran $ran)"
  local excluded_bad="$excluded"
  [ "${ALLOW_EXCLUDED:-0}" = 1 ] && excluded_bad=0
  if [ "$failures" -ne 0 ] || [ "$skipped" -ne 0 ] || [ "$excluded_bad" -ne 0 ] || [ "$ran" -lt "$min" ]; then
    echo "R-043: failures=$failures skipped=$skipped excluded=$excluded ran=$ran (need >= $min)" >&2
    grep -E '\(skipped\)|\(excluded\)' "$log" | head -n 5 >&2 || true
    return 1
  fi
  local name
  for name in "$@"; do
    if ! grep -F -- "$name" "$log" | grep -vE '\((excluded|skipped)\)' >/dev/null; then
      echo "R-043: the test \"$name\" did not run" >&2
      return 1
    fi
  done
}

# show_failures LOG: repeats each ExUnit failure block at the end.
show_failures() {
  echo "R-043: failures in $1:" >&2
  grep -n -A 25 -E '^ +[0-9]+\) (test|doctest)' "$1" >&2 || echo "  (no failure block found)" >&2
}

# -- 1. root unit tests -----------------------------------------------------------

export MIX_ENV=test
mix deps.get
echo "R-043: root unit tests"
# The :wx window tests are excluded: they run in ci/platform/windows/R-064.sh.
# The pure WebView2 choice is the module WxBackendChoiceTest, which has no
# :wx tag. package/linux_test.exs is not run, because it checks Unix modes.
UNIT_FILES=(
  test/live_view_native/ui/build_test.exs
  test/mix/tasks/ui_tasks_test.exs
  test/live_view_native/ui/desktop_launcher_test.exs
  test/live_view_native/ui/package/windows_test.exs
  test/live_view_native/ui/window/wx_backend_test.exs
  test/live_view_native/ui/action/system_shortcuts_test.exs
)
set +e
mix test "${UNIT_FILES[@]}" --exclude wx --trace 2>&1 | tee "$OUT/R-043-unit.log"
status=${PIPESTATUS[0]}
set -e
[ "$status" -eq 0 ] || {
  show_failures "$OUT/R-043-unit.log"
  fail "unit tests (mix test exited $status)"
}
# 4 doctests and 115 tests, of which the 10 :wx window tests are excluded,
# when this script was written: 109 must run.
ALLOW_EXCLUDED=1 check "$OUT/R-043-unit.log" 109 \
  "R-043 mode: :package returns exactly the eight Windows steps in order" \
  "R-043 mode: :run returns the Linux desktop run steps with :windows in place of :linux" \
  "no error message names R-042 or R-043 any more, and macOS still names R-044" \
  "R-043 windows on a Linux host raises exactly one line naming the task" \
  "R-043 windows outside MIX_ENV=prod raises exactly one line and writes nothing" \
  "R-043 mix help ui.package describes mix ui.package windows" \
  "R-043 uses only CRLF line endings and ends with one" \
  "R-043 ends with the Launcher.run eval call followed by exit /b" \
  "R-043 raises ArgumentError for a bad app name or an id with cmd characters" \
  "R-043 maps the Windows inputs to x86_64 or aarch64" \
  "R-043 writes every entry under top/ and extracts to the same contents" \
  "R-043 paths with backslashes, as Windows gives them, are searched literally" \
  "R-043 :windows returns wxWebViewEdge when WebView2 is available" \
  "R-043 :windows never returns or asks for wxWebViewIE" \
  "R-043 :linux keeps the order of R-039: the wx default, then WebKit, Edge, IE" \
  "R-043 a missing WebView2 Runtime prints one line naming it and halts with 1" \
  "the launcher and the modules it runs call no Mix module" \
  "R-043 Alt+ArrowUp and Alt+ArrowDown, the counter's hotkeys, are free on :windows (2.1.4)" ||
  fail "unit tests" "$OUT/R-043-unit.log"
pass "unit tests"

# -- 2. the end-to-end test of examples/counter -----------------------------------

cd "$APP"
mix deps.get
echo "R-043: examples/counter: mix test --only ui_task:windows"
set +e
mix test --only ui_task:windows --trace 2>&1 | tee "$ROOT/$OUT/R-043-ui-task.log"
status=${PIPESTATUS[0]}
set -e
cd "$ROOT"
[ "$status" -eq 0 ] || {
  show_failures "$OUT/R-043-ui-task.log"
  fail "ui_task:windows (mix test exited $status)"
}
# --only excludes every other test of the suite.
ALLOW_EXCLUDED=1 check "$OUT/R-043-ui-task.log" 1 \
  "MIX_ENV=prod mix ui.package windows writes the zip" ||
  fail "ui_task:windows" "$OUT/R-043-ui-task.log"
pass "ui_task:windows"

# -- 3. the package ---------------------------------------------------------------

echo "R-043: MIX_ENV=prod mix ui.package windows"
cd "$APP"
set +e
MIX_ENV=prod mix ui.package windows >"$ROOT/$OUT/R-043-package.log" 2>&1
status=$?
set -e
cd "$ROOT"
[ "$status" -eq 0 ] || fail "build (mix ui.package windows exited $status)" "$OUT/R-043-package.log"
LAST=$(tr -d '\r' <"$OUT/R-043-package.log" | grep -v '^[[:space:]]*$' | tail -n 1)
[ "$LAST" = "$ZIP_REL" ] || fail "build (last line \"$LAST\", expected \"$ZIP_REL\")" "$OUT/R-043-package.log"
ZIP="$ROOT/$APP/$ZIP_REL"
[ -f "$ZIP" ] || fail "build (no file $ZIP)"
pass "build"

# -- 4. the listing ---------------------------------------------------------------

powershell -NoProfile -Command \
  "Add-Type -AssemblyName System.IO.Compression.FileSystem; \$z = [System.IO.Compression.ZipFile]::OpenRead('$(winpath "$ZIP")'); try { \$z.Entries | ForEach-Object { \$_.FullName } } finally { \$z.Dispose() }" |
  tr -d '\r' >"$OUT/R-043-zip-listing.txt"
LISTING="$OUT/R-043-zip-listing.txt"
[ -s "$LISTING" ] || fail "listing (empty)"
if grep -v "^$TOP/" "$LISTING" | grep -q .; then
  grep -v "^$TOP/" "$LISTING" | head -n 5 >&2
  fail "listing (entries outside $TOP/)"
fi
for entry in "bin/counter.bat" "bin/counter-desktop.cmd" "share/icons/dev.livien.counter.svg"; do
  grep -qxF "$TOP/$entry" "$LISTING" || fail "listing (no $TOP/$entry)"
done
[ "$(grep -cE "^$TOP/erts-[^/]+/bin/erl\.exe$" "$LISTING")" -eq 1 ] || fail "listing (not exactly one erts-*/bin/erl.exe)"
grep -qE "^$TOP/lib/wx-[^/]+/priv/wxe_driver\.dll$" "$LISTING" || fail "listing (no lib/wx-*/priv/wxe_driver.dll)"
grep -qiE "/webview2loader\.dll$" "$LISTING" || fail "listing (no WebView2Loader.dll)"
grep -iE "/webview2loader\.dll$" "$LISTING"
pass "listing"

# -- 5. unpack --------------------------------------------------------------------

newtmp U
powershell -NoProfile -Command \
  "Add-Type -AssemblyName System.IO.Compression.FileSystem; [System.IO.Compression.ZipFile]::ExtractToDirectory('$(winpath "$ZIP")', '$(winpath "$U")')"
PKG="$U/$TOP"
[ -f "$PKG/bin/counter-desktop.cmd" ] || fail "unpack (no bin/counter-desktop.cmd under $PKG)"
case "$(winpath "$PKG")" in
  "$(winpath "$ROOT")"*) fail "unpack (the folder is inside the repository)" ;;
esac
cmp "$PKG/share/icons/dev.livien.counter.svg" "$APP/assets/icon.svg" ||
  fail "unpack (the icon differs from examples/counter/assets/icon.svg)"
pass "unpack and icon"

# -- 6. sys.config ----------------------------------------------------------------

ERL=$(ls "$PKG"/erts-*/bin/erl.exe | head -n 1)
SYS=$(mixpath "$PKG/releases/0.1.0/sys.config")
# No double quotes in the code: the path is an atom and "Counter" is bytes,
# so nothing depends on how Git Bash quotes the argument for erl.exe.
CODE="{ok,[C]}=file:consult('$SYS'), L=proplists:get_value(live_view_native,C,[]), T=proplists:get_value(target,L), P=proplists:get_value(project,L,[]), N=proplists:get_value(name,P), E=proplists:get_value(elixir,C,[]), R=lists:keymember(config_provider_init,1,E), io:format('target=~p name=~p config_provider_init=~p~n',[T,N,R]), case {T,N,R} of {windows,<<67,111,117,110,116,101,114>>,false} -> halt(0); _ -> halt(1) end."
set +e
# The same boot as bin\counter.bat eval: the release's start_clean with
# RELEASE_LIB, so nothing depends on an erl.ini or a root bin\start.boot.
MSYS_NO_PATHCONV=1 "$ERL" -noshell \
  -boot "$(mixpath "$PKG/releases/0.1.0/start_clean")" \
  -boot_var RELEASE_LIB "$(mixpath "$PKG/lib")" \
  -eval "$CODE" >"$OUT/R-043-sys-config.log" 2>&1
status=$?
set -e
cat "$OUT/R-043-sys-config.log"
[ "$status" -eq 0 ] || fail "sys.config (the bundled erl.exe exited $status)" "$OUT/R-043-sys-config.log"
[ ! -e "$PKG/releases/0.1.0/runtime.exs" ] || fail "sys.config (releases/0.1.0/runtime.exs exists)"
pass "sys.config"

# -- 7 to 9. start, window, WebView2, UI Automation, keyboard, close, move ----------

newtmp U2
cat >"$OUT/R-043-run.ps1" <<'PS1'
# R-043 steps 7 to 9 (docs/adr/R-043.md, D11). Prints one line per gate:
# "R-043: PASS <name>", "R-043: FAIL <name>" or "R-043: NOT PROVED <name>".
# Exits 1 at the first FAIL.
param([string]$Pkg, [string]$Out, [string]$MoveTo)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Threading;
using System.Runtime.InteropServices;
public static class R043 {
  public delegate bool EnumProc(IntPtr hwnd, IntPtr lparam);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr lparam);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd, StringBuilder text, int max);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr hwnd);
  [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr hwnd);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr hwnd, int cmd);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, out uint pid);
  [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] static extern bool AttachThreadInput(uint from, uint to, bool attach);
  [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] static extern uint MapVirtualKey(uint code, uint type);
  [DllImport("user32.dll", SetLastError = true)] public static extern bool SystemParametersInfo(uint action, uint param, IntPtr pv, uint winIni);
  [DllImport("user32.dll", SetLastError = true)] static extern bool SystemParametersInfo(uint action, uint param, ref int pv, uint winIni);
  // SPI_GETSCREENREADER / SPI_SETSCREENREADER: the flag that Narrator, NVDA
  // and JAWS set while they run. Chromium (and so WebView2) builds its
  // accessibility tree for UI Automation when an assistive technology is on.
  public static bool ScreenReader() { int on = 0; SystemParametersInfo(0x0046, 0, ref on, 0); return on != 0; }
  public static void SetScreenReader(bool on) { SystemParametersInfo(0x0047, on ? 1u : 0u, IntPtr.Zero, 2); }
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr hwnd, int index);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hwnd, uint msg, IntPtr w, IntPtr l);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out RECT rect);
  const uint KEYUP = 2, EXTENDED = 1;

  public static string Title(IntPtr hwnd) {
    var text = new StringBuilder(256);
    GetWindowText(hwnd, text, 256);
    return text.ToString();
  }
  public static uint Pid(IntPtr hwnd) { uint pid; GetWindowThreadProcessId(hwnd, out pid); return pid; }
  // The visible top-level window titled exactly `title` of process `pid`.
  public static IntPtr Find(string title, uint pid) {
    IntPtr found = IntPtr.Zero;
    EnumWindows((hwnd, l) => {
      if (IsWindowVisible(hwnd) && Title(hwnd) == title && Pid(hwnd) == pid) { found = hwnd; return false; }
      return true;
    }, IntPtr.Zero);
    return found;
  }
  static void Key(byte vk, uint flags) { keybd_event(vk, (byte)MapVirtualKey(vk, 0), flags, UIntPtr.Zero); }
  // A key event from this process lifts the foreground lock; Shift opens no menu.
  public static void Shift() { Key(0x10, 0); Key(0x10, KEYUP); }
  // What a user's launch from a window in front gives the new window: the
  // foreground. No click and no key reach the window.
  public static void Front(IntPtr hwnd) {
    ShowWindow(hwnd, 9);
    uint me = GetCurrentThreadId();
    uint dummy;
    uint front = GetWindowThreadProcessId(GetForegroundWindow(), out dummy);
    uint target = GetWindowThreadProcessId(hwnd, out dummy);
    if (front != 0 && front != me) AttachThreadInput(me, front, true);
    if (target != me) AttachThreadInput(me, target, true);
    BringWindowToTop(hwnd);
    SetForegroundWindow(hwnd);
    if (target != me) AttachThreadInput(me, target, false);
    if (front != 0 && front != me) AttachThreadInput(me, front, false);
  }
  // Alt+Up (up = true) or Alt+Down; the arrows are extended keys.
  public static void AltArrow(bool up) {
    byte arrow = (byte)(up ? 0x26 : 0x28);
    Key(0x12, 0);
    Key(arrow, EXTENDED);
    Thread.Sleep(50);
    Key(arrow, EXTENDED | KEYUP);
    Key(0x12, KEYUP);
  }
}
'@

$UIA = [System.Windows.Automation.AutomationElement]
$CT = [System.Windows.Automation.ControlType]
$Scope = [System.Windows.Automation.TreeScope]
$script:Started = @()
$Minus = [string][char]0x2212
$DataFolder = Join-Path $env:LOCALAPPDATA 'dev.livien.counter\WebView2'

function Pass($name) { Write-Output "R-043: PASS $name" }
function Fail($name, $log) {
  Write-Output "R-043: FAIL $name"
  if ($log -and (Test-Path $log)) {
    Write-Output "R-043: last 50 lines of ${log}:"
    ReadLog $log | Select-Object -Last 50 | ForEach-Object { Write-Output $_ }
  }
  StopAll
  exit 1
}

# The log is still open in cmd.exe, so it is read with sharing.
function ReadLog($path) {
  if (-not (Test-Path $path)) { return @() }
  $fs = [System.IO.File]::Open($path, 'Open', 'Read', 'ReadWrite')
  try { $sr = New-Object System.IO.StreamReader($fs); return ($sr.ReadToEnd() -split "`r?`n") } finally { $fs.Dispose() }
}
function LogCount($path, $text) { @(ReadLog $path | Where-Object { $_.Contains($text) }).Count }
function WaitLog($path, $text, $seconds, $atLeast = 1) {
  $deadline = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $deadline) {
    if ((LogCount $path $text) -ge $atLeast) { return $true }
    Start-Sleep -Milliseconds 250
  }
  return $false
}

# The environment of a user without Erlang, Elixir or Mix (D11, step 7).
function MinimalEnv($psi) {
  $drop = @($psi.EnvironmentVariables.Keys | Where-Object {
    $_ -match '^(ERL|ELIXIR|MIX|RELEASE_|HEX_)' -or $_ -in @('SECRET_KEY_BASE', 'LIVE_VIEW_SIGNING_SALT', 'WEBVIEW2_USER_DATA_FOLDER')
  })
  foreach ($k in $drop) { $psi.EnvironmentVariables.Remove($k) }
  $sr = $env:SystemRoot
  $psi.EnvironmentVariables['PATH'] = "$sr\System32;$sr;$sr\System32\WindowsPowerShell\v1.0"
  $psi.EnvironmentVariables['LVN_LOG_LEVEL'] = 'debug'
  # The runner has no screen reader, so Chromium would build no UI Automation
  # tree for the page (the first CI run found only the frame: no inc, dec or
  # count). A running screen reader switches that tree on; the flag does the
  # same deterministically. It changes nothing in the package and nothing in
  # the page; the gate still checks WebView2's own role, name and
  # AcceleratorKey mapping (docs/platform_support.md).
  $psi.EnvironmentVariables['WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS'] = '--force-renderer-accessibility'
}

function RunCmd($arguments) {
  $psi = New-Object System.Diagnostics.ProcessStartInfo
  $psi.FileName = "$env:SystemRoot\System32\cmd.exe"
  $psi.Arguments = $arguments
  $psi.UseShellExecute = $false
  $psi.CreateNoWindow = $true
  $psi.WorkingDirectory = $env:TEMP
  MinimalEnv $psi
  return $psi
}

function Children($parentId) {
  @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$parentId")
}
function Descendants($rootId) {
  $all = @(); $queue = @($rootId)
  while ($queue.Count -gt 0) {
    $next = @()
    foreach ($id in $queue) { foreach ($c in (Children $id)) { $all += $c; $next += $c.ProcessId } }
    $queue = $next
  }
  return $all
}
function FindErl($cmdPid, $seconds) {
  $deadline = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $deadline) {
    $erl = Descendants $cmdPid | Where-Object { $_.Name -eq 'erl.exe' } | Select-Object -First 1
    if ($erl) { return $erl }
    Start-Sleep -Milliseconds 500
  }
  return $null
}
function StopAll {
  if ($null -ne $script:ReaderWas) { [R043]::SetScreenReader($script:ReaderWas); $script:ReaderWas = $null }
  foreach ($p in $script:Started) {
    foreach ($d in (Descendants $p.Id)) { Stop-Process -Id $d.ProcessId -Force -ErrorAction SilentlyContinue }
    Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue
  }
}

function Listing($dir) {
  $base = (Get-Item -LiteralPath $dir).FullName.TrimEnd('\')
  Get-ChildItem -LiteralPath $base -Recurse -Force | Sort-Object FullName | ForEach-Object {
    $rel = $_.FullName.Substring($base.Length)
    if ($_.PSIsContainer) { "D $rel" } else { "F $rel $($_.Length) $($_.LastWriteTimeUtc.Ticks)" }
  }
}

function Refused($port) {
  $client = New-Object System.Net.Sockets.TcpClient
  try { $client.Connect('127.0.0.1', $port); return $false } catch { return $true } finally { $client.Close() }
}

# Starts bin\counter-desktop.cmd of $dir with the minimal environment and
# its output in $log. Returns the cmd.exe process.
function StartApp($dir, $log) {
  $script = Join-Path $dir 'bin\counter-desktop.cmd'
  $psi = RunCmd ('/d /s /c ""' + $script + '" > "' + $log + '" 2>&1"')
  $p = [System.Diagnostics.Process]::Start($psi)
  $script:Started += $p
  return $p
}

function WaitWindow($erlPid, $seconds) {
  $deadline = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $deadline) {
    $h = [R043]::Find('Counter', [uint32]$erlPid)
    if ($h -ne [IntPtr]::Zero) { return $h }
    Start-Sleep -Milliseconds 500
  }
  return [IntPtr]::Zero
}

function ListenPort($erlPid) {
  $c = Get-NetTCPConnection -State Listen -OwningProcess $erlPid -ErrorAction SilentlyContinue |
    Where-Object { $_.LocalAddress -eq '127.0.0.1' } | Select-Object -First 1
  if ($c) { return [int]$c.LocalPort } else { return 0 }
}

function Uia($cond, $root, $seconds) {
  $deadline = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $deadline) {
    $e = $root.FindFirst($Scope::Descendants, $cond)
    if ($e) { return $e }
    Start-Sleep -Milliseconds 500
  }
  return $null
}
function ById($root, $id, $seconds) {
  Uia (New-Object System.Windows.Automation.PropertyCondition($UIA::AutomationIdProperty, $id)) $root $seconds
}
# The text of an element: its Name, else its TextPattern, else the names of
# the text elements inside it (a paragraph's name is not its content).
function TextOf($e) {
  $n = $e.Current.Name
  if ($n -and $n.Trim()) { return $n.Trim() }
  try {
    $tp = $e.GetCurrentPattern([System.Windows.Automation.TextPattern]::Pattern)
    $t = $tp.DocumentRange.GetText(-1)
    if ($t -and $t.Trim()) { return $t.Trim() }
  } catch {}
  $parts = foreach ($c in $e.FindAll($Scope::Descendants, [System.Windows.Automation.Condition]::TrueCondition)) {
    if ($c.Current.ControlType -eq $CT::Text -and $c.Current.Name) { $c.Current.Name }
  }
  return (($parts -join '').Trim())
}
function DumpUia($root, $path, $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker) {
  $lines = New-Object System.Collections.Generic.List[string]
  $stack = New-Object System.Collections.Stack
  $stack.Push(@($root, 0))
  while ($stack.Count -gt 0 -and $lines.Count -lt 3000) {
    $item = $stack.Pop(); $e = $item[0]; $depth = $item[1]
    try {
      $c = $e.Current
      $lines.Add(('  ' * $depth) + $c.ControlType.ProgrammaticName + ' id=' + $c.AutomationId + ' name=' + $c.Name + ' accel=' + $c.AcceleratorKey)
    } catch { continue }
    if ($depth -ge 40) { continue }
    $kids = @(); $k = $walker.GetFirstChild($e)
    while ($k) { $kids += $k; $k = $walker.GetNextSibling($k) }
    [array]::Reverse($kids)
    foreach ($k in $kids) { $stack.Push(@($k, $depth + 1)) }
  }
  [System.IO.File]::WriteAllLines($path, $lines, (New-Object System.Text.UTF8Encoding($false)))
}

try {
  # -- 7. before the start ------------------------------------------------------
  $before = Join-Path $Out 'R-043-listing-before.txt'
  Listing $Pkg | Set-Content -Path $before -Encoding UTF8
  Remove-Item -LiteralPath (Join-Path $env:LOCALAPPDATA 'dev.livien.counter') -Recurse -Force -ErrorAction SilentlyContinue
  foreach ($tool in @('erl', 'elixir', 'mix')) {
    $p = [System.Diagnostics.Process]::Start((RunCmd "/d /c where $tool >nul 2>&1"))
    $p.WaitForExit()
    if ($p.ExitCode -eq 0) { Fail "minimal PATH (where $tool finds it)" }
  }
  Pass 'minimal PATH (where erl, where elixir and where mix fail)'
  # As a running screen reader does; restored by StopAll.
  $script:ReaderWas = [R043]::ScreenReader()
  [R043]::SetScreenReader($true)
  Write-Output "R-043: screen reader flag on for the run (it was $($script:ReaderWas))"

  # -- 8. start ------------------------------------------------------------------
  $log = Join-Path $Out 'R-043-run.log'
  $cmd = StartApp $Pkg $log
  $erl = FindErl $cmd.Id 60
  if (-not $erl) { Fail 'start (no erl.exe under cmd.exe within 60 s)' $log }
  # Compared by the last folder names: the temporary path may be given in
  # its short 8.3 form and reported in its long form.
  if ($erl.ExecutablePath -notlike ('*\' + (Split-Path $Pkg -Leaf) + '\erts-*\bin\erl.exe')) {
    Fail "start (erl.exe is $($erl.ExecutablePath), not the bundled one)" $log
  }
  $hwnd = WaitWindow $erl.ProcessId 120
  if ($hwnd -eq [IntPtr]::Zero) { Fail 'window (no visible top-level window titled Counter within 120 s)' $log }
  Pass 'window titled Counter'
  if (-not (WaitLog $log 'CONNECTED TO Phoenix.LiveView.Socket' 60)) { Fail 'connected (no CONNECTED TO Phoenix.LiveView.Socket within 60 s)' $log }
  Pass 'connected'

  # WebView2 is in use.
  $edge = $null
  $deadline = (Get-Date).AddSeconds(30)
  while (-not $edge -and (Get-Date) -lt $deadline) {
    $edge = Descendants $erl.ProcessId | Where-Object { $_.Name -eq 'msedgewebview2.exe' } | Select-Object -First 1
    if (-not $edge) { Start-Sleep -Milliseconds 500 }
  }
  Descendants $erl.ProcessId | ForEach-Object { "$($_.ProcessId) $($_.ParentProcessId) $($_.Name)" } |
    Set-Content -Path (Join-Path $Out 'R-043-process-tree.txt') -Encoding UTF8
  if (-not $edge) { Fail 'WebView2 (no msedgewebview2.exe under erl.exe)' $log }
  if ((LogCount $log 'wxWebViewIE') -ne 0) { Fail 'WebView2 (the log names wxWebViewIE)' $log }
  if (-not (Test-Path -LiteralPath $DataFolder)) { Fail "WebView2 (no data folder $DataFolder)" $log }
  Pass 'WebView2 (msedgewebview2.exe, no wxWebViewIE, data folder under LOCALAPPDATA)'

  # Screenshot.
  Start-Sleep -Seconds 2
  $rect = New-Object R043+RECT
  [void][R043]::GetWindowRect($hwnd, [ref]$rect)
  $w = $rect.Right - $rect.Left; $h = $rect.Bottom - $rect.Top
  if ($w -le 0 -or $h -le 0) { Fail "screenshot (window rect ${w}x${h})" }
  $bmp = New-Object System.Drawing.Bitmap($w, $h)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.CopyFromScreen($rect.Left, $rect.Top, 0, 0, $bmp.Size)
  $png = Join-Path $Out 'R-043-counter.png'
  $bmp.Save($png, [System.Drawing.Imaging.ImageFormat]::Png)
  $g.Dispose(); $bmp.Dispose()
  if ((Get-Item $png).Length -le 0) { Fail 'screenshot (empty file)' }
  Pass "screenshot (${w}x${h})"

  # UI Automation: the window, then the page that WebView2 provides.
  $win = $UIA::FromHandle($hwnd)
  $uiaTxt = Join-Path $Out 'R-043-uia.txt'
  if ($win.Current.ControlType -ne $CT::Window -or $win.Current.Name -ne 'Counter') {
    DumpUia $win $uiaTxt
    Fail "UI Automation window ($($win.Current.ControlType.ProgrammaticName), name '$($win.Current.Name)')"
  }
  Pass 'UI Automation window (ControlType.Window, Name Counter)'
  $inc = ById $win 'inc' 60
  $dec = ById $win 'dec' 10
  $count = ById $win 'count' 10
  DumpUia $win $uiaTxt
  if (-not $inc -or -not $dec -or -not $count) {
    # The raw view also shows elements the control view hides, so a failure
    # says whether the page's tree is missing or only filtered.
    $raw = Join-Path $Out 'R-043-uia-raw.txt'
    DumpUia $win $raw ([System.Windows.Automation.TreeWalker]::RawViewWalker)
    Get-Content $raw | Select-Object -First 60 | ForEach-Object { Write-Output "  uia: $_" }
    Fail 'UI Automation content (no inc, dec or count; see R-043-uia.txt and R-043-uia-raw.txt)'
  }
  if ($inc.Current.ControlType -ne $CT::Button -or $inc.Current.Name.Trim() -ne '+') { Fail "UI Automation inc ($($inc.Current.ControlType.ProgrammaticName), name '$($inc.Current.Name)')" }
  if ($dec.Current.ControlType -ne $CT::Button -or $dec.Current.Name.Trim() -ne $Minus) { Fail "UI Automation dec ($($dec.Current.ControlType.ProgrammaticName), name '$($dec.Current.Name)')" }
  $text = TextOf $count
  if ($text -ne 'Count: 0') { Fail "UI Automation count (reads '$text')" }
  $accel = $inc.Current.AcceleratorKey
  if ($accel -notmatch '(?i)alt' -or $accel -notmatch '(?i)up') { Fail "UI Automation AcceleratorKey of inc ('$accel')" }
  Pass "UI Automation content (buttons + and U+2212, Count: 0, inc AcceleratorKey '$accel')"

  # No keyboard trap: the system menu and the caption stay.
  $style = [R043]::GetWindowLong($hwnd, -16)
  if (($style -band 0x00080000) -eq 0 -or ($style -band 0x00C00000) -ne 0x00C00000) { Fail ('frame style (GWL_STYLE 0x{0:X8})' -f $style) }
  Pass ('frame style (WS_SYSMENU and WS_CAPTION, GWL_STYLE 0x{0:X8})' -f $style)

  # Keyboard without a pointer: bring the window to the front as a user's
  # launch does, send no click, and press the page's hotkeys.
  $fgLog = Join-Path $Out 'R-043-foreground.log'
  Set-Content -Path $fgLog -Value "target hwnd $hwnd" -Encoding UTF8
  [R043]::Shift(); Start-Sleep -Milliseconds 100
  [void][R043]::SystemParametersInfo(0x2001, 0, [IntPtr]::Zero, 3)
  $front = $false
  for ($i = 1; $i -le 10 -and -not $front; $i++) {
    [R043]::Front($hwnd)
    Start-Sleep -Milliseconds 300
    $fg = [R043]::GetForegroundWindow()
    Add-Content -Path $fgLog -Value ("try $i foreground '" + [R043]::Title($fg) + "' hwnd $fg pid " + [R043]::Pid($fg))
    $front = ($fg -eq $hwnd)
    if (-not $front) { [R043]::Shift() }
  }
  if ($front) {
    Start-Sleep -Seconds 2
    $incBefore = LogCount $log 'HANDLE EVENT "inc"'
    $decBefore = LogCount $log 'HANDLE EVENT "dec"'
    [R043]::AltArrow($true)
    if (-not (WaitLog $log 'HANDLE EVENT "inc"' 10 ($incBefore + 1))) { Fail 'keyboard without a pointer (Alt+Up gave no HANDLE EVENT "inc" within 10 s)' $log }
    [R043]::AltArrow($false)
    if (-not (WaitLog $log 'HANDLE EVENT "dec"' 10 ($decBefore + 1))) { Fail 'keyboard without a pointer (Alt+Down gave no HANDLE EVENT "dec" within 10 s)' $log }
    Start-Sleep -Seconds 1
    $text = TextOf $count
    if ($text -ne 'Count: 0') { Fail "keyboard without a pointer (count reads '$text' after Alt+Up and Alt+Down)" }
    Pass 'keyboard without a pointer (Alt+Up and Alt+Down reached the page; Count: 0 again)'
  } else {
    Write-Output 'R-043: NOT PROVED keyboard without a pointer (the runner did not grant the foreground; see ci/output/R-043-foreground.log)'
  }

  # Close with WM_CLOSE, the message Alt+F4 sends.
  $port = ListenPort $erl.ProcessId
  if ($port -eq 0) { Fail 'close (no loopback listening port of erl.exe)' $log }
  [void][R043]::PostMessage($hwnd, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero)
  if (-not $cmd.WaitForExit(15000)) { Fail 'close (the app did not exit within 15 s of WM_CLOSE)' $log }
  if ($cmd.ExitCode -ne 0) { Fail "close (exit status $($cmd.ExitCode) after WM_CLOSE)" $log }
  Start-Sleep -Milliseconds 500
  if (-not (Refused $port)) { Fail "close (127.0.0.1:$port still accepts connections)" $log }
  Pass "close (WM_CLOSE, exit status 0, port $port refused)"

  # Nothing written into the package.
  Start-Sleep -Seconds 2
  $after = Join-Path $Out 'R-043-listing-after.txt'
  Listing $Pkg | Set-Content -Path $after -Encoding UTF8
  $diff = Compare-Object (Get-Content $before) (Get-Content $after)
  if ($diff) {
    $diff | Select-Object -First 20 | ForEach-Object { Write-Output ("  " + $_.SideIndicator + " " + $_.InputObject) }
    Fail 'nothing written into the package (the listings differ)'
  }
  Pass 'nothing written into the package'

  # -- 9. moved -------------------------------------------------------------------
  $moved = Join-Path $MoveTo 'moved'
  Move-Item -LiteralPath $Pkg -Destination $moved
  $log2 = Join-Path $Out 'R-043-run-moved.log'
  $cmd2 = StartApp $moved $log2
  $erl2 = FindErl $cmd2.Id 60
  if (-not $erl2) { Fail 'moved (no erl.exe within 60 s)' $log2 }
  if ($erl2.ExecutablePath -notlike '*\moved\erts-*\bin\erl.exe') {
    Fail "moved (erl.exe is $($erl2.ExecutablePath), not the moved one)" $log2
  }
  $hwnd2 = WaitWindow $erl2.ProcessId 120
  if ($hwnd2 -eq [IntPtr]::Zero) { Fail 'moved (no window titled Counter within 120 s)' $log2 }
  [void](WaitLog $log2 'CONNECTED TO Phoenix.LiveView.Socket' 60)
  $port2 = ListenPort $erl2.ProcessId
  if ($port2 -eq 0) { Fail 'moved (no loopback listening port of erl.exe)' $log2 }
  Stop-Process -Id $erl2.ProcessId -Force
  $gone = $false
  $deadline = (Get-Date).AddSeconds(15)
  while (-not $gone -and (Get-Date) -lt $deadline) {
    $gone = -not (Get-Process -Id $erl2.ProcessId -ErrorAction SilentlyContinue)
    if (-not $gone) { Start-Sleep -Milliseconds 250 }
  }
  if (-not $gone) { Fail 'moved (erl.exe still runs 15 s after Stop-Process)' $log2 }
  Start-Sleep -Milliseconds 500
  if (-not (Refused $port2)) { Fail "moved (127.0.0.1:$port2 still accepts connections)" $log2 }
  Pass "moved (the window opened from the moved folder; Stop-Process ended it; port $port2 refused)"
} catch {
  Write-Output ("R-043: FAIL run script error: " + $_.Exception.Message)
  Write-Output $_.ScriptStackTrace
  StopAll
  exit 1
}
StopAll
exit 0
PS1

echo "R-043: starting the unpacked package"
set +e
powershell -NoProfile -ExecutionPolicy Bypass -File "$(winpath "$ROOT/$OUT/R-043-run.ps1")" \
  -Pkg "$(winpath "$PKG")" -Out "$(winpath "$ROOT/$OUT")" -MoveTo "$(winpath "$U2")" 2>&1 |
  tr -d '\r' | tee "$OUT/R-043-run-steps.log"
status=${PIPESTATUS[0]}
set -e
while IFS= read -r line; do
  case "$line" in
    "R-043: PASS "*) PASSED+=("${line#R-043: PASS }") ;;
    "R-043: NOT PROVED "*) NOT_PROVED+=("${line#R-043: NOT PROVED }") ;;
  esac
done <"$OUT/R-043-run-steps.log"
if [ "$status" -ne 0 ] || grep -q '^R-043: FAIL' "$OUT/R-043-run-steps.log"; then
  fail "the unpacked package (R-043-run.ps1 exited $status)" "$OUT/R-043-run.log"
fi
# The run script must have reached its last gate.
grep -q '^R-043: PASS moved' "$OUT/R-043-run-steps.log" || fail "the unpacked package (the run script stopped early)"

# -- 10. no token, summary ----------------------------------------------------------

if grep -lE 'lvn_desktop_token=[A-Za-z0-9_-]{16,}' "$OUT"/R-043-*.log "$OUT"/R-043-*.txt 2>/dev/null; then
  fail "no token (a log holds lvn_desktop_token=...)"
fi
pass "no token in any log"

echo
echo "R-043: summary"
for name in "${PASSED[@]}"; do echo "  PASS $name"; done
for name in "${NOT_PROVED[@]}"; do echo "  NOT PROVED $name"; done
if [ "${#NOT_PROVED[@]}" -gt 0 ]; then
  echo "R-043: the keyboard step is NOT PROVED on this runner; docs/platform_support.md records it as not proved."
fi
echo "R-043: windows checks done; output in $OUT/"
ls -l "$OUT"
