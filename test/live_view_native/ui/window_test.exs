defmodule LiveViewNative.UI.WindowTest do
  # R-039 (docs/adr/R-039.md): the desktop window, through the mock backend.
  # No display and no :wx are needed. Not async: it writes the application
  # env (:project, :window_available?, :window_backend and the mock's keys).
  use ExUnit.Case, async: false

  import ExUnit.CaptureLog

  alias LiveViewNative.UI.{Desktop, Window}
  alias LiveViewNative.UI.Window.{Backend, MockBackend, WxBackend}

  @token "SECRETTOKEN123"
  @url "http://127.0.0.1:4555/start?lvn_desktop_token=#{@token}"
  @env_keys [
    :project,
    :window_available?,
    :window_backend,
    :mock_window_backend_pid,
    :mock_window_backend_open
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

    Application.put_env(:live_view_native, :project,
      app: :window_test,
      name: "Window Test",
      id: "dev.phexalia.windowtest",
      version: "0.1.0",
      icon: "assets/icon.svg",
      start: "/",
      router: LiveViewNativeTest.DesktopRouter,
      permissions: []
    )

    Application.put_env(:live_view_native, :mock_window_backend_pid, self())

    {:ok, name: :"lvn_window_test_#{System.unique_integer([:positive])}"}
  end

  defp open!(name, opts \\ []) do
    {:ok, window} = Window.open([url: @url, backend: MockBackend, name: name] ++ opts)
    on_exit(fn -> Window.close(window) end)
    assert_receive {:mock_window_backend, :open, [config]}
    assert_receive {:mock_window_backend, :handle, handle}
    {window, config, handle}
  end

  defp fields({:error, errors}) when is_list(errors), do: Enum.map(errors, & &1.field)

  # -- the behaviour ---------------------------------------------------------------

  test "Backend defines open/1, set_title/2 and close/1, and both backends implement it" do
    callbacks = Backend.behaviour_info(:callbacks)
    assert {:open, 1} in callbacks
    assert {:set_title, 2} in callbacks
    assert {:close, 1} in callbacks

    for module <- [WxBackend, MockBackend] do
      behaviours = module.module_info(:attributes) |> Keyword.get_values(:behaviour)
      assert Backend in List.flatten(behaviours), "#{inspect(module)} must declare the behaviour"
    end
  end

  # -- defaults and explicit values ------------------------------------------------

  test "the backend gets the manifest name and the default size, min size and resizable",
       %{name: name} do
    {window, config, _handle} = open!(name)

    assert config.title == "Window Test"
    assert config.size == {1024, 768}
    assert config.min_size == {320, 480}
    assert config.resizable == true
    assert config.url == @url
    assert config.owner == window.pid
    assert Map.keys(config) |> Enum.sort() == [:min_size, :owner, :resizable, :size, :title, :url]
    refute_received {:mock_window_backend, :open, _}
  end

  test "the default min width is the 320 px reflow width (1.4.10)" do
    assert Window.default_min_size() == {320, 480}
    assert elem(Window.default_min_size(), 0) == 320
    assert Window.default_size() == {1024, 768}
  end

  test "explicit title, size, min size and resizable reach the backend unchanged",
       %{name: name} do
    {_window, config, _handle} =
      open!(name, title: "Counter", size: {800, 600}, min_size: {400, 300}, resizable: false)

    assert config.title == "Counter"
    assert config.size == {800, 600}
    assert config.min_size == {400, 300}
    assert config.resizable == false
  end

  test "a %Desktop{} as :url passes its url field", %{name: name} do
    desktop = %Desktop{url: @url, token: @token, port: 4555, endpoint: Foo, name: Desktop}
    {window, config, _handle} = open!(name, url: desktop)

    assert config.url == @url
    assert window.url == @url
  end

  # -- validation ------------------------------------------------------------------

  describe "invalid options return {:error, errors} and never call the backend" do
    @cases [
      {"missing :url", [url: :__drop__], [:url]},
      {"https URL", [url: "https://127.0.0.1:1/"], [:url]},
      {"localhost URL", [url: "http://localhost:1/"], [:url]},
      {"URL without a port", [url: "http://127.0.0.1/"], [:url]},
      {"port 0", [url: "http://127.0.0.1:0/"], [:url]},
      {"port too large", [url: "http://127.0.0.1:70000/"], [:url]},
      {"another host", [url: "http://127.0.0.10:4000/"], [:url]},
      {"user info", [url: "http://user@127.0.0.1:4000/"], [:url]},
      {"not a URL", [url: "not a url"], [:url]},
      {"integer URL", [url: 42], [:url]},
      {"empty title", [title: ""], [:title]},
      {"blank title", [title: "   "], [:title]},
      {"atom title", [title: :atom], [:title]},
      {"zero size", [size: {0, 1}], [:size]},
      {"negative size", [size: {-1, 1}], [:size]},
      {"float size", [size: {1.5, 1}], [:size]},
      {"list size", [size: [1, 1]], [:size]},
      {"zero min size", [min_size: {320, 0}], [:min_size]},
      {"min size wider than size", [min_size: {2000, 10}], [:min_size]},
      {"min size taller than size", [size: {800, 600}, min_size: {400, 601}], [:min_size]},
      {"string resizable", [resizable: "yes"], [:resizable]},
      {"backend without the behaviour", [backend: String], [:backend]},
      {"backend that is not a module", [backend: :not_a_module], [:backend]},
      {"name that is not an atom", [name: "w"], [:name]},
      {"owner that is not a pid", [owner: :me], [:owner]},
      {"unknown option", [foo: 1], [:foo]}
    ]

    for {label, opts, expected} <- @cases do
      @opts opts
      @expected expected
      test label do
        opts =
          [url: @url, backend: MockBackend]
          |> Keyword.merge(@opts)
          |> Enum.reject(&(&1 == {:url, :__drop__}))

        assert {:error, errors} = Window.open(opts)
        assert Enum.map(errors, & &1.field) == @expected
        assert Enum.all?(errors, &(is_binary(&1.message) and &1.message != ""))
        refute_received {:mock_window_backend, _, _}
      end
    end

    test "a non-keyword argument" do
      assert {:error, [%{field: :opts}]} = Window.open(:nope)
      assert {:error, [%{field: :opts}]} = Window.open([1, 2])
      refute_received {:mock_window_backend, _, _}
    end
  end

  test "all errors are returned together, in field order" do
    result = Window.open(url: "x", title: "", size: {0, 0}, foo: 1, backend: MockBackend)
    assert fields(result) == [:url, :title, :size, :foo]
    refute_received {:mock_window_backend, _, _}
  end

  test "without :title and without a manifest the error is returned, not raised" do
    # An env that Project.current/0 cannot turn into a manifest makes it
    # raise, as a VM without any manifest does.
    Application.put_env(:live_view_native, :project, bogus_key: 1)

    assert {:error, [%{field: :title, message: message}]} =
             Window.open(url: @url, backend: MockBackend)

    assert message =~ "no app manifest"
    refute_received {:mock_window_backend, _, _}
  end

  # -- lifecycle -------------------------------------------------------------------

  test "a user close notifies the owner and the window exits :normal", %{name: name} do
    {window, _config, handle} = open!(name)
    ref = Process.monitor(window.pid)

    MockBackend.simulate_close(handle)

    assert_receive {:lvn_window, %Window{pid: pid} = closed, :closed}
    assert pid == window.pid
    assert closed.title == "Window Test"
    assert_receive {:DOWN, ^ref, :process, _, :normal}
    refute_received {:mock_window_backend, :close, _}
  end

  test "close/1 calls the backend once and is idempotent", %{name: name} do
    {window, _config, handle} = open!(name)
    ref = Process.monitor(window.pid)

    assert Window.close(window) == :ok
    assert_received {:mock_window_backend, :close, [^handle]}
    assert_received {:DOWN, ^ref, :process, _, :normal}

    assert Window.close(window) == :ok
    assert Window.close(name) == :ok
    assert Window.close(:no_such_window) == :ok
    assert Window.close(window.pid) == :ok

    refute_received {:mock_window_backend, :close, _}
    refute_received {:lvn_window, _, :closed}
  end

  test "open/1 does not link the window, and a taken name is reported", %{name: name} do
    {window, _config, _handle} = open!(name)

    {:links, links} = Process.info(self(), :links)
    refute window.pid in links

    assert Window.open(url: @url, backend: MockBackend, name: name) ==
             {:error, :already_started}
  end

  test "child_spec/1 starts under a supervisor, info/1 returns the options and a user close is not restarted",
       %{name: name} do
    pid =
      start_supervised!(
        {Window, url: @url, backend: MockBackend, owner: self(), name: name, title: "Sup"}
      )

    assert %{id: {Window, ^name}, restart: :transient} =
             Window.child_spec(url: @url, name: name)

    assert_receive {:mock_window_backend, :open, [_config]}
    assert_receive {:mock_window_backend, :handle, handle}

    info = Window.info(name)
    assert %Window{pid: ^pid, name: ^name, url: @url, title: "Sup"} = info
    assert info.size == {1024, 768}
    assert info.min_size == {320, 480}
    assert info.resizable == true
    assert info.backend == MockBackend
    assert info.owner == self()
    assert Window.info(pid) == info
    assert Window.info(info) == info

    ref = Process.monitor(pid)
    MockBackend.simulate_close(handle)
    assert_receive {:lvn_window, _, :closed}
    assert_receive {:DOWN, ^ref, :process, _, :normal}

    refute_receive {:mock_window_backend, :open, _}, 100
    assert Process.whereis(name) == nil
  end

  test "info/1 raises when the window is not running" do
    assert_raise ArgumentError, ~r/not running/, fn -> Window.info(:no_such_window) end
  end

  test "the window closes when its owner exits", %{name: name} do
    test = self()

    owner =
      spawn(fn ->
        {:ok, window} = Window.open(url: @url, backend: MockBackend, name: name)
        send(test, {:opened, window})

        receive do
          :exit -> :ok
        end
      end)

    assert_receive {:opened, window}
    assert window.owner == owner
    assert_receive {:mock_window_backend, :handle, handle}
    ref = Process.monitor(window.pid)

    send(owner, :exit)

    assert_receive {:DOWN, ^ref, :process, _, :normal}
    assert_received {:mock_window_backend, :close, [^handle]}
  end

  test "set_title/2 calls the backend and rejects a blank title", %{name: name} do
    {window, _config, handle} = open!(name)

    assert Window.set_title(window, "New") == :ok
    assert_received {:mock_window_backend, :set_title, [^handle, "New"]}
    assert Window.info(window).title == "New"

    assert {:error, [%{field: :title}]} = Window.set_title(window, " ")
    assert {:error, [%{field: :title}]} = Window.set_title(window, nil)
    refute_received {:mock_window_backend, :set_title, _}
    assert Window.info(window).title == "New"

    assert Window.set_title(:no_such_window, "X") == {:error, :not_running}
  end

  # -- unsupported and available?/0 ------------------------------------------------

  test "with available? false the default backend gives {:error, :unsupported}" do
    Application.put_env(:live_view_native, :window_available?, false)

    assert Window.available?() == false
    assert Window.open(url: @url) == {:error, :unsupported}
    assert Window.start_link(url: @url) == {:error, :unsupported}
    assert Window.open(url: @url, backend: WxBackend) == {:error, :unsupported}
  end

  test "with available? false a backend from the :window_backend env still opens", %{name: name} do
    Application.put_env(:live_view_native, :window_available?, false)
    Application.put_env(:live_view_native, :window_backend, MockBackend)

    assert {:ok, window} = Window.open(url: @url, name: name)
    assert window.backend == MockBackend
    assert_receive {:mock_window_backend, :open, [_]}
    assert Window.close(window) == :ok
  end

  test "available?/0 returns a boolean and honours the override" do
    assert is_boolean(Window.available?())

    Application.put_env(:live_view_native, :window_available?, true)
    assert Window.available?() == true

    Application.put_env(:live_view_native, :window_available?, false)
    assert Window.available?() == false

    Application.put_env(:live_view_native, :window_available?, "not a boolean")
    assert is_boolean(Window.available?())
  end

  # -- redaction -------------------------------------------------------------------

  test "inspect/1 of a window hides the token", %{name: name} do
    {window, _config, _handle} = open!(name)

    text = inspect(window)
    refute text =~ @token
    assert text =~ "**redacted**"
    assert text =~ "http://127.0.0.1:4555/start?lvn_desktop_token=**redacted**"
    refute inspect(Window.info(window)) =~ @token
  end

  test "a backend error never contains the token or the URL" do
    Application.put_env(
      :live_view_native,
      :mock_window_backend_open,
      {:error, {:load_failed, @url, %{token: @token}, [~c"x", @token]}}
    )

    log =
      capture_log([level: :debug], fn ->
        assert {:error, {:backend, reason}} = Window.open(url: @url, backend: MockBackend)
        refute inspect(reason) =~ @token
        assert inspect(reason) =~ "**redacted**"
      end)

    refute log =~ @token
    assert log =~ "failed to open"
  end

  test "a backend crash in open/1 is returned as an error, not raised" do
    defmodule RaisingBackend do
      @behaviour LiveViewNative.UI.Window.Backend
      def open(config), do: raise(ArgumentError, "cannot load " <> config.url)
      def set_title(_, _), do: :ok
      def close(_), do: :ok
    end

    log =
      capture_log([level: :debug], fn ->
        assert {:error, {:backend, reason}} = Window.open(url: @url, backend: RaisingBackend)
        refute inspect(reason) =~ @token
      end)

    refute log =~ @token
  end

  test "a backend process that crashes with the URL leaks no token to the exit reason or the log",
       %{name: name} do
    defmodule CrashingBackend do
      @behaviour LiveViewNative.UI.Window.Backend

      def open(_config) do
        pid =
          spawn(fn ->
            receive do
              {:crash, reason} -> exit(reason)
            end
          end)

        {:ok, pid}
      end

      def set_title(_, _), do: :ok
      def close(_), do: :ok
    end

    log =
      capture_log([level: :debug], fn ->
        {:ok, window} = Window.open(url: @url, backend: CrashingBackend, name: name)
        ref = Process.monitor(window.pid)
        handle = :sys.get_state(window.pid).handle

        send(handle, {:crash, {:load_failed, @url}})

        assert_receive {:DOWN, ^ref, :process, _, {:backend_down, _} = reason}, 5_000
        refute inspect(reason) =~ @token
        # Let the crash report reach the log before it is read.
        Process.sleep(100)
      end)

    assert log =~ "backend stopped"
    refute log =~ @token
  end

  test "validation errors for a bad URL never quote it" do
    bad = "https://127.0.0.1:4555/start?lvn_desktop_token=#{@token}"
    assert {:error, errors} = Window.open(url: bad, backend: MockBackend)
    refute inspect(errors) =~ @token
  end

  test "nothing logged during open, close or a user close contains the token", %{name: name} do
    log =
      capture_log([level: :debug], fn ->
        {:ok, window} = Window.open(url: @url, backend: MockBackend, name: name)
        assert :ok = Window.close(window)

        {:ok, window} = Window.open(url: @url, backend: MockBackend, name: name)
        assert_receive {:mock_window_backend, :handle, _}
        assert_receive {:mock_window_backend, :handle, handle}
        ref = Process.monitor(window.pid)
        MockBackend.simulate_close(handle)
        assert_receive {:DOWN, ^ref, :process, _, :normal}
      end)

    refute log =~ @token
  end

  test "redact/2 replaces the token and the URL inside nested terms" do
    term =
      {:a, [@url, %{key: "x#{@token}y"}], ~c"chars", [1 | @token],
       %ArgumentError{message: "cannot load " <> @url}, self()}

    redacted = Window.redact(term, @url)

    refute inspect(redacted) =~ @token
    assert %ArgumentError{message: "cannot load " <> _} = elem(redacted, 4)
    assert elem(redacted, 5) == self()
    assert inspect(redacted) =~ "lvn_desktop_token=**redacted**"
    assert Window.redact(term, "http://127.0.0.1:1/") == term
  end

  # -- no window code in apps ------------------------------------------------------

  test "no screen, widget or example app contains window code" do
    files =
      Path.wildcard("lib/live_view_native/ui/widgets/**/*.{ex,exs}") ++
        Path.wildcard("lib/live_view_native/ui/screen*.ex") ++
        (Path.wildcard("examples/**/*.{ex,exs,heex,eex,js,json}")
         |> Enum.reject(&String.contains?(&1, ["/_build/", "/deps/", "/node_modules/"])))

    assert files != []

    offenders = for file <- files, File.read!(file) =~ ":wx", do: file
    assert offenders == []
  end

  # -- WxBackend without wx --------------------------------------------------------

  describe "WxBackend frame style and shortcuts (no wx needed)" do
    test "resizable: false removes only the resize border and the maximize box (2.1.2)" do
      flags = WxBackend.style_flags()
      fixed = WxBackend.frame_style(false)
      resizable = WxBackend.frame_style(true)

      assert Bitwise.band(resizable, flags.resize_border) != 0
      assert Bitwise.band(resizable, flags.maximize_box) != 0
      assert Bitwise.band(fixed, flags.resize_border) == 0
      assert Bitwise.band(fixed, flags.maximize_box) == 0

      for style <- [fixed, resizable],
          key <- [:close_box, :system_menu, :caption, :minimize_box] do
        assert Bitwise.band(style, Map.fetch!(flags, key)) != 0, "#{key} must stay"
      end
    end

    test "it registers no accelerator table and no menu bar (2.1.4)" do
      source = File.read!("lib/live_view_native/ui/window/wx_backend.ex")
      refute source =~ "setAcceleratorTable"
      refute source =~ "wxAcceleratorTable"
      refute source =~ "wxMenuBar"
      refute source =~ "setMenuBar"
    end

    test "close/1 on a window that is not running returns :ok" do
      pid = spawn(fn -> :ok end)
      ref = Process.monitor(pid)
      assert_receive {:DOWN, ^ref, :process, _, _}
      assert WxBackend.close(pid) == :ok
    end
  end
end
