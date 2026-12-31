defmodule LiveViewNative.UI.ServicesTest do
  # R-040 (docs/adr/R-040.md): commands queued by a screen or an App run on
  # every target. On the Web and on mobile every command answers
  # {:error, :unsupported}. Every scenario runs once against the App-only
  # LiveView and once against the ScreenHost. Not async: it writes the
  # application env (:target and the test keys).
  use ExUnit.Case, async: false
  use LiveViewNative.UI.Test

  import ExUnit.CaptureLog
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{Command, Event, Screen, ScreenHost, Services}
  alias LiveViewNativeTest.UI.Services, as: Support

  @endpoint LiveViewNativeTest.Endpoint

  @env_keys [
    :target,
    :services_test_icon,
    :services_test_mount_notify,
    :desktop_services_backend,
    :mock_desktop_services_pid,
    :mock_desktop_services_supported
  ]

  @modes [app: Support.AppLive, host: Support.HostLive]

  # The 7 commands, by button, with the handler and id their result uses.
  @commands [
    {"open-file", "result", "open"},
    {"save-file", "result", "save"},
    {"notify", "result", "note"},
    {"set-menu", "menu", "menu"},
    {"clear-menu", "result", "menu"},
    {"set-tray", "tray", "tray"},
    {"clear-tray", "result", "tray"}
  ]

  setup do
    previous = for key <- @env_keys, do: {key, Application.fetch_env(:live_view_native, key)}

    on_exit(fn ->
      for {key, value} <- previous do
        case value do
          {:ok, value} -> Application.put_env(:live_view_native, key, value)
          :error -> Application.delete_env(:live_view_native, key)
        end
      end
    end)

    for key <- @env_keys, do: Application.delete_env(:live_view_native, key)

    dir = Path.join(System.tmp_dir!(), "lvn_services_#{System.unique_integer([:positive])}")
    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    icon = Path.join(dir, "tray.png")
    File.write!(icon, "png")
    Application.put_env(:live_view_native, :services_test_icon, icon)

    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")

    {:ok, conn: conn}
  end

  defp mount!(conn, module) do
    {:ok, view, _html} = live_isolated(conn, module)
    view
  end

  # Each sync call is handled after every message queued before it, and a
  # result is queued while the run message is handled.
  defp settle(view) do
    for _ <- 1..4, do: :sys.get_state(view.pid)
    view
  end

  defp assigns(view), do: :sys.get_state(view.pid).socket.assigns

  defp events(view, :app), do: assigns(view).events
  defp events(view, :host), do: ScreenHost.current_screen(assigns(view)).assigns.events

  defp last_result(view) do
    {:ok, doc} = view |> render() |> Floki.parse_document()
    doc |> Floki.find("#last-result") |> Floki.text()
  end

  defp run_all_commands(view) do
    for {button, _handler, _id} <- @commands, do: view |> tap(button) |> settle()
    view
  end

  defp unsupported_events do
    for {_button, handler, id} <- @commands do
      {handler,
       %Event{
         event: :on_result,
         widget_id: id,
         widget_type: "Service",
         value: {:error, :unsupported}
       }}
    end
  end

  describe "the default on the Web and on mobile" do
    for target <- [nil, :android, :ios] do
      @target target

      test "every command answers {:error, :unsupported}, in both hosts (target #{inspect(target)})",
           %{conn: conn} do
        if @target, do: Application.put_env(:live_view_native, :target, @target)

        recorded =
          for {mode, module} <- @modes do
            view = conn |> mount!(module) |> run_all_commands()

            assert events(view, mode) == unsupported_events(),
                   "#{mode} must get one :unsupported result per command, in order"

            # The screen is still rendered and its buttons still work.
            assert last_result(view) =~ "{:error, :unsupported}"
            view |> tap("inc") |> settle()
            assert render(view) =~ "Count: 1"
            events(view, mode)
          end

        assert [same, same] = recorded
      end

      test "supported?/1 is false for every service (target #{inspect(target)})" do
        if @target, do: Application.put_env(:live_view_native, :target, @target)

        for service <- Services.services(), do: refute(Services.supported?(service))
        refute Services.supported?(:unknown)
      end
    end
  end

  test "a hotkey bound with Keymap opens the file dialog and the screen gets :on_result (2.1.1)",
       %{conn: conn} do
    for {mode, module} <- @modes do
      view = mount!(conn, module)
      html = render(view)
      assert html =~ ~s(aria-keyshortcuts="Control+O")

      render_hook(view, "open_file", %{
        "lvn_widget" => "open-file",
        "lvn_event" => "on_press",
        "lvn_hotkey" => "Control+O"
      })

      settle(view)

      assert [{"result", %Event{event: :on_result, widget_id: "open", value: value}}] =
               events(view, mode)

      assert value == {:error, :unsupported}
    end
  end

  test "a client event that names a service or a result never runs a command", %{conn: conn} do
    for {mode, module} <- @modes do
      view = mount!(conn, module)

      log =
        capture_log(fn ->
          render_hook(view, "open_file", %{"lvn_widget" => "x", "lvn_event" => "open_file"})

          render_hook(view, "result", %{
            "lvn_widget" => "open-file",
            "lvn_event" => "on_result",
            "value" => "{:ok, [\"/etc/passwd\"]}"
          })

          settle(view)
        end)

      assert log =~ ":unknown_widget"
      assert log =~ ":unbound_event"
      assert events(view, mode) == []
      assert Process.alive?(view.pid)
    end
  end

  test "a command queued in the disconnected mount does not run; the connected one runs once",
       %{conn: conn} do
    Application.put_env(:live_view_native, :services_test_mount_notify, true)

    for {mode, module} <- @modes do
      view = conn |> mount!(module) |> settle()

      assert [{"result", %Event{widget_id: "mounted", value: {:error, :unsupported}}}] =
               events(view, mode)
    end
  end

  test "an app's own handle_info/2 keeps working next to the services hook", %{conn: conn} do
    for {_mode, module} <- @modes do
      view = mount!(conn, module)
      send(view.pid, {:ping, self()})
      assert_receive :pong
    end
  end

  test "the Services moduledoc example shows the status text when notify is unsupported (1.4.1)",
       %{conn: conn} do
    view = mount!(conn, LiveViewNativeTest.UI.Services.ExampleHostLive)
    {:ok, doc} = view |> render() |> Floki.parse_document()
    assert [_] = Floki.find(doc, "#status[role=status]")
    refute Floki.text(Floki.find(doc, "#status")) =~ "Notes saved"

    view |> tap("save") |> settle()

    {:ok, doc} = view |> render() |> Floki.parse_document()
    assert [status] = Floki.find(doc, "#status.lvn-snackbar--open[role=status]")
    assert Floki.text(status) =~ "Notes saved"
  end

  describe "Screen.command/2" do
    setup do
      {:ok, notify} = Command.notify(id: "a", title: "A")
      {:ok, clear} = Command.clear_menu()
      %{notify: notify, clear: clear}
    end

    test "appends in order and leaves assigns unchanged", %{notify: notify, clear: clear} do
      screen = %Screen{module: M, name: :s, title: "S", assigns: %{count: 1}}
      queued = screen |> Screen.command(notify) |> Screen.command(clear)

      assert queued.commands == [notify, clear]
      assert queued.assigns == screen.assigns
      assert %{queued | commands: []} == screen
    end

    test "raises for a value that is not a command or not a screen", %{notify: notify} do
      screen = %Screen{module: M, name: :s, title: "S"}

      assert_raise ArgumentError, ~r/command\/2 expects/, fn ->
        Screen.command(screen, :notify)
      end

      assert_raise ArgumentError, ~r/command\/2 expects/, fn -> Screen.command(%{}, notify) end
    end
  end

  test "only Services reads the target" do
    files =
      ~w(screen screen_host app command)
      |> Enum.map(&"lib/live_view_native/ui/#{&1}.ex")

    assert {"", 1} = System.cmd("grep", ["-nE", "Target\\.(current|family)" | files])

    assert {_, 0} =
             System.cmd("grep", [
               "-nE",
               "Target\\.(current|family)",
               "lib/live_view_native/ui/services.ex"
             ])
  end

  test "the wx backends set no colors, fonts, bitmaps, accelerators or attention requests" do
    services = File.read!("lib/live_view_native/ui/desktop/services/wx_backend.ex")

    for banned <- ~w(wxOwnerDrawn setBitmap requestUserAttention Raise setBackgroundColour
                     setForegroundColour setFont setAcceleratorTable) do
      refute services =~ banned, "the services wx backend must not use #{banned}"
    end

    refute File.read!("lib/live_view_native/ui/window/wx_backend.ex") =~ "setAcceleratorTable"
  end
end
