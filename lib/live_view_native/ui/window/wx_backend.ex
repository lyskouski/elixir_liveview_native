defmodule LiveViewNative.UI.Window.WxBackend do
  @moduledoc """
  The default `LiveViewNative.UI.Window.Backend`: an OTP `:wx` frame with a
  `:wxWebView` that fills it (`docs/adr/R-039.md`, D8).

  `open/1` starts a process that owns the wx environment, the frame and the
  WebView, and returns its pid as the handle. That process:

    * creates a plain `wxFrame` with the title, size and minimum size. With
      `resizable: false` only the resize border and the maximize box are
      removed, so the close box and the system menu, and with them the
      platform's close shortcut, always stay;
    * puts a `:wxWebView` that loads the URL once, at creation, inside the
      frame, and shows the frame;
    * gives the WebView keyboard focus when the page has loaded, so the app
      can be used from the keyboard without a click first;
    * sends `{:lvn_window_backend, pid, :closed}` to the owner when the user
      closes the frame, then destroys it and exits normally.

  It registers no accelerator table or hotkey of its own; menu shortcuts
  come only from a `set_menu` command (`docs/adr/R-064.md`). It registers
  no menu bar or tray icon unless one is requested through
  `LiveViewNative.UI.Services`. It never
  shows or logs the URL, and does not copy the page `<title>` into the
  frame title.

  The same process runs the desktop services of `docs/adr/R-040.md`: it
  passes `{:services, op, args}` requests and every wx event it does not
  handle itself to `LiveViewNative.UI.Desktop.Services.WxBackend`, because
  wx calls must run in the process that owns the frame.

  All `:wx` modules are called only at run time, so the project compiles on
  an OTP build without `:wx`; `LiveViewNative.UI.Window.available?/0` tells
  whether this backend can be used.
  """

  @behaviour LiveViewNative.UI.Window.Backend

  import Bitwise

  alias LiveViewNative.UI.Desktop.Services.WxBackend, as: Services

  # Values of wx.hrl (wxWidgets 3.x). They are plain integers there, not
  # run-time constants, so they are copied here.
  @wx_caption 0x20000000
  @wx_system_menu 0x0800
  @wx_resize_border 0x0040
  @wx_minimize_box 0x0400
  @wx_maximize_box 0x0200
  @wx_close_box 0x1000
  @wx_clip_children 0x00400000
  @wx_default_frame_style @wx_system_menu ||| @wx_resize_border ||| @wx_minimize_box |||
                            @wx_maximize_box ||| @wx_close_box ||| @wx_caption |||
                            @wx_clip_children
  @wx_vertical 0x0008
  @wx_expand 0x2000

  @webview_backends ["wxWebViewWebKit", "wxWebViewEdge", "wxWebViewIE"]
  @timeout 5_000
  @open_timeout 30_000

  @doc false
  # The style bits used by the frame, by name, for tests.
  @spec style_flags() :: %{atom() => non_neg_integer()}
  def style_flags do
    %{
      caption: @wx_caption,
      system_menu: @wx_system_menu,
      resize_border: @wx_resize_border,
      minimize_box: @wx_minimize_box,
      maximize_box: @wx_maximize_box,
      close_box: @wx_close_box
    }
  end

  @doc false
  # The frame style: the default frame style, without the resize border and
  # the maximize box when the window is not resizable.
  @spec frame_style(boolean()) :: non_neg_integer()
  def frame_style(true), do: @wx_default_frame_style

  def frame_style(false),
    do: @wx_default_frame_style &&& bnot(@wx_resize_border ||| @wx_maximize_box)

  @doc """
  Opens the window and returns the pid of the process that owns it, once
  the frame is shown. Errors hold only the error class and the exception
  module, never a message that could include the URL.
  """
  @impl true
  @spec open(LiveViewNative.UI.Window.Backend.config()) :: {:ok, pid()} | {:error, term()}
  def open(config) do
    case :proc_lib.start(__MODULE__, :init_frame, [config], @open_timeout) do
      {:ok, pid} -> {:ok, pid}
      {:error, reason} -> {:error, reason}
      other -> {:error, {:bad_start, error_tag(other)}}
    end
  catch
    kind, reason -> {:error, {kind, error_tag(reason)}}
  end

  @doc """
  Sets the frame title, which is also the window's accessible name.
  """
  @impl true
  @spec set_title(pid(), String.t()) :: :ok | {:error, term()}
  def set_title(pid, title) when is_pid(pid) and is_binary(title) do
    case call(pid, {:set_title, title}) do
      :ok -> :ok
      {:error, reason} -> {:error, reason}
    end
  end

  @doc """
  Destroys the frame and its wx environment. Returns `:ok` also when the
  window is already closed.
  """
  @impl true
  @spec close(pid()) :: :ok
  def close(pid) when is_pid(pid) do
    _ = call(pid, :close)
    :ok
  end

  @doc false
  # For the :wx tests only: the wx env, the frame and the WebView, to read
  # the frame's properties from the test process with :wx.set_env/1.
  @spec info(pid()) :: map() | {:error, term()}
  def info(pid), do: call(pid, :info)

  @doc false
  # For the desktop tests only (docs/adr/R-041.md, D10): asks the frame to
  # close with :wxWindow.close/1, which sends the same close event as the
  # close box and Alt+F4. Apps and examples never call :wx themselves.
  @spec request_close(pid()) :: :ok | {:error, term()}
  def request_close(pid), do: call(pid, :request_close)

  @doc false
  # For the desktop tests only (docs/adr/R-041.md, validation note on
  # keyboard focus): whether the page in the WebView reports
  # document.hasFocus(), so keys reach it without a pointer action or Tab.
  # wx's own focus (findFocus/0) can name the WebView while the toolkit focus
  # is elsewhere, so the tests ask the page.
  @spec page_focused?(pid()) :: boolean() | {:error, term()}
  def page_focused?(pid), do: call(pid, :page_focused?)

  @doc false
  # Whether :wxWebView has a usable backend. Starts and destroys a wx
  # environment, so LiveViewNative.UI.Window.available?/0 runs it in a
  # separate process.
  @spec webview_available?() :: boolean()
  def webview_available? do
    {:ok, _} = Application.ensure_all_started(:wx)
    _ = :wx.new()

    try do
      Enum.any?(backend_names(), fn name -> :wxWebView.isBackendAvailable(name) == true end)
    after
      :wx.destroy()
    end
  catch
    _, _ -> false
  end

  defp backend_names do
    default =
      try do
        [:wxe_util.get_const(:wxWebViewBackendDefault)]
      catch
        _, _ -> []
      end

    default ++ @webview_backends
  end

  # -- the window process ------------------------------------------------------------

  @doc false
  @spec init_frame(LiveViewNative.UI.Window.Backend.config()) :: no_return()
  def init_frame(config) do
    owner_ref = Process.monitor(config.owner)

    case create(config) do
      {:ok, state} ->
        :proc_lib.init_ack({:ok, self()})

        loop(
          Map.merge(state, %{
            owner: config.owner,
            owner_ref: owner_ref,
            focused: false,
            services: Services.initial_state()
          })
        )

      {:error, reason} ->
        :proc_lib.init_ack({:error, reason})
        exit(:normal)
    end
  end

  defp create(config) do
    {:ok, _} = Application.ensure_all_started(:wx)
    _ = :wx.new()
    {width, height} = config.size

    frame =
      :wxFrame.new(:wx.null(), -1, config.title,
        size: {width, height},
        style: frame_style(config.resizable)
      )

    :wxWindow.setMinSize(frame, config.min_size)
    unless config.resizable, do: :wxWindow.setMaxSize(frame, config.size)

    webview = :wxWebView.new(frame, -1, url: config.url)
    sizer = :wxBoxSizer.new(@wx_vertical)
    _ = :wxSizer.add(sizer, webview, proportion: 1, flag: @wx_expand)
    :wxWindow.setSizer(frame, sizer)

    :ok = :wxEvtHandler.connect(frame, :close_window)
    :ok = :wxEvtHandler.connect(webview, :webview_loaded)
    _ = :wxWindow.show(frame)

    {:ok, %{frame: frame, webview: webview, env: :wx.get_env()}}
  catch
    kind, reason ->
      destroy_env()
      {:error, {kind, error_tag(reason)}}
  end

  defp loop(state) do
    receive do
      {:wx, _id, _obj, _data, {:wxClose, :close_window}} ->
        send(state.owner, {:lvn_window_backend, self(), :closed})
        destroy(state)
        exit(:normal)

      {:wx, _id, _obj, _data, event}
      when elem(event, 0) == :wxWebView and elem(event, 1) == :webview_loaded ->
        if state.focused do
          loop(state)
        else
          # Raise first: on a top-level frame it asks the system to activate
          # the window and give it keyboard focus (on GTK `gtk_window_present`,
          # which sets the X input focus itself when no window manager runs).
          # setFocus/1 alone only moves focus inside the frame, so a window
          # that the system never focused could not take keys without a
          # pointer action (2.1.1, 2.4.3; docs/adr/R-041.md, Implementation
          # notes, fallback for assumption 4).
          #
          # setFocus/1 marks the WebView focused for wx, but on wxGTK the
          # WebKit widget sits inside a container and does not get the
          # toolkit's keyboard focus from it: the page then reports
          # document.hasFocus() == false and gets no key until the user
          # presses Tab. navigate/1 runs the same focus move as Tab inside
          # the frame, whose only child is the WebView, so the toolkit focus
          # lands in the page on every platform. It must be the last call:
          # a setFocus/1 after it undoes the move on wxGTK
          # (docs/adr/R-041.md, validation note on keyboard focus).
          :wxWindow.raise(state.frame)
          :wxWindow.setFocus(state.webview)
          _ = :wxWindow.navigate(state.webview)
          loop(%{state | focused: true})
        end

      {:lvn_wx, from, {:set_title, title}} ->
        :wxFrame.setTitle(state.frame, title)
        reply(from, :ok)
        loop(state)

      {:lvn_wx, from, :close} ->
        destroy(state)
        reply(from, :ok)
        exit(:normal)

      {:lvn_wx, from, :info} ->
        reply(from, %{env: state.env, frame: state.frame, webview: state.webview})
        loop(state)

      {:lvn_wx, from, :request_close} ->
        _ = :wxWindow.close(state.frame)
        reply(from, :ok)
        loop(state)

      {:lvn_wx, from, :page_focused?} ->
        result =
          try do
            :wxWebView.runScript(state.webview, "String(document.hasFocus())") == {true, ~c"true"}
          catch
            _kind, _reason -> false
          end

        reply(from, result)
        loop(state)

      # Desktop services run here, because wx objects belong to the process
      # that owns the frame (docs/adr/R-040.md, D6).
      {:lvn_wx, from, {:services, op, args}} ->
        {result, services} =
          try do
            Services.in_frame(op, args, services_ctx(state), state.services)
          catch
            kind, reason -> {{:error, {kind, error_tag(reason)}}, state.services}
          end

        reply(from, result)
        loop(%{state | services: services})

      {:lvn_wx_services, message} ->
        loop(%{state | services: services_step(:handle_message, message, state)})

      {:DOWN, ref, :process, _, _} when ref == state.owner_ref ->
        destroy(state)
        exit(:normal)

      {:wx, _id, _obj, _data, _event} = event ->
        loop(%{state | services: services_step(:handle_event, event, state)})

      _ ->
        loop(state)
    end
  end

  defp services_ctx(state), do: %{frame: state.frame, webview: state.webview}

  # A services failure never stops the window.
  defp services_step(fun, message, state) do
    apply(Services, fun, [message, services_ctx(state), state.services])
  catch
    _, _ -> state.services
  end

  defp destroy(state) do
    # The tray icon is not a child of the frame, so it goes first.
    try do
      Services.destroy(Map.get(state, :services))
    catch
      _, _ -> :ok
    end

    try do
      :wxFrame.destroy(state.frame)
    catch
      _, _ -> :ok
    end

    destroy_env()
  end

  defp destroy_env do
    :wx.destroy()
  catch
    _, _ -> :ok
  end

  # -- calls into the window process -------------------------------------------------

  defp call(pid, request) do
    ref = Process.monitor(pid)
    send(pid, {:lvn_wx, {self(), ref}, request})

    receive do
      {^ref, reply} ->
        Process.demonitor(ref, [:flush])
        reply

      {:DOWN, ^ref, :process, _, _} ->
        {:error, :closed}
    after
      @timeout ->
        Process.demonitor(ref, [:flush])
        {:error, :timeout}
    end
  end

  defp reply({pid, ref}, value), do: send(pid, {ref, value})

  # Only the exception module or a plain atom: an exception message, or a
  # term from wx, could hold the URL.
  defp error_tag(%module{__exception__: true}), do: module
  defp error_tag(reason) when is_atom(reason), do: reason
  defp error_tag({reason, _}) when is_atom(reason), do: reason
  defp error_tag(_), do: :error
end
