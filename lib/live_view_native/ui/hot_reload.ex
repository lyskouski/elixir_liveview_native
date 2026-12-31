defmodule LiveViewNative.UI.HotReload do
  @moduledoc """
  Hot reload for `mix ui.run`: save a file and every connected view shows
  the change on the same screen, with the same values. See
  `docs/adr/R-095.md`.

  The process is started by `mix ui.run` in `MIX_ENV=dev` (the
  `{:hot_reload, app}` step of `LiveViewNative.UI.Build`). Apps never start
  it themselves, and it never runs in a release: `start_link/1` and
  `start/1` return `{:error, :not_dev}` when `Mix` is not loaded or the Mix
  env is not `:dev`.

  ## What it does

    1. A `LiveViewNative.UI.HotReload.Watcher` reports changed `.ex`, `.exs`
       and `.heex` files under the project's `elixirc_paths`, plus
       `mix.exs` and `config/*.exs`. Changes within `:debounce` ms are
       merged into one reload.
    2. The project is recompiled by Mix (`compile.elixir`), so only the
       changed files and the modules that depend on them at compile time
       are recompiled. The new modules replace the old ones in the running
       VM.
    3. Every connected view that uses `LiveViewNative.UI.App` registered
       itself when it mounted. Each one is sent the new
       `LiveViewNative.UI.HotReload.Status`; it re-renders **in its own
       process**, with its assigns and its screen manager untouched.

  A compile error keeps the old code running. The error (file, line,
  message) is printed in the terminal and sent to every view, which shows
  it over the current screen until the next successful compile.

  A change that a reload cannot apply safely restarts the project's own
  OTP application instead, and sends every view to the manifest's `start`
  path, so it mounts from scratch. Those changes are: the `:screens`,
  `:widgets`, `:transition` or `:path` of a `LiveViewNative.UI.ScreenHost`,
  the `use LiveViewNative.UI.Screen` options of a screen (`name`, `title`,
  `lazy`, `retain`, `children`), and a removed module that a connected view
  uses. The reason is printed and announced.

  A change to `mix.exs` or `config/*.exs` is not applied: one line says
  that `mix ui.run` must be started again.

  ## In IEx

  Under `iex -S mix ui.run` no keys are read; call `reload/0` and
  `restart/0` instead. Both return `:ok` or `{:error, message}`.

  ## Hiding the compile error

  The panel that shows a compile error has a "Hide" button, which is the
  action returned by `hide_action/0`, with the default hotkey `Escape`. To
  remap or turn it off, add the action to the app's keymap and change it
  there like any other action:

      {:ok, keymap} = Keymap.new([LiveViewNative.UI.HotReload.hide_action() | my_actions])
      {:ok, keymap} = Keymap.remap(keymap, :lvn_hide_compile_error, :all, "Alt+H")

  `Keymap.remap/4` and `Keymap.disable/3` refuse an id the keymap does not
  have, which is why the action must be added first.

  ## Limits

  Values already captured in a view (an anonymous function in assigns, a
  running task, a timer message) keep running old code until they are
  replaced. If new code expects an assign that the old `mount/3` never
  set, the next render raises and the view mounts again; press `R` (or
  call `restart/0`) after such a change.
  """

  use GenServer

  alias LiveViewNative.UI.Action
  alias LiveViewNative.UI.HotReload.Watcher

  defmodule Status do
    @moduledoc """
    What a view shows about hot reload: the compile error, if any, and the
    last notice.

      * `generation` - goes up by one on every compile, so every status a
        view receives differs from the previous one.
      * `error` - `nil`, or `%{id: generation, file: path, line: line,
        message: text}`. `file` is relative to the project root, `line` is
        a positive integer or `nil`.
      * `notice` - `nil`, or `{:fixed, generation}` when this compile fixed
        the error of the previous one.
    """

    defstruct generation: 0, error: nil, notice: nil

    @type error :: %{
            id: non_neg_integer(),
            file: String.t() | nil,
            line: pos_integer() | nil,
            message: String.t()
          }

    @type t :: %__MODULE__{
            generation: non_neg_integer(),
            error: error() | nil,
            notice: nil | {:fixed, non_neg_integer()}
          }
  end

  defmodule Result do
    @moduledoc """
    The outcome of the last reload or restart, returned by
    `LiveViewNative.UI.HotReload.last_result/0`.

      * `kind` - `:reloaded`, `:error`, `:restarted`, `:noop` (nothing
        changed) or `:config_changed` (only `mix.exs` or `config/*.exs`
        changed, nothing was compiled).
      * `files` - the source files whose compiled code changed or whose
        modules were removed, relative to the project root, sorted.
      * `duration_ms` - from the first watcher event (or the call) to after
        the last view was sent the new status.
      * `reason` - why a restart happened, or `nil`.
      * `error` - the error of a failed compile, as in
        `LiveViewNative.UI.HotReload.Status`, or `nil`.
    """

    defstruct kind: :noop, files: [], duration_ms: 0, reason: nil, error: nil

    @type t :: %__MODULE__{
            kind: :reloaded | :error | :restarted | :noop | :config_changed,
            files: [String.t()],
            duration_ms: non_neg_integer(),
            reason: String.t() | nil,
            error: LiveViewNative.UI.HotReload.Status.error() | nil
          }
  end

  @table __MODULE__
  @pending_ttl_ms 30_000
  @config_line "mix.exs or config changed; stop and start mix ui.run again to apply it"

  # The functions whose result is compared before and after a compile. A
  # change of any of them needs a restart (docs/adr/R-095.md, D3).
  @option_functions [
    {:__lvn_ui_screen_host__, :screens},
    {:__lvn_ui_screen_transition__, :transition},
    {:__lvn_ui_screen_routing__, :path},
    {:__screen__, :screen}
  ]

  @typedoc "What a view registers with `register/2`."
  @type view_info :: %{id: String.t() | nil, view: module(), modules: [module()]}

  ## Start

  @doc """
  Starts hot reload, linked to the caller, and registers it under this
  module's name.

  Returns `{:error, :not_dev}` when `Mix` is not loaded or the Mix env is
  not `:dev`, so it can never run in a release.

  ## Options

    * `:app` - the project's OTP application. Required.
    * `:paths` - the directories to watch. Defaults to the project's
      `elixirc_paths`.
    * `:root` - the project root, used for relative file names and to
      watch `mix.exs` and `config/`. Defaults to the current directory.
    * `:watcher` - a module that implements
      `LiveViewNative.UI.HotReload.Watcher`. Defaults to
      `LiveViewNative.UI.HotReload.Watcher.default/0`.
    * `:debounce` - milliseconds within which changes are merged into one
      reload. Defaults to `100`.
    * `:start_path` - where views go after a restart. Defaults to the
      `start` of `LiveViewNative.UI.Project.current/0`, or `"/"`.
    * `:print` - a function that prints one terminal line. Defaults to
      `Mix.shell().info/1`.
    * `:env` - the Mix env to check. Defaults to `Mix.env()`.
  """
  @spec start_link(keyword()) :: GenServer.on_start() | {:error, :not_dev}
  def start_link(opts) when is_list(opts) do
    with :ok <- check_env(opts) do
      GenServer.start_link(__MODULE__, opts, name: __MODULE__)
    end
  end

  @doc """
  Starts hot reload like `start_link/1`, without a link to the caller.

  `mix ui.run` uses it, so the process outlives the Mix task process and a
  restart of the project's application.
  """
  @spec start(keyword()) :: GenServer.on_start() | {:error, :not_dev}
  def start(opts) when is_list(opts) do
    with :ok <- check_env(opts) do
      GenServer.start(__MODULE__, opts, name: __MODULE__)
    end
  end

  @doc false
  # `:ok` only with Mix loaded and the env `:dev`. `:mix_loaded?` and `:env`
  # stub the two checks in tests.
  @spec check_env(keyword()) :: :ok | {:error, :not_dev}
  def check_env(opts) do
    mix? = Keyword.get_lazy(opts, :mix_loaded?, fn -> Code.ensure_loaded?(Mix) end)

    if mix? and Keyword.get_lazy(opts, :env, fn -> Mix.env() end) == :dev,
      do: :ok,
      else: {:error, :not_dev}
  end

  ## Public API

  @doc """
  Recompiles now and updates every view, like the `r` key.

  Returns `:ok`, or `{:error, message}` for a compile error or when hot
  reload is not running. The full outcome is in `last_result/0`.
  """
  @spec reload() :: :ok | {:error, String.t()}
  def reload, do: call(:reload)

  @doc """
  Recompiles, restarts the project's own OTP application and sends every
  view to the manifest's `start` path with fresh state, like the `R` key.

  Never restarts `:live_view_native`, Phoenix or any other dependency.
  Returns `:ok`, or `{:error, message}` for a compile error (nothing is
  restarted), a failed start, or when hot reload is not running.
  """
  @spec restart() :: :ok | {:error, String.t()}
  def restart, do: call(:restart)

  @doc """
  Returns `true` while hot reload runs. Always `false` in a release.
  """
  @spec enabled?() :: boolean()
  def enabled?, do: :ets.whereis(@table) != :undefined

  @doc """
  Registers a connected view, so it receives every new status.

  Called by `LiveViewNative.UI.App` when a view mounts. `info.id` is the
  view's id, `info.modules` the modules it uses (the view and, for a
  screen host, its screens and widgets). The view is dropped when its
  process exits.
  """
  @spec register(pid(), view_info()) :: :ok
  def register(pid, %{} = info) when is_pid(pid) do
    if enabled?(), do: GenServer.cast(__MODULE__, {:register, pid, info})
    :ok
  end

  @doc """
  Takes the restart reason recorded for the view `id` by the last restart.

  Returns `{:ok, reason}` once per id, or `:error`. `reason` is the text
  to announce, such as `"Restarted"`. Entries expire after 30 seconds.
  """
  @spec take_pending_restart(String.t() | nil) :: {:ok, String.t()} | :error
  def take_pending_restart(id) when is_binary(id) do
    if enabled?() and :ets.member(@table, {:pending, id}),
      do: call({:take_pending, id}),
      else: :error
  end

  def take_pending_restart(_id), do: :error

  @doc """
  Returns the current status, or an empty one when hot reload is not
  running.
  """
  @spec status() :: Status.t()
  def status, do: lookup(:status, %Status{})

  @doc """
  Returns the outcome of the last reload or restart, or `nil`.
  """
  @spec last_result() :: Result.t() | nil
  def last_result, do: lookup(:last_result, nil)

  @doc """
  Returns the path views are sent to after a restart.
  """
  @spec start_path() :: String.t()
  def start_path, do: lookup(:start_path, "/")

  @doc """
  Returns the action of the "Hide" button of the compile error panel.

  Its id is `:lvn_hide_compile_error`, its label "Hide compile error" and
  its default hotkey `Escape`. See "Hiding the compile error" in the
  module documentation.
  """
  @spec hide_action() :: Action.t()
  def hide_action do
    Action.new!(
      id: :lvn_hide_compile_error,
      label: "Hide compile error",
      hotkeys: %{default: "Escape"}
    )
  end

  @doc false
  # The watcher process, for tests that drive `Watcher.Manual`.
  @spec __watcher__() :: pid() | nil
  def __watcher__, do: lookup(:watcher, nil)

  @doc false
  # Compiles the current Mix project, as `mix compile.elixir` does, and
  # returns its status and diagnostics. The new modules are loaded into the
  # running VM by the compiler.
  @spec compile_project() :: {:ok | :noop | :error, [Mix.Task.Compiler.Diagnostic.t()]}
  def compile_project do
    Mix.Task.reenable("compile.elixir")

    case Mix.Task.run("compile.elixir", ["--return-errors"]) do
      {status, diagnostics} when status in [:ok, :noop, :error] and is_list(diagnostics) ->
        {status, diagnostics}

      _other ->
        {:ok, []}
    end
  end

  defp call(message) do
    if enabled?() do
      GenServer.call(__MODULE__, message, :infinity)
    else
      {:error, "hot reload is not running"}
    end
  catch
    :exit, _reason -> {:error, "hot reload is not running"}
  end

  defp lookup(key, default) do
    case :ets.lookup(@table, key) do
      [{^key, value}] -> value
      [] -> default
    end
  rescue
    ArgumentError -> default
  end

  ## Server

  @impl GenServer
  def init(opts) do
    Process.flag(:trap_exit, true)

    app = Keyword.fetch!(opts, :app)
    root = opts |> Keyword.get_lazy(:root, &File.cwd!/0) |> Path.expand()
    in_project = Keyword.get(opts, :in_project, fn fun -> fun.() end)
    compile = Keyword.get(opts, :compile, &compile_project/0)
    print = Keyword.get_lazy(opts, :print, fn -> &Mix.shell().info/1 end)

    paths =
      opts
      |> Keyword.get_lazy(:paths, fn ->
        in_project.(fn -> Mix.Project.config()[:elixirc_paths] || ["lib"] end)
      end)
      |> Enum.map(&Path.expand(&1, root))

    table = :ets.new(@table, [:named_table, :protected, read_concurrency: true])

    state = %{
      app: app,
      root: root,
      paths: paths,
      in_project: in_project,
      compile: compile,
      print: print,
      debounce: Keyword.get(opts, :debounce, 100),
      start_path: Keyword.get_lazy(opts, :start_path, &default_start_path/0),
      table: table,
      watcher: nil,
      views: %{},
      pending: %{},
      changed: MapSet.new(),
      first_event: nil,
      timer: nil,
      status: %Status{},
      snapshot: nil
    }

    state = %{state | snapshot: in_project.(fn -> snapshot() end)}
    state = start_watcher(state, Keyword.get_lazy(opts, :watcher, &Watcher.default/0))

    :ets.insert(table, [
      {:status, state.status},
      {:start_path, state.start_path},
      {:watcher, state.watcher}
    ])

    {:ok, state}
  end

  defp default_start_path do
    LiveViewNative.UI.Project.current().start
  rescue
    _error -> "/"
  end

  # Starts the watcher; when `Watcher.FileSystem` cannot start (for example
  # without inotify-tools) it falls back to polling and says so.
  defp start_watcher(state, module) do
    watched = state.paths ++ [Path.join(state.root, "mix.exs"), Path.join(state.root, "config")]

    case module.start_link(watched, self(), root: state.root) do
      {:ok, pid} ->
        %{state | watcher: pid}

      _error when module != Watcher.Poll ->
        state.print.("Hot reload: file events are not available, polling for changes instead")
        start_watcher(state, Watcher.Poll)

      {:error, reason} ->
        raise "hot reload could not watch files: #{inspect(reason)}"
    end
  end

  @impl GenServer
  def handle_call(:reload, _from, state) do
    {reply, state} = run_reload(state, now(), [])
    {:reply, reply, state}
  end

  def handle_call(:restart, _from, state) do
    started = now()

    case compile(state, started) do
      {:ok, state, {_compiled, after_snapshot}} ->
        {reply, state} = run_restart(state, started, nil, after_snapshot)
        {:reply, reply, state}

      {:error, state, message} ->
        {:reply, {:error, message}, state}
    end
  end

  def handle_call({:take_pending, id}, _from, state) do
    now_ms = System.monotonic_time(:millisecond)

    case Map.pop(state.pending, id) do
      {{reason, expires}, pending} when expires > now_ms ->
        :ets.delete(state.table, {:pending, id})
        {:reply, {:ok, reason}, %{state | pending: pending}}

      {_expired_or_nil, pending} ->
        :ets.delete(state.table, {:pending, id})
        {:reply, :error, %{state | pending: pending}}
    end
  end

  @impl GenServer
  def handle_cast({:register, pid, info}, state) do
    if Map.has_key?(state.views, pid) do
      {:noreply, %{state | views: Map.update!(state.views, pid, &Map.merge(&1, info))}}
    else
      ref = Process.monitor(pid)
      {:noreply, %{state | views: Map.put(state.views, pid, Map.put(info, :ref, ref))}}
    end
  end

  @impl GenServer
  def handle_info({:lvn_hot_reload_watcher, paths}, state) when is_list(paths) do
    relevant = Enum.filter(paths, &relevant?(&1, state))

    cond do
      relevant == [] ->
        {:noreply, state}

      state.timer ->
        {:noreply, %{state | changed: MapSet.union(state.changed, MapSet.new(relevant))}}

      true ->
        timer = Process.send_after(self(), :lvn_hot_reload_run, state.debounce)

        {:noreply, %{state | changed: MapSet.new(relevant), first_event: now(), timer: timer}}
    end
  end

  def handle_info(:lvn_hot_reload_run, state) do
    changed = MapSet.to_list(state.changed)
    started = state.first_event || now()
    state = %{state | changed: MapSet.new(), first_event: nil, timer: nil}
    {_reply, state} = run_reload(state, started, changed)
    {:noreply, state}
  end

  def handle_info({:DOWN, ref, :process, pid, _reason}, state) do
    case Map.fetch(state.views, pid) do
      {:ok, %{ref: ^ref}} -> {:noreply, %{state | views: Map.delete(state.views, pid)}}
      _other -> {:noreply, state}
    end
  end

  def handle_info({:EXIT, pid, reason}, %{watcher: pid} = state) do
    {:stop, reason, state}
  end

  def handle_info(_message, state), do: {:noreply, state}

  @impl GenServer
  def terminate(_reason, _state), do: :ok

  ## Reload

  # One reload cycle (docs/adr/R-095.md, D1). `changed` is empty for
  # `reload/0` and the `r` key, which always compile.
  defp run_reload(state, started, changed) do
    {config, code} = Enum.split_with(changed, &config_file?(&1, state.root))

    if config != [], do: state.print.(@config_line)

    if changed != [] and code == [] do
      result = %Result{kind: :config_changed, duration_ms: elapsed(started)}
      {:ok, put_result(state, result)}
    else
      case compile(state, started) do
        {:ok, state, after_snapshot} -> apply_compile(state, started, after_snapshot)
        {:error, state, message} -> {{:error, message}, state}
      end
    end
  end

  # Compiles once. On error keeps the old snapshot (the old code stays
  # loaded), shows the error in every view and prints it.
  defp compile(state, started) do
    {binaries, {status, diagnostics}} =
      state.in_project.(fn -> {object_code(), state.compile.()} end)

    case status do
      :error ->
        # Mix purges a stale module and its compile-time dependents before
        # it compiles them, so after a failed compile they are gone from
        # the VM. Loading the saved code back keeps the app running on the
        # old code.
        restore_object_code(binaries)
        error = to_error(diagnostics, state)
        generation = state.status.generation + 1
        error = %{error | id: generation}
        status = %Status{generation: generation, error: error, notice: nil}
        state = broadcast(%{state | status: status})
        state.print.("Compile error in " <> where(error) <> ": " <> error.message)

        result = %Result{kind: :error, error: error, duration_ms: elapsed(started)}
        {:error, put_result(state, result), error_text(error)}

      ok_or_noop ->
        {:ok, state, {ok_or_noop, state.in_project.(fn -> snapshot() end)}}
    end
  end

  defp apply_compile(state, started, {compiled, after_snapshot}) do
    before = state.snapshot

    case restart_reason(before, after_snapshot, state.views) do
      nil ->
        files = changed_files(before, after_snapshot, state.root)
        had_error = state.status.error != nil

        if compiled == :noop and files == [] and not had_error do
          state = %{state | snapshot: after_snapshot}
          state.print.("Nothing to reload")
          {:ok, put_result(state, %Result{kind: :noop, duration_ms: elapsed(started)})}
        else
          generation = state.status.generation + 1
          notice = if had_error, do: {:fixed, generation}
          status = %Status{generation: generation, error: nil, notice: notice}
          state = broadcast(%{state | status: status, snapshot: after_snapshot})
          duration = elapsed(started)
          state.print.("Reloaded #{length(files)} file(s) in #{duration} ms")

          result = %Result{kind: :reloaded, files: files, duration_ms: duration}
          {:ok, put_result(state, result)}
        end

      reason ->
        run_restart(state, started, reason, after_snapshot)
    end
  end

  ## Restart

  defp run_restart(state, started, reason, after_snapshot) do
    text = if reason, do: "Restarted: " <> reason, else: "Restarted"
    expires = System.monotonic_time(:millisecond) + @pending_ttl_ms
    now_ms = System.monotonic_time(:millisecond)

    pending =
      state.pending
      |> Enum.filter(fn {_id, {_text, at}} -> at > now_ms end)
      |> Map.new()

    pending =
      for {_pid, %{id: id}} <- state.views, is_binary(id), into: pending do
        :ets.insert(state.table, {{:pending, id}, true})
        {id, {text, expires}}
      end

    _ = Application.stop(state.app)

    case Application.ensure_all_started(state.app) do
      {:ok, _started} ->
        generation = state.status.generation + 1
        status = %Status{generation: generation}
        state = %{state | status: status, snapshot: after_snapshot, pending: pending}
        :ets.insert(state.table, {:status, status})

        for {pid, _info} <- state.views do
          send(pid, {:lvn_hot_reload_restart, text, state.start_path})
        end

        state.print.(text)
        result = %Result{kind: :restarted, reason: reason, duration_ms: elapsed(started)}
        {:ok, put_result(state, result)}

      {:error, error} ->
        message = "could not start #{inspect(state.app)}: #{inspect(error)}"
        state.print.("Restart failed, " <> message)
        {{:error, message}, %{state | pending: pending, snapshot: after_snapshot}}
    end
  end

  ## Snapshots (docs/adr/R-095.md, D3)

  @doc false
  # Every module of the current Mix project's compile path: its md5, its
  # source file and the result of the option functions it exports.
  @spec snapshot() :: %{module() => %{md5: binary(), source: String.t() | nil, options: map()}}
  def snapshot do
    Mix.Project.compile_path()
    |> Path.join("*.beam")
    |> Path.wildcard()
    |> Enum.map(&(&1 |> Path.basename(".beam") |> String.to_atom()))
    |> Enum.filter(&Code.ensure_loaded?/1)
    |> Map.new(fn module ->
      {module, %{md5: module.module_info(:md5), source: source(module), options: options(module)}}
    end)
  end

  # `[{module, beam_path, binary}]` of every compiled module of the current
  # Mix project, read before a compile.
  defp object_code do
    for beam <- Path.wildcard(Path.join(Mix.Project.compile_path(), "*.beam")),
        {:ok, binary} <- [File.read(beam)],
        do: {beam |> Path.basename(".beam") |> String.to_atom(), beam, binary}
  end

  # Puts back what a failed compile removed. Mix keeps its manifest from
  # the last good compile but deletes the `.beam` files of the stale
  # modules, so they are written back too; otherwise reverting the bad
  # edit would look up to date to Mix while the files are missing.
  defp restore_object_code(binaries) do
    for {module, beam, binary} <- binaries do
      unless File.exists?(beam), do: File.write!(beam, binary)

      unless :erlang.module_loaded(module) do
        # Mix leaves the purged module as old code, which blocks a load. A
        # module that cannot be loaded back (for example its `on_load`
        # fails) is skipped, so one module never stops hot reload itself.
        _ = :code.purge(module)
        _ = :code.load_binary(module, String.to_charlist(beam), binary)
      end
    end

    :ok
  end

  defp source(module) do
    case module.module_info(:compile)[:source] do
      nil -> nil
      source -> List.to_string(source)
    end
  end

  defp options(module) do
    host_widgets =
      if function_exported?(module, :__lvn_ui_screen_host__, 0) and
           function_exported?(module, :__lvn_ui_app__, 0),
         do: [{:widgets, module.__lvn_ui_app__().widgets}],
         else: []

    for {fun, key} <- @option_functions,
        function_exported?(module, fun, 0),
        into: Map.new(host_widgets) do
      {key, apply(module, fun, [])}
    end
  end

  @doc false
  # The reason a compile needs a restart, or `nil`. A removed module that
  # a registered view uses comes first, then changed options, in module
  # order. Names the module and the option, never the values.
  @spec restart_reason(map(), map(), map()) :: String.t() | nil
  def restart_reason(before, after_snapshot, views) do
    used = views |> Map.values() |> Enum.flat_map(&Map.get(&1, :modules, [])) |> MapSet.new()

    removed =
      before
      |> Map.keys()
      |> Enum.reject(&Map.has_key?(after_snapshot, &1))
      |> Enum.filter(&MapSet.member?(used, &1))
      |> Enum.sort()

    case removed do
      [module | _] -> "#{inspect(module)} was removed"
      [] -> changed_option(before, after_snapshot)
    end
  end

  defp changed_option(before, after_snapshot) do
    before
    |> Enum.sort_by(fn {module, _} -> module end)
    |> Enum.find_value(fn {module, %{options: old}} ->
      case after_snapshot do
        %{^module => %{options: new}} when new != old -> describe_change(module, old, new)
        _ -> nil
      end
    end)
  end

  defp describe_change(module, old, new) do
    key =
      Enum.find([:screens, :widgets, :transition, :path, :screen], fn key ->
        Map.get(old, key) != Map.get(new, key)
      end)

    case key do
      :screen ->
        fields = screen_fields(Map.get(old, :screen), Map.get(new, :screen))
        "#{inspect(module)}: screen options changed (#{Enum.join(fields, ", ")})"

      key ->
        "#{inspect(module)}: #{inspect(key)} changed"
    end
  end

  defp screen_fields(old, new) when is_map(old) and is_map(new) do
    (Map.keys(old) ++ Map.keys(new))
    |> Enum.uniq()
    |> Enum.filter(&(Map.get(old, &1) != Map.get(new, &1)))
    |> Enum.sort()
    |> Enum.map(&to_string/1)
  end

  defp screen_fields(_old, _new), do: ["all"]

  defp changed_files(before, after_snapshot, root) do
    changed =
      for {module, %{md5: md5, source: source}} <- after_snapshot,
          Map.get(before, module, %{md5: nil}).md5 != md5,
          do: source

    removed =
      for {module, %{source: source}} <- before,
          not Map.has_key?(after_snapshot, module),
          do: source

    (changed ++ removed)
    |> Enum.reject(&is_nil/1)
    |> Enum.map(&Path.relative_to(&1, root))
    |> Enum.uniq()
    |> Enum.sort()
  end

  ## Helpers

  defp broadcast(state) do
    :ets.insert(state.table, {:status, state.status})
    for {pid, _info} <- state.views, do: send(pid, {:lvn_hot_reload, state.status})
    state
  end

  defp put_result(state, result) do
    :ets.insert(state.table, {:last_result, result})
    state
  end

  defp to_error(diagnostics, state) do
    diagnostic =
      Enum.find(diagnostics, &(&1.severity == :error)) || List.first(diagnostics)

    case diagnostic do
      nil ->
        %{id: 0, file: nil, line: nil, message: "compilation failed"}

      %{} = diagnostic ->
        %{
          id: 0,
          file: diagnostic.file && Path.relative_to(diagnostic.file, state.root),
          line: line(diagnostic.position),
          message: diagnostic.message |> to_string() |> String.trim()
        }
    end
  end

  defp line(line) when is_integer(line) and line > 0, do: line
  defp line({line, _column}) when is_integer(line) and line > 0, do: line
  defp line({line, _column, _end_line, _end_column}) when is_integer(line) and line > 0, do: line
  defp line(_position), do: nil

  @doc false
  # "lib/app/screen.ex, line 12", the place of an error as the panel and
  # the terminal show it.
  @spec where(Status.error()) :: String.t()
  def where(%{file: nil}), do: "an unknown file"
  def where(%{file: file, line: nil}), do: file
  def where(%{file: file, line: line}), do: "#{file}, line #{line}"

  defp error_text(%{file: nil, message: message}), do: message
  defp error_text(%{file: file, line: nil, message: message}), do: "#{file}: #{message}"
  defp error_text(%{file: file, line: line, message: message}), do: "#{file}:#{line}: #{message}"

  defp relevant?(path, state) do
    config_file?(path, state.root) or
      (Path.extname(path) in [".ex", ".exs", ".heex"] and
         Enum.any?(state.paths, &inside?(path, &1)))
  end

  @doc false
  # `mix.exs` of the project root, or a `.exs` file under its `config/`.
  @spec config_file?(Path.t(), Path.t()) :: boolean()
  def config_file?(path, root) do
    path = Path.expand(path, root)

    path == Path.join(root, "mix.exs") or
      (Path.extname(path) == ".exs" and inside?(path, Path.join(root, "config")))
  end

  defp inside?(path, dir) do
    path = Path.expand(path)
    dir = Path.expand(dir)
    path == dir or String.starts_with?(path, dir <> "/")
  end

  defp now, do: System.monotonic_time(:millisecond)
  defp elapsed(started), do: max(now() - started, 0)
end
