defmodule LiveViewNative.UI.HotReload.Watcher do
  @moduledoc """
  Watches files for `LiveViewNative.UI.HotReload` (`docs/adr/R-095.md`,
  D2).

  A watcher is started with the paths to watch and a subscriber pid. On
  every change it sends the subscriber

      {:lvn_hot_reload_watcher, [absolute_path]}

  with the changed, added or removed files that matter: `.ex`, `.exs` and
  `.heex` files under the paths. `mix.exs` and `config/` are passed in the
  paths like any other file or directory.

  Implementations:

    * `LiveViewNative.UI.HotReload.Watcher.FileSystem` - native file events
      through the optional `:file_system` package.
    * `LiveViewNative.UI.HotReload.Watcher.Poll` - polls modification times
      and sizes; needs no package.
    * `LiveViewNative.UI.HotReload.Watcher.Manual` - reports a change only
      when `LiveViewNative.UI.HotReload.Watcher.Manual.change/2` is called.
      Used by tests.
  """

  @extensions [".ex", ".exs", ".heex"]

  @doc """
  Starts the watcher, linked to the caller. `paths` are files or
  directories; `subscriber` receives the change messages.
  """
  @callback start_link(paths :: [Path.t()], subscriber :: pid(), opts :: keyword()) ::
              GenServer.on_start()

  @doc """
  Returns `LiveViewNative.UI.HotReload.Watcher.FileSystem` when the
  `:file_system` package is loaded, otherwise
  `LiveViewNative.UI.HotReload.Watcher.Poll`.
  """
  @spec default() :: module()
  def default do
    if Code.ensure_loaded?(FileSystem),
      do: LiveViewNative.UI.HotReload.Watcher.FileSystem,
      else: LiveViewNative.UI.HotReload.Watcher.Poll
  end

  @doc """
  Returns `true` for a file a watcher reports: an `.ex`, `.exs` or `.heex`
  file that is one of `paths` or inside one of them.
  """
  @spec watched?(Path.t(), [Path.t()]) :: boolean()
  def watched?(path, paths) do
    path = Path.expand(path)

    Path.extname(path) in @extensions and
      Enum.any?(paths, fn dir ->
        dir = Path.expand(dir)
        path == dir or String.starts_with?(path, dir <> "/")
      end)
  end
end

defmodule LiveViewNative.UI.HotReload.Watcher.Poll do
  @moduledoc """
  A `LiveViewNative.UI.HotReload.Watcher` that polls: every `:interval`
  milliseconds (default 250) it reads the modification time and size of
  every watched file and reports the ones that changed, appeared or
  disappeared.
  """

  use GenServer

  alias LiveViewNative.UI.HotReload.Watcher

  @behaviour Watcher

  @impl Watcher
  def start_link(paths, subscriber, opts \\ []) do
    GenServer.start_link(__MODULE__, {paths, subscriber, opts})
  end

  @impl GenServer
  def init({paths, subscriber, opts}) do
    paths = Enum.map(paths, &Path.expand/1)
    interval = Keyword.get(opts, :interval, 250)
    state = %{paths: paths, subscriber: subscriber, interval: interval, files: scan(paths)}
    Process.send_after(self(), :poll, interval)
    {:ok, state}
  end

  @impl GenServer
  def handle_info(:poll, state) do
    files = scan(state.paths)

    changed =
      (Map.keys(files) ++ Map.keys(state.files))
      |> Enum.uniq()
      |> Enum.filter(&(Map.get(files, &1) != Map.get(state.files, &1)))
      |> Enum.sort()

    if changed != [], do: send(state.subscriber, {:lvn_hot_reload_watcher, changed})
    Process.send_after(self(), :poll, state.interval)
    {:noreply, %{state | files: files}}
  end

  @doc false
  # `%{path => {mtime, size}}` for every watched file under `paths`.
  @spec scan([Path.t()]) :: %{Path.t() => {integer(), non_neg_integer()}}
  def scan(paths) do
    paths
    |> Enum.flat_map(fn path ->
      if File.dir?(path), do: Path.wildcard(Path.join(path, "**/*")), else: [path]
    end)
    |> Enum.filter(&Watcher.watched?(&1, paths))
    |> Enum.flat_map(fn file ->
      case File.stat(file, time: :posix) do
        {:ok, %File.Stat{type: :regular, mtime: mtime, size: size}} -> [{file, {mtime, size}}]
        _other -> []
      end
    end)
    |> Map.new()
  end
end

defmodule LiveViewNative.UI.HotReload.Watcher.FileSystem do
  @moduledoc """
  A `LiveViewNative.UI.HotReload.Watcher` on native file events, through
  the optional `:file_system` package. Its start fails when the package is
  not loaded or its backend cannot run (for example `inotify-tools` is
  missing on Linux); `LiveViewNative.UI.HotReload` then polls instead.
  """

  use GenServer

  alias LiveViewNative.UI.HotReload.Watcher

  @behaviour Watcher

  @impl Watcher
  def start_link(paths, subscriber, opts \\ []) do
    if Code.ensure_loaded?(FileSystem) do
      GenServer.start_link(__MODULE__, {paths, subscriber, opts})
    else
      {:error, :file_system_not_loaded}
    end
  end

  @impl GenServer
  def init({paths, subscriber, _opts}) do
    paths = Enum.map(paths, &Path.expand/1)
    # `FileSystem` watches directories; a watched file (mix.exs) is
    # watched through its directory and filtered below.
    dirs = paths |> Enum.map(&if(File.dir?(&1), do: &1, else: Path.dirname(&1))) |> Enum.uniq()

    # Called through `apply/3`, so the package stays optional at compile
    # time.
    case apply(FileSystem, :start_link, [[dirs: dirs]]) do
      {:ok, pid} ->
        apply(FileSystem, :subscribe, [pid])
        {:ok, %{paths: paths, subscriber: subscriber, pid: pid}}

      other ->
        {:stop, other}
    end
  end

  @impl GenServer
  def handle_info({:file_event, pid, {path, _events}}, %{pid: pid} = state) do
    path = path |> to_string() |> Path.expand()

    if Watcher.watched?(path, state.paths),
      do: send(state.subscriber, {:lvn_hot_reload_watcher, [path]})

    {:noreply, state}
  end

  def handle_info({:file_event, pid, :stop}, %{pid: pid} = state), do: {:stop, :normal, state}
  def handle_info(_message, state), do: {:noreply, state}
end

defmodule LiveViewNative.UI.HotReload.Watcher.Manual do
  @moduledoc """
  A `LiveViewNative.UI.HotReload.Watcher` that watches nothing. Tests call
  `change/2` to report a change, so a reload runs exactly when the test
  wants it.
  """

  use GenServer

  alias LiveViewNative.UI.HotReload.Watcher

  @behaviour Watcher

  @impl Watcher
  def start_link(paths, subscriber, opts \\ []) do
    GenServer.start_link(__MODULE__, {paths, subscriber, opts})
  end

  @doc """
  Reports `paths` as changed to the subscriber of the watcher `pid`. Paths
  are expanded; they are not filtered, so a test can report any file.
  """
  @spec change(pid(), [Path.t()]) :: :ok
  def change(pid, paths) when is_pid(pid) and is_list(paths) do
    GenServer.call(pid, {:change, Enum.map(paths, &Path.expand/1)})
  end

  @impl GenServer
  def init({_paths, subscriber, _opts}), do: {:ok, %{subscriber: subscriber}}

  @impl GenServer
  def handle_call({:change, paths}, _from, state) do
    send(state.subscriber, {:lvn_hot_reload_watcher, paths})
    {:reply, :ok, state}
  end
end
