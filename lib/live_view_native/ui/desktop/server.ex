defmodule LiveViewNative.UI.Desktop.Server do
  @moduledoc false
  # The process that owns a desktop runtime's token (docs/adr/R-038.md, D1
  # and D2). It makes the token, owns the protected ETS table that
  # LiveViewNative.UI.Desktop.Guard reads, writes the endpoint's application
  # env when the listener is up, and puts the env back when it stops.
  #
  # The token is kept in a closure, so a crash report that prints the state
  # shows a function, not the token.

  use GenServer

  alias LiveViewNative.UI.Desktop

  @spec start_link(keyword()) :: GenServer.on_start()
  def start_link(opts), do: GenServer.start_link(__MODULE__, opts)

  @spec table(pid()) :: :ets.tid()
  def table(server), do: GenServer.call(server, :table)

  @spec activate(pid(), :inet.port_number(), String.t()) :: Desktop.t()
  def activate(server, port, start), do: GenServer.call(server, {:activate, port, start})

  @spec info(pid()) :: Desktop.t()
  def info(server), do: GenServer.call(server, :info)

  @impl true
  def init(opts) do
    Process.flag(:trap_exit, true)

    token = :crypto.strong_rand_bytes(32) |> Base.url_encode64(padding: false)
    table = :ets.new(__MODULE__, [:set, :protected, read_concurrency: true])

    {:ok,
     %{
       token: fn -> token end,
       table: table,
       endpoint: Keyword.fetch!(opts, :endpoint),
       otp_app: Keyword.fetch!(opts, :otp_app),
       name: Keyword.fetch!(opts, :name),
       port: nil,
       start: nil,
       previous: nil
     }}
  end

  @impl true
  def handle_call(:table, _from, state), do: {:reply, state.table, state}

  def handle_call({:activate, port, start}, _from, %{port: nil} = state) do
    %{endpoint: endpoint, otp_app: otp_app} = state
    _ = Application.load(otp_app)
    previous = Application.fetch_env(otp_app, endpoint)

    config =
      case previous do
        {:ok, config} when is_list(config) -> config
        _ -> []
      end

    url =
      Keyword.merge(Keyword.get(config, :url) || [],
        host: "127.0.0.1",
        port: port,
        scheme: "http"
      )

    config =
      config
      |> Keyword.put(:url, url)
      |> Keyword.put(:check_origin, ["http://127.0.0.1:#{port}"])
      |> Keyword.put(:server, false)

    Application.put_env(otp_app, endpoint, config, persistent: true)

    state = %{state | port: port, start: start, previous: previous}
    true = :ets.insert(state.table, {:guard, port, state.token.()})
    {:reply, desktop(state), state}
  end

  def handle_call(:info, _from, state), do: {:reply, desktop(state), state}

  @impl true
  def terminate(_reason, state) do
    restore_env(state)
  end

  defp restore_env(%{previous: nil}), do: :ok

  defp restore_env(%{previous: {:ok, config}, otp_app: app, endpoint: endpoint}),
    do: Application.put_env(app, endpoint, config, persistent: true)

  defp restore_env(%{previous: :error, otp_app: app, endpoint: endpoint}),
    do: Application.delete_env(app, endpoint, persistent: true)

  defp desktop(state) do
    token = state.token.()

    %Desktop{
      endpoint: state.endpoint,
      port: state.port,
      token: token,
      url: state.port && Desktop.launch_url(state.port, state.start, token),
      name: state.name
    }
  end
end
