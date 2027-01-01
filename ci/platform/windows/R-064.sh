#!/usr/bin/env bash
# R-064 (docs/adr/R-064.md, D10): desktop hotkeys in native menus, on Windows.
#
# 1. `mix test --only wx`: the real wx menu gets "\tCtrl+O" for Mod+O and wx
#    accepts every accelerator the framework draws (R-064 W1-W3).
# 2. `mix test --only platform_e2e`: a real window titled "R-064 hotkeys"
#    with a native menu; PowerShell brings it to the front (checked with
#    GetForegroundWindow) and presses Ctrl+O with user32 keybd_event; the
#    test asserts the handler ran exactly once and the page reads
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

# The foreground lock (R-041 validation, docs/adr/R-041.md). A window that a
# user starts from Explorer, the Start menu or a console in front becomes the
# foreground window, because Windows lets the foreground process hand the
# foreground on to what it launches. Here erl.exe is started by the runner
# service, which is never in front, so Windows refuses to make its windows
# the foreground window: the frame is only active inside its own thread
# (wxTopLevelWindow:isActive/1 is true) and WebView2 never gets the system
# keyboard focus, so document.hasFocus() stays false. The :page_focus test in
# wx_backend_test.exs asks the page itself, so it needs the same start
# condition a user gives. The unlock step tries to set that condition for the
# session: a synthetic Shift press makes this process eligible to change
# the foreground, and then it sets the foreground lock timeout to 0, the
# documented setting under which SetForegroundWindow from any process
# succeeds. During that test the watcher also brings each new test window to
# the front once, as a user's launch does; it never sends a key or a click
# to the window. Four CI runs showed that this is still not enough on this
# runner, so the :page_focus test is information only here and its Windows
# claim belongs to R-043 (docs/adr/R-041.md, fifth validation round).
cat >"$OUT/R-064-foreground.ps1" <<'PS1'
param([string]$Mode = 'unlock', [string]$Log = '')
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class R064Fg {
  [DllImport("user32.dll", SetLastError = true)]
  public static extern bool SystemParametersInfo(uint action, uint param, IntPtr pv, uint winIni);
  [DllImport("user32.dll", SetLastError = true)]
  public static extern bool SystemParametersInfo(uint action, uint param, out uint pv, uint winIni);
  [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] static extern uint MapVirtualKey(uint code, uint type);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd, StringBuilder text, int max);
  public delegate bool EnumProc(IntPtr hwnd, IntPtr lparam);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr lparam);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr hwnd);
  [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr hwnd);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, IntPtr pid);
  [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] static extern bool AttachThreadInput(uint from, uint to, bool attach);
  public static string Title(IntPtr hwnd) {
    var text = new StringBuilder(256);
    GetWindowText(hwnd, text, 256);
    return text.ToString();
  }
  public static IntPtr Find(string title) {
    IntPtr found = IntPtr.Zero;
    EnumWindows((hwnd, l) => {
      if (IsWindowVisible(hwnd) && Title(hwnd) == title) { found = hwnd; return false; }
      return true;
    }, IntPtr.Zero);
    return found;
  }
  // What a user's launch from a window in front gives the new window: the
  // foreground. SetForegroundWindow succeeds for a thread that shares input
  // with the current foreground thread, so attach to it for the call. It
  // does not touch the keyboard focus inside the window: wx restores that
  // on activation, and the app has to have put it into the page.
  public static void Front(IntPtr hwnd) {
    uint me = GetCurrentThreadId();
    uint front = GetWindowThreadProcessId(GetForegroundWindow(), IntPtr.Zero);
    uint target = GetWindowThreadProcessId(hwnd, IntPtr.Zero);
    if (front != 0 && front != me) AttachThreadInput(me, front, true);
    if (target != me) AttachThreadInput(me, target, true);
    BringWindowToTop(hwnd);
    SetForegroundWindow(hwnd);
    if (target != me) AttachThreadInput(me, target, false);
    if (front != 0 && front != me) AttachThreadInput(me, front, false);
  }
  public static void Shift() {
    keybd_event(0x10, (byte)MapVirtualKey(0x10, 0), 0, UIntPtr.Zero);
    keybd_event(0x10, (byte)MapVirtualKey(0x10, 0), 2, UIntPtr.Zero);
  }
}
'@
$SPI_GETFOREGROUNDLOCKTIMEOUT = 0x2000
$SPI_SETFOREGROUNDLOCKTIMEOUT = 0x2001

