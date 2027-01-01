defmodule Mix.Tasks.Ui.Package do
  @shortdoc "Packages the app for a platform"

  @moduledoc """
  Packages the app for a platform.

      MIX_ENV=prod mix ui.package web
      MIX_ENV=prod mix ui.package linux
      MIX_ENV=prod mix ui.package windows

  The platform is required, because a package is a deliberate output. It is
  one of `web`, `linux`, `windows`, `macos`, `android` and `ios`.

  The task checks the platform, compiles the project, and loads and
  validates the `ui:` manifest of `mix.exs` (`LiveViewNative.UI.Project`).

  For `web` it builds a Mix release in `_build/prod/rel/<app>`, named after
  the project `:app` and versioned from `:version`. The release's
  `releases/<version>/sys.config` gets `target: :web` and the validated
  manifest under `:live_view_native`, so `LiveViewNative.UI.Project.current/0`
  and `LiveViewNative.UI.Target.current/0` work in the release, where
  `mix.exs` is not present. The task does not start the release.

  A Mix task cannot change `MIX_ENV` once the project is loaded, so
  `mix ui.package web`, `mix ui.package linux` and `mix ui.package windows`
  fail unless they run with `MIX_ENV=prod`. An app may add this to its `mix.exs` to make `prod` the
  default for this task:

      def cli, do: [preferred_envs: ["ui.package": :prod]]

  ## Linux

  `mix ui.package linux` turns the same app, unchanged, into a tarball that
  a user unpacks and starts from the desktop menu, with no Erlang, Elixir
  or Mix on their machine (`docs/adr/R-042.md`). It runs only on Linux and
  prints the path of the tarball as its last line:

      _build/prod/ui/linux/<app>-<version>-linux-<arch>.tar.gz

  `<arch>` is `x86_64` or `aarch64`, the architecture of the building
  machine. The tarball holds one directory, `<app>-<version>/`:

    * `bin/<app>-desktop` - starts the app in its desktop window. It works
      from any directory, after the directory is moved, and through a
      symlink.
    * `bin/<app>`, `erts-*/`, `lib/`, `releases/` - the self-contained Mix
      release, with ERTS, Elixir, every OTP application the app needs
      (including `wx`), every dependency and the app.
    * `share/applications/<id>.desktop` - the menu entry, named with the
      manifest `name`. Its `Exec` is the bare name `<app>-desktop`.
    * `share/icons/hicolor/scalable/apps/<id>.svg` - the manifest icon.

  To start it, run `<app>-<version>/bin/<app>-desktop`. For the menu entry
  and its icon, put `<app>-<version>/bin` on `PATH` (or link
  `bin/<app>-desktop` into a directory on `PATH`) and copy `share/` into
  `~/.local/share`.

  The window is the same as with `mix ui.run linux`: titled with the
  manifest `name`, served on a random loopback port behind a per-launch
  token. It exits with status 0 when the window closes. Each failure prints
  the same single line as `mix ui.run linux` to stderr and exits with
  status 1. `bin/<app> start` is in the tarball too, but it is not the
  desktop entry point: it would start the endpoint before the desktop
  runtime.

  The package does not evaluate `config/runtime.exs`. A missing endpoint
  `secret_key_base` and LiveView `signing_salt` are generated for each
  launch, so no user sets a secret; sessions do not survive a restart. Set
  `LVN_LOG_LEVEL` to a `Logger` level (for example `debug`) to change the
  log level of a packaged app.

  The tarball does not bundle system libraries. The target machine needs
  GTK 3, WebKitGTK (`libwebkit2gtk-4.1-0` on Debian and Ubuntu) and the
  wxGTK libraries that the building machine's `erlang-wx` links to. Build
  on the same architecture as the target machines, with a glibc no newer
  than theirs. The task fails with one line when the release has no ERTS or
  no `:wx` application (install `erlang-wx`).

  ## Windows

  `mix ui.package windows` turns the same app, unchanged, into a zip that a
  Windows user unpacks and starts, with no Erlang, Elixir or Mix on their
  machine (`docs/adr/R-043.md`). The page is shown by WebView2 (Microsoft
  Edge), never by the legacy IE engine. The task runs only on Windows and
  prints the path of the zip as its last line, with forward slashes:

      _build/prod/ui/windows/<app>-<version>-windows-<arch>.zip

  `<arch>` is `x86_64` or `aarch64`, the architecture of the Erlang/OTP
  build that makes the zip. The zip holds one folder, `<app>-<version>\\`:

    * `bin\\<app>-desktop.cmd` - starts the app in its desktop window. It
      works from any folder and after the folder is moved. This is the
      only desktop entry point.
    * `bin\\<app>.bat`, `erts-*\\`, `lib\\`, `releases\\` - the
      self-contained Mix release, with ERTS, Elixir, every OTP application
      the app needs (including `wx` with `wxe_driver.dll` and
      `WebView2Loader.dll`), every dependency and the app.
    * `share\\icons\\<id>.svg` - the manifest icon.

  To start it, unpack the zip anywhere and run
  `<app>-<version>\\bin\\<app>-desktop.cmd`, by double-click in Explorer,
  by selecting it and pressing Enter, or from a console. A console window
  stays open while the app runs; closing it ends the app at once. The app
  window is titled with the manifest `name`, is served on a random loopback
  port behind a per-launch token, and exits with status 0 when it closes.
  Each failure prints one line and exits with status 1.
  `bin\\<app>.bat start` is in the zip too, but it is not the desktop entry
  point: it would start the endpoint before the desktop runtime.

  WebView2 keeps its data (cache, cookies, local storage) in
  `%LOCALAPPDATA%\\<id>\\WebView2`, never in the package folder, which may
  be read-only. Set `WEBVIEW2_USER_DATA_FOLDER` before the start to use
  another folder. Set `LVN_LOG_LEVEL` to a `Logger` level (for example
  `debug`) to change the log level. As on Linux, `config/runtime.exs` is not
  evaluated and missing endpoint secrets are generated for each launch.

  The zip does not bundle these system parts, which the target machine
  needs: Windows 10 or 11, the Microsoft Edge WebView2 Evergreen Runtime
  (part of Windows 11 and current Windows 10), and the Visual C++
  2015-2022 runtime that the Erlang/OTP DLLs link to. Without the WebView2
  Runtime the app prints `cannot open a desktop window: the Microsoft Edge
  WebView2 Runtime is not installed; ...`. Build the zip on Windows, with
  the Erlang/OTP Windows build from erlang.org and the same architecture as
  the target machines. The zip is not signed, so Windows may ask to unblock
  a downloaded copy (file Properties, "Unblock") or show SmartScreen. The
  task fails with one line when the release has no ERTS, no `:wx`
  application, no `lib/wx-*/priv/wxe_driver.dll`, or no
  `WebView2Loader.dll` in the release or the Erlang/OTP installation.

  ## Other platforms

  The other platforms (`macos`, `android` and `ios`) are not available yet. The task exits with status 1
  and names the roadmap item that adds the platform. An unknown platform, or
  no platform, exits with status 1.
  """
  use Mix.Task

  alias LiveViewNative.UI.{Build, Target}

  @usage "usage: mix ui.package <web|linux|windows|macos|android|ios>"

  @impl Mix.Task
  def run(args) do
    target = parse_args(args)

    Mix.Task.run("compile")
    project = Mix.Tasks.Ui.Run.load_project!()

    case Build.plan(project, target, mode: :package) do
      {:ok, steps} -> Build.execute(steps, command: "mix ui.package #{target}")
      {:error, message} -> Mix.raise(message)
    end
  end

  @doc false
  # Returns the target, or raises Mix.Error with the usage or the platform
  # error.
  @spec parse_args([String.t()]) :: Target.t()
  def parse_args(args) do
    case args do
      [name] ->
        case Target.parse(name) do
          {:ok, target} -> target
          {:error, message} -> Mix.raise(message)
        end

      _ ->
        Mix.raise(@usage)
    end
  end
end
