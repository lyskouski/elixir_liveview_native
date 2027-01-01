defmodule CounterWeb.DesktopTest do
  # R-041 (docs/adr/R-041.md, D10): the unchanged counter in a real Linux
  # desktop window, started through the same path as `mix ui.run linux
  # --halt`: Build.plan(project, :linux, mode: :run, no_halt: false) and
  # Build.execute/1. It needs a display, an OTP build with wx and a WebView
  # backend (WebKitGTK), so it is excluded by default. Run it with:
  #
  #     xvfb-run -a dbus-run-session mix test --only desktop
  #
  # The window and the runtime belong to the test process, so everything is
  # checked in one test, in the order the user sees it.
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias LiveViewNative.UI.{Build, Desktop, Window}
  alias LiveViewNative.UI.Desktop.Guard
  alias LiveViewNative.UI.Window.WxBackend
  alias Mix.Tasks.Ui.Run

  @moduletag :desktop

  unless Window.available?() do
    @moduletag skip: "desktop window unavailable: " <> Window.unsupported_reason()
  end

  @mount_event [:phoenix, :live_view, :mount, :stop]

  @doc false
  # Telemetry handler: tells the test which LiveView mounted, and whether
  # the mount was connected (the WebView joined the LiveView socket).
  def handle_mount(_event, _measurements, %{socket: socket}, pid) do
    send(pid, {:mounted, socket.view, Phoenix.LiveView.connected?(socket)})
  end

  def handle_mount(_event, _measurements, _metadata, _pid), do: :ok

  setup do
    level = Logger.level()
    handler = "r041-desktop-#{System.unique_integer([:positive])}"
    :ok = :telemetry.attach(handler, @mount_event, &__MODULE__.handle_mount/4, self())

    # `mix test` has started :counter; a desktop target starts the runtime
    # before the endpoint, so the app is stopped first.
    :ok = Application.stop(:counter)
    # Test config logs at :warning; the token check reads every line.
    Logger.configure(level: :debug)

    on_exit(fn ->
      Window.close(Window)
      Desktop.stop(Desktop)
      :telemetry.detach(handler)
      Logger.configure(level: level)
      # Back to the state the suite started in: the endpoint with its own
      # config, not the runtime's.
      Application.stop(:counter)
      {:ok, _} = Application.ensure_all_started(:counter)
    end)

    :ok
  end

  @tag timeout: 180_000
  test "R-041 runs the unchanged counter in a Linux desktop window" do
    {desktop, log} =
      with_log([level: :debug], fn ->
        project = Run.load_project!()
        assert project.name == "Counter"

        # The path of `mix ui.run linux --halt`.
        {:ok, steps} = Build.plan(project, :linux, mode: :run, no_halt: false)
        assert Build.execute(steps) == :ok

        # R-041 opens Counter: the title is the manifest name and the
        # window's accessible name (2.4.2, 4.1.2); the minimum width is the
        # 320 px reflow width (1.4.10).
        window = Window.info(Window)
        assert window.title == "Counter"
        assert window.min_size == {320, 480}
        assert window.backend == WxBackend
        assert Build.wx_exit_guard_installed?()

        # R-041 connects the LiveView: the WebView passed the guard and
        # joined the LiveView socket.
        assert_receive {:mounted, CounterWeb.CounterLive, true}, 30_000

        # R-041 gives the page keyboard focus: the page itself reports it,
        # so Alt+ArrowUp works at once, with no Tab and no pointer action
        # (2.1.1, 2.4.3). wx's own focus is not enough: on wxGTK it can name
        # the WebView while WebKit never got the toolkit focus.
        assert page_focused?(),
               "the counter page must have keyboard focus once it has loaded"

        desktop = Desktop.info(Desktop)
        assert desktop.endpoint == CounterWeb.Endpoint

        # R-041 serves the same HTML through the guard.
        assert_same_html(desktop)

        # R-041 closes and stops: the event the close box sends ends
        # {:await_window}, which stops the runtime.
        task = Task.async(fn -> Build.execute([{:await_window}]) end)
        close_frame()
        assert Task.await(task, 10_000) == :ok

        assert_receive {:lvn_window, _, :closed}, 5_000
        assert Process.whereis(Window) == nil
        assert Process.whereis(Desktop) == nil

        # The VM no longer listens and nothing answers on the port. The port
        # may still complete a TCP handshake: WebKitGTK's network process
        # inherited the listening socket (ERTS sockets are not
        # close-on-exec) and keeps it until the VM exits, but it never
        # accepts. ci/platform/linux/R-041.sh checks that the port refuses
        # connections once `mix ui.run linux` has exited.
        refute Enum.any?(Map.keys(:ranch.info()), &match?({Desktop, _}, &1))
        refute served?(desktop.port)

        desktop
      end)

    # R-041 never logs the token.
    refute log =~ desktop.token
    refute log =~ "lvn_desktop_token="
    # The log was really captured: the LiveView socket connected.
    assert log =~ "CONNECTED TO Phoenix.LiveView.Socket"
  end

  # The start path, fetched with the session cookie the guard gives for the
  # launch URL, is the counter page with its label and both buttons.
  defp assert_same_html(%Desktop{port: port, url: url, token: token}) do
    %URI{path: path, query: query} = URI.parse(url)
    {302, headers, _} = get(port, path <> "?" <> query, [])
    cookie_name = Guard.cookie_name(port)

    assert Enum.any?(headers, fn {k, v} ->
             k == "set-cookie" and String.starts_with?(v, cookie_name <> "=")
           end)

    {status, _headers, body} = get(port, path, [{"cookie", "#{cookie_name}=#{token}"}])
    assert status == 200

    document = Floki.parse_document!(body)
    assert [_] = Floki.find(document, ~s([id="count"]))
    assert Floki.find(document, ~s([id="count"])) |> Floki.text() =~ "Count: 0"

    assert [_] = Floki.find(document, ~s(button#inc[aria-keyshortcuts="Alt+ArrowUp"]))
    assert [_] = Floki.find(document, ~s(button#dec[aria-keyshortcuts="Alt+ArrowDown"]))
  end

  # Sends the frame the close event its close box sends. The framework's
  # backend does the wx call; apps and examples never call wx themselves.
  defp close_frame do
    {:ok, handle, _url} = Window.__handle__(Window)
    assert WxBackend.request_close(handle) == :ok
  end

  # Whether the page in the window reports document.hasFocus() within 10 s.
  defp page_focused?(tries \\ 40) do
    {:ok, handle, _url} = Window.__handle__(Window)

    cond do
      WxBackend.page_focused?(handle) == true -> true
      tries == 0 -> false
      true -> Process.sleep(250) && page_focused?(tries - 1)
    end
  end

  # Whether any byte comes back for a request on `port` within 3 s.
  defp served?(port) do
    case :gen_tcp.connect({127, 0, 0, 1}, port, [:binary, active: false], 1_000) do
      {:ok, socket} ->
        _ = :gen_tcp.send(socket, "GET / HTTP/1.1\r\nhost: 127.0.0.1\r\n\r\n")
        result = :gen_tcp.recv(socket, 0, 3_000)
        :gen_tcp.close(socket)
        match?({:ok, _}, result)

      {:error, _} ->
        false
    end
  end

  # A plain HTTP/1.1 GET over :gen_tcp. :httpc is not used because :inets
  # is not a dependency of this project.
  defp get(port, target, headers) do
    {:ok, socket} = :gen_tcp.connect({127, 0, 0, 1}, port, [:binary, active: false], 2_000)

    request =
      "GET #{target} HTTP/1.1\r\nhost: 127.0.0.1:#{port}\r\nconnection: close\r\n" <>
        Enum.map_join(headers, "", fn {k, v} -> "#{k}: #{v}\r\n" end) <> "\r\n"

    :ok = :gen_tcp.send(socket, request)
    response = recv_all(socket, "")
    :gen_tcp.close(socket)

    [head, body] = String.split(response, "\r\n\r\n", parts: 2)
    [status_line | lines] = String.split(head, "\r\n")
    ["HTTP/1.1", code | _] = String.split(status_line, " ")

    resp_headers =
      for line <- lines do
        [k, v] = String.split(line, ":", parts: 2)
        {String.downcase(k), String.trim(v)}
      end

    body =
      if {"transfer-encoding", "chunked"} in resp_headers, do: dechunk(body, ""), else: body

    {String.to_integer(code), resp_headers, body}
  end

  defp recv_all(socket, acc) do
    case :gen_tcp.recv(socket, 0, 5_000) do
      {:ok, data} -> recv_all(socket, acc <> data)
      {:error, _} -> acc
    end
  end

  defp dechunk(data, acc) do
    [size, rest] = String.split(data, "\r\n", parts: 2)

    case String.to_integer(size, 16) do
      0 ->
        acc

      n ->
        <<chunk::binary-size(n), "\r\n", rest::binary>> = rest
        dechunk(rest, acc <> chunk)
    end
  end
end
