defmodule Mix.Tasks.Ui.Package do
  @shortdoc "Packages the app for a platform"

  @moduledoc """
  Packages the app for a platform.

      MIX_ENV=prod mix ui.package web
      MIX_ENV=prod mix ui.package linux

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
  `mix ui.package web` and `mix ui.package linux` fail unless they run with
  `MIX_ENV=prod`. An app may add this to its `mix.exs` to make `prod` the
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

  ## Other platforms

  The other platforms are not available yet. The task exits with status 1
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
