defmodule LiveViewNative.UI.Build do
  @moduledoc """
  The work behind `mix ui.run` and `mix ui.package`, as data.

  `plan/3` is a pure function. Given a validated `LiveViewNative.UI.Project`,
  a `LiveViewNative.UI.Target` and a mode, it returns the list of steps to
  run, or an error. It reads no file, env or process, so every platform rule
  is tested without compiling, starting or releasing anything. `execute/1`
  is the only part that does the work.

  ## Platforms

    * `:web` is built by this module. `mode: :run` starts the app with its
      HTTP server on and prints the URL of the start path. `mode: :package`
      builds a Mix release in `MIX_ENV=prod` and writes the target and the
      manifest into its `sys.config`.
    * `:linux`, `:windows`, `:macos`, `:android` and `:ios` are not built
      yet. `plan/3` returns `{:error, message}` naming the roadmap item that
      adds each one.

  A later packaging item adds its platform as a clause of `plan/3` and new
  step kinds to `execute/1`. It does not write a new Mix task.

  ## Desktop runtime

  When R-041 adds the `:linux`, `:windows` and `:macos` targets, their plan
  starts `LiveViewNative.UI.Desktop.start/1` **before** `{:start_app, app}`
  (the runtime refuses an endpoint that already runs) and the window loads
  the runtime's `url`. The endpoint is served on a random loopback port
  behind a per-launch token, so `{:serve_endpoints, app}` is not used for
  desktop. See `docs/adr/R-038.md`.

  ## Steps

    * `{:put_env, :live_view_native, key, value}` - writes the application
      env, persistently.
    * `{:serve_endpoints, app}` - turns the HTTP server of `app`'s Phoenix
      endpoints on, as `mix phx.server` does.
    * `{:start_app, app}` - starts the app (`mix app.start`).
    * `{:print_url, start}` - prints where the start screen is served.
    * `{:no_halt}` - keeps the VM running, unless IEx is running.
    * `{:hot_reload, app}` - starts `LiveViewNative.UI.HotReload` for
      `app` (`docs/adr/R-095.md`). Only in `mode: :run` with
      `hot_reload: true`.
    * `{:read_keys}` - replaces `{:no_halt}` when hot reload is on: in a
      terminal outside IEx it reads the `r`, `R`, `h` and `q` keys
      (`LiveViewNative.UI.HotReload.KeyReader`); otherwise it keeps the VM
      running as `{:no_halt}` does.
    * `{:require_mix_env, :prod}` - fails unless `MIX_ENV=prod`.
    * `{:release, app}` - runs `mix release` for the default release, which
      is named after `app` and versioned from the project `:version`.
    * `{:patch_sys_config, app, version, entries}` - merges `entries` into
      the `:live_view_native` entry of the release's `sys.config`.
  """

  alias LiveViewNative.UI.{HotReload, Project, Target}
  alias LiveViewNative.UI.HotReload.KeyReader

  @type mode :: :run | :package
  @type step ::
          {:put_env, :live_view_native, :target | :project, term()}
          | {:serve_endpoints, atom()}
          | {:start_app, atom()}
          | {:print_url, String.t()}
          | {:no_halt}
          | {:hot_reload, atom()}
          | {:read_keys}
          | {:require_mix_env, :prod}
          | {:release, atom()}
          | {:patch_sys_config, atom(), String.t(), keyword()}

  # Each entry is removed by the roadmap item that builds the platform.
  @not_yet %{
    linux: "linux is not available yet; it is added by R-041 and R-042",
    windows: "windows is not available yet; it is added by R-043",
    macos: "macos is not available yet; it is added by R-044",
    android: "android is not available yet; it is added by R-087",
    ios: "ios is not available yet; it is added by R-088"
  }

  @doc """
  Returns the steps that run (`mode: :run`) or package (`mode: :package`)
  `project` for `target`.

  Returns `{:error, message}` for a platform that is not built yet. The
  message names the roadmap item that adds it. A target outside
  `LiveViewNative.UI.Target.all/0` raises `FunctionClauseError`.

  ## Options

    * `:mode` - `:run` or `:package`. Required.
    * `:no_halt` - for `mode: :run`, whether to keep the VM running after
      the app starts. Defaults to `true`.
    * `:hot_reload` - for `mode: :run`, whether to add the
      `{:hot_reload, app}` step and to read keys (`{:read_keys}` instead of
      `{:no_halt}`). Defaults to `false`, which returns exactly the steps
      without hot reload. `mode: :package` ignores it. `mix ui.run` passes
      `true` only in `MIX_ENV=dev` and without `--no-hot-reload`.
  """
  @spec plan(Project.t(), Target.t(), keyword()) :: {:ok, [step(), ...]} | {:error, String.t()}
  def plan(%Project{} = project, :web, opts) do
    env = [
      {:put_env, :live_view_native, :target, :web},
      {:put_env, :live_view_native, :project, Project.to_env(project)}
    ]

    case Keyword.fetch!(opts, :mode) do
      :run ->
        hot_reload? = Keyword.get(opts, :hot_reload, false) == true
        no_halt? = Keyword.get(opts, :no_halt, true)

        halt =
          cond do
            not no_halt? -> []
            hot_reload? -> [{:read_keys}]
            true -> [{:no_halt}]
          end

        hot_reload = if hot_reload?, do: [{:hot_reload, project.app}], else: []

        {:ok,
         env ++
           [{:serve_endpoints, project.app}] ++
           hot_reload ++
           [
             {:start_app, project.app},
             {:print_url, project.start}
           ] ++ halt}

      :package ->
        {:ok,
         [{:require_mix_env, :prod}] ++
           env ++
           [
             {:release, project.app},
             {:patch_sys_config, project.app, project.version,
              [target: :web, project: Project.to_env(project)]}
           ]}
    end
  end

  def plan(%Project{}, target, opts) when is_map_key(@not_yet, target) do
    case Keyword.fetch!(opts, :mode) do
      mode when mode in [:run, :package] -> {:error, Map.fetch!(@not_yet, target)}
    end
  end

  @doc """
  Runs the steps returned by `plan/3`, in order.

  Errors are raised with `Mix.raise/1`, so a Mix task exits with status 1.
  """
  @spec execute([step()]) :: :ok
  def execute(steps) when is_list(steps) do
    Enum.each(steps, &run_step/1)
  end

  defp run_step({:put_env, app, key, value}) do
    Application.put_env(app, key, value, persistent: true)
  end

  defp run_step({:serve_endpoints, app}) do
    Application.put_env(:phoenix, :serve_endpoints, true, persistent: true)

    # An explicit `server: false` in the app's config wins over
    # :serve_endpoints, so each endpoint's own key is set too.
    for endpoint <- endpoints(app) do
      config = Application.get_env(app, endpoint, [])
      Application.put_env(app, endpoint, Keyword.put(config, :server, true), persistent: true)
    end
  end

  defp run_step({:start_app, _app}) do
    Mix.Task.run("app.start")
  end

  defp run_step({:print_url, start}) do
    app = Mix.Project.config()[:app]

    case endpoints(app) do
      [endpoint] -> Mix.shell().info("Running at " <> endpoint.url() <> start)
      _ -> Mix.shell().info("Running; start path " <> start)
    end
  end

  defp run_step({:no_halt}) do
    unless Code.ensure_loaded?(IEx) and IEx.started?() do
      Process.sleep(:infinity)
    end
  end

  # The endpoint config is not touched: views learn about a reload from
  # `HotReload` itself (docs/adr/R-095.md, Option 1B).
  defp run_step({:hot_reload, app}) do
    case HotReload.start(app: app) do
      {:ok, _pid} ->
        :ok

      {:error, {:already_started, _pid}} ->
        :ok

      {:error, :not_dev} ->
        Mix.shell().info("Hot reload is off: it runs only in MIX_ENV=dev")

      {:error, reason} ->
        Mix.shell().info("Hot reload is off: #{inspect(reason)}")
    end
  end

  defp run_step({:read_keys}) do
    iex? = Code.ensure_loaded?(IEx) and IEx.started?()

    case KeyReader.mode(iex?, KeyReader.terminal?()) do
      :keys ->
        if KeyReader.raw_mode() do
          Mix.shell().info(KeyReader.start_line())
        else
          Mix.shell().info(KeyReader.start_line() <> " (press Enter after each key)")
        end

        KeyReader.run(:stdio)
        # End of input (stdin closed): keep serving, as {:no_halt} does.
        Process.sleep(:infinity)

      :no_halt ->
        if iex?, do: Mix.shell().info(KeyReader.iex_line())
        run_step({:no_halt})
    end
  end

  defp run_step({:require_mix_env, env}) do
    if Mix.env() != env do
      Mix.raise("mix ui.package web must run with MIX_ENV=#{env}")
    end
  end

  defp run_step({:release, _app}) do
    Mix.Task.run("release", ["--overwrite"])
  end

  defp run_step({:patch_sys_config, app, version, entries}) do
    [Mix.Project.build_path(), "rel", Atom.to_string(app), "releases", version, "sys.config"]
    |> Path.join()
    |> patch_sys_config(entries)
  end

  @doc false
  # Merges `entries` into the :live_view_native entry of the sys.config at
  # `path` and writes it back. Raises Mix.Error naming the path when the file
  # is missing or is not one list term.
  @spec patch_sys_config(Path.t(), keyword()) :: :ok
  def patch_sys_config(path, entries) do
    config =
      case :file.consult(String.to_charlist(path)) do
        {:ok, [config]} when is_list(config) -> config
        _ -> Mix.raise("cannot update #{path}: expected a sys.config holding one list")
      end

    current =
      case List.keyfind(config, :live_view_native, 0) do
        {_, kw} when is_list(kw) -> kw
        _ -> []
      end

    config =
      List.keystore(
        config,
        :live_view_native,
        0,
        {:live_view_native, Keyword.merge(current, entries)}
      )

    data = :unicode.characters_to_binary(:io_lib.format(~c"~tp.~n", [config]))
    File.write!(path, data)
  end

  @doc false
  # The Phoenix endpoints of `app`: its modules that export the functions
  # every `use Phoenix.Endpoint` module defines.
  @spec endpoints(atom()) :: [module()]
  def endpoints(app) do
    _ = Application.load(app)

    for module <- Application.spec(app, :modules) || [],
        Code.ensure_loaded?(module),
        function_exported?(module, :config_change, 2),
        function_exported?(module, :url, 0),
        function_exported?(module, :__sockets__, 0),
        do: module
  end
end
