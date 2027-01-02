# Platform support: what is proved where

This page records, for each system, what an automated check proves and what it does not. R-050 will generate the full matrix later. Until then, each roadmap item that proves something on a system it cannot run here adds a section. A claim is listed as proved only when a run showed it. "Not proved" means that no automated check covers it yet.

## Windows (R-043)

Source: [docs/adr/R-043.md](adr/R-043.md), the script `ci/platform/windows/R-043.sh` and [docs/implementation-flow/R-043.md](implementation-flow/R-043.md).

`R-043.sh` runs on the GitHub Actions `windows` runner for every pull request. Each gate prints `R-043: PASS <name>`, `R-043: FAIL <name>` or `R-043: NOT PROVED <name>` in the job log, and the logs, listings and `R-043-counter.png` are saved in `ci/output/`. The script exits with status 0 only when every gate passes, or when the keyboard gate alone is NOT PROVED.

This page was written in the implementation stage on a Linux machine, before the first Windows run of this pull request. So it lists what the script checks, not the result of a particular run. The job log of the pull request is the record of that result. If a later run changes a line below, that item updates this page.

The first Windows run (commit 83c1fa1) stopped at the first gate, the root unit tests. So nothing under "Checked on the Windows runner" was shown by that run. The causes that were found were fixed in validation (see the implementation flow). Until a run passes, every line in that section is still unproved on Windows.

The second Windows run (commit 97e372d) got past the unit tests, the `ui_task:windows` test, the build, the listing, the unpack, `sys.config`, the window, the WebView2 gate and the screenshot. The files in `ci/output/` show this. It stopped at the UI Automation content gate: the dump (`R-043-uia.txt`) held only the frame, with no `inc`, `dec` or `count`. The job log kept only the end of the job, so the exact FAIL line is not in the findings. The probable cause: Chromium, and so WebView2, builds the page's UI Automation tree only when an assistive technology is running, and the runner has none. The script now does two things before the start, as a running screen reader would. It turns on the system screen reader flag (`SPI_SETSCREENREADER`; the old value is put back at the end), and it passes `--force-renderer-accessibility` through `WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS` to the app's environment only. Neither changes the package or the page. So the UI Automation gate proves WebView2's role, name, value and `AcceleratorKey` mapping with an accessibility tree that is switched on. It does **not** prove that Narrator or NVDA switch that tree on by themselves. That is standard Chromium behaviour, and it stays unproved here (R-066). If the gate fails again, the script also writes the raw UI Automation view to `R-043-uia-raw.txt` and prints its first 60 lines in the job log.

The third Windows run (commit 6f32f5d) still stopped at the UI Automation content gate. This happened with the flag and the browser argument in place. Both dumps, `R-043-uia.txt` (682 bytes) and `R-043-uia-raw.txt` (914 bytes), again held only the frame, its title bar and the native panes. Switching the tree on changed nothing, so the reader was the more likely cause. The script read the tree through the managed `System.Windows.Automation` client of .NET Framework, which is known not to see Chromium's web content. Inspect.exe, Narrator and NVDA use the native COM client, `IUIAutomation`. The script now uses `IUIAutomation` through COM interop, on an MTA thread, and writes one raw-view dump, `R-043-uia.txt`, in every case. The count label is `<span id="count">`, and Chromium may leave that element out of the platform tree and keep only its text. So `count` is looked up by `AutomationId` first, and then as the `Text` element whose name starts with `Count: `. The gate still needs the exact text `Count: 0`. Until a run passes this gate, the UI Automation line below is still unproved on Windows.

### Proved on any system (root `mix test`)

- `Build.plan/3` for `:windows`: the eight package steps in order, and the run steps (the Linux run steps with `:windows` in place of `:linux`).
- The host and `MIX_ENV` lines of `mix ui.run windows` and `mix ui.package windows`.
- `Package.Windows`: the launcher script (CRLF line endings, `%~dp0`, `RELEASE_DISTRIBUTION=none`, `WEBVIEW2_USER_DATA_FOLDER`), `arch/1`, `paths/3`, `locate_loader/2`, the icon copy and a zip written with OTP's `:zip`.
- The WebView backend rule: on `:windows`, `wxWebViewEdge` or an error that names the WebView2 Runtime, and never `wxWebViewIE`.
- No Mix call in `Package.Windows` or the launcher.
- `Alt+ArrowUp` and `Alt+ArrowDown` are not reserved on `:windows`.