if ($Mode -eq 'watch') {
  # 1. Each new wx test window ("Window Wx Test", the manifest name in
  #    wx_backend_test.exs) is brought to the front once, as a user's launch
  #    from Explorer or a console would (R-041, fourth validation round: with
  #    only the lock lifted, the log showed the runner's agent in front for
  #    almost the whole run). It is tried for at most 5 s per window.
  # 2. Evidence for the CI log: the foreground window title every 250 ms.
  # Both stop after 30 minutes, so a missed kill never keeps the job alive.
  $stop = (Get-Date).AddMinutes(30)
  $seen = @{}
  while ((Get-Date) -lt $stop) {
    $hwnd = [R064Fg]::Find('Window Wx Test')
    if ($hwnd -ne [IntPtr]::Zero) {
      $key = $hwnd.ToInt64()
      if (-not $seen.ContainsKey($key)) { $seen[$key] = (Get-Date).AddSeconds(5) }
      if ([R064Fg]::GetForegroundWindow() -ne $hwnd -and (Get-Date) -lt $seen[$key]) {
        [R064Fg]::Front($hwnd)
      }
    } else {
      # Between two tests: a later window may get a recycled handle.
      $seen.Clear()
    }
    $line = (Get-Date -Format 'HH:mm:ss.fff') + ' ' + [R064Fg]::Title([R064Fg]::GetForegroundWindow())
    Add-Content -Path $Log -Value $line
    Start-Sleep -Milliseconds 250
  }
  exit 0
}

[uint32]$before = 0
[uint32]$after = 1
[void][R064Fg]::SystemParametersInfo($SPI_GETFOREGROUNDLOCKTIMEOUT, 0, [ref]$before, 0)
Set-ItemProperty -Path 'HKCU:\Control Panel\Desktop' -Name ForegroundLockTimeout -Value 0 -Type DWord
$ok = $false
for ($i = 0; $i -lt 5 -and -not $ok; $i++) {
  [R064Fg]::Shift()
  Start-Sleep -Milliseconds 100
  # SPIF_UPDATEINIFILE | SPIF_SENDCHANGE
  [void][R064Fg]::SystemParametersInfo($SPI_SETFOREGROUNDLOCKTIMEOUT, 0, [IntPtr]::Zero, 3)
  $after = 1
  [void][R064Fg]::SystemParametersInfo($SPI_GETFOREGROUNDLOCKTIMEOUT, 0, [ref]$after, 0)
  $ok = ($after -eq 0)
}
Write-Output "R-064 foreground: lock timeout $before -> $after"
if (-not $ok) { exit 1 }
PS1
fg_ps1="$(cygpath -w "$PWD/$OUT/R-064-foreground.ps1" 2>/dev/null || echo "$PWD/$OUT/R-064-foreground.ps1")"
fg_log="$(cygpath -w "$PWD/$OUT/R-064-windows-foreground.log" 2>/dev/null || echo "$PWD/$OUT/R-064-windows-foreground.log")"
# The gate: every wx test except the :page_focus one (docs/adr/R-041.md,
# fifth validation round). That test needs the test window to be the system
# foreground window, which this runner does not grant to erl.exe (four CI
# runs failed it with the lock lifted and the window brought to the front).
# It is run below for information only; the Windows claim that the page gets
# the keyboard focus belongs to R-043 (the Windows run item).
echo "R-064: wx tests"
set +e
mix test --only wx --exclude page_focus --trace 2>&1 | tee "$OUT/R-064-windows-wx.log"
status=${PIPESTATUS[0]}
set -e
[ "$status" -eq 0 ] || {
  show_failures "$OUT/R-064-windows-wx.log"
  echo "R-064: mix test --only wx exited $status" >&2
  exit 1
}
check "$OUT/R-064-windows-wx.log" 10 "R-064 W1" "R-064 W2" "R-064 W3" "W3 and W6"

# Information only, never the exit status: the :page_focus test on Windows,
# with the foreground lock lifted and the watcher bringing the test window to
# the front, and a log of the foreground window, for the person who owns
# R-043.
echo "R-064: (information only) the :page_focus test on Windows"
if powershell -NoProfile -ExecutionPolicy Bypass -File "$fg_ps1" -Mode unlock; then
  : >"$OUT/R-064-windows-foreground.log"
  powershell -NoProfile -ExecutionPolicy Bypass -File "$fg_ps1" -Mode watch -Log "$fg_log" \
    </dev/null >/dev/null 2>&1 &
  fg_watch=$!
  set +e
  mix test --only page_focus --trace >"$OUT/R-064-windows-page-focus.log" 2>&1
  page_status=$?
  set -e
  kill "$fg_watch" 2>/dev/null || true
  grep -E '[0-9]+ tests?, [0-9]+ failures?' "$OUT/R-064-windows-page-focus.log" | tail -n 1 || true
  echo "R-064: (information only) the :page_focus test exited $page_status on Windows;" \
    "this does not affect R-064. Foreground windows during it:"
  cut -d' ' -f2- "$OUT/R-064-windows-foreground.log" | sort | uniq -c | head -n 40 || true
else
  echo "R-064: (information only) could not lift the foreground lock; the :page_focus test was not run"
fi

