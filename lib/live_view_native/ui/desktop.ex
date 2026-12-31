defmodule LiveViewNative.UI.Desktop do
  @moduledoc """
  The desktop runtime: serves an app's own Phoenix endpoint on a random
  loopback port, behind a per-launch token (`docs/adr/R-038.md`).

  On desktop, the app's endpoint runs inside the installed app and a
  WebView window (R-039) shows it. A loopback port can be reached by every
  process on the machine and by every web page open in the user's browser,
  so the endpoint is never served directly. `start/1` starts a separate
  `Plug.Cowboy` listener that serves `LiveViewNative.UI.Desktop.Guard`,
  which checks every request, including the `/live/websocket` upgrade and
  static files, before it calls the endpoint. Apps do not change: the
  endpoint, router and screens are the same on every platform.

  ## What `start/1` does

    1. Starts a supervisor, linked to the caller, with a server process that
       makes the token (`:crypto.strong_rand_bytes(32)`, Base64url without
       padding) and a protected ETS table, then the listener on
       `{127, 0, 0, 1}` and port `0`, so the operating system picks a free
       port. The real port is read back with `:ranch.get_port/1`.
    2. Writes the endpoint's application env: `url` with host `127.0.0.1`
       and the real port, `check_origin: ["http://127.0.0.1:<port>"]` and
       `server: false`. The endpoint's own HTTP server stays off.
    3. Opens the guard. Until then every request gets `403`.

  The endpoint is **not** started by `start/1`. Start the runtime first and
  the endpoint (or the app that supervises it) second; when the endpoint is
  already running, `start/1` returns `{:error, :endpoint_already_started}`,
  because a running endpoint has already cached its origin check.

  ## The token

  The token exists only in memory: in the runtime's processes and in the
  returned struct. It is never written to the application env, a file,
  `sys.config` or the log, and `inspect/1` of the struct shows
  `**redacted**` in its place. The launch `url` carries it once, in the
  `lvn_desktop_token` query parameter; the guard trades it for a session
  cookie named `_lvn_desktop_token_<port>` and redirects to the same path
  without the parameter.

  ## Example

      {:ok, desktop} = LiveViewNative.UI.Desktop.start(endpoint: MyAppWeb.Endpoint)
      {:ok, _} = Application.ensure_all_started(:my_app)
      # R-039 loads desktop.url into the window
      :ok = LiveViewNative.UI.Desktop.stop(desktop)

  `stop/1` closes the port and puts the endpoint's env back as it was.
  """

  alias LiveViewNative.UI.Desktop.{Guard, Server}

  @token_param "lvn_desktop_token"

  defstruct [:endpoint, :port, :token, :url, :name]

  @typedoc """
  A running runtime.

    * `:endpoint` - the app's endpoint module.
    * `:port` - the loopback port the listener got from the system.
    * `:token` - this launch's token, Base64url of 32 random bytes.
    * `:url` - the launch URL for the window: the start path on
      `http://127.0.0.1:<port>` with the token as the `lvn_desktop_token`
      query parameter. Load it once and never log it.
    * `:name` - the registered name (or pid) of the runtime, for `stop/1`
      and `info/1`.
  """
  @type t :: %__MODULE__{
          endpoint: module(),
          port: :inet.port_number(),
          token: String.t(),
          url: String.t(),
          name: atom() | pid()
        }

  @type runtime :: t() | atom() | pid()

  @doc false
  @spec token_param() :: String.t()
  def token_param, do: @token_param

  @doc """
  Starts the runtime and returns it.

  Options:

    * `:endpoint` (required) - the app's `Phoenix.Endpoint` module.
      `LiveViewNative.UI.Build.endpoints/1` finds it for an app.
    * `:start` - the path loaded first. Defaults to the `start` of
      `LiveViewNative.UI.Project.current/0`. Must start with `/`.
    * `:name` - the registered name of the runtime. Defaults to
      `LiveViewNative.UI.Desktop`. Two runtimes in one VM need two names.
    * `:otp_app` - the endpoint's OTP application. Defaults to
      `Application.get_application(endpoint)`.

  Returns `{:error, :endpoint_already_started}` when the endpoint runs,
  `{:error, {:invalid_start, :must_start_with_slash}}` for a bad `:start`,
  `{:error, {:unknown_otp_app, endpoint}}` when the app cannot be found and
  `{:error, :already_started}` when the name is taken. Raises
  `ArgumentError` without `:endpoint`.

  The runtime is linked to the calling process.
  """
  @spec start(keyword()) :: {:ok, t()} | {:error, term()}
  def start(opts) when is_list(opts) do
    with {:ok, config} <- validate(opts),
         {:ok, sup} <- start_supervisor(config) do
      case open(sup, config) do
        {:ok, desktop} ->
          {:ok, desktop}

        {:error, _} = error ->
          stop(sup)
          error
      end
    end
  end

  @doc """
  Starts the runtime and returns the pid of its supervisor, for use in a
  supervision tree (see `child_spec/1`). Takes the options of `start/1`;
  read the struct, with its `url`, with `info/1`.
  """
  @spec start_link(keyword()) :: {:ok, pid()} | {:error, term()}
  def start_link(opts) when is_list(opts) do
    case start(opts) do
      {:ok, %__MODULE__{} = desktop} -> {:ok, supervisor(desktop.name)}
      {:error, _} = error -> error
    end
  end

  @doc """
  A child spec that starts the runtime with `start_link/1`.
  """
  @spec child_spec(keyword()) :: Supervisor.child_spec()
  def child_spec(opts) when is_list(opts) do
    %{
      id: {__MODULE__, Keyword.get(opts, :name, __MODULE__)},
      start: {__MODULE__, :start_link, [opts]},
      type: :supervisor
    }
  end

  @doc """
  Returns the struct of a running runtime, given its struct, name or
  supervisor pid. Raises when it is not running.
  """
  @spec info(runtime()) :: t()
  def info(runtime) do
    case supervisor(runtime) do
      nil ->
        raise ArgumentError, "the desktop runtime #{inspect(name_of(runtime))} is not running"

      sup ->
        Server.info(server(sup))
    end
  end

  @doc """
  Stops a runtime, given its struct, name or supervisor pid.

  The listener closes, so the port refuses connections, and the endpoint's
  application env is put back as it was before `start/1`. A running
  endpoint is not stopped; its owner stops it. Returns `:ok` also when the
  runtime is not running. It waits until the runtime has fully stopped.
  """
  @spec stop(runtime()) :: :ok
  def stop(runtime) do
    case supervisor(runtime) do
      nil ->
        :ok

      sup ->
        ref = Process.monitor(sup)

        try do
          Supervisor.stop(sup)
        catch
          :exit, _ -> :ok
        end

        receive do
          {:DOWN, ^ref, :process, _, _} -> :ok
        end
    end
  end

  # -- start/1 ---------------------------------------------------------------

  defp validate(opts) do
    endpoint =
      case Keyword.fetch(opts, :endpoint) do
        {:ok, endpoint} when is_atom(endpoint) and not is_nil(endpoint) ->
          endpoint

        _ ->
          raise ArgumentError,
                "LiveViewNative.UI.Desktop.start/1 needs the :endpoint option, " <>
                  "the app's Phoenix.Endpoint module"
      end

    name = Keyword.get(opts, :name, __MODULE__)

    with {:ok, start} <- start_path(opts),
         {:ok, otp_app} <- otp_app(opts, endpoint),
         :ok <- not_running(endpoint) do
      {:ok, %{endpoint: endpoint, start: start, name: name, otp_app: otp_app}}
    end
  end

  defp start_path(opts) do
    start =
      case Keyword.fetch(opts, :start) do
        {:ok, start} -> start
        :error -> LiveViewNative.UI.Project.current().start
      end

    if is_binary(start) and String.starts_with?(start, "/") do
      {:ok, start}
    else
      {:error, {:invalid_start, :must_start_with_slash}}
    end
  end

  defp otp_app(opts, endpoint) do
    case Keyword.get(opts, :otp_app) || Application.get_application(endpoint) do
      nil -> {:error, {:unknown_otp_app, endpoint}}
      app -> {:ok, app}
    end
  end

  defp not_running(endpoint) do
    if is_pid(Process.whereis(endpoint)),
      do: {:error, :endpoint_already_started},
      else: :ok
  end

  defp start_supervisor(config) do
    children = [
      Supervisor.child_spec(
        {Server, endpoint: config.endpoint, otp_app: config.otp_app, name: config.name},
        id: Server
      )
    ]

    case Supervisor.start_link(children,
           strategy: :one_for_all,
           max_restarts: 0,
           name: config.name
         ) do
      {:ok, sup} -> {:ok, sup}
      {:error, {:already_started, _}} -> {:error, :already_started}
      {:error, reason} -> {:error, reason}
    end
  end

  # The listener is added only after the server has made the table, and the
  # guard opens only after the real port is known.
  defp open(sup, config) do
    server = server(sup)
    ref = {__MODULE__, config.name}

    listener =
      Plug.Cowboy.child_spec(
        scheme: :http,
        plug: {Guard, %{table: Server.table(server), endpoint: config.endpoint}},
        options: [ip: {127, 0, 0, 1}, port: 0, ref: ref]
      )

    case Supervisor.start_child(sup, listener) do
      {:ok, _} ->
        port = :ranch.get_port(ref)
        {:ok, Server.activate(server, port, config.start)}

      {:error, reason} ->
        {:error, {:listener, reason}}
    end
  end

  @doc false
  # Builds the launch URL. Used by the server.
  @spec launch_url(:inet.port_number(), String.t(), String.t()) :: String.t()
  def launch_url(port, start, token) do
    separator = if String.contains?(start, "?"), do: "&", else: "?"
    "http://127.0.0.1:#{port}#{start}#{separator}#{@token_param}=#{token}"
  end

  # -- lookup ------------------------------------------------------------------

  defp name_of(%__MODULE__{name: name}), do: name
  defp name_of(other), do: other

  defp supervisor(runtime) do
    case name_of(runtime) do
      pid when is_pid(pid) -> if Process.alive?(pid), do: pid
      name when is_atom(name) -> Process.whereis(name)
    end
  end

  defp server(sup) do
    Enum.find_value(Supervisor.which_children(sup), fn
      {Server, pid, _, _} when is_pid(pid) -> pid
      _ -> nil
    end)
  end
end

defimpl Inspect, for: LiveViewNative.UI.Desktop do
  import Inspect.Algebra

  def inspect(desktop, opts) do
    url =
      case desktop do
        %{url: url, token: token} when is_binary(url) and is_binary(token) and token != "" ->
          String.replace(url, token, "**redacted**")

        %{url: url} ->
          url
      end

    token = if desktop.token, do: "**redacted**"

    fields = [
      endpoint: desktop.endpoint,
      port: desktop.port,
      token: token,
      url: url,
      name: desktop.name
    ]

    concat(["#LiveViewNative.UI.Desktop<", to_doc(fields, opts), ">"])
  end
end
