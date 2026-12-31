defmodule LiveViewNative.UI.Desktop.ServicesTest do
  # R-040 (docs/adr/R-040.md): desktop services through
  # `Desktop.Services.MockBackend`, in a `Window.MockBackend` window. No
  # display and no :wx are needed. Every scenario that involves a view runs
  # against the App-only LiveView and the ScreenHost. Not async: it writes
  # the application env and uses the default window name.
  use ExUnit.Case, async: false
  use LiveViewNative.UI.Test

  import ExUnit.CaptureLog
  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{Event, ScreenHost, Services, Window}
  alias LiveViewNative.UI.Desktop.Services.MockBackend
  alias LiveViewNativeTest.UI.Services, as: Support

  @endpoint LiveViewNativeTest.Endpoint

  @token "SECRETTOKEN123"
  @url "http://127.0.0.1:4555/start?lvn_desktop_token=#{@token}"

  @env_keys [
    :target,
    :services_test_icon,
    :desktop_services_backend,
    :mock_desktop_services_pid,
    :mock_desktop_services_supported,
    :mock_desktop_services_result,
    :mock_window_backend_pid,
    :window_backend
  ]

  @modes [app: Support.AppLive, host: Support.HostLive]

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

    Application.put_env(:live_view_native, :target, :linux)
    Application.put_env(:live_view_native, :desktop_services_backend, MockBackend)
    Application.put_env(:live_view_native, :mock_desktop_services_pid, self())
    Application.put_env(:live_view_native, :mock_window_backend_pid, self())
    MockBackend.reset()

    dir =
      Path.join(System.tmp_dir!(), "lvn_desktop_services_#{System.unique_integer([:positive])}")

    File.mkdir_p!(dir)
    on_exit(fn -> File.rm_rf!(dir) end)
    icon = Path.join(dir, "tray.png")
    File.write!(icon, "png")
    Application.put_env(:live_view_native, :services_test_icon, icon)

    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")

    {:ok, conn: conn, icon: icon}
  end

  defp open_window! do
    {:ok, window} = Window.open(url: @url, backend: Window.MockBackend, title: "Services")
    on_exit(fn -> Window.close(window) end)
    assert_receive {:mock_window_backend, :handle, handle}
    {window, handle}
  end

  defp mount!(conn, module) do
    {:ok, view, _html} = live_isolated(conn, module)
    view
  end

  defp settle(view) do
    for _ <- 1..4, do: :sys.get_state(view.pid)
    view
  end

  defp assigns(view), do: :sys.get_state(view.pid).socket.assigns

  defp events(view, :app), do: assigns(view).events
  defp events(view, :host), do: ScreenHost.current_screen(assigns(view)).assigns.events

  defp values(view, mode), do: Enum.map(events(view, mode), fn {_h, e} -> e.value end)

  defp press(view, id), do: view |> tap(id) |> settle()

  describe "file dialogs" do
    test "open_file reaches the mock and delivers {:ok, paths} and :cancel; focus is restored",
         %{conn: conn} do
      {_window, handle} = open_window!()

      for {mode, module} <- @modes do
        view = mount!(conn, module)
        press(view, "open-file")

        assert_receive {:mock_desktop_services, :open_file, [^handle, params, {pid, _ref}]}
        assert pid == view.pid

        assert params == %{
                 title: "Open notes",
                 filters: [%{label: "Text", extensions: ["txt", "md"]}],
                 multiple: false
               }

        MockBackend.simulate_file_result(handle, {:ok, ["/tmp/a.txt"]})
        settle(view)

        assert [
                 {"result",
                  %Event{
                    event: :on_result,
                    widget_id: "open",
                    widget_type: "Service",
                    value: {:ok, ["/tmp/a.txt"]}
                  }}
               ] = events(view, mode)

        assert_receive {:mock_desktop_services, :restore_focus, [^handle]}

        press(view, "open-files")
        assert_receive {:mock_desktop_services, :open_file, [^handle, %{multiple: true}, _]}
        MockBackend.simulate_file_result(handle, :cancel)
        settle(view)

        assert values(view, mode) == [{:ok, ["/tmp/a.txt"]}, :cancel]
        # 2.4.3: focus goes back to the WebView after a cancel too.
        assert_receive {:mock_desktop_services, :restore_focus, [^handle]}

        # One result per dialog: a second one is dropped.
        MockBackend.simulate_file_result(handle, :cancel)
        settle(view)
        assert length(events(view, mode)) == 2
      end
    end

    test "save_file delivers {:ok, path} and :cancel", %{conn: conn} do
      {_window, handle} = open_window!()

      for {mode, module} <- @modes do
        view = mount!(conn, module)
        press(view, "save-file")

        assert_receive {:mock_desktop_services, :save_file, [^handle, params, _reply]}
        assert params == %{title: "Save notes", suggested_name: "notes.txt", filters: []}
        MockBackend.simulate_file_result(handle, {:ok, "/tmp/notes.txt"})
        settle(view)

        press(view, "save-file")
        MockBackend.simulate_file_result(handle, :cancel)
        settle(view)

        assert values(view, mode) == [{:ok, "/tmp/notes.txt"}, :cancel]
        assert [{"result", %Event{widget_id: "save"}}, _] = events(view, mode)
      end
    end
  end

  test "notify reaches the mock with title and body, delivers :activated, and never asks for focus (4.1.3)",
       %{conn: conn} do
    {_window, handle} = open_window!()

    for {mode, module} <- @modes do
      view = mount!(conn, module)
      press(view, "notify")

      assert_receive {:mock_desktop_services, :notify,
                      [^handle, %{title: "Saved", body: "Notes saved"}, {_pid, ref}]}

      MockBackend.simulate_notification(ref, :shown)
      MockBackend.simulate_notification(ref, :activated)
      settle(view)

      assert [
               {"result", %Event{event: :on_result, widget_id: "note", value: :shown}},
               {"result", %Event{event: :on_result, widget_id: "note", value: :activated}}
             ] = events(view, mode)

      # A notification without reply delivers nothing.
      press(view, "notify-silent")

      assert_receive {:mock_desktop_services, :notify,
                      [^handle, %{title: "Saved quietly"}, {_, silent}]}

      MockBackend.simulate_notification(silent, :activated)
      settle(view)
      assert length(events(view, mode)) == 2

      refute_received {:mock_desktop_services, :restore_focus, _}
    end
  end

  describe "menus and tray" do
    test "a menu selection reaches the reply handler; a disabled one is dropped", %{conn: conn} do
      {_window, handle} = open_window!()

      for {mode, module} <- @modes do
        view = mount!(conn, module)
        press(view, "set-menu")

        assert_receive {:mock_desktop_services, :set_menu, [^handle, menus, _reply]}
        assert [%{label: "File", items: [save, :separator, quit]}, %{label: "Help"}] = menus
        assert save.enabled
        # The mock is told that the item is disabled.
        refute quit.enabled

        MockBackend.simulate_menu_select(handle, :save)
        settle(view)

        assert [
                 {"menu",
                  %Event{
                    event: :on_select,
                    widget_id: "save",
                    widget_type: "MenuItem",
                    value: nil
                  }}
               ] = events(view, mode)

        log =
          capture_log(fn ->
            MockBackend.simulate_menu_select(handle, :quit)
            MockBackend.simulate_menu_select(handle, :invented)
            settle(view)
          end)

        assert log =~ ":disabled"
        assert log =~ ":unknown_action"
        assert length(events(view, mode)) == 1

        press(view, "clear-menu")
        assert_receive {:mock_desktop_services, :clear_menu, [^handle]}
        # A cleared menu delivers nothing more.
        MockBackend.simulate_menu_select(handle, :save)
        settle(view)
        assert length(events(view, mode)) == 1

        # The next menu command forgets the clear_menu entry, so pending
        # entries do not pile up.
        press(view, "set-menu")
        assert_receive {:mock_desktop_services, :set_menu, _}
        pending = :sys.get_state(view.pid).socket.private.lvn_services
        assert [%{command: %{kind: :set_menu}}] = Map.values(pending)
      end
    end

    test "a tray selection reaches the reply handler as a TrayItem", %{conn: conn, icon: icon} do
      {_window, handle} = open_window!()

      for {mode, module} <- @modes do
        view = mount!(conn, module)
        press(view, "set-tray")

        assert_receive {:mock_desktop_services, :set_tray,
                        [^handle, %{icon: ^icon, tooltip: "Notes", items: [_, quit]}, _]}

        refute quit.enabled
        MockBackend.simulate_tray_select(handle, :save)

        capture_log(fn ->
          MockBackend.simulate_tray_select(handle, :quit)
          settle(view)
        end)

        assert [
                 {"tray",
                  %Event{
                    event: :on_select,
                    widget_id: "save",
                    widget_type: "TrayItem",
                    value: nil
                  }}
               ] = events(view, mode)

        press(view, "clear-tray")
        assert_receive {:mock_desktop_services, :clear_tray, [^handle]}
      end
    end

    test "set_tray answers :unsupported when the session has no tray", %{conn: conn} do
      {_window, _handle} = open_window!()
      Application.put_env(:live_view_native, :mock_desktop_services_supported, %{tray: false})

      for {mode, module} <- @modes do
        view = mount!(conn, module)
        press(view, "set-tray")

        assert [{"tray", %Event{widget_id: "tray", value: {:error, :unsupported}}}] =
                 events(view, mode)

        refute_received {:mock_desktop_services, :set_tray, _}
      end
    end

    test "closing the window clears the menu and the tray" do
      {_window, handle} = open_window!()
      Window.MockBackend.simulate_close(handle)

      assert_receive {:mock_desktop_services, :clear_menu, [^handle]}
      assert_receive {:mock_desktop_services, :clear_tray, [^handle]}
    end
  end

  test "supported?/1 follows the backend on desktop, and is false with no window" do
    for service <- Services.services(), do: refute(Services.supported?(service))

    open_window!()
    for service <- Services.services(), do: assert(Services.supported?(service))

    Application.put_env(:live_view_native, :mock_desktop_services_supported, %{tray: false})
    refute Services.supported?(:tray)
    assert Services.supported?(:menu)

    Application.put_env(:live_view_native, :mock_desktop_services_supported, false)
    for service <- Services.services(), do: refute(Services.supported?(service))
  end

  test "with no window every command delivers :unsupported and the view stays alive",
       %{conn: conn} do
    for {mode, module} <- @modes do
      view = mount!(conn, module)

      for button <- ~w(open-file save-file notify set-menu clear-menu set-tray clear-tray),
          do: press(view, button)

      assert values(view, mode) == List.duplicate({:error, :unsupported}, 7)
      assert Process.alive?(view.pid)
      refute_received {:mock_desktop_services, _, _}
    end
  end

  test "a backend error or exception becomes {:error, {:backend, _}} and the view stays alive",
       %{conn: conn} do
    {_window, _handle} = open_window!()

    Application.put_env(:live_view_native, :mock_desktop_services_result, %{
      open_file: {:error, :boom},
      save_file: :raise
    })

    for {mode, module} <- @modes do
      view = mount!(conn, module)
      press(view, "open-file")
      press(view, "save-file")

      assert [{:error, {:backend, :boom}}, {:error, {:backend, _}}] = values(view, mode)
      assert Process.alive?(view.pid)
      press(view, "inc")
      assert render(view) =~ "Count: 1"
    end
  end

  test "a client event that names a service never reaches the backend", %{conn: conn} do
    {_window, _handle} = open_window!()

    for {mode, module} <- @modes do
      view = mount!(conn, module)

      capture_log(fn ->
        render_hook(view, "open_file", %{"lvn_widget" => "x", "lvn_event" => "open_file"})
        render_hook(view, "menu", %{"lvn_widget" => "set-menu", "lvn_event" => "on_select"})
        settle(view)
      end)

      refute_received {:mock_desktop_services, _, _}
      assert events(view, mode) == []
    end
  end

  test "neither the token nor the URL nor a chosen path appears in a log line or an error",
       %{conn: conn} do
    {_window, handle} = open_window!()

    Application.put_env(:live_view_native, :mock_desktop_services_result, %{
      notify: {:error, {:failed, @url}}
    })

    log =
      capture_log([level: :debug], fn ->
        for {mode, module} <- @modes do
          view = mount!(conn, module)

          press(view, "open-file")
          MockBackend.simulate_file_result(handle, {:ok, ["/tmp/a.txt"]})
          settle(view)

          for button <- ~w(save-file notify set-menu clear-menu set-tray clear-tray) do
            press(view, button)
          end

          MockBackend.simulate_file_result(handle, :cancel)
          MockBackend.simulate_menu_select(handle, :quit)
          settle(view)

          values = values(view, mode)

          assert [{:ok, ["/tmp/a.txt"]}, {:error, {:backend, {:failed, text}}}, :cancel] =
                   values

          # The error is redacted like every Window error (docs/adr/R-038.md).
          refute inspect(values) =~ @token
          refute inspect(values) =~ @url
          assert text =~ "**redacted**"
        end
      end)

    refute log =~ @token
    refute log =~ "127.0.0.1:4555"
    refute log =~ "/tmp/a.txt"
  end
end
