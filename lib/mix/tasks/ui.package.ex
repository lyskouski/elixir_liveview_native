defmodule Mix.Tasks.Ui.Package do
  @shortdoc "Packages the app for a platform"

  @moduledoc """
  Packages the app for a platform.

      MIX_ENV=prod mix ui.package web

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
  `mix ui.package web` fails unless it runs with `MIX_ENV=prod`. An app may
  add this to its `mix.exs` to make `prod` the default for this task:

      def cli, do: [preferred_envs: ["ui.package": :prod]]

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
      {:ok, steps} -> Build.execute(steps)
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
