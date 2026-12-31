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
    * `:linux` in `mode: :run` follows the desktop steps below: the app runs
      in one native window with a WebView (`docs/adr/R-041.md`).
    * `:linux` in `mode: :package`, `:windows`, `:macos`, `:android` and
      `:ios` are not built yet. `plan/3` returns `{:error, message}` naming
      the roadmap item that adds each one.

  A later packaging item adds its platform as a clause of `plan/3` and new
  step kinds to `execute/1`. It does not write a new Mix task.

  ## Desktop runtime

  A desktop target runs these steps, in this order:

      {:require_host, target}
      {:put_env, :live_view_native, :target, target}
      {:put_env, :live_view_native, :project, project}
      {:desktop_runtime, app}
      {:start_app, app}
      {:open_window, app}
      {:await_window}            # left out with no_halt: false

  `{:desktop_runtime, app}` starts `LiveViewNative.UI.Desktop.start/1`
  **before** `{:start_app, app}`, because the runtime refuses an endpoint
  that already runs (`docs/adr/R-038.md`). The endpoint is served on a
  random loopback port behind a per-launch token, so
  `{:serve_endpoints, app}` is not used, and the `http:` config of the
  endpoint is ignored. Hot reload is not used on desktop either: the
  `:hot_reload` option of `plan/3` is ignored.

  The steps find each other through the default registered names: the
  runtime is `LiveViewNative.UI.Desktop` and the window is
  `LiveViewNative.UI.Window`. So one VM runs one desktop app through this
  module.

  `{:await_window}` returns when the window closes and then stops the
  runtime, so `mix ui.run linux` exits with status 0. Inside IEx it returns
  at once and a separate process does the same work when the window closes.

  WebKitGTK can abort the VM in a C `atexit` handler once a WebView has been
  destroyed. When the window uses the default `:wx` backend, the VM
  therefore halts without running C `atexit` handlers, keeping the exit
  status.

  The steps are the same for every desktop target. Only the targets in
  `@desktop_run_targets` (`:linux` today) are enabled; Windows and macOS are
  added by R-043 and R-044.

  ## Steps

    * `{:require_host, target}` - fails unless this machine runs the
      operating system of `target`. A desktop target runs only on its own
      system.
    * `{:put_env, :live_view_native, key, value}` - writes the application
      env, persistently.
    * `{:serve_endpoints, app}` - turns the HTTP server of `app`'s Phoenix
      endpoints on, as `mix phx.server` does.
    * `{:desktop_runtime, app}` - loads the runtime config (`mix
      app.config`), starts Cowboy and Ranch, then starts
      `LiveViewNative.UI.Desktop` for the single Phoenix endpoint of `app`,
      at the manifest `start` path. `app` itself is not started. Fails when
      `app` has no endpoint or more than one.
    * `{:start_app, app}` - starts the app (`mix app.start`) and makes sure
      it runs afterwards, also when `app.start` already ran in this VM.
    * `{:open_window, app}` - opens `LiveViewNative.UI.Window` on the
      runtime's URL, titled with the manifest `name`, with the default size
      and minimum size. When it cannot open, the runtime is stopped and the
      step fails with one line naming the cause.
    * `{:await_window}` - waits until the window closes, then stops the
      runtime.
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

  require Logger

  alias LiveViewNative.UI.{Desktop, HotReload, Project, Target, Window}
  alias LiveViewNative.UI.HotReload.KeyReader

  @type mode :: :run | :package
  @type step ::
          {:require_host, Target.t()}
          | {:put_env, :live_view_native, :target | :project, term()}
          | {:serve_endpoints, atom()}
          | {:desktop_runtime, atom()}
          | {:start_app, atom()}
          | {:open_window, atom()}
          | {:await_window}
          | {:print_url, String.t()}
          | {:no_halt}
          | {:hot_reload, atom()}
          | {:read_keys}
          | {:require_mix_env, :prod}
          | {:release, atom()}
          | {:patch_sys_config, atom(), String.t(), keyword()}

  # The desktop targets whose `mode: :run` is enabled. R-043 and R-044 add
  # :windows and :macos here and remove their @not_yet entries.
  @desktop_run_targets [:linux]

  # Each entry is removed by the roadmap item that builds the platform.
  @not_yet %{
    windows: "windows is not available yet; it is added by R-043",
    macos: "macos is not available yet; it is added by R-044",
    android: "android is not available yet; it is added by R-087",
    ios: "ios is not available yet; it is added by R-088"
  }

  # Packaging of a desktop target whose run is already enabled.
  @not_yet_package %{
    linux: "linux packaging is not available yet; it is added by R-042"
  }

  @host_names %{linux: "Linux", windows: "Windows", macos: "macOS"}
  @wx_exit_guard_key {__MODULE__, :wx_exit_guard}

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
      `true` only in `MIX_ENV=dev` and without `--no-hot-reload`. Desktop
      targets ignore it.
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

  def plan(%Project{} = project, target, opts) when target in @desktop_run_targets do
    case Keyword.fetch!(opts, :mode) do
      :run -> {:ok, desktop_run(project, target, opts)}
      :package -> {:error, Map.fetch!(@not_yet_package, target)}
    end
  end

  def plan(%Project{}, target, opts) when is_map_key(@not_yet, target) do
    case Keyword.fetch!(opts, :mode) do
      mode when mode in [:run, :package] -> {:error, Map.fetch!(@not_yet, target)}
    end
  end

  # The run steps of every desktop target. Nothing here is specific to one
  # operating system; `:hot_reload` is ignored (docs/adr/R-041.md, D1).
  defp desktop_run(project, target, opts) do
    await = if Keyword.get(opts, :no_halt, true), do: [{:await_window}], else: []

    [
      {:require_host, target},
      {:put_env, :live_view_native, :target, target},
      {:put_env, :live_view_native, :project, Project.to_env(project)},
      {:desktop_runtime, project.app},
      {:start_app, project.app},
      {:open_window, project.app}
    ] ++ await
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

  # `app.start` runs once per VM, so the app is also started directly: after
  # a stop (as in the counter's desktop test) it would stay down otherwise.
  defp run_step({:start_app, app}) do
    Mix.Task.run("app.start")

    case Application.ensure_all_started(app) do
      {:ok, _} -> :ok
      {:error, reason} -> Mix.raise("#{app} did not start: #{inspect(reason)}")
    end
  end

  defp run_step({:require_host, target}) do
    case check_host(target, host_os()) do
      :ok -> :ok
      {:error, message} -> Mix.raise(message)
    end
  end

  defp run_step({:desktop_runtime, app}) do
    endpoint = desktop_endpoint!(app, endpoints(app))

    # Runtime config (config/runtime.exs) is loaded first, so it cannot
    # override the endpoint env the runtime writes (`server: false`, the
    # loopback url and origin) when {:start_app, app} runs.
    Mix.Task.run("app.config")

    # The runtime's listener needs Cowboy and Ranch; the app itself must
    # not start before the runtime.
    case Application.ensure_all_started(:plug_cowboy) do
      {:ok, _} -> :ok
      {:error, reason} -> Mix.raise("the desktop runtime did not start: #{inspect(reason)}")
    end

    case Desktop.start(endpoint: endpoint, start: Project.current().start) do
      {:ok, _desktop} ->
        :ok

      {:error, :endpoint_already_started} ->
        Mix.raise(
          "the endpoint #{inspect(endpoint)} is already running; a desktop target " <>
            "starts it after the loopback runtime (stop the app first)"
        )

      {:error, reason} ->
        Mix.raise("the desktop runtime did not start: #{inspect(reason)}")
    end
  end

  defp run_step({:open_window, _app}) do
    desktop = Desktop.info(Desktop)

    case Window.open(url: desktop, title: Project.current().name) do
      {:ok, window} ->
        if window.backend == Window.WxBackend, do: install_wx_exit_guard()
        Mix.shell().info(~s(Opened window "#{window.title}"))

      {:error, reason} ->
        Desktop.stop(Desktop)
        Mix.raise(window_error(reason))
    end
  end

  defp run_step({:await_window}) do
    if Code.ensure_loaded?(IEx) and IEx.started?() do
      {:ok, _} = Task.start(fn -> await_window(:log) end)
      Mix.shell().info("The window stays open; closing it stops the desktop runtime")
    else
      await_window(:raise)
    end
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

  # -- desktop helpers (docs/adr/R-041.md) -----------------------------------------

  @doc false
  # Whether a desktop `target` can run on a machine whose `:os.type()` is
  # `os_type`. Pure. The message is one line.
  @spec check_host(Target.t(), {atom(), atom()}) :: :ok | {:error, String.t()}
  def check_host(:linux, {:unix, :linux}), do: :ok
  def check_host(:windows, {:win32, _}), do: :ok
  def check_host(:macos, {:unix, :darwin}), do: :ok

  def check_host(target, os_type) when is_map_key(@host_names, target) do
    {:error,
     "mix ui.run #{target} runs only on #{Map.fetch!(@host_names, target)}; " <>
       "this machine is #{inspect(os_type)}"}
  end

  @doc false
  # `:os.type()`, unless the test-only `config :live_view_native, :host_os`
  # is set.
  @spec host_os() :: {atom(), atom()}
  def host_os, do: Application.get_env(:live_view_native, :host_os, :os.type())

  @doc false
  # The single endpoint a desktop target serves. Raises Mix.Error with one
  # line for zero endpoints or more than one.
  @spec desktop_endpoint!(atom(), [module()]) :: module()
  def desktop_endpoint!(_app, [endpoint]), do: endpoint

  def desktop_endpoint!(app, []) do
    Mix.raise(
      "mix ui.run: #{inspect(app)} has no Phoenix endpoint; a desktop target needs exactly one"
    )
  end

  def desktop_endpoint!(app, endpoints) when is_list(endpoints) do
    names = Enum.map_join(endpoints, ", ", &inspect/1)

    Mix.raise(
      "mix ui.run: #{inspect(app)} has #{length(endpoints)} Phoenix endpoints (#{names}); " <>
        "a desktop target needs exactly one"
    )
  end

  # One line per Window.open/1 error. No message holds the URL or the token.
  defp window_error(:unsupported),
    do: "cannot open a desktop window: " <> Window.unsupported_reason()

  defp window_error({:backend, reason}),
    do: "the desktop window failed to open: " <> inspect(reason)

  defp window_error(:already_started), do: "a desktop window is already open in this VM"

  defp window_error([_ | _] = errors) do
    "invalid window options: " <>
      Enum.map_join(errors, "; ", fn %{field: field, message: message} ->
        "#{field} #{message}"
      end)
  end

  defp window_error(other), do: "the desktop window failed to open: " <> inspect(other)

  @doc false
  # Waits until the window `LiveViewNative.UI.Window` closes, then stops the
  # runtime `LiveViewNative.UI.Desktop`. A window that stopped for another
  # reason than a close raises Mix.Error (`:raise`) or logs a warning
  # (`:log`). Works from any process: the window process is monitored, and
  # the owner's `{:lvn_window, _, :closed}` message is accepted too.
  @spec await_window(:raise | :log) :: :ok
  def await_window(on_crash) when on_crash in [:raise, :log] do
    case Process.whereis(Window) do
      nil ->
        Desktop.stop(Desktop)

      pid ->
        ref = Process.monitor(pid)
        reason = wait_for_close(ref)
        flush_closed()
        Desktop.stop(Desktop)
        window_stopped(reason, on_crash)
    end
  end

  defp wait_for_close(ref) do
    receive do
      {:lvn_window, _window, :closed} ->
        # The window exits :normal right after the message.
        receive do
          {:DOWN, ^ref, :process, _, reason} -> reason
        after
          5_000 ->
            Process.demonitor(ref, [:flush])
            :normal
        end

      {:DOWN, ^ref, :process, _, reason} ->
        reason
    end
  end

  defp flush_closed do
    receive do
      {:lvn_window, _window, :closed} -> flush_closed()
    after
      0 -> :ok
    end
  end

  defp window_stopped(reason, _on_crash)
       when reason in [:normal, :shutdown] or
              (is_tuple(reason) and tuple_size(reason) == 2 and elem(reason, 0) == :shutdown),
       do: :ok

  defp window_stopped(reason, on_crash) do
    # The window process redacts backend reasons before it exits.
    message = "the desktop window stopped unexpectedly: " <> inspect(reason)

    case on_crash do
      :raise -> Mix.raise(message)
      :log -> Logger.warning(message)
    end

    :ok
  end

  @doc false
  # Makes the VM halt without C atexit handlers, keeping the exit status:
  # WebKitGTK aborts the VM in its atexit handler once a WebView has been
  # destroyed (docs/adr/R-041.md, D7). Registered once per VM.
  @spec install_wx_exit_guard() :: :ok
  def install_wx_exit_guard do
    unless :persistent_term.get(@wx_exit_guard_key, false) do
      :persistent_term.put(@wx_exit_guard_key, true)

      System.at_exit(fn status ->
        # Lets the stdio port write the last lines before the halt.
        Process.sleep(100)
        :erlang.halt(status, flush: false)
      end)
    end

    :ok
  end

  @doc false
  # Whether install_wx_exit_guard/0 has run in this VM. For tests.
  @spec wx_exit_guard_installed?() :: boolean()
  def wx_exit_guard_installed?, do: :persistent_term.get(@wx_exit_guard_key, false)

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
