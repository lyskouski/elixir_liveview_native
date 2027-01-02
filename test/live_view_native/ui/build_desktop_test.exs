defmodule LiveViewNative.UI.BuildDesktopTest do
  # R-041 (docs/adr/R-041.md): the desktop steps of Build.execute/1, with a
  # real desktop runtime on the loopback interface and the mock window
  # backend. No display and no :wx are needed. Not async: it writes the
  # application env and uses the default names LiveViewNative.UI.Desktop and
  # LiveViewNative.UI.Window.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias LiveViewNative.UI.{Build, Desktop, Window}
  alias LiveViewNative.UI.Desktop.Launcher
  alias LiveViewNative.UI.Window.MockBackend
  alias LiveViewNativeTest.DesktopEndpoint

  @env_keys [
    :project,
    :window_available?,
    :window_backend,
    :mock_window_backend_pid,
    :mock_window_backend_open,
    :host_os,
    DesktopEndpoint
  ]

  @endpoint_config [
    secret_key_base: String.duplicate("desktop-secret-", 5),
    live_view: [signing_salt: "desktopLiveSalt1"],
    render_errors: [formats: [html: LiveViewNativeTest.DesktopErrorHTML], layout: false],
    http: [ip: {127, 0, 0, 1}, port: 4999],
    url: [host: "example.com", port: 443, scheme: "https", path: "/"]
  ]

  setup do
    previous = for key <- @env_keys, do: {key, Application.fetch_env(:live_view_native, key)}

    on_exit(fn ->
      Window.close(Window)
      Desktop.stop(Desktop)

      for {key, value} <- previous do
        case value do
          {:ok, value} -> Application.put_env(:live_view_native, key, value)
          :error -> Application.delete_env(:live_view_native, key)
        end
      end
    end)

    for key <- @env_keys, do: Application.delete_env(:live_view_native, key)

    Application.put_env(:live_view_native, :project,
      app: :live_view_native,
      name: "Build Test",
      id: "dev.phexalia.buildtest",
      version: "0.1.0",
      icon: "assets/icon.svg",
      start: "/desk",
      router: LiveViewNativeTest.DesktopRouter,
      permissions: []
    )

    Application.put_env(:live_view_native, DesktopEndpoint, @endpoint_config)
    :ok
  end

  # Starts the runtime under its default name, as {:desktop_runtime, app}
  # does, for an endpoint that is not running.
  defp start_runtime do
    {:ok, desktop} = Desktop.start(endpoint: DesktopEndpoint, start: "/desk")
    desktop
  end

  defp refused?(port) do
    :gen_tcp.connect({127, 0, 0, 1}, port, [:binary, active: false], 1_000) ==
      {:error, :econnrefused}
  end

  defp use_mock_backend do
    Application.put_env(:live_view_native, :window_backend, MockBackend)
    Application.put_env(:live_view_native, :mock_window_backend_pid, self())
  end

  # When another test has entered a fixture project (test/mix), the step's
  # Mix.Task.run("app.start") runs again in this VM, and that resets the
  # Logger to Erlang's defaults (level :notice, no Elixir translator). The
  # Logger configuration of the suite is put back afterwards, so later log
  # tests see the same Logger.
  defp preserve_logger do
    primary = :logger.get_primary_config()
    handlers = :logger.get_handler_ids()

    on_exit(fn ->
      :ok = :logger.set_primary_config(primary)

      for id <- :logger.get_handler_ids(), id not in handlers do
        :logger.remove_handler(id)
      end
    end)
  end

  # Runs steps in a task and returns :ok or {:raised, message}, so a raise
  # in the task does not crash the test.
  defp execute_async(steps) do
    Task.async(fn ->
      try do
        Build.execute(steps)
      rescue
        error in Mix.Error -> {:raised, error.message}
      end
    end)
  end

  # Waits until `task` blocks in await_window/1 with a monitor on `pid`.
  # Window.open/1 also monitors the window while it starts, so the current
  # function is checked too.
  defp wait_until_awaiting(task, pid, tries \\ 500) do
    {:monitors, monitors} = Process.info(task.pid, :monitors)
    {:current_function, current} = Process.info(task.pid, :current_function)

    cond do
      # The wait moved from Build to the shared Launcher (docs/adr/R-042.md, D3).
      {:process, pid} in monitors and current == {Launcher, :wait_for_close, 1} -> :ok
      tries == 0 -> flunk("the task never started waiting for the window")
      true -> Process.sleep(10) && wait_until_awaiting(task, pid, tries - 1)
    end
  end

  describe "{:require_host, target}" do
    test "a host that is not Linux raises one line naming it" do
      Application.put_env(:live_view_native, :host_os, {:unix, :darwin})

      error = assert_raise Mix.Error, fn -> Build.execute([{:require_host, :linux}]) end

      assert error.message ==
               "mix ui.run linux runs only on Linux; this machine is {:unix, :darwin}"
    end

    test "Linux passes" do
      Application.put_env(:live_view_native, :host_os, {:unix, :linux})
      assert Build.execute([{:require_host, :linux}]) == :ok
    end

    test "with command: the line names the command that was called (R-042)" do
      Application.put_env(:live_view_native, :host_os, {:unix, :darwin})

      error =
        assert_raise Mix.Error, fn ->
          Build.execute([{:require_host, :linux}], command: "mix ui.package linux")
        end

      assert error.message ==
               "mix ui.package linux runs only on Linux; this machine is {:unix, :darwin}"

      error =
        assert_raise Mix.Error, fn ->
          Build.execute([{:require_host, :linux}], command: "mix ui.run linux")
        end

      assert error.message ==
               "mix ui.run linux runs only on Linux; this machine is {:unix, :darwin}"
    end

    test "R-043 :windows on Linux names the command that was called; Windows passes" do
      Application.put_env(:live_view_native, :host_os, {:unix, :linux})

      for command <- ["mix ui.package windows", "mix ui.run windows"] do
        error =
          assert_raise Mix.Error, fn ->
            Build.execute([{:require_host, :windows}], command: command)
          end

        assert error.message == "#{command} runs only on Windows; this machine is {:unix, :linux}"
      end

      Application.put_env(:live_view_native, :host_os, {:win32, :nt})
      assert Build.execute([{:require_host, :windows}], command: "mix ui.run windows") == :ok
    end
  end

  describe "{:desktop_runtime, app}" do
    test "an app without an endpoint raises one line and starts nothing" do
      error = assert_raise Mix.Error, fn -> Build.execute([{:desktop_runtime, :logger}]) end
      assert error.message =~ ":logger has no Phoenix endpoint"
      refute error.message =~ "\n"
      assert Process.whereis(Desktop) == nil
    end

    # Two endpoints are covered by desktop_endpoint!/2 in build_test.exs: no
    # app in this build has two.

    test "an app with one endpoint gets the runtime at the manifest start path" do
      # The test build of :live_view_native has one endpoint.
      assert Build.endpoints(:live_view_native) == [DesktopEndpoint]

      assert Build.execute([{:desktop_runtime, :live_view_native}]) == :ok

      desktop = Desktop.info(Desktop)
      assert desktop.endpoint == DesktopEndpoint
      assert desktop.url =~ ~r"\Ahttp://127\.0\.0\.1:#{desktop.port}/desk\?lvn_desktop_token="
      # The endpoint itself is not started by this step.
      assert Process.whereis(DesktopEndpoint) == nil
      assert Application.get_env(:live_view_native, DesktopEndpoint)[:server] == false
    end

    test "an endpoint that already runs raises one line and starts no runtime" do
      start_supervised!(DesktopEndpoint)

      error =
        assert_raise Mix.Error, fn -> Build.execute([{:desktop_runtime, :live_view_native}]) end

      assert error.message ==
               "the endpoint #{inspect(DesktopEndpoint)} is already running; a desktop target " <>
                 "starts it after the loopback runtime (stop the app first)"

      assert Process.whereis(Desktop) == nil
    end
  end

  describe "{:start_app, app}" do
    test "starts the app again after it was stopped in a VM where app.start already ran" do
      # :eex has no processes and nothing stops with it. `mix test` has run
      # app.start, so Mix.Task.run("app.start") alone would start nothing.
      :ok = Application.stop(:eex)
      on_exit(fn -> Application.ensure_all_started(:eex) end)
      preserve_logger()
      refute List.keymember?(Application.started_applications(), :eex, 0)

      assert Build.execute([{:start_app, :eex}]) == :ok
      assert List.keymember?(Application.started_applications(), :eex, 0)
    end
  end

  describe "{:open_window, app}" do
    test "without a usable WebView raises the reason and stops the runtime" do
      desktop = start_runtime()
      Application.put_env(:live_view_native, :window_available?, false)

      {error, log} =
        with_log([level: :debug], fn ->
          assert_raise Mix.Error, fn -> Build.execute([{:open_window, :live_view_native}]) end
        end)

      assert error.message == "cannot open a desktop window: " <> Window.unsupported_reason()
      assert error.message =~ ~r/display|WebView|wx/
      refute error.message =~ "\n"

      assert Process.whereis(Desktop) == nil
      assert refused?(desktop.port)

      for text <- [error.message, log] do
        refute text =~ desktop.token
        refute text =~ "lvn_desktop_token="
      end
    end

    test "a backend failure raises the redacted reason and stops the runtime" do
      desktop = start_runtime()
      use_mock_backend()
      Application.put_env(:live_view_native, :mock_window_backend_open, {:error, :no_gpu})

      {error, log} =
        with_log([level: :debug], fn ->
          assert_raise Mix.Error, fn -> Build.execute([{:open_window, :live_view_native}]) end
        end)

      assert error.message == "the desktop window failed to open: :no_gpu"
      assert Process.whereis(Desktop) == nil
      assert refused?(desktop.port)
      refute log =~ desktop.token
    end

    test "the mock backend installs no wx exit guard" do
      start_runtime()
      use_mock_backend()

      assert Build.execute([{:open_window, :live_view_native}]) == :ok
      refute Build.wx_exit_guard_installed?()
      assert_received {:mix_shell, :info, [~s(Opened window "Build Test")]}
    end
  end

  describe "{:await_window}" do
    test "a close returns, then the runtime is stopped and its port refuses connections" do
      desktop = start_runtime()
      use_mock_backend()

      {result, log} =
        with_log([level: :debug], fn ->
          task = execute_async([{:open_window, :live_view_native}, {:await_window}])

          assert_receive {:mock_window_backend, :open, [config]}, 5_000
          assert_receive {:mock_window_backend, :handle, handle}, 5_000

          # The manifest name is the title and the accessible name (2.4.2,
          # 4.1.2); the minimum size keeps the 320 px reflow width (1.4.10).
          assert config.title == "Build Test"
          assert config.min_size == {320, 480}
          assert config.size == Window.default_size()

          wait_until_awaiting(task, Process.whereis(Window))
          assert Process.whereis(Desktop) != nil

          :ok = MockBackend.simulate_close(handle)
          Task.await(task, 10_000)
        end)

      assert result == :ok
      assert Process.whereis(Window) == nil
      assert Process.whereis(Desktop) == nil
      assert refused?(desktop.port)
      refute log =~ desktop.token
      refute log =~ "lvn_desktop_token="
    end

    test "a window that crashes raises and still stops the runtime" do
      desktop = start_runtime()
      use_mock_backend()

      task = execute_async([{:open_window, :live_view_native}, {:await_window}])
      assert_receive {:mock_window_backend, :handle, _handle}, 5_000

      window = Process.whereis(Window)
      wait_until_awaiting(task, window)
      Process.exit(window, :kill)

      assert {:raised, message} = Task.await(task, 10_000)
      assert message == "the desktop window stopped unexpectedly: :killed"
      assert Process.whereis(Desktop) == nil
      assert refused?(desktop.port)
    end

    test "without a window it only stops the runtime" do
      desktop = start_runtime()
      assert Build.execute([{:await_window}]) == :ok
      assert Process.whereis(Desktop) == nil
      assert refused?(desktop.port)
    end
  end

  describe "Window.unsupported_reason/0" do
    test "is one non-empty line, and names the config override when it applies" do
      Application.put_env(:live_view_native, :window_available?, false)
      reason = Window.unsupported_reason()

      assert is_binary(reason) and reason != ""
      refute reason =~ "\n"

      display? =
        Enum.any?(["DISPLAY", "WAYLAND_DISPLAY"], &(System.get_env(&1) not in [nil, ""]))

      cond do
        :os.type() == {:unix, :linux} and not display? -> assert reason =~ "no display"
        not Code.ensure_loaded?(:wx) -> assert reason =~ ":wx is not in this OTP build"
        not Code.ensure_loaded?(:wxWebView) -> assert reason =~ ":wxWebView"
        true -> assert reason =~ "window_available?: false"
      end
    end
  end
end
