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
for entry in "bin/counter.bat" "bin/counter-desktop.cmd" "share/icons/dev.phexalia.counter.svg"; do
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
cmp "$PKG/share/icons/dev.phexalia.counter.svg" "$APP/assets/icon.svg" ||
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
Add-Type -AssemblyName System.Drawing
# UI Automation through the native COM client (IUIAutomation, the one that
# Narrator, NVDA and Inspect.exe use). The managed System.Windows.Automation
# client of .NET Framework does not see Chromium's web content: three CI
# runs with it found only the frame and its title bar, even with the
# accessibility tree switched on. Only the methods used here are declared;
# the placeholders keep the vtable order of UIAutomationClient.h.
Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Threading;
using System.Runtime.InteropServices;

[ComImport, Guid("352ffba8-0973-437c-a61f-f64cafd81df9"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IUIAutomationCondition {}

[ComImport, Guid("14314595-b4bc-4055-95f2-58f2e42c9855"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IUIAutomationElementArray {
  int Length();
  IUIAutomationElement GetElement(int index);
}

[ComImport, Guid("d22108aa-8ac5-49a5-837b-37bbb3d7591e"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IUIAutomationElement {
  void _SetFocus();
  void _GetRuntimeId();
  IUIAutomationElement FindFirst(int scope, IUIAutomationCondition condition);
  IUIAutomationElementArray FindAll(int scope, IUIAutomationCondition condition);
  void _FindFirstBuildCache();
  void _FindAllBuildCache();
  void _BuildUpdatedCache();
  [return: MarshalAs(UnmanagedType.Struct)] object GetCurrentPropertyValue(int propertyId);
}

[ComImport, Guid("30cbe57d-d9d0-452a-ab13-7ac5ac4825ee"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IUIAutomation {
  void _CompareElements();
  void _CompareRuntimeIds();
  void _GetRootElement();
  IUIAutomationElement ElementFromHandle(IntPtr hwnd);
  void _ElementFromPoint();
  void _GetFocusedElement();
  void _GetRootElementBuildCache();
  void _ElementFromHandleBuildCache();
  void _ElementFromPointBuildCache();
  void _GetFocusedElementBuildCache();
  void _CreateTreeWalker();
  void _get_ControlViewWalker();
  void _get_ContentViewWalker();
  void _get_RawViewWalker();
  void _get_RawViewCondition();
  void _get_ControlViewCondition();
  void _get_ContentViewCondition();
  void _CreateCacheRequest();
  IUIAutomationCondition CreateTrueCondition();
  void _CreateFalseCondition();
  IUIAutomationCondition CreatePropertyCondition(int propertyId, [MarshalAs(UnmanagedType.Struct)] object value);
}

// One UI Automation element. Every call runs on an MTA thread, as UI
// Automation clients should (PowerShell's own thread is STA).
public class UiaEl {
  public const int Button = 50000, Text = 50020, Document = 50030, Window = 50032;
  const int Children = 2, Descendants = 4;
  const int PControlType = 30003, PName = 30005, PAccel = 30006, PAutomationId = 30011, PClassName = 30012;
  static IUIAutomation automation;
  static readonly Dictionary<int, string> TypeNames = new Dictionary<int, string> {
    {50000, "Button"}, {50004, "Edit"}, {50005, "Hyperlink"}, {50020, "Text"}, {50021, "ToolBar"},
    {50026, "Group"}, {50030, "Document"}, {50032, "Window"}, {50033, "Pane"}, {50037, "TitleBar"},
    {50010, "MenuBar"}, {50011, "MenuItem"}, {50025, "Custom"}
  };
  readonly IUIAutomationElement e;
  UiaEl(IUIAutomationElement element) { e = element; }

  static T Mta<T>(Func<T> f) {
    T result = default(T);
    Exception error = null;
    var t = new Thread(() => { try { result = f(); } catch (Exception x) { error = x; } });
    t.SetApartmentState(ApartmentState.MTA);
    t.Start();
    t.Join();
    if (error != null) throw new InvalidOperationException("UI Automation: " + error.Message, error);
    return result;
  }
  static IUIAutomation U() {
    if (automation == null)
      automation = (IUIAutomation)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("ff48dba4-60ef-4201-aa87-54103eef594e")));
    return automation;
  }
  static UiaEl Wrap(IUIAutomationElement x) { return x == null ? null : new UiaEl(x); }
  static string Str(IUIAutomationElement x, int id) { var v = x.GetCurrentPropertyValue(id) as string; return v ?? ""; }
  static int Int(IUIAutomationElement x, int id) { var v = x.GetCurrentPropertyValue(id); return v is int ? (int)v : 0; }
  static string TypeName(int t) { string n; return TypeNames.TryGetValue(t, out n) ? n : t.ToString(); }
  static List<IUIAutomationElement> All(IUIAutomationElement x, int scope) {
    var list = new List<IUIAutomationElement>();
    var arr = x.FindAll(scope, U().CreateTrueCondition());
    if (arr == null) return list;
    int n = arr.Length();
    for (int i = 0; i < n; i++) list.Add(arr.GetElement(i));
    return list;
  }

  public static UiaEl FromHandle(IntPtr hwnd) { return Mta(() => Wrap(U().ElementFromHandle(hwnd))); }
  public string Name { get { return Mta(() => Str(e, PName)); } }
  public string AutomationId { get { return Mta(() => Str(e, PAutomationId)); } }
  public string AcceleratorKey { get { return Mta(() => Str(e, PAccel)); } }
  public int ControlType { get { return Mta(() => Int(e, PControlType)); } }
  public string ControlTypeName { get { return Mta(() => TypeName(Int(e, PControlType))); } }

  // The first descendant whose AutomationId (the HTML id in WebView2) is id.
  public UiaEl FindById(string id) {
    return Mta(() => Wrap(e.FindFirst(Descendants, U().CreatePropertyCondition(PAutomationId, id))));
  }
  // The first descendant of control type t whose trimmed name starts with prefix.
  public UiaEl FindByTypeAndPrefix(int t, string prefix) {
    return Mta(() => {
      foreach (var x in All(e, Descendants))
        if (Int(x, PControlType) == t && Str(x, PName).Trim().StartsWith(prefix, StringComparison.Ordinal)) return new UiaEl(x);
      return null;
    });
  }
  // The text of an element: its name, else the names of the text elements
  // inside it.
  public string TextOf() {
    return Mta(() => {
      var n = Str(e, PName).Trim();
      if (n != "") return n;
      var parts = new List<string>();
      foreach (var x in All(e, Descendants))
        if (Int(x, PControlType) == Text) parts.Add(Str(x, PName));
      return string.Join("", parts.ToArray()).Trim();
    });
  }
  // The raw view of the subtree: control type, class, id, name and
  // accelerator key, one element per line.
  public string[] Dump(int maxLines) {
    return Mta(() => {
      var lines = new List<string>();
      var stack = new Stack<KeyValuePair<IUIAutomationElement, int>>();
      stack.Push(new KeyValuePair<IUIAutomationElement, int>(e, 0));
      while (stack.Count > 0 && lines.Count < maxLines) {
        var item = stack.Pop();
        var x = item.Key;
        try {
          lines.Add(new string(' ', 2 * item.Value) + TypeName(Int(x, PControlType)) + " class=" + Str(x, PClassName) +
            " id=" + Str(x, PAutomationId) + " name=" + Str(x, PName) + " accel=" + Str(x, PAccel));
          if (item.Value >= 40) continue;
          var kids = All(x, Children);
          kids.Reverse();
          foreach (var k in kids) stack.Push(new KeyValuePair<IUIAutomationElement, int>(k, item.Value + 1));
        } catch (Exception ex) {
          lines.Add(new string(' ', 2 * item.Value) + "(error: " + ex.Message + ")");
        }
      }
      return lines.ToArray();
    });
  }
}
'@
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

$script:Started = @()
$Minus = [string][char]0x2212
$DataFolder = Join-Path $env:LOCALAPPDATA 'dev.phexalia.counter\WebView2'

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

# Waits up to $seconds for the script block to return an element.
function WaitUia([scriptblock]$find, $seconds) {
  $deadline = (Get-Date).AddSeconds($seconds)
  while ((Get-Date) -lt $deadline) {
    $e = & $find
    if ($e) { return $e }
    Start-Sleep -Milliseconds 500
  }
  return $null
}
# The count label. Its HTML is <span id="count">, a generic element that
# Chromium may leave out of the platform tree, keeping only its text. So it
# is looked up by AutomationId first, then as the Text element whose name
# starts with "Count: ".
function CountEl($win) {
  $e = $win.FindById('count')
  if (-not $e) { $e = $win.FindByTypeAndPrefix([UiaEl]::Text, 'Count: ') }
  return $e
}
function DumpUia($root, $path) {
  [System.IO.File]::WriteAllLines($path, $root.Dump(3000), (New-Object System.Text.UTF8Encoding($false)))
}

try {
  # -- 7. before the start ------------------------------------------------------
  $before = Join-Path $Out 'R-043-listing-before.txt'
  Listing $Pkg | Set-Content -Path $before -Encoding UTF8
  Remove-Item -LiteralPath (Join-Path $env:LOCALAPPDATA 'dev.phexalia.counter') -Recurse -Force -ErrorAction SilentlyContinue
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
  $win = [UiaEl]::FromHandle($hwnd)
  $uiaTxt = Join-Path $Out 'R-043-uia.txt'
  if (-not $win) { Fail 'UI Automation window (ElementFromHandle gave no element)' }
  if ($win.ControlType -ne [UiaEl]::Window -or $win.Name -ne 'Counter') {
    DumpUia $win $uiaTxt
    Fail "UI Automation window ($($win.ControlTypeName), name '$($win.Name)')"
  }
  Pass 'UI Automation window (ControlType.Window, Name Counter)'
  $inc = WaitUia { $win.FindById('inc') } 60
  $dec = WaitUia { $win.FindById('dec') } 10
  $count = WaitUia { CountEl $win } 10
  # The raw view, in every case, so a failure says whether the page's tree
  # is missing or only named differently.
  DumpUia $win $uiaTxt
  if (-not $inc -or -not $dec -or -not $count) {
    Get-Content $uiaTxt | Select-Object -First 60 | ForEach-Object { Write-Output "  uia: $_" }
    Fail "UI Automation content (inc $([bool]$inc), dec $([bool]$dec), count $([bool]$count); see R-043-uia.txt)"
  }
  if ($inc.ControlType -ne [UiaEl]::Button -or $inc.Name.Trim() -ne '+') { Fail "UI Automation inc ($($inc.ControlTypeName), name '$($inc.Name)')" }
  if ($dec.ControlType -ne [UiaEl]::Button -or $dec.Name.Trim() -ne $Minus) { Fail "UI Automation dec ($($dec.ControlTypeName), name '$($dec.Name)')" }
  $text = $count.TextOf()
  if ($text -ne 'Count: 0') { Fail "UI Automation count (reads '$text')" }
  $accel = $inc.AcceleratorKey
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
    # Looked up again: LiveView patches the label's text node, so the
    # element found before may be gone.
    $again = WaitUia { $e = CountEl $win; if ($e -and $e.TextOf() -eq 'Count: 0') { $e } } 5
    $text = if ($again) { $again.TextOf() } else { $c = CountEl $win; if ($c) { $c.TextOf() } else { '(no count element)' } }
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
