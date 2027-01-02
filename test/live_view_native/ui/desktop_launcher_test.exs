defmodule LiveViewNativeTest.LauncherEndpoint do
  # The endpoint of the launcher's fixture app (docs/adr/R-042.md). It is
  # defined here and not in test/support, because every module there
  # belongs to :live_view_native, whose single endpoint the R-041 tests
  # expect. Its otp_app is the fixture app, so the runtime and the secrets
  # are written where this endpoint reads them.
  use Phoenix.Endpoint, otp_app: :lvn_launcher_fixture

  @session_options [store: :cookie, key: "_launcher_key", signing_salt: "launcherSalt"]

  socket("/live", Phoenix.LiveView.Socket, websocket: [connect_info: [session: @session_options]])

  plug(Plug.Session, @session_options)
  plug(LiveViewNativeTest.DesktopRouter)
end

defmodule LiveViewNativeTest.LauncherFixtureApp do
  # The application callback of the fixture app. Its start tells the test
  # whether the desktop runtime was already running, then starts the
  # endpoint, as an app's supervision tree does.
  use Application

  @impl true
  def start(_type, _args) do
    if pid = Application.get_env(:live_view_native, :launcher_test_pid) do
      send(pid, {:fixture_app_started, Process.whereis(LiveViewNative.UI.Desktop) != nil})
    end

    Supervisor.start_link([LiveViewNativeTest.LauncherEndpoint],
      strategy: :one_for_one,
      name: LiveViewNativeTest.LauncherFixtureSup
    )
  end
end

defmodule LiveViewNativeTest.LauncherStubEndpointA do
  # Exports what Launcher.endpoints/1 looks for; never started.
  def config_change(_changed, _removed), do: :ok
  def url, do: "http://localhost"
  def __sockets__, do: []
end

defmodule LiveViewNativeTest.LauncherStubEndpointB do
  def config_change(_changed, _removed), do: :ok
  def url, do: "http://localhost"
  def __sockets__, do: []
end