echo "R-064: end-to-end key press"
# Brings the window titled "R-064 hotkeys" to the front and presses Ctrl+O.
# WScript.Shell.AppActivate returns true even when Windows refuses to move
# the window to the foreground (the foreground lock), and SendKeys then
# types into whatever window is in front. So the script finds the window
# with user32, makes it the foreground window, checks that it is, and only
# then presses Ctrl+O with keybd_event. If it cannot make the window the
# foreground window, it exits 1 and names the window that is in front.
cat >"$OUT/R-064-sendkeys.ps1" <<'PS1'
$ErrorActionPreference = 'Stop'
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Threading;
using System.Runtime.InteropServices;
public static class R064Keys {
  public delegate bool EnumProc(IntPtr hwnd, IntPtr lparam);
  [DllImport("user32.dll")] static extern bool EnumWindows(EnumProc cb, IntPtr lparam);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetWindowText(IntPtr hwnd, StringBuilder text, int max);
  [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr hwnd);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr hwnd);
  [DllImport("user32.dll")] static extern bool BringWindowToTop(IntPtr hwnd);
  [DllImport("user32.dll")] static extern bool ShowWindow(IntPtr hwnd, int cmd);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr hwnd, IntPtr pid);
  [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] static extern bool AttachThreadInput(uint from, uint to, bool attach);
  [DllImport("user32.dll")] static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] static extern uint MapVirtualKey(uint code, uint type);
  const uint KEYUP = 2;

  public static string Title(IntPtr hwnd) {
    var text = new StringBuilder(256);
    GetWindowText(hwnd, text, 256);
    return text.ToString();
  }

  public static IntPtr Find(string title) {
    IntPtr found = IntPtr.Zero;
    EnumWindows((hwnd, l) => {
      if (IsWindowVisible(hwnd) && Title(hwnd) == title) { found = hwnd; return false; }
      return true;
    }, IntPtr.Zero);
    return found;
  }

  static void Key(byte vk, uint flags) {
    keybd_event(vk, (byte)MapVirtualKey(vk, 0), flags, UIntPtr.Zero);
  }

  // SetForegroundWindow succeeds for a thread that shares input with the
  // current foreground thread, so attach to it for the call.
  static void TryActivate(IntPtr hwnd) {
    ShowWindow(hwnd, 9); // SW_RESTORE
    uint me = GetCurrentThreadId();
    uint front = GetWindowThreadProcessId(GetForegroundWindow(), IntPtr.Zero);
    uint target = GetWindowThreadProcessId(hwnd, IntPtr.Zero);
    if (front != 0 && front != me) AttachThreadInput(me, front, true);
    if (target != me) AttachThreadInput(me, target, true);
    BringWindowToTop(hwnd);
    SetForegroundWindow(hwnd);
    if (target != me) AttachThreadInput(me, target, false);
    if (front != 0 && front != me) AttachThreadInput(me, front, false);
  }

  public static bool Activate(IntPtr hwnd) {
    if (GetForegroundWindow() == hwnd) return true;
    TryActivate(hwnd);
    Thread.Sleep(200);
    if (GetForegroundWindow() == hwnd) return true;
    // A key event from this process lifts the foreground lock. Shift is
    // used because Alt would open the menu bar of the window in front.
    Key(0x10, 0); Key(0x10, KEYUP);
    TryActivate(hwnd);
    Thread.Sleep(200);
    return GetForegroundWindow() == hwnd;
  }

  public static void CtrlO() {
    Key(0x11, 0);      // VK_CONTROL down
    Key(0x4F, 0);      // O down
    Thread.Sleep(50);
    Key(0x4F, KEYUP);
    Key(0x11, KEYUP);
  }
}
'@

$title = 'R-064 hotkeys'
$deadline = (Get-Date).AddSeconds(20)
$hwnd = [IntPtr]::Zero
while ($hwnd -eq [IntPtr]::Zero) {
  $hwnd = [R064Keys]::Find($title)
  if ($hwnd -ne [IntPtr]::Zero) { break }
  if ((Get-Date) -gt $deadline) { Write-Output "R-064 sendkeys: no window titled $title"; exit 1 }
  Start-Sleep -Milliseconds 200
}

$activated = $false
for ($i = 0; $i -lt 10 -and -not $activated; $i++) {
  $activated = [R064Keys]::Activate($hwnd)
  if (-not $activated) { Start-Sleep -Milliseconds 300 }
}
$front = [R064Keys]::GetForegroundWindow()
if (-not $activated) {
  Write-Output ("R-064 sendkeys: could not bring '$title' to the front; the foreground window is '" + [R064Keys]::Title($front) + "'")
  exit 1
}
Start-Sleep -Milliseconds 500
[R064Keys]::CtrlO()
Write-Output ("R-064 sendkeys: pressed Ctrl+O in the foreground window '" + [R064Keys]::Title($front) + "'")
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