### Checked on the Windows runner by `R-043.sh`

- The root R-043 unit tests and `mix test --only ui_task:windows` in `examples/counter` run with no failure and no skip.
- `MIX_ENV=prod mix ui.package windows` exits 0 and prints `_build/prod/ui/windows/counter-0.1.0-windows-x86_64.zip` as its last line.
- The zip holds only `counter-0.1.0/` paths. It includes `bin/counter.bat`, `bin/counter-desktop.cmd`, exactly one `erts-*/bin/erl.exe`, `lib/wx-*/priv/wxe_driver.dll`, a `WebView2Loader.dll`, and the icon, which is byte-identical to `examples/counter/assets/icon.svg`.
- `sys.config`, read with the bundled `erl.exe`, has `{target, windows}` and the name `Counter`, and no `config_provider_init`. `runtime.exs` is absent.
- The package is unpacked outside the repository and started with `PATH` set to `System32`, the Windows folder and the PowerShell folder only. `where erl`, `where elixir` and `where mix` fail on that `PATH`. No `SECRET_KEY_BASE` is set.
- A visible window titled exactly `Counter`, owned by the bundled `erl.exe`, appears within 120 s. The log shows `CONNECTED TO Phoenix.LiveView.Socket`.
- WebView2 is in use: a `msedgewebview2.exe` runs under `erl.exe`, the log never names `wxWebViewIE`, and `%LOCALAPPDATA%\dev.phexalia.counter\WebView2` exists after the start.
- Nothing is written into the package folder: a recursive listing is the same before and after the run.
- UI Automation (WCAG 1.3.1, 2.4.2, 4.1.2): the window is `ControlType.Window` named `Counter`. The buttons `inc` and `dec` are `ControlType.Button` named `+` and U+2212. `count` reads `Count: 0`, and the `AcceleratorKey` of `inc` contains `Alt` and `Up` (from `aria-keyshortcuts`).
- No keyboard trap (WCAG 2.1.2): the frame has `WS_SYSMENU` and `WS_CAPTION`. `WM_CLOSE`, the message that Alt+F4 sends, ends the app with exit status 0, and the loopback port is then refused.
- The folder still works after it is moved: the window opens again, and `Stop-Process` ends the app within 15 s.
- No log holds a per-launch token.

### Proved only under a condition

- **Keyboard without a pointer on Windows (WCAG 2.1.1, 2.4.3).** This holds only when the runner lets the window into the foreground. The script brings the window to the front as a user's launch does (`AttachThreadInput`, `SetForegroundWindow`, checked with `GetForegroundWindow`) and sends no click. Then `Alt+Up` and `Alt+Down` must reach the page (`HANDLE EVENT "inc"` and `"dec"`). If the runner never grants the foreground, as in four R-064 runs, the script prints `R-043: NOT PROVED keyboard without a pointer` and writes `ci/output/R-043-foreground.log`. In that case the claim that the page gets keyboard focus by itself on Windows is **not proved**. It then rests on the focus code that Windows shares with Linux, where R-041 and R-042 prove it.

### Not proved

- Real Narrator or NVDA speech (R-066). UI Automation proves the mapping, not spoken output.
- That a real screen reader switches on WebView2's accessibility tree by itself. The script switches it on with the screen reader flag and `--force-renderer-accessibility`.
- The count change is not announced (WCAG 4.1.3, R-063).
- `aarch64` packages. Only the `arch/1` unit test covers them; the runner is x86_64.
- A machine without the Visual C++ 2015-2022 runtime or without the WebView2 Runtime. The runner has both. For a missing WebView2 Runtime, only the error line is proved, by unit tests.
- SmartScreen and "Mark of the Web" behaviour for a downloaded, unsigned zip.
- Start from Explorer by double-click. The script starts `cmd.exe /c bin\counter-desktop.cmd` with no console window. A user's start shows a console window, which is a known limitation (ADR R-043).