defmodule LiveViewNative.UI.Desktop.LauncherTest do
  # R-042 (docs/adr/R-042.md, D3 to D5): the release-side boot without Mix,
  # in-process, with a real desktop runtime on the loopback interface and
  # the mock window backend. No display and no :wx are needed. Not async: it
  # writes the application env and uses the default names
  # LiveViewNative.UI.Desktop and LiveViewNative.UI.Window.
  use ExUnit.Case, async: false

  import ExUnit.CaptureIO
  import ExUnit.CaptureLog

  alias LiveViewNative.UI.{Desktop, Window}
  alias LiveViewNative.UI.Desktop.Launcher
  alias LiveViewNative.UI.Window.MockBackend
  alias LiveViewNativeTest.{LauncherEndpoint, LauncherFixtureApp}
  alias LiveViewNativeTest.{LauncherStubEndpointA, LauncherStubEndpointB}

  @app :lvn_launcher_fixture

  @env_keys [
    :project,
    :target,
    :window_available?,
    :window_backend,
    :mock_window_backend_pid,
    :mock_window_backend_open,
    :host_os,
    :launcher_test_pid
  ]

  setup do
    previous = for key <- @env_keys, do: {key, Application.fetch_env(:live_view_native, key)}
    level = Logger.level()
    log_env = System.get_env("LVN_LOG_LEVEL")

    on_exit(fn ->
      Window.close(Window)
      Desktop.stop(Desktop)

      for app <- [@app, :lvn_launcher_empty, :lvn_launcher_two] do
        Application.stop(app)
        Application.unload(app)
      end

      for {key, value} <- previous do
        case value do
          {:ok, value} -> Application.put_env(:live_view_native, key, value)
          :error -> Application.delete_env(:live_view_native, key)
        end
      end

      Logger.configure(level: level)

      if log_env,
        do: System.put_env("LVN_LOG_LEVEL", log_env),
        else: System.delete_env("LVN_LOG_LEVEL")
    end)

    for key <- @env_keys, do: Application.delete_env(:live_view_native, key)
    System.delete_env("LVN_LOG_LEVEL")

    Application.put_env(:live_view_native, :target, :linux)
    Application.put_env(:live_view_native, :host_os, {:unix, :linux})
    Application.put_env(:live_view_native, :launcher_test_pid, self())

    Application.put_env(:live_view_native, :project,
      app: @app,
      name: "Launcher Test",
      id: "dev.phexalia.launchertest",
      version: "0.1.0",
      icon: "assets/icon.svg",
      start: "/desk",
      router: LiveViewNativeTest.DesktopRouter,
      permissions: []
    )

    load_app(@app, [LauncherEndpoint, LauncherFixtureApp], mod: {LauncherFixtureApp, []})

    Application.put_env(@app, LauncherEndpoint,
      render_errors: [formats: [html: LiveViewNativeTest.DesktopErrorHTML], layout: false]
    )

    :ok
  end

  defp load_app(name, modules, extra \\ []) do
    spec =
      [
        description: ~c"R-042 launcher fixture",
        vsn: ~c"0.1.0",
        modules: modules,
        registered: [],
        applications: [:kernel, :stdlib]
      ] ++ extra

    :ok = :application.load({:application, name, spec})
  end

  defp use_mock_backend do
    Application.put_env(:live_view_native, :window_backend, MockBackend)
    Application.put_env(:live_view_native, :mock_window_backend_pid, self())
  end

  # Windows retries a SYN to a closed loopback port for about 2 s before it
  # reports the refusal, so the timeout leaves room for that (R-043.sh runs
  # this file on Windows). The check still needs :econnrefused.
  defp refused?(port) do
    :gen_tcp.connect({127, 0, 0, 1}, port, [:binary, active: false], 5_000) ==
      {:error, :econnrefused}
  end

  defp started?(app), do: List.keymember?(Application.started_applications(), app, 0)

  # Waits until `task` blocks in the launcher's wait with a monitor on `pid`.
  defp wait_until_awaiting(task, pid, tries \\ 500) do
    {:monitors, monitors} = Process.info(task.pid, :monitors)
    {:current_function, current} = Process.info(task.pid, :current_function)

    cond do
      {:process, pid} in monitors and current == {Launcher, :wait_for_close, 1} -> :ok
      tries == 0 -> flunk("the launcher never started waiting for the window")
      true -> Process.sleep(10) && wait_until_awaiting(task, pid, tries - 1)
    end
  end

  # Runs fun in a task that ends when the window is closed; returns the
  # task's result, the runtime seen while the window was open and the
  # endpoint env at that moment.
  defp launch_and_close(fun) do
    use_mock_backend()
    task = Task.async(fun)

    assert_receive {:fixture_app_started, runtime_up?}, 10_000
    assert_receive {:mock_window_backend, :open, [config]}, 10_000
    assert_receive {:mock_window_backend, :handle, handle}, 10_000

    wait_until_awaiting(task, Process.whereis(Window))
    desktop = Desktop.info(Desktop)
    env = Application.get_env(@app, LauncherEndpoint)
    level = Logger.level()

    :ok = MockBackend.simulate_close(handle)
    result = Task.await(task, 10_000)

    %{
      result: result,
      runtime_up?: runtime_up?,
      config: config,
      desktop: desktop,
      env: env,
      level: level
    }
  end

  describe "run/2 and launch/2" do
    test "starts the runtime before the app, titles the window, and halts with 0 after the close" do
      test = self()

      {seen, log} =
        with_log([level: :debug], fn ->
          launch_and_close(fn -> Launcher.run(@app, halt: &send(test, {:halted, &1})) end)
        end)

      # The runtime was up when the app (and its endpoint) started.
      assert seen.runtime_up?
      assert seen.desktop.endpoint == LauncherEndpoint
      assert seen.env[:server] == false

      # The manifest name is the title and the accessible name (4.1.2).
      assert seen.config.title == "Launcher Test"
      assert seen.config.min_size == {320, 480}

      assert seen.result == :ok
      assert_receive {:halted, 0}
      refute_received {:halted, _}

      assert Process.whereis(Desktop) == nil
      assert Process.whereis(Window) == nil
      assert refused?(seen.desktop.port)
      refute started?(@app)

      refute log =~ seen.desktop.token
      refute log =~ "lvn_desktop_token="
    end

    test "launch/2 returns :ok once the window has closed" do
      seen = launch_and_close(fn -> Launcher.launch(@app) end)

      assert seen.result == :ok
      assert Process.whereis(Desktop) == nil
      refute started?(@app)
    end

    test "an app without an endpoint prints the mix ui.run line and halts with 1" do
      load_app(:lvn_launcher_empty, [])
      test = self()

      stderr =
        capture_io(:stderr, fn ->
          Launcher.run(:lvn_launcher_empty, halt: &send(test, {:halted, &1}))
        end)

      assert stderr ==
               "mix ui.run: :lvn_launcher_empty has no Phoenix endpoint; " <>
                 "a desktop target needs exactly one\n"

      # The same line as mix ui.run linux.
      error =
        assert_raise Mix.Error, fn ->
          LiveViewNative.UI.Build.desktop_endpoint!(:lvn_launcher_empty, [])
        end

      assert stderr == error.message <> "\n"
      assert_receive {:halted, 1}
      assert Process.whereis(Desktop) == nil
    end

    test "an app with two endpoints prints one line naming both and halts with 1" do
      load_app(:lvn_launcher_two, [LauncherStubEndpointA, LauncherStubEndpointB])
      test = self()

      stderr =
        capture_io(:stderr, fn ->
          Launcher.run(:lvn_launcher_two, halt: &send(test, {:halted, &1}))
        end)

      assert stderr ==
               "mix ui.run: :lvn_launcher_two has 2 Phoenix endpoints " <>
                 "(#{inspect(LauncherStubEndpointA)}, #{inspect(LauncherStubEndpointB)}); " <>
                 "a desktop target needs exactly one\n"

      assert_receive {:halted, 1}
      assert Process.whereis(Desktop) == nil
    end

    test "a host that is not Linux prints the mix ui.run linux line and starts nothing" do
      Application.put_env(:live_view_native, :host_os, {:unix, :darwin})
      test = self()

      stderr = capture_io(:stderr, fn -> Launcher.run(@app, halt: &send(test, {:halted, &1})) end)

      assert stderr == "mix ui.run linux runs only on Linux; this machine is {:unix, :darwin}\n"
      assert_receive {:halted, 1}
      assert Process.whereis(Desktop) == nil
      refute started?(@app)
      refute_received {:fixture_app_started, _}
    end

    test "without a usable window it prints the reason, stops the runtime and halts with 1" do
      Application.put_env(:live_view_native, :window_available?, false)
      test = self()

      {stderr, log} =
        with_log([level: :debug], fn ->
          capture_io(:stderr, fn -> Launcher.run(@app, halt: &send(test, {:halted, &1})) end)
        end)

      assert stderr == "cannot open a desktop window: " <> Window.unsupported_reason() <> "\n"
      assert_receive {:fixture_app_started, true}
      assert_receive {:halted, 1}
      assert Process.whereis(Desktop) == nil
      refute started?(@app)

      for text <- [stderr, log], do: refute(text =~ "lvn_desktop_token=")
    end

    test "a target that is not a desktop target prints one line and halts with 1" do
      Application.put_env(:live_view_native, :target, :web)
      test = self()

      stderr = capture_io(:stderr, fn -> Launcher.run(@app, halt: &send(test, {:halted, &1})) end)

      assert stderr =~ "not for a desktop target"
      # R-043: the line names no single platform.
      assert stderr =~ "package it with mix ui.package <linux|windows|macos>"
      refute stderr =~ "mix ui.package linux\n"
      assert length(String.split(stderr, "\n", trim: true)) == 1
      assert_receive {:halted, 1}
      assert Process.whereis(Desktop) == nil
    end

    test "R-043 a :windows release on a Windows host starts and halts with 0 after the close" do
      Application.put_env(:live_view_native, :target, :windows)
      Application.put_env(:live_view_native, :host_os, {:win32, :nt})
      test = self()

      seen = launch_and_close(fn -> Launcher.run(@app, halt: &send(test, {:halted, &1})) end)

      assert seen.runtime_up?
      assert seen.config.title == "Launcher Test"
      assert_receive {:halted, 0}
      assert Process.whereis(Desktop) == nil
    end

    test "R-043 a :windows release on Linux prints the Windows host line" do
      Application.put_env(:live_view_native, :target, :windows)
      test = self()

      stderr = capture_io(:stderr, fn -> Launcher.run(@app, halt: &send(test, {:halted, &1})) end)

      assert stderr ==
               "mix ui.run windows runs only on Windows; this machine is {:unix, :linux}\n"

      assert_receive {:halted, 1}
    end

    test "R-043 a missing WebView2 Runtime prints one line naming it and halts with 1" do
      Application.put_env(:live_view_native, :target, :windows)
      Application.put_env(:live_view_native, :host_os, {:win32, :nt})
      use_mock_backend()

      {:error, line} =
        LiveViewNative.UI.Window.WxBackend.webview_backend(:windows, fn _ -> false end)

      Application.put_env(
        :live_view_native,
        :mock_window_backend_open,
        {:error, {:webview2_missing, line}}
      )

      test = self()

      {stderr, log} =
        with_log([level: :debug], fn ->
          capture_io(:stderr, fn -> Launcher.run(@app, halt: &send(test, {:halted, &1})) end)
        end)

      assert stderr == "cannot open a desktop window: " <> line <> "\n"
      assert stderr =~ "WebView2 Runtime"
      assert_receive {:halted, 1}
      assert Process.whereis(Desktop) == nil
      for text <- [stderr, log], do: refute(text =~ "lvn_desktop_token=")
    end
  end

  describe "endpoint secrets (D4)" do
    test "a missing secret_key_base and signing salt are generated per launch" do
      env = Application.get_env(@app, LauncherEndpoint)
      refute Keyword.has_key?(env, :secret_key_base)
      refute Keyword.has_key?(env, :live_view)

      first = launch_and_close(fn -> Launcher.launch(@app) end)

      assert byte_size(first.env[:secret_key_base]) >= 64
      assert is_binary(first.env[:live_view][:signing_salt])
      assert byte_size(first.env[:live_view][:signing_salt]) >= 8
      # Other keys are kept.
      assert first.env[:render_errors]

      # A second launch of a fresh VM: the env holds no secret again.
      Application.put_env(@app, LauncherEndpoint,
        render_errors: [formats: [html: LiveViewNativeTest.DesktopErrorHTML], layout: false]
      )

      second = launch_and_close(fn -> Launcher.launch(@app) end)

      assert second.env[:secret_key_base] != first.env[:secret_key_base]
      assert second.env[:live_view][:signing_salt] != first.env[:live_view][:signing_salt]
    end

    test "values the app sets are kept" do
      secret = String.duplicate("app-secret-", 7)

      Application.put_env(@app, LauncherEndpoint,
        secret_key_base: secret,
        live_view: [signing_salt: "appSalt123", other: 1]
      )

      seen = launch_and_close(fn -> Launcher.launch(@app) end)

      assert seen.env[:secret_key_base] == secret
      assert seen.env[:live_view] == [signing_salt: "appSalt123", other: 1]
    end

    test "ensure_secrets/1 of an endpoint of no loaded app changes nothing" do
      assert Launcher.ensure_secrets(Some.Unknown.Endpoint) == :ok
    end
  end

  describe "LVN_LOG_LEVEL (D5)" do
    test "a Logger level name sets the level while the app runs" do
      Logger.configure(level: :info)
      System.put_env("LVN_LOG_LEVEL", "debug")

      seen = launch_and_close(fn -> Launcher.launch(@app) end)
      assert seen.level == :debug
    end

    test "an unknown value changes nothing" do
      Logger.configure(level: :info)
      System.put_env("LVN_LOG_LEVEL", "loud")

      assert Launcher.apply_log_level() == :ok
      assert Logger.level() == :info
    end
  end

  describe "no Mix in the release path (Force 4)" do
    test "the launcher and the modules it runs call no Mix module" do
      for module <- [
            Launcher,
            LiveViewNative.UI.Package.Linux,
            LiveViewNative.UI.Package.Windows,
            Desktop,
            Desktop.Guard,
            Desktop.Server,
            Window
          ] do
        {:ok, {^module, [imports: imports]}} =
          :beam_lib.chunks(:code.which(module), [:imports])

        mix =
          for {m, _, _} <- imports, String.starts_with?(Atom.to_string(m), "Elixir.Mix"), do: m

        assert mix == [], "#{inspect(module)} calls #{inspect(Enum.uniq(mix))}"
      end
    end
  end
end
