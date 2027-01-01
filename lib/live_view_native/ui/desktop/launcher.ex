defmodule LiveViewNative.UI.Desktop.Launcher do
  @moduledoc """
  Starts a desktop app without Mix (`docs/adr/R-042.md`, D3 to D5).

  A packaged desktop app runs `run/1` from its launcher script,
  `bin/<app>-desktop`, through `bin/<app> eval`:

      LiveViewNative.UI.Desktop.Launcher.run(:counter)

  `eval` boots only Kernel, STDLIB and Elixir, so no application of the app
  runs yet. `launch/2` then does, in this order:

    1. applies `LVN_LOG_LEVEL`, when it names a `Logger` level;
    2. checks that this machine runs the operating system of the release's
       target (`config :live_view_native, :target`);
    3. finds the app's single Phoenix endpoint;
    4. starts Cowboy and `LiveViewNative.UI.Desktop` for that endpoint, at
       the manifest `start` path, after it has filled in a per-launch
       `secret_key_base` and LiveView signing salt where the app config has
       none;
    5. starts the app, so its endpoint starts after the runtime;
    6. opens `LiveViewNative.UI.Window`, titled with the manifest `name`;
    7. waits until the window closes, then stops the runtime;
    8. stops the app.

  `run/2` halts the VM with status 0 afterwards. On the first failure it
  prints one line to stderr and halts with status 1. The lines are the same
  as those of `mix ui.run linux` and `mix ui.run windows`, and none holds
  the launch URL or its token.

  On Windows the launcher script is `bin\\<app>-desktop.cmd`, which runs the
  same call through `bin\\<app>.bat eval` (`docs/adr/R-043.md`).

  `mix ui.run` uses the same functions through `LiveViewNative.UI.Build`,
  so both entry points behave the same. No function in this module calls
  Mix.
  """

  require Logger

  alias LiveViewNative.UI.{Desktop, Project, Target, Window}

  @host_names %{linux: "Linux", windows: "Windows", macos: "macOS"}
  @wx_exit_guard_key {LiveViewNative.UI.Build, :wx_exit_guard}

  @doc """
  Runs `launch/2` and halts the VM: with status 0 after the window has
  closed, or with status 1 after printing the error line to stderr.

  ## Options

    * `:halt` - a function called with the exit status instead of halting
      the VM. For tests.
  """
  @spec run(atom(), keyword()) :: :ok | no_return()
  def run(app, opts \\ []) when is_atom(app) do
    halt = Keyword.get(opts, :halt, &halt/1)

    case launch(app, opts) do
      :ok ->
        halt.(0)

      {:error, line} ->
        IO.puts(:stderr, line)
        halt.(1)
    end

    :ok
  end

  @doc """
  Starts `app` in its desktop window and returns when the window has
  closed, with the runtime and the app stopped. Returns `{:error, line}` at
  the first step that fails, with the runtime stopped.

  Reads the target and the manifest from the application env
  (`LiveViewNative.UI.Target.current/0` and
  `LiveViewNative.UI.Project.current/0`), which a release gets from its
  `sys.config`.
  """
  @spec launch(atom(), keyword()) :: :ok | {:error, String.t()}
  def launch(app, _opts \\ []) when is_atom(app) do
    apply_log_level()
    target = Target.current()

    with :ok <- desktop_target(target),
         :ok <- check_host("mix ui.run #{target}", target, host_os()),
         project = Project.current(),
         {:ok, endpoint} <- desktop_endpoint(app, endpoints(app)),
         {:ok, _desktop} <- start_runtime(endpoint, project.start) do
      case run_app(app, project) do
        :ok ->
          _ = Application.stop(app)
          :ok

        {:error, _line} = error ->
          Desktop.stop(Desktop)
          _ = Application.stop(app)
          error
      end
    end
  end

  defp run_app(app, project) do
    with :ok <- start_app(app),
         # Logger's own start applies the app's configured level, so the
         # override is applied again once the app runs.
         :ok <- apply_log_level(),
         {:ok, _window} <- open_window(project.name) do
      await_window(:raise)
    end
  end

  defp desktop_target(target) do
    if Target.family(target) == :desktop do
      :ok
    else
      {:error,
       "this release is built for #{target}, not for a desktop target; " <>
         "package it with mix ui.package <linux|windows|macos>"}
    end
  end

  @doc false
  # Sets the Logger level from LVN_LOG_LEVEL when it names a level. An
  # unset or unknown value changes nothing.
  @spec apply_log_level() :: :ok
  def apply_log_level do
    value = System.get_env("LVN_LOG_LEVEL", "")

    case Enum.find(Logger.levels(), &(Atom.to_string(&1) == value)) do
      nil -> :ok
      level -> Logger.configure(level: level)
    end

    :ok
  end

  # -- the shared steps (also used by LiveViewNative.UI.Build) ----------------------

  @doc false
  # Whether a desktop `target` can run on a machine whose `:os.type()` is
  # `os_type`. Pure. `command` starts the one-line message, for example
  # "mix ui.run linux".
  @spec check_host(String.t(), Target.t(), {atom(), atom()}) :: :ok | {:error, String.t()}
  def check_host(_command, :linux, {:unix, :linux}), do: :ok
  def check_host(_command, :windows, {:win32, _}), do: :ok
  def check_host(_command, :macos, {:unix, :darwin}), do: :ok

  def check_host(command, target, os_type) when is_map_key(@host_names, target) do
    {:error,
     "#{command} runs only on #{Map.fetch!(@host_names, target)}; " <>
       "this machine is #{inspect(os_type)}"}
  end

  @doc false
  # `:os.type()`, unless the test-only `config :live_view_native, :host_os`
  # is set.
  @spec host_os() :: {atom(), atom()}
  def host_os, do: Application.get_env(:live_view_native, :host_os, :os.type())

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

  @doc false
  # The single endpoint a desktop target serves, or one line for zero
  # endpoints or more than one.
  @spec desktop_endpoint(atom(), [module()]) :: {:ok, module()} | {:error, String.t()}
  def desktop_endpoint(_app, [endpoint]), do: {:ok, endpoint}

  def desktop_endpoint(app, []) do
    {:error,
     "mix ui.run: #{inspect(app)} has no Phoenix endpoint; a desktop target needs exactly one"}
  end

  def desktop_endpoint(app, endpoints) when is_list(endpoints) do
    names = Enum.map_join(endpoints, ", ", &inspect/1)

    {:error,
     "mix ui.run: #{inspect(app)} has #{length(endpoints)} Phoenix endpoints (#{names}); " <>
       "a desktop target needs exactly one"}
  end

  @doc false
  # Starts Cowboy and Ranch, fills in missing endpoint secrets
  # (ensure_secrets/1), then the runtime LiveViewNative.UI.Desktop for
  # `endpoint` at `start`. The endpoint itself is not started.
  @spec start_runtime(module(), String.t()) :: {:ok, Desktop.t()} | {:error, String.t()}
  def start_runtime(endpoint, start) do
    with :ok <- start_cowboy() do
      ensure_secrets(endpoint)

      case Desktop.start(endpoint: endpoint, start: start) do
        {:ok, desktop} ->
          {:ok, desktop}

        {:error, :endpoint_already_started} ->
          {:error,
           "the endpoint #{inspect(endpoint)} is already running; a desktop target " <>
             "starts it after the loopback runtime (stop the app first)"}

        {:error, reason} ->
          {:error, "the desktop runtime did not start: #{inspect(reason)}"}
      end
    end
  end

  defp start_cowboy do
    case Application.ensure_all_started(:plug_cowboy) do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, "the desktop runtime did not start: #{inspect(reason)}"}
    end
  end

  @doc false
  # Puts a random `secret_key_base` and LiveView `signing_salt` into the
  # endpoint's application env where the app config has none, so a
  # packaged app needs no secret from its user (docs/adr/R-042.md, D4).
  # Values that are set are kept. The values are new for each launch and
  # are never logged.
  @spec ensure_secrets(module()) :: :ok
  def ensure_secrets(endpoint) do
    case Application.get_application(endpoint) do
      nil ->
        :ok

      otp_app ->
        config = Application.get_env(otp_app, endpoint, [])
        config = if is_list(config), do: config, else: []

        config =
          if Keyword.get(config, :secret_key_base) in [nil, ""],
            do: Keyword.put(config, :secret_key_base, random(64)),
            else: config

        live_view = Keyword.get(config, :live_view) || []

        config =
          if Keyword.get(live_view, :signing_salt) in [nil, ""],
            do:
              Keyword.put(config, :live_view, Keyword.put(live_view, :signing_salt, random(24))),
            else: config

        Application.put_env(otp_app, endpoint, config, persistent: true)
    end
  end

  defp random(bytes),
    do: bytes |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)

  @doc false
  # Starts `app` and everything it needs.
  @spec start_app(atom()) :: :ok | {:error, String.t()}
  def start_app(app) do
    case Application.ensure_all_started(app) do
      {:ok, _} -> :ok
      {:error, reason} -> {:error, "#{app} did not start: #{inspect(reason)}"}
    end
  end

  @doc false
  # Opens LiveViewNative.UI.Window on the runtime's URL, titled `title`. On
  # failure the runtime is stopped and one line names the cause.
  @spec open_window(String.t()) :: {:ok, Window.t()} | {:error, String.t()}
  def open_window(title) do
    desktop = Desktop.info(Desktop)

    case Window.open(url: desktop, title: title) do
      {:ok, window} ->
        if window.backend == Window.WxBackend, do: install_wx_exit_guard()
        {:ok, window}

      {:error, reason} ->
        Desktop.stop(Desktop)
        {:error, window_error(reason)}
    end
  end

  # One line per Window.open/1 error. No message holds the URL or the token.
  defp window_error(:unsupported),
    do: "cannot open a desktop window: " <> Window.unsupported_reason()

  # A Windows host without the WebView2 Runtime (docs/adr/R-043.md, D4).
  defp window_error({:backend, {:webview2_missing, line}}) when is_binary(line),
    do: "cannot open a desktop window: " <> line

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
  # Waits until the window LiveViewNative.UI.Window closes, then stops the
  # runtime LiveViewNative.UI.Desktop. A window that stopped for another
  # reason than a close returns one line (`:raise`) or logs a warning and
  # returns :ok (`:log`). Works from any process: the window process is
  # monitored, and the owner's `{:lvn_window, _, :closed}` message is
  # accepted too.
  @spec await_window(:raise | :log) :: :ok | {:error, String.t()}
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
      :raise ->
        {:error, message}

      :log ->
        Logger.warning(message)
        :ok
    end
  end

  @doc false
  # Makes the VM halt without C atexit handlers, keeping the exit status:
  # WebKitGTK aborts the VM in its atexit handler once a WebView has been
  # destroyed (docs/adr/R-041.md, D7). Registered once per VM.
  @spec install_wx_exit_guard() :: :ok
  def install_wx_exit_guard do
    unless wx_exit_guard_installed?() do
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
  # Whether install_wx_exit_guard/0 has run in this VM.
  @spec wx_exit_guard_installed?() :: boolean()
  def wx_exit_guard_installed?, do: :persistent_term.get(@wx_exit_guard_key, false)

  # The halt of run/2. With the wx exit guard installed it halts as the
  # guard does, without C atexit handlers; System.at_exit/1 callbacks may
  # not run under `eval`, so it does not rely on them.
  @spec halt(non_neg_integer()) :: no_return()
  defp halt(status) do
    if wx_exit_guard_installed?() do
      Process.sleep(100)
      :erlang.halt(status, flush: false)
    else
      System.halt(status)
    end
  end
end
