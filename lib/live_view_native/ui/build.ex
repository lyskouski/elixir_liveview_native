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
    * `:linux` in `mode: :package` follows the desktop package steps below:
      a self-contained release in a tarball with a `.desktop` entry
      (`docs/adr/R-042.md`).
    * `:windows` in `mode: :run` follows the same desktop steps as `:linux`:
      the app runs in one native window with a WebView2 (Microsoft Edge)
      WebView (`docs/adr/R-043.md`).
    * `:windows` in `mode: :package` follows the desktop package steps
      below: a self-contained release in a zip with a `.cmd` launcher
      (`docs/adr/R-043.md`).
    * `:macos`, `:android` and `:ios` are not built yet.
      `plan/3` returns `{:error, message}` naming the roadmap item that adds
      each one.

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
  runtime, so `mix ui.run linux` and `mix ui.run windows` exit with status
  0. Inside IEx it returns
  at once and a separate process does the same work when the window closes.

  WebKitGTK can abort the VM in a C `atexit` handler once a WebView has been
  destroyed. When the window uses the default `:wx` backend, the VM
  therefore halts without running C `atexit` handlers, keeping the exit
  status.

  The steps are the same for every desktop target. Only the targets in
  `@desktop_run_targets` (`:linux` and `:windows`) are enabled; macOS is
  added by R-044.

  The step bodies are in `LiveViewNative.UI.Desktop.Launcher`, which a
  packaged app runs without Mix. This module only adds the Mix parts
  (`mix app.config`, `mix app.start`, the shell and `Mix.raise/1`).

  ## Desktop package

  `:linux` in `mode: :package` runs these steps, in this order:

      {:require_host, :linux}
      {:require_mix_env, :prod}
      {:put_env, :live_view_native, :target, :linux}
      {:put_env, :live_view_native, :project, project}
      {:desktop_release, :linux, app, version}
      {:patch_desktop_sys_config, :linux, app, version, [target: :linux, project: project]}
      {:linux_files, project}
      {:linux_tarball, app, version}

  `:windows` in `mode: :package` runs these steps, in this order:

      {:require_host, :windows}
      {:require_mix_env, :prod}
      {:put_env, :live_view_native, :target, :windows}
      {:put_env, :live_view_native, :project, project}
      {:desktop_release, :windows, app, version}
      {:patch_desktop_sys_config, :windows, app, version, [target: :windows, project: project]}
      {:windows_files, project}
      {:windows_zip, app, version}

  The Linux package is started with `bin/<app>-desktop` and the Windows
  package with `bin\\<app>-desktop.cmd`. Both run
  `LiveViewNative.UI.Desktop.Launcher.run/1` under `bin/<app> eval`
  (`bin\\<app>.bat eval` on Windows), so the app starts after the desktop
  runtime. `config/runtime.exs` is not
  evaluated in the package; missing endpoint secrets are generated per
  launch (`docs/adr/R-042.md`, D2 and D4).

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
    * `{:desktop_release, target, app, version}` - deletes
      `_build/<env>/ui/<target>/<app>-<version>/`, then writes the default
      release there (`mix release --path`), with ERTS. Fails when the
      release has no ERTS (`erts-*/bin/erl.exe` on Windows,
      `erts-*/bin/beam.smp` elsewhere) or no `:wx` application. On
      `:windows` it also fails when `lib/wx-*/priv/wxe_driver.dll` is
      missing, and copies `WebView2Loader.dll` from the Erlang/OTP
      installation into `lib/wx-*/priv` when the release lacks it. It
      fails when neither has it.
    * `{:patch_desktop_sys_config, target, app, version, entries}` - merges
      `entries` into the `:live_view_native` entry of that release's
      `sys.config`, removes the runtime config provider from it and deletes
      `releases/<version>/runtime.exs`, so `config/runtime.exs` is not
      evaluated.
    * `{:linux_files, project}` - writes `bin/<app>-desktop`,
      `share/applications/<id>.desktop` and the icon
      `share/icons/hicolor/scalable/apps/<id>.svg` into that release
      (`LiveViewNative.UI.Package.Linux`).
    * `{:linux_tarball, app, version}` - writes the release directory to
      `_build/<env>/ui/linux/<app>-<version>-linux-<arch>.tar.gz` and prints
      the path as the last line.
    * `{:windows_files, project}` - writes `bin\\<app>-desktop.cmd` and the
      icon `share\\icons\\<id>.svg` into that release
      (`LiveViewNative.UI.Package.Windows`).
    * `{:windows_zip, app, version}` - writes the release folder to
      `_build/<env>/ui/windows/<app>-<version>-windows-<arch>.zip` and
      prints the path, with forward slashes, as the last line.
  """

  alias LiveViewNative.UI.{HotReload, Project, Target}
  alias LiveViewNative.UI.Desktop.Launcher
  alias LiveViewNative.UI.HotReload.KeyReader
  alias LiveViewNative.UI.Package.{Linux, Windows}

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
          | {:desktop_release, Target.t(), atom(), String.t()}
          | {:patch_desktop_sys_config, Target.t(), atom(), String.t(), keyword()}
          | {:linux_files, Project.t()}
          | {:linux_tarball, atom(), String.t()}
          | {:windows_files, Project.t()}
          | {:windows_zip, atom(), String.t()}

  # The desktop targets whose `mode: :run` is enabled. R-044 adds :macos
  # here and removes its @not_yet entry.
  @desktop_run_targets [:linux, :windows]

  # The desktop targets whose `mode: :package` is enabled.
  @desktop_package_targets [:linux, :windows]

  # Each entry is removed by the roadmap item that builds the platform.
  @not_yet %{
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
      :package when target in @desktop_package_targets -> {:ok, desktop_package(project, target)}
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

  # The package steps of a desktop target (docs/adr/R-042.md, D1). Only
  # {:linux_files, _} and {:linux_tarball, _, _} are specific to Linux.
  defp desktop_package(project, :linux) do
    env = Project.to_env(project)

    [
      {:require_host, :linux},
      {:require_mix_env, :prod},
      {:put_env, :live_view_native, :target, :linux},
      {:put_env, :live_view_native, :project, env},
      {:desktop_release, :linux, project.app, project.version},
      {:patch_desktop_sys_config, :linux, project.app, project.version,
       [target: :linux, project: env]},
      {:linux_files, project},
      {:linux_tarball, project.app, project.version}
    ]
  end

  # Only {:windows_files, _} and {:windows_zip, _, _} are specific to
  # Windows (docs/adr/R-043.md, D1).
  defp desktop_package(project, :windows) do
    env = Project.to_env(project)

    [
      {:require_host, :windows},
      {:require_mix_env, :prod},
      {:put_env, :live_view_native, :target, :windows},
      {:put_env, :live_view_native, :project, env},
      {:desktop_release, :windows, project.app, project.version},
      {:patch_desktop_sys_config, :windows, project.app, project.version,
       [target: :windows, project: env]},
      {:windows_files, project},
      {:windows_zip, project.app, project.version}
    ]
  end

  @doc """
  Runs the steps returned by `plan/3`, in order.

  Errors are raised with `Mix.raise/1`, so a Mix task exits with status 1.

  ## Options

    * `:command` - the command as the user typed it, such as
      `"mix ui.package linux"`. The host check and the `MIX_ENV` check name
      it in their messages. Without it they name `mix ui.run <target>` and
      `mix ui.package web`.
  """
  @spec execute([step()], keyword()) :: :ok
  def execute(steps, opts \\ []) when is_list(steps) and is_list(opts) do
    command = Keyword.get(opts, :command)

    steps
    |> Enum.map(&with_command(&1, command))
    |> Enum.each(&run_step/1)
  end

  # The checks whose message names the command get it in an internal form.
  defp with_command({:require_host, target}, command),
    do: {:require_host, target, command || "mix ui.run #{target}"}

  defp with_command({:require_mix_env, env}, command),
    do: {:require_mix_env, env, command || "mix ui.package web"}

  defp with_command(step, _command), do: step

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
    ok!(Launcher.start_app(app))
  end

  defp run_step({:require_host, target, command}) do
    ok!(Launcher.check_host(command, target, host_os()))
  end

  defp run_step({:desktop_runtime, app}) do
    endpoint = desktop_endpoint!(app, endpoints(app))

    # Runtime config (config/runtime.exs) is loaded first, so it cannot
    # override the endpoint env the runtime writes (`server: false`, the
    # loopback url and origin) when {:start_app, app} runs.
    Mix.Task.run("app.config")

    # The runtime's listener needs Cowboy and Ranch; the app itself must
    # not start before the runtime.
    ok!(Launcher.start_runtime(endpoint, Project.current().start))
  end

  defp run_step({:open_window, _app}) do
    {:ok, window} = ok!(Launcher.open_window(Project.current().name))
    Mix.shell().info(~s(Opened window "#{window.title}"))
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

  defp run_step({:require_mix_env, env, command}) do
    if Mix.env() != env do
      Mix.raise("#{command} must run with MIX_ENV=#{env}")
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

  # A fresh directory per desktop target, so nothing of an earlier web or
  # desktop build goes into the package (docs/adr/R-042.md, D2).
  defp run_step({:desktop_release, target, app, version}) do
    dir = desktop_dir(target, app, version)
    command = "mix ui.package #{target}"
    File.rm_rf!(dir)
    # No name: an app without a `releases:` key has only the default release,
    # and `mix release <name>` refuses it.
    Mix.Task.run("release", ["--path", dir, "--overwrite"])

    if Path.wildcard(Path.join([dir, "erts-*", "bin", erts_marker(target)])) == [] do
      Mix.raise("#{command}: the release has no ERTS")
    end

    if Path.wildcard(Path.join([dir, "lib", "wx-*", "ebin"])) == [] do
      Mix.raise("#{command}: the release has no :wx application (#{wx_fix(target)})")
    end

    if target == :windows, do: check_windows_wx!(dir, command)
    :ok
  end

  defp run_step({:patch_desktop_sys_config, target, app, version, entries}) do
    releases = Path.join([desktop_dir(target, app, version), "releases", version])
    sys_config = Path.join(releases, "sys.config")

    patch_sys_config(sys_config, entries)
    update_sys_config(sys_config, &drop_runtime_config/1)
    File.rm_rf!(Path.join(releases, "runtime.exs"))
    :ok
  end

  defp run_step({:linux_files, %Project{} = project}) do
    dir = desktop_dir(:linux, project.app, project.version)

    case Linux.write_files(project, dir) do
      :ok -> :ok
      {:error, line} -> Mix.raise("mix ui.package linux: " <> line)
    end
  end

  defp run_step({:linux_tarball, app, version}) do
    arch =
      case Linux.arch(to_string(:erlang.system_info(:system_architecture))) do
        {:ok, arch} -> arch
        {:error, line} -> Mix.raise(line)
      end

    paths = Linux.paths(Mix.Project.build_path(), {app, version}, arch)

    case Linux.write_tarball(paths.dir, paths.top, paths.tarball) do
      :ok -> Mix.shell().info(Path.relative_to_cwd(paths.tarball))
      {:error, line} -> Mix.raise("mix ui.package linux: " <> line)
    end
  end

  defp run_step({:windows_files, %Project{} = project}) do
    dir = desktop_dir(:windows, project.app, project.version)

    case Windows.write_files(project, dir) do
      :ok -> :ok
      {:error, line} -> Mix.raise("mix ui.package windows: " <> line)
    end
  end

  defp run_step({:windows_zip, app, version}) do
    arch =
      case Windows.arch(windows_arch_input()) do
        {:ok, arch} -> arch
        {:error, line} -> Mix.raise(line)
      end

    paths = Windows.paths(Mix.Project.build_path(), {app, version}, arch)

    case Windows.write_zip(paths.dir, paths.top, paths.zip) do
      :ok -> Mix.shell().info(zip_line(paths.zip))
      {:error, line} -> Mix.raise("mix ui.package windows: " <> line)
    end
  end

  defp windows_arch_input do
    %{
      system_architecture: to_string(:erlang.system_info(:system_architecture)),
      wordsize: :erlang.system_info(:wordsize),
      processor_architecture: System.get_env("PROCESSOR_ARCHITECTURE", "")
    }
  end

  # The last line of `mix ui.package windows`: relative, with forward
  # slashes on every system.
  defp zip_line(zip), do: zip |> Path.relative_to_cwd() |> String.replace("\\", "/")

  # A Windows ERTS starts through erl.exe and keeps the emulator in
  # beam.smp.dll, so it has no beam.smp (docs/adr/R-043.md, D2).
  defp erts_marker(:windows), do: "erl.exe"
  defp erts_marker(_target), do: "beam.smp"

  defp wx_fix(:windows),
    do: "install the Erlang/OTP Windows build from erlang.org, which includes wx"

  defp wx_fix(_target), do: "install erlang-wx or an OTP build with wx"

  # The wx driver and the WebView2 loader are checked before any zip is
  # written (docs/adr/R-043.md, D2).
  defp check_windows_wx!(dir, command) do
    case Path.wildcard(Path.join([dir, "lib", "wx-*", "priv", "wxe_driver.dll"])) do
      [] ->
        Mix.raise(
          "#{command}: the release has no lib/wx-*/priv/wxe_driver.dll; " <>
            "this OTP build's wx has no Windows driver"
        )

      [driver | _] ->
        otp_root = to_string(:code.root_dir())

        case Windows.locate_loader(dir, otp_root) do
          {:in_release, _path} ->
            :ok

          {:copy_from, source} ->
            File.cp!(source, Path.join(Path.dirname(driver), "WebView2Loader.dll"))

          :missing ->
            Mix.raise(
              "#{command}: no WebView2Loader.dll in the release or in the Erlang/OTP " <>
                "installation at #{otp_root}; wx needs an OTP build with WebView2 (wxWebViewEdge)"
            )
        end
    end
  end

  defp desktop_dir(target, app, version) do
    Path.join([Mix.Project.build_path(), "ui", Atom.to_string(target), "#{app}-#{version}"])
  end

  defp ok!(:ok), do: :ok
  defp ok!({:ok, _} = ok), do: ok
  defp ok!({:error, line}), do: Mix.raise(line)

  @doc false
  # Removes the runtime config provider (`config_provider_init` under
  # `:elixir`) from a sys.config term, so config/runtime.exs is not
  # evaluated when the release boots (docs/adr/R-042.md, D2). Pure.
  @spec drop_runtime_config(list()) :: list()
  def drop_runtime_config(config) when is_list(config) do
    case List.keyfind(config, :elixir, 0) do
      {:elixir, elixir} when is_list(elixir) ->
        if Keyword.has_key?(elixir, :config_provider_init) do
          List.keystore(
            config,
            :elixir,
            0,
            {:elixir, Keyword.delete(elixir, :config_provider_init)}
          )
        else
          config
        end

      _ ->
        config
    end
  end

  @doc false
  # Merges `entries` into the :live_view_native entry of the sys.config at
  # `path` and writes it back. Raises Mix.Error naming the path when the file
  # is missing or is not one list term.
  @spec patch_sys_config(Path.t(), keyword()) :: :ok
  def patch_sys_config(path, entries) do
    update_sys_config(path, fn config ->
      current =
        case List.keyfind(config, :live_view_native, 0) do
          {_, kw} when is_list(kw) -> kw
          _ -> []
        end

      List.keystore(
        config,
        :live_view_native,
        0,
        {:live_view_native, Keyword.merge(current, entries)}
      )
    end)
  end

  # Reads the sys.config at `path`, applies `fun` to its list and writes it
  # back. Raises Mix.Error naming the path when the file is missing or is
  # not one list term.
  defp update_sys_config(path, fun) do
    config =
      case :file.consult(String.to_charlist(path)) do
        {:ok, [config]} when is_list(config) -> config
        _ -> Mix.raise("cannot update #{path}: expected a sys.config holding one list")
      end

    data = :unicode.characters_to_binary(:io_lib.format(~c"~tp.~n", [fun.(config)]))
    File.write!(path, data)
  end

  # -- desktop helpers (docs/adr/R-041.md) -----------------------------------------
  #
  # The bodies are in LiveViewNative.UI.Desktop.Launcher, which runs without
  # Mix in a packaged app (docs/adr/R-042.md, D3). These wrappers keep the
  # names and the Mix.Error raises of `mix ui.run`.

  @doc false
  # Whether a desktop `target` can run on a machine whose `:os.type()` is
  # `os_type`. Pure. The message is one line and names `mix ui.run`.
  @spec check_host(Target.t(), {atom(), atom()}) :: :ok | {:error, String.t()}
  def check_host(target, os_type),
    do: Launcher.check_host("mix ui.run #{target}", target, os_type)

  @doc false
  # `:os.type()`, unless the test-only `config :live_view_native, :host_os`
  # is set.
  @spec host_os() :: {atom(), atom()}
  defdelegate host_os, to: Launcher

  @doc false
  # The single endpoint a desktop target serves. Raises Mix.Error with one
  # line for zero endpoints or more than one.
  @spec desktop_endpoint!(atom(), [module()]) :: module()
  def desktop_endpoint!(app, endpoints) do
    {:ok, endpoint} = ok!(Launcher.desktop_endpoint(app, endpoints))
    endpoint
  end

  @doc false
  # Waits until the window `LiveViewNative.UI.Window` closes, then stops the
  # runtime `LiveViewNative.UI.Desktop`. A window that stopped for another
  # reason than a close raises Mix.Error (`:raise`) or logs a warning
  # (`:log`).
  @spec await_window(:raise | :log) :: :ok
  def await_window(on_crash), do: ok!(Launcher.await_window(on_crash))

  @doc false
  # Makes the VM halt without C atexit handlers, keeping the exit status
  # (docs/adr/R-041.md, D7). Registered once per VM.
  @spec install_wx_exit_guard() :: :ok
  defdelegate install_wx_exit_guard, to: Launcher

  @doc false
  # Whether install_wx_exit_guard/0 has run in this VM. For tests.
  @spec wx_exit_guard_installed?() :: boolean()
  defdelegate wx_exit_guard_installed?, to: Launcher

  @doc false
  # The Phoenix endpoints of `app`: its modules that export the functions
  # every `use Phoenix.Endpoint` module defines.
  @spec endpoints(atom()) :: [module()]
  defdelegate endpoints(app), to: Launcher
end
