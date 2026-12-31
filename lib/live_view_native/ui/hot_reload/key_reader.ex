defmodule LiveViewNative.UI.HotReload.KeyReader do
  @moduledoc """
  Reads the developer's keys in the terminal of `mix ui.run`
  (`docs/adr/R-095.md`, D7).

    * `r` - reload (`LiveViewNative.UI.HotReload.reload/0`)
    * `R` - restart with fresh state
      (`LiveViewNative.UI.HotReload.restart/0`)
    * `h` - print the key list
    * `q` - stop the app

  Any other key is ignored. These keys are read from the terminal only:
  they are never hotkeys inside the app.
  """

  alias LiveViewNative.UI.HotReload

  @start_line "Hot reload on. r reload, R restart with fresh state, h help, q quit"
  @iex_line "Hot reload on. Call LiveViewNative.UI.HotReload.reload/0 or restart/0."

  @help """
  Hot reload keys:
    r  reload the changed code, keeping every screen and value
    R  restart the app with fresh state
    h  show this list
    q  quit\
  """

  @doc "The line `mix ui.run` prints when it starts reading keys."
  @spec start_line() :: String.t()
  def start_line, do: @start_line

  @doc "The line printed instead when keys are not read (IEx or no terminal)."
  @spec iex_line() :: String.t()
  def iex_line, do: @iex_line

  @doc "The key list that `h` prints."
  @spec help() :: String.t()
  def help, do: @help

  @doc """
  Reads one key at a time from `device` until `q` or the end of input.

  Returns `:ok` at the end of input. `q` calls the `:stop` function.

  ## Options

    * `:reload` - called for `r`. Defaults to `HotReload.reload/0`, which
      prints its own result line.
    * `:restart` - called for `R`. Defaults to `HotReload.restart/0`.
    * `:stop` - called for `q`. Defaults to `fn -> System.stop(0) end`.
    * `:print` - prints a line. Defaults to `IO.puts/1`.
  """
  @spec run(IO.device(), keyword()) :: :ok
  def run(device, opts \\ []) do
    handlers = %{
      reload: Keyword.get(opts, :reload, &HotReload.reload/0),
      restart: Keyword.get(opts, :restart, &HotReload.restart/0),
      stop: Keyword.get(opts, :stop, fn -> System.stop(0) end),
      print: Keyword.get(opts, :print, &IO.puts/1)
    }

    loop(device, handlers)
  end

  defp loop(device, handlers) do
    case IO.getn(device, "", 1) do
      "q" ->
        handlers.stop.()
        :ok

      key when is_binary(key) ->
        handle_key(key, handlers)
        loop(device, handlers)

      _eof_or_error ->
        :ok
    end
  end

  @doc false
  # Runs the action of one key and returns it, or `:ignored`.
  @spec handle_key(String.t(), map()) :: :reload | :restart | :help | :ignored
  def handle_key("r", handlers) do
    report(handlers.reload.(), handlers)
    :reload
  end

  def handle_key("R", handlers) do
    report(handlers.restart.(), handlers)
    :restart
  end

  def handle_key("h", handlers) do
    handlers.print.(@help)
    :help
  end

  def handle_key(_key, _handlers), do: :ignored

  # `HotReload` prints the result of a reload or restart itself; only an
  # error that it could not print (it is not running) is printed here.
  defp report({:error, "hot reload is not running" = message}, handlers),
    do: handlers.print.(message)

  defp report(_result, _handlers), do: :ok

  @doc false
  # How `{:read_keys}` runs: `:keys` in a terminal outside IEx, otherwise
  # `:no_halt`. The checks are passed in, so tests can decide them.
  @spec mode(boolean(), boolean()) :: :keys | :no_halt
  def mode(iex?, terminal?) do
    if not iex? and terminal?, do: :keys, else: :no_halt
  end

  @doc false
  # Whether the standard input is a terminal.
  @spec terminal?() :: boolean()
  def terminal? do
    :io.getopts(:standard_io)[:terminal] == true
  rescue
    _error -> false
  end

  @doc false
  # Puts the terminal into single-key mode (OTP 26 and later). Returns
  # `true` on success; otherwise keys are read line by line.
  @spec raw_mode() :: boolean()
  def raw_mode do
    if Code.ensure_loaded?(:shell) and function_exported?(:shell, :start_interactive, 1) do
      match?(:ok, apply(:shell, :start_interactive, [{:noshell, :raw}]))
    else
      false
    end
  rescue
    _error -> false
  end
end
