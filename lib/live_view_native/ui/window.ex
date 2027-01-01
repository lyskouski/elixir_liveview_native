defmodule LiveViewNative.UI.Window do
  @moduledoc """
  The desktop window: shows the desktop runtime's launch URL in a native
  window with a WebView (`docs/adr/R-039.md`).

  Apps and screens never call this module. Only the framework's desktop
  start path does, so app code stays the same on every platform. The window
  itself is drawn by a backend that implements
  `LiveViewNative.UI.Window.Backend`. The default backend is
  `LiveViewNative.UI.Window.WxBackend`, an OTP `:wx` frame with a
  `:wxWebView`; set another one with the `:backend` option or the
  `:window_backend` application env of `:live_view_native`.

  ## Example

      {:ok, desktop} = LiveViewNative.UI.Desktop.start(endpoint: MyAppWeb.Endpoint)
      {:ok, window} = LiveViewNative.UI.Window.open(url: desktop)

      receive do
        {:lvn_window, ^window, :closed} -> LiveViewNative.UI.Desktop.stop(desktop)
      end

  ## The token

  The launch URL holds the desktop token. It is never logged, `inspect/1` of
  a window shows `**redacted**` in its place, validation errors never quote a
  value, and every backend error and exit reason has the token and the URL
  replaced with `**redacted**` before it is returned or logged.

  ## Accessibility

  The window's accessible name is its title: the app's manifest `name` by
  default, and never blank, because a blank title is rejected. Its role is
  the platform's standard top-level window. The content is the same HTML the
  Web gets, so its roles, names and states reach the screen reader unchanged.
  The backend focuses the WebView once the page is loaded, keeps the close
  box and system menu so the platform close shortcut always works, and adds
  no shortcuts of its own. The default minimum width is 320, the WCAG reflow
  width.
  """

  use GenServer

  require Logger

  alias LiveViewNative.UI.Window.{Backend, WxBackend}

  @default_size {1024, 768}
  @default_min_size {320, 480}
  @known [:url, :title, :size, :min_size, :resizable, :backend, :name, :owner]
  @call_timeout 15_000

  defstruct [:pid, :name, :url, :title, :size, :min_size, :resizable, :backend, :owner]

  @typedoc """
  An open window.

    * `:pid` - the window process.
    * `:name` - its registered name.
    * `:url` - the launch URL. Shown as redacted by `inspect/1`.
    * `:title`, `:size`, `:min_size`, `:resizable` - the validated options.
    * `:backend` - the backend module.
    * `:owner` - the process that receives `{:lvn_window, window, :closed}`.
  """
  @type t :: %__MODULE__{
          pid: pid() | nil,
          name: atom(),
          url: String.t(),
          title: String.t(),
          size: {pos_integer(), pos_integer()},
          min_size: {pos_integer(), pos_integer()},
          resizable: boolean(),
          backend: module(),
          owner: pid()
        }

  @type window :: t() | atom() | pid()

  @type error :: %{field: atom(), message: String.t()}

  @doc """
  The default window size, `{1024, 768}`.
  """
  @spec default_size() :: {pos_integer(), pos_integer()}
  def default_size, do: @default_size

  @doc """
  The default minimum window size, `{320, 480}`. The width is the WCAG 2.1
  reflow width (1.4.10).
  """
  @spec default_min_size() :: {pos_integer(), pos_integer()}
  def default_min_size, do: @default_min_size

  @doc """
  Opens a window and returns it.

  Options, all checked before any backend is called. Every broken rule is
  returned together as `{:error, [%{field: atom, message: String.t()}]}`:

    * `:url` (required) - an `http://127.0.0.1:<port>/...` URL, normally
      the `url` of a `LiveViewNative.UI.Desktop` runtime. The runtime struct
      itself is also accepted.
    * `:title` - a non-blank string. Defaults to the `name` of
      `LiveViewNative.UI.Project.current/0`.
    * `:size` - `{width, height}`, positive integers. Defaults to
      `{1024, 768}`.
    * `:min_size` - `{width, height}`, positive integers, no larger than
      `:size`. Defaults to `{320, 480}`.
    * `:resizable` - a boolean. Defaults to `true`.
    * `:backend` - a module that implements
      `LiveViewNative.UI.Window.Backend`. Defaults to the `:window_backend`
      application env, or `LiveViewNative.UI.Window.WxBackend`.
    * `:name` - the registered name. Defaults to `LiveViewNative.UI.Window`.
    * `:owner` - the pid that receives `{:lvn_window, window, :closed}` when
      the user closes the window. Defaults to the caller.

  Other results: `{:error, :unsupported}` when the default `WxBackend` is
  used and `available?/0` is `false`; `{:error, {:backend, reason}}` when the
  backend fails (with the token redacted); `{:error, :already_started}` when
  the name is taken.

  The window is not linked to the caller, so a backend failure never
  crashes it. The window monitors its owner and closes when the owner exits.
  Monitor `window.pid` to notice a window crash.
  """
  @spec open(keyword()) ::
          {:ok, t()}
          | {:error, [error()]}
          | {:error, :unsupported | :already_started | {:backend, term()}}
  def open(opts) do
    with {:ok, config} <- validate(opts),
         :ok <- supported(config) do
      case GenServer.start(__MODULE__, config, name: config.name) do
        {:ok, pid} -> {:ok, window_struct(config, pid)}
        error -> start_error(error)
      end
    end
  end

  @doc """
  Starts a window linked to the caller and returns its pid, for a
  supervision tree (see `child_spec/1`). Takes the options of `open/1`. Give
  `:owner`, because the default owner would be the supervisor.
  """
  @spec start_link(keyword()) ::
          {:ok, pid()}
          | {:error, [error()]}
          | {:error, :unsupported | :already_started | {:backend, term()}}
  def start_link(opts) do
    with {:ok, config} <- validate(opts),
         :ok <- supported(config) do
      case GenServer.start_link(__MODULE__, config, name: config.name) do
        {:ok, pid} -> {:ok, pid}
        error -> start_error(error)
      end
    end
  end

  @doc """
  A child spec that starts the window with `start_link/1`. It uses
  `restart: :transient`, so a window the user closed is not opened again,
  but a crashed one is.
  """
  @spec child_spec(keyword()) :: Supervisor.child_spec()
  def child_spec(opts) when is_list(opts) do
    %{
      id: {__MODULE__, Keyword.get(opts, :name, __MODULE__)},
      start: {__MODULE__, :start_link, [opts]},
      restart: :transient
    }
  end

  @doc """
  Closes a window, given its struct, name or pid, and waits until its
  process has stopped. Returns `:ok` also when the window is already closed.
  The owner is not sent `{:lvn_window, window, :closed}`.
  """
  @spec close(window()) :: :ok
  def close(window) do
    case whereis(window) do
      nil ->
        :ok

      pid ->
        ref = Process.monitor(pid)

        try do
          GenServer.call(pid, :close, @call_timeout)
        catch
          :exit, _ -> :ok
        end

        # A window that does not stop in time is killed, so close/1 never
        # blocks its caller forever.
        receive do
          {:DOWN, ^ref, :process, _, _} -> :ok
        after
          @call_timeout ->
            Process.exit(pid, :kill)

            receive do
              {:DOWN, ^ref, :process, _, _} -> :ok
            end
        end
    end
  end

  @doc """
  Returns the struct of a running window, given its struct, name or pid,
  with the validated options. Raises `ArgumentError` when it is not running.
  """
  @spec info(window()) :: t()
  def info(window) do
    case whereis(window) do
      nil ->
        raise ArgumentError, "the window #{inspect(name_of(window))} is not running"

      pid ->
        try do
          GenServer.call(pid, :info, @call_timeout)
        catch
          :exit, _ ->
            raise ArgumentError, "the window #{inspect(name_of(window))} is not running"
        end
    end
  end

  @doc """
  Sets the title of a running window, which is also its accessible name.
  The title must be a non-blank string, as for `open/1`. Returns
  `{:error, :not_running}` when the window is not running.
  """
  @spec set_title(window(), String.t()) ::
          :ok | {:error, [error()]} | {:error, :not_running | {:backend, term()}}
  def set_title(window, title) do
    case title_errors(title) do
      [] ->
        case whereis(window) do
          nil ->
            {:error, :not_running}

          pid ->
            try do
              GenServer.call(pid, {:set_title, title}, @call_timeout)
            catch
              :exit, _ -> {:error, :not_running}
            end
        end

      errors ->
        {:error, errors}
    end
  end

  @doc """
  Returns `true` only when a WebView window can be opened: `:wx` and
  `:wxWebView` load, a display is available (on Linux, `DISPLAY` or
  `WAYLAND_DISPLAY` is set) and `:wxWebView.isBackendAvailable/1` is `true`
  for the default backend. Never raises.

  The check runs once in a separate process and its result is cached for
  the life of the VM. The `:window_available?` application env of
  `:live_view_native`, when a boolean, is returned instead. It is meant for
  tests only.
  """
  @spec available?() :: boolean()
  def available? do
    case Application.fetch_env(:live_view_native, :window_available?) do
      {:ok, value} when is_boolean(value) -> value
      _ -> cached_check()
    end
  end

  @doc false
  # Why a WebView window cannot open on this machine: one line, the first
  # reason that holds, in the order available?/0 checks them. Used by the
  # `mix ui.run` error and by the test helpers (docs/adr/R-041.md, D5).
  @spec unsupported_reason() :: String.t()
  def unsupported_reason do
    cond do
      not display?() ->
        "no display (DISPLAY and WAYLAND_DISPLAY are unset)"

      not Code.ensure_loaded?(:wx) ->
        ":wx is not in this OTP build (on Debian and Ubuntu: apt install erlang-wx)"

      not Code.ensure_loaded?(:wxWebView) ->
        ":wxWebView is not in this OTP build"

      Application.get_env(:live_view_native, :window_available?) == false ->
        "a WebView window is disabled by config :live_view_native, window_available?: false"

      (line = windows_webview_line()) != nil ->
        line

      true ->
        ":wxWebView has no usable backend, or wx did not start within 5 s " <>
          "(on Linux install WebKitGTK, and run under dbus-run-session if GTK stalls)"
    end
  end

  # -- validation ----------------------------------------------------------------

  @doc false
  # Checks every option and returns the config, or every error in a fixed
  # field order. Messages never include values, because a URL holds the token.
  @spec validate(term()) :: {:ok, map()} | {:error, [error(), ...]}
  def validate(opts) do
    if is_list(opts) and Keyword.keyword?(opts) do
      do_validate(opts)
    else
      {:error, [error(:opts, "options must be a keyword list")]}
    end
  end

  defp do_validate(opts) do
    {url, url_errors} = check_url(Keyword.fetch(opts, :url))
    {title, title_errors} = check_title(opts)
    {size, size_errors} = check_size(:size, Keyword.get(opts, :size, @default_size))

    {min_size, min_errors} =
      check_size(:min_size, Keyword.get(opts, :min_size, @default_min_size))

    min_errors = min_errors ++ check_min_fits(size, min_size)
    {resizable, resizable_errors} = check_resizable(Keyword.get(opts, :resizable, true))
    {backend, backend_errors} = check_backend(Keyword.get(opts, :backend, default_backend()))
    {name, name_errors} = check_name(Keyword.get(opts, :name, __MODULE__))
    {owner, owner_errors} = check_owner(Keyword.get(opts, :owner, self()))

    unknown =
      for {key, _} <- opts, key not in @known, uniq: true, do: error(key, "unknown option")

    errors =
      url_errors ++
        title_errors ++
        size_errors ++
        min_errors ++
        resizable_errors ++ backend_errors ++ name_errors ++ owner_errors ++ unknown

    case errors do
      [] ->
        {:ok,
         %{
           url: url,
           title: title,
           size: size,
           min_size: min_size,
           resizable: resizable,
           backend: backend,
           name: name,
           owner: owner
         }}

      errors ->
        {:error, errors}
    end
  end

  defp check_url(:error), do: {nil, [error(:url, "is required")]}

  defp check_url({:ok, %LiveViewNative.UI.Desktop{url: url}}), do: check_url({:ok, url})

  defp check_url({:ok, url}) do
    if loopback_url?(url),
      do: {url, []},
      else: {nil, [error(:url, "must be an http://127.0.0.1:<port> URL")]}
  end

  defp loopback_url?(url) when is_binary(url) do
    with true <- Regex.match?(~r"\Ahttp://127\.0\.0\.1:[0-9]{1,5}(?=[/?#]|\z)", url),
         %URI{scheme: "http", host: "127.0.0.1", port: port, path: path, userinfo: nil}
         when is_integer(port) and port in 1..65_535 <- URI.parse(url) do
      is_nil(path) or String.starts_with?(path, "/")
    else
      _ -> false
    end
  end

  defp loopback_url?(_), do: false

  defp check_title(opts) do
    case Keyword.fetch(opts, :title) do
      {:ok, title} ->
        case title_errors(title) do
          [] -> {title, []}
          errors -> {nil, errors}
        end

      :error ->
        case manifest_name() do
          {:ok, title} -> {title, []}
          :error -> {nil, [error(:title, "no :title given and no app manifest found")]}
        end
    end
  end

  defp manifest_name do
    case LiveViewNative.UI.Project.current() do
      %{name: name} when is_binary(name) ->
        if String.trim(name) != "", do: {:ok, name}, else: :error

      _ ->
        :error
    end
  rescue
    _ -> :error
  end

  defp title_errors(title) when is_binary(title) do
    if String.trim(title) != "", do: [], else: [error(:title, "must not be blank")]
  end

  defp title_errors(_), do: [error(:title, "must be a non-blank string")]

  defp check_size(_field, {w, h} = size)
       when is_integer(w) and is_integer(h) and w > 0 and h > 0,
       do: {size, []}

  defp check_size(field, _),
    do: {nil, [error(field, "must be {width, height} with positive integers")]}

  defp check_min_fits({w, h}, {min_w, min_h}) when min_w > w or min_h > h,
    do: [error(:min_size, "must not be larger than :size")]

  defp check_min_fits(_, _), do: []

  defp check_resizable(value) when is_boolean(value), do: {value, []}
  defp check_resizable(_), do: {nil, [error(:resizable, "must be true or false")]}

  defp check_backend(backend) do
    if backend_module?(backend),
      do: {backend, []},
      else: {nil, [error(:backend, "must implement LiveViewNative.UI.Window.Backend")]}
  end

  defp backend_module?(module) when is_atom(module) and not is_nil(module) do
    Code.ensure_loaded?(module) and
      Backend in List.flatten(Keyword.get_values(module.module_info(:attributes), :behaviour))
  rescue
    _ -> false
  end

  defp backend_module?(_), do: false

  defp check_name(name) when is_atom(name) and not is_nil(name), do: {name, []}
  defp check_name(_), do: {nil, [error(:name, "must be an atom")]}

  defp check_owner(owner) when is_pid(owner), do: {owner, []}
  defp check_owner(_), do: {nil, [error(:owner, "must be a pid")]}

  defp default_backend, do: Application.get_env(:live_view_native, :window_backend, WxBackend)

  defp error(field, message), do: %{field: field, message: message}

  defp supported(%{backend: WxBackend}) do
    if available?(), do: :ok, else: {:error, :unsupported}
  end

  defp supported(_), do: :ok

  defp start_error({:error, {:already_started, _}}), do: {:error, :already_started}
  defp start_error({:error, {:shutdown, {:backend, reason}}}), do: {:error, {:backend, reason}}
  defp start_error({:error, reason}), do: {:error, reason}
  defp start_error(:ignore), do: {:error, :ignore}

  defp window_struct(config, pid) do
    %__MODULE__{
      pid: pid,
      name: config.name,
      url: config.url,
      title: config.title,
      size: config.size,
      min_size: config.min_size,
      resizable: config.resizable,
      backend: config.backend,
      owner: config.owner
    }
  end

  @doc false
  # The backend handle and the launch URL of a running window, for
  # `LiveViewNative.UI.Desktop.Services` (docs/adr/R-040.md, D6). The URL is
  # returned only for `redact/2` and is never logged.
  @spec __handle__(window()) :: {:ok, Backend.handle(), String.t()} | :error
  def __handle__(window) do
    case whereis(window) do
      nil ->
        :error

      pid ->
        try do
          GenServer.call(pid, :handle, @call_timeout)
        catch
          :exit, _ -> :error
        end
    end
  end

  # -- redaction -------------------------------------------------------------------

  @doc false
  # The token in a launch URL, or nil.
  @spec token(term()) :: String.t() | nil
  def token(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{query: query} when is_binary(query) ->
        case URI.decode_query(query) |> Map.get(LiveViewNative.UI.Desktop.token_param()) do
          token when is_binary(token) and token != "" -> token
          _ -> nil
        end

      _ ->
        nil
    end
  rescue
    _ -> nil
  end

  def token(_), do: nil

  @doc false
  # Replaces the token, and the whole URL, everywhere inside `term`.
  @spec redact(term(), String.t() | nil) :: term()
  def redact(term, url) do
    case token(url) do
      nil -> term
      token -> walk(term, url, String.replace(url, token, "**redacted**"), token)
    end
  rescue
    # Fails closed: a term that cannot be walked is not shown at all.
    _ -> :"**redacted**"
  end

  defp walk(bin, url, redacted_url, token) when is_binary(bin) do
    bin
    |> String.replace(url, redacted_url)
    |> String.replace(token, "**redacted**")
  end

  defp walk([head | tail], url, r, token),
    do: [walk(head, url, r, token) | walk(tail, url, r, token)]

  defp walk(tuple, url, r, token) when is_tuple(tuple) do
    tuple |> Tuple.to_list() |> Enum.map(&walk(&1, url, r, token)) |> List.to_tuple()
  end

  # :maps functions also take structs, which are not Enumerable.
  defp walk(map, url, r, token) when is_map(map) do
    map
    |> :maps.to_list()
    |> Enum.map(fn {k, v} -> {walk(k, url, r, token), walk(v, url, r, token)} end)
    |> :maps.from_list()
  end

  defp walk(other, _url, _r, _token), do: other

  # -- available?/0 ----------------------------------------------------------------

  defp cached_check do
    case :persistent_term.get({__MODULE__, :available?}, :unknown) do
      value when is_boolean(value) ->
        value

      :unknown ->
        value = check_available()
        :persistent_term.put({__MODULE__, :available?}, value)
        value
    end
  end

  defp check_available do
    display?() and Code.ensure_loaded?(:wx) and Code.ensure_loaded?(:wxWebView) and
      check_in_process()
  catch
    _, _ -> false
  end

  # On Linux, wx cannot open a frame without an X11 or Wayland display, and
  # starting it there is not attempted.
  defp display? do
    case :os.type() do
      {:unix, :linux} ->
        Enum.any?(["DISPLAY", "WAYLAND_DISPLAY"], &(System.get_env(&1) not in [nil, ""]))

      _ ->
        true
    end
  end

  defp check_in_process, do: in_process(&WxBackend.webview_available?/0) == true

  # On a Windows host where wx loads but WebView2 is not available, the line
  # that names the WebView2 Runtime (docs/adr/R-043.md, D4). nil otherwise.
  defp windows_webview_line do
    with {:win32, _} <- :os.type(),
         {:error, line} when is_binary(line) <- in_process(&WxBackend.host_webview_backend/0),
         true <- line =~ "WebView2" do
      line
    else
      _ -> nil
    end
  end

  # Runs `fun` in a separate process, because it starts and destroys a wx
  # environment. Returns its result, or nil after a crash or 5 s.
  defp in_process(fun) do
    parent = self()
    ref = make_ref()

    {pid, monitor} = spawn_monitor(fn -> send(parent, {ref, fun.()}) end)

    receive do
      {^ref, value} ->
        Process.demonitor(monitor, [:flush])
        value

      {:DOWN, ^monitor, :process, ^pid, _} ->
        nil
    after
      5_000 ->
        Process.exit(pid, :kill)
        Process.demonitor(monitor, [:flush])
        nil
    end
  end

  # -- lookup ------------------------------------------------------------------------

  defp name_of(%__MODULE__{pid: pid, name: name}), do: pid || name
  defp name_of(other), do: other

  defp whereis(window) do
    case name_of(window) do
      pid when is_pid(pid) -> if Process.alive?(pid), do: pid
      name when is_atom(name) and not is_nil(name) -> Process.whereis(name)
      _ -> nil
    end
  end

  # -- the window process --------------------------------------------------------

  @impl true
  def init(config) do
    Process.flag(:trap_exit, true)
    owner_ref = Process.monitor(config.owner)
    window = window_struct(config, self())
    url = config.url

    backend_config = %{
      url: url,
      title: config.title,
      size: config.size,
      min_size: config.min_size,
      resizable: config.resizable,
      owner: self()
    }

    case safe_open(config.backend, backend_config) do
      {:ok, handle} ->
        handle_ref = if is_pid(handle), do: Process.monitor(handle)

        {:ok,
         %{
           window: window,
           handle: handle,
           handle_ref: handle_ref,
           owner_ref: owner_ref,
           closed: false
         }}

      {:error, reason} ->
        reason = redact(reason, url)
        Logger.warning("LiveViewNative.UI.Window backend failed to open: " <> inspect(reason))
        {:stop, {:shutdown, {:backend, reason}}}
    end
  end

  defp safe_open(backend, config) do
    case backend.open(config) do
      {:ok, handle} -> {:ok, handle}
      {:error, reason} -> {:error, reason}
      other -> {:error, {:bad_return, other}}
    end
  catch
    kind, reason -> {:error, {kind, reason}}
  end

  @impl true
  def handle_call(:info, _from, state), do: {:reply, state.window, state}

  def handle_call(:handle, _from, state),
    do: {:reply, {:ok, state.handle, state.window.url}, state}

  def handle_call(:close, _from, state) do
    services_closed(state)
    close_backend(state)
    {:stop, :normal, :ok, %{state | closed: true}}
  end

  def handle_call({:set_title, title}, _from, state) do
    result =
      try do
        state.window.backend.set_title(state.handle, title)
      catch
        kind, reason -> {:error, {kind, reason}}
      end

    case result do
      :ok ->
        {:reply, :ok, put_in(state.window.title, title)}

      {:error, reason} ->
        {:reply, {:error, {:backend, redact(reason, state.window.url)}}, state}
    end
  end

  @impl true
  def handle_info({:lvn_window_backend, handle, :closed}, %{handle: handle} = state) do
    services_closed(state)
    send(state.window.owner, {:lvn_window, state.window, :closed})
    {:stop, :normal, %{state | closed: true}}
  end

  def handle_info({:DOWN, ref, :process, _, _}, %{owner_ref: ref} = state) do
    services_closed(state)
    close_backend(state)
    {:stop, :normal, %{state | closed: true}}
  end

  def handle_info({:DOWN, ref, :process, _, :normal}, %{handle_ref: ref} = state) do
    send(state.window.owner, {:lvn_window, state.window, :closed})
    {:stop, :normal, %{state | closed: true}}
  end

  def handle_info({:DOWN, ref, :process, _, reason}, %{handle_ref: ref} = state) do
    reason = redact(reason, state.window.url)
    Logger.warning("LiveViewNative.UI.Window backend stopped: " <> inspect(reason))
    # Stop from a message of our own: the GenServer crash report prints the
    # last message, and the backend's raw :DOWN reason may hold the token.
    send(self(), {:lvn_window_backend_down, reason})
    {:noreply, %{state | closed: true, handle_ref: nil}}
  end

  def handle_info({:lvn_window_backend_down, reason}, state) do
    {:stop, {:backend_down, reason}, state}
  end

  def handle_info(_message, state), do: {:noreply, state}

  @impl true
  def terminate(_reason, %{closed: false} = state) do
    services_closed(state)
    close_backend(state)
  end

  def terminate(_reason, _state), do: :ok

  # The menu bar and the tray icon go away with the window
  # (docs/adr/R-040.md, D6). Errors are ignored.
  defp services_closed(state) do
    LiveViewNative.UI.Desktop.Services.window_closed(state.handle)
  catch
    _, _ -> :ok
  end

  defp close_backend(state) do
    state.window.backend.close(state.handle)
  catch
    _, _ -> :ok
  end
end

defimpl Inspect, for: LiveViewNative.UI.Window do
  import Inspect.Algebra

  def inspect(window, opts) do
    url =
      case LiveViewNative.UI.Window.token(window.url) do
        nil -> window.url
        token -> String.replace(window.url, token, "**redacted**")
      end

    fields = [
      pid: window.pid,
      name: window.name,
      url: url,
      title: window.title,
      size: window.size,
      min_size: window.min_size,
      resizable: window.resizable,
      backend: window.backend,
      owner: window.owner
    ]

    concat(["#LiveViewNative.UI.Window<", to_doc(fields, opts), ">"])
  end
end
