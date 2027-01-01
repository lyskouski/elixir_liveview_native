defmodule Mix.Tasks.Ui.Run do
  @shortdoc "Runs the app on a platform (web by default)"

  @moduledoc """
  Runs the app on a platform.

      mix ui.run          # the same as mix ui.run web
      mix ui.run web
      mix ui.run linux
      mix ui.run windows

  The platform is one of `web`, `linux`, `windows`, `macos`, `android` and
  `ios`, and defaults to `web`. The task compiles the project, loads and
  validates the `ui:` manifest of `mix.exs` (`LiveViewNative.UI.Project`),
  sets `config :live_view_native, :target` and `:project`, and starts the app.

  For `web` it starts the Phoenix endpoint with the HTTP server on, as
  `mix phx.server` does, and prints the URL of the manifest's `start` path.
  The port comes from the app's own config. The task then keeps running
  until it is stopped, unless it runs inside IEx (`iex -S mix ui.run`).

  `macos`, `android` and `ios` are not available yet. The task
  exits with status 1 and names the roadmap item that adds the platform. An
  unknown platform exits with status 1 and lists the valid ones.

  ## Linux desktop

  `mix ui.run linux` runs the same app, unchanged, in one native desktop
  window (`docs/adr/R-041.md`):

    * The window is titled with the manifest `name`, which is also its
      accessible name, and shows the manifest `start` path. Its minimum
      size is 320 by 480, so pages can reflow at 320 px.
    * The app's endpoint is served on a random loopback port behind a
      per-launch token (`LiveViewNative.UI.Desktop`). The endpoint's own
      `http:` config is not used, so a `mix ui.run web` on its port does
      not conflict.
    * The task exits with status 0 when the window is closed, and the
      loopback port is closed first.
    * `--halt` returns once the window has opened.
    * Under `iex -S mix ui.run linux` the shell stays usable; closing the
      window stops the runtime.
    * Hot reload is off for desktop targets; restart the task after a
      change.

  It needs Linux, a display (X11 or Wayland), an Erlang/OTP build with
  `:wx` (on Debian and Ubuntu: `apt install erlang-wx`) and WebKitGTK
  (`libwebkit2gtk-4.1-0`). Each failure exits with status 1 and one line:

    * `mix ui.run linux runs only on Linux; this machine is ...`
    * `mix ui.run: :app has no Phoenix endpoint; a desktop target needs
      exactly one`, or `... has 2 Phoenix endpoints (...)`
    * `cannot open a desktop window: no display (DISPLAY and
      WAYLAND_DISPLAY are unset)`, or the missing `:wx`, `:wxWebView` or
      WebView backend
    * `the desktop window failed to open: ...`
    * `the desktop window stopped unexpectedly: ...`

  No line ever shows the launch URL or its token.

  ## Windows desktop

  `mix ui.run windows` runs the same app, unchanged, in the same desktop
  window on Windows (`docs/adr/R-043.md`). Everything in "Linux desktop"
  above holds, except the system parts. The page is always shown by
  WebView2 (Microsoft Edge), never by the legacy IE engine.

  It needs Windows 10 or 11, the Erlang/OTP Windows build from erlang.org
  (which includes `:wx`) and the Microsoft Edge WebView2 Runtime. Each
  failure exits with status 1 and one line, as on Linux, for example:

    * `mix ui.run windows runs only on Windows; this machine is ...`
    * `cannot open a desktop window: the Microsoft Edge WebView2 Runtime is
      not installed; install the Evergreen WebView2 Runtime from
      https://developer.microsoft.com/microsoft-edge/webview2/`

  ## Hot reload

  In `MIX_ENV=dev` (the default) the task also starts
  `LiveViewNative.UI.HotReload`. Save a file under the project's
  `elixirc_paths` and every open page shows the change in about a second,
  on the same screen and with the same values. Apps need no code and no
  config for it. See `docs/adr/R-095.md`.

    * A compile error keeps the app running on the old code and is shown
      in a panel over the current screen until the next successful
      compile. The panel's "Hide" button (hotkey `Escape`) hides it.
    * A change of a screen host's `:screens`, `:widgets`, `:transition` or
      `:path`, of a screen's `use LiveViewNative.UI.Screen` options, or the
      removal of a module an open page uses, restarts the app instead:
      every page goes to the manifest's `start` path with fresh state. The
      reason is printed and announced.
    * A change of `mix.exs` or `config/*.exs` is not applied; stop and
      start `mix ui.run` again.

  In a terminal the task reads single keys:

    * `r` - reload now
    * `R` - restart the app with fresh state (first screen, empty history,
      initial values)
    * `h` - print the key list
    * `q` - stop the app

  These are keys of the terminal, never hotkeys inside the app. Under
  `iex -S mix ui.run`, or when the input is not a terminal, no keys are
  read; call `LiveViewNative.UI.HotReload.reload/0` and `restart/0`
  instead.

  ## Options

    * `--halt` - return once the app has started, instead of running until
      stopped.
    * `--no-hot-reload` - start without hot reload and without reading
      keys, exactly as in other Mix envs.
  """
  use Mix.Task

  alias LiveViewNative.UI.{Build, Project, Target}

  @usage "usage: mix ui.run [web|linux|windows|macos|android|ios] [--halt] [--no-hot-reload]"

  @impl Mix.Task
  def run(args) do
    {target, opts} = parse_args(args)

    Mix.Task.run("compile")
    project = load_project!()
    hot_reload = Mix.env() == :dev and Keyword.get(opts, :hot_reload, true)
    hot_reload_notice(target, hot_reload)

    case Build.plan(project, target, mode: :run, no_halt: not opts[:halt], hot_reload: hot_reload) do
      {:ok, steps} -> Build.execute(steps, command: "mix ui.run #{target}")
      {:error, message} -> Mix.raise(message)
    end
  end

  @doc false
  # Prints that hot reload is off when it would have been on for a desktop
  # target (docs/adr/R-041.md, D8). Build.plan/3 ignores it there.
  @spec hot_reload_notice(Target.t(), boolean()) :: :ok
  def hot_reload_notice(target, hot_reload) do
    if hot_reload and Target.family(target) == :desktop do
      Mix.shell().info("Hot reload is off for desktop targets")
    end

    :ok
  end

  @doc false
  # Returns {target, opts}, or raises Mix.Error with the usage or the
  # platform error.
  @spec parse_args([String.t()]) :: {Target.t(), keyword()}
  def parse_args(args) do
    {opts, argv, invalid} =
      OptionParser.parse(args, strict: [halt: :boolean, hot_reload: :boolean])

    if invalid != [], do: Mix.raise(@usage)

    name =
      case argv do
        [] -> "web"
        [name] -> name
        _ -> Mix.raise(@usage)
      end

    case Target.parse(name) do
      {:ok, target} -> {target, Keyword.put_new(opts, :halt, false)}
      {:error, message} -> Mix.raise(message)
    end
  end

  @doc false
  # Loads the manifest of the current Mix project, or raises Mix.Error with
  # one line per error.
  @spec load_project!() :: Project.t()
  def load_project! do
    case Project.load(Mix.Project.config()) do
      {:ok, project} ->
        project

      {:error, errors} ->
        Mix.raise("invalid ui: manifest in mix.exs\n" <> Project.format_errors(errors))
    end
  end
end
