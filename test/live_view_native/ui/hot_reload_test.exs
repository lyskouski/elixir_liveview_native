defmodule LiveViewNative.UI.HotReloadTest do
  # R-095 (docs/adr/R-095.md): hot reload of a real project. The fixture
  # app test/fixtures/hot_reload_app is copied to a temporary directory,
  # compiled into this VM with `Mix.Project.in_project/4`, served by the
  # shared test endpoint at /hot_reload and /hot_reload/plain, and edited
  # by the tests. `HotReload` runs with `Watcher.Manual`, so each test
  # decides when a change is reported. Every test starts from the original
  # sources, compiled.
  use ExUnit.Case, async: false
  use LiveViewNative.UI.Test

  import Phoenix.ConnTest
  import Phoenix.LiveViewTest

  alias LiveViewNative.UI.{HotReload, ScreenHost, ScreenManager}
  alias LiveViewNative.UI.HotReload.{KeyReader, Result, Status, Watcher}
  alias LiveViewNativeTest.HotReloadHelpers

  @endpoint LiveViewNativeTest.Endpoint
  @fixture Path.expand("../../fixtures/hot_reload_app", __DIR__)
  @app :hot_reload_fixture
  @start "/hot_reload"
  @first "lib/hot_reload_fixture/first.ex"
  @second "lib/hot_reload_fixture/second.ex"
  @host "lib/hot_reload_fixture/host_live.ex"
  @extra "lib/hot_reload_fixture/extra.ex"
  @wait 10_000

  setup_all do
    tmp = Path.join(System.tmp_dir!(), "lvn_hot_reload_#{System.unique_integer([:positive])}")
    File.rm_rf!(tmp)
    File.cp_r!(@fixture, tmp)

    in_project = HotReloadHelpers.in_project(@app, tmp)
    ebin = HotReloadHelpers.ebin(@app, tmp)

    originals =
      Map.new(Path.wildcard(Path.join(tmp, "**/*.{ex,exs}")), &{&1, File.read!(&1)})

    in_project.(fn ->
      {status, diagnostics} = HotReload.compile_project()
      status in [:ok, :noop] || raise "fixture did not compile: #{inspect(diagnostics)}"
      Mix.Task.rerun("compile.app")
    end)

    {:ok, _} = Application.ensure_all_started(@app)

    on_exit(fn ->
      _ = Application.stop(@app)
      _ = Application.unload(@app)
      Code.delete_path(ebin)
      File.rm_rf(tmp)
    end)

    {:ok, tmp: tmp, in_project: in_project, originals: originals}
  end

  setup %{tmp: tmp, in_project: in_project, originals: originals} do
    restore!(tmp, originals, in_project)
    {:ok, _} = Application.ensure_all_started(@app)

    test = self()

    start_supervised!(
      {HotReload,
       app: @app,
       root: tmp,
       in_project: in_project,
       watcher: Watcher.Manual,
       env: :dev,
       debounce: 20,
       start_path: @start,
       print: fn line -> send(test, {:hot_reload_line, line}) end}
    )

    conn =
      build_conn()
      |> Plug.Test.init_test_session(%{})
      |> Plug.Conn.put_req_header("accept", "text/html")

    {:ok, conn: conn}
  end

  # Helpers

  # Writes back every original file that a test changed, deletes the files
  # a test added and compiles, so every test starts from the fixture.
  defp restore!(tmp, originals, in_project) do
    for file <- Path.wildcard(Path.join(tmp, "{lib,config}/**/*.{ex,exs}")),
        not Map.has_key?(originals, file),
        do: File.rm!(file)

    for {file, content} <- originals, File.read(file) != {:ok, content} do
      File.mkdir_p!(Path.dirname(file))
      File.write!(file, content)
    end

    {status, diagnostics} = in_project.(&HotReload.compile_project/0)
    assert status in [:ok, :noop], inspect(diagnostics)
  end

  defp path(tmp, rel), do: Path.join(tmp, rel)

  defp edit!(tmp, rel, from, to) do
    file = path(tmp, rel)
    content = File.read!(file)
    assert content =~ from, "#{rel} does not contain #{inspect(from)}"
    File.write!(file, String.replace(content, from, to, global: false))
    file
  end

  defp change!(files), do: Watcher.Manual.change(HotReload.__watcher__(), files)

  # Waits for the terminal line that ends a reload, a restart or a compile
  # error, and returns it.
  defp await_line(prefix, seen \\ []) do
    receive do
      {:hot_reload_line, line} ->
        if String.starts_with?(line, prefix), do: line, else: await_line(prefix, [line | seen])
    after
      @wait ->
        flunk(
          "no terminal line starting with #{inspect(prefix)}, got: " <>
            inspect(Enum.reverse(seen))
        )
    end
  end

  # Waits until the view has handled every message sent to it before this
  # call, so the next `render/1` shows its newest render.
  defp sync(view) do
    _ = :sys.get_state(view.pid)
    view
  end

  defp assigns(view), do: :sys.get_state(view.pid).socket.assigns
  defp manager(view), do: view |> assigns() |> ScreenHost.manager()
  defp screen_assigns(view, name), do: Map.fetch!(manager(view).screens, name).assigns

  defp nested_history(view) do
    view
    |> assigns()
    |> ScreenHost.current_screen()
    |> Map.fetch!(:assigns)
    |> Map.fetch!(:inner)
    |> ScreenManager.history()
  end

  defp doc(html), do: Floki.parse_document!(html)

  defp attr(html, selector, name) do
    html |> doc() |> Floki.find(selector) |> Floki.attribute(name)
  end

  defp text(html, selector), do: html |> doc() |> Floki.find(selector) |> Floki.text()

  defp hotkeys(html) do
    html |> doc() |> Floki.find("[aria-keyshortcuts]") |> Floki.attribute("aria-keyshortcuts")
  end

  # Mounts the host and walks it to the nested item with two presses and a
  # name typed on the first screen.
  defp mount_deep(conn) do
    {:ok, view, _html} = live(conn, @start)
    enter_text(view, "name", "Ada")
    tap(view, "inc")
    tap(view, "inc")
    tap(view, "next")
    tap(view, "open-item")
    view
  end

  # Runs `fun` without the compiler's own error report on stderr; the
  # tests check what HotReload prints and shows instead.
  defp quietly(fun) do
    {result, _stderr} = ExUnit.CaptureIO.with_io(:stderr, fun)
    result
  end

  defp syntax_error!(tmp) do
    edit!(tmp, @first, "{:noreply, update(screen, :count, &(&1 + 1))}", "{:noreply, update(")
  end

  describe "start" do
    test "start_link/1 returns {:error, :not_dev} outside the dev env or without Mix" do
      assert HotReload.start_link(app: @app, env: :prod) == {:error, :not_dev}
      assert HotReload.start_link(app: @app, env: :test) == {:error, :not_dev}
      assert HotReload.start_link(app: @app, mix_loaded?: false) == {:error, :not_dev}
      assert HotReload.start(app: @app, env: :prod) == {:error, :not_dev}
    end

    test "is enabled while it runs and reports an empty status" do
      assert HotReload.enabled?()
      assert %Status{error: nil} = HotReload.status()
      assert HotReload.start_path() == @start
    end
  end

  describe "a changed widget" do
    test "re-renders the view in its own process with every value, screen and history kept",
         %{conn: conn, tmp: tmp} do
      view = mount_deep(conn)
      pid = view.pid
      before = render(view)
      before_manager = manager(view)
      unrelated_md5 = HotReloadFixture.Unrelated.module_info(:md5)

      assert text(before, "#inner-item-title") == "Inner item"
      assert before =~ "Second screen"

      change!([edit!(tmp, @second, ~s("Second screen"), ~s("Second screen, edited"))])
      assert await_line("Reloaded ") =~ ~r/^Reloaded 1 file\(s\) in \d+ ms$/
      html = view |> sync() |> render()

      # The new text is shown.
      assert text(html, "#second-text") == "Second screen, edited"

      # Same process, same values.
      assert view.pid == pid
      assert screen_assigns(view, :first).name == "Ada"
      assert screen_assigns(view, :first).count == 2

      # Same screen, history and nested history.
      assert ScreenHost.current_screen(assigns(view)).name == :second
      assert ScreenManager.history(manager(view)) == ScreenManager.history(before_manager)
      assert ScreenManager.history(manager(view)) == [:first]
      assert nested_history(view) == [:inner_list]

      # LvnScreen moves no focus: the navigation counter is unchanged.
      assert attr(html, "#lvn-screen", "data-lvn-nav") ==
               attr(before, "#lvn-screen", "data-lvn-nav")

      assert attr(html, "#lvn-screen", "data-lvn-screen") == ["second"]

      # Nothing is announced again.
      assert text(html, "#lvn-announcer") == text(before, "#lvn-announcer")

      # The focusable widgets and the ScrollView keep their ids, so focus and
      # scroll stay on the same elements.
      for selector <- ["#scroll", "#item-back", "#second-back"] do
        assert attr(html, selector, "id") == attr(before, selector, "id")
        assert attr(html, selector, "id") != []
      end

      # Only the edited file has new code; an unrelated module is untouched.
      assert %Result{kind: :reloaded, files: [@second]} = HotReload.last_result()
      assert HotReloadFixture.Unrelated.module_info(:md5) == unrelated_md5

      # Under 1000 ms on a warm build; CI allows 2000 ms.
      assert HotReload.last_result().duration_ms < 2000
    end
  end

  describe "changed event code" do
    test "the next press runs the new code from the kept value", %{conn: conn, tmp: tmp} do
      {:ok, view, _html} = live(conn, @start)
      tap(view, "inc")
      tap(view, "inc")
      assert view |> render() |> text("#count") == "2"

      change!([edit!(tmp, @first, "&(&1 + 1)", "&(&1 + 10)")])
      await_line("Reloaded ")
      sync(view)

      tap(view, "inc")
      assert view |> render() |> text("#count") == "12"
      assert ScreenHost.current_screen(assigns(view)).name == :first
      assert ScreenManager.history(manager(view)) == []
    end
  end

  describe "a compile error" do
    test "keeps the old code, shows the error in every view, and goes away when fixed",
         %{conn: conn, tmp: tmp} do
      {:ok, view, _html} = live(conn, @start)
      {:ok, plain, _html} = live(conn, "/hot_reload/plain")
      tap(view, "inc")
      tap(view, "inc")
      pid = view.pid
      before = render(view)

      file = syntax_error!(tmp)
      line = quietly(fn -> change!([file]) && await_line("Compile error in ") end)

      assert %Status{error: %{file: @first, line: n, message: message}} = HotReload.status()
      assert is_integer(n)
      assert line == "Compile error in #{@first}, line #{n}: #{message}"
      assert HotReload.last_result().kind == :error

      for v <- [view, plain] do
        html = v |> sync() |> render()
        assert [_] = html |> doc() |> Floki.find("#lvn-hot-reload")
        assert text(html, ".lvn-hot-reload__where") == "#{@first}, line #{n}"
        assert text(html, ".lvn-hot-reload__message pre") == message
      end

      # The app runs on the old code, with its values and screen.
      assert ScreenHost.current_screen(assigns(view)).name == :first
      assert view |> render() |> text("#count") == "2"
      tap(view, "inc")
      assert view |> render() |> text("#count") == "3"
      tap(plain, "plain-inc")
      assert plain |> render() |> text("#plain-count") == "1"

      # Fixed: the panel goes, the fix applies, the values stay.
      change!([
        edit!(tmp, @first, "{:noreply, update(", "{:noreply, update(screen, :count, &(&1 + 1))}")
      ])

      await_line("Reloaded ")

      for v <- [view, plain] do
        html = v |> sync() |> render()
        assert html |> doc() |> Floki.find("#lvn-hot-reload") == []
        assert text(html, "#lvn-announcer") == "Compile error fixed"
      end

      assert view |> render() |> text("#count") == "3"
      assert plain |> render() |> text("#plain-count") == "1"

      # State is kept as for a changed widget: same process, screen,
      # history and navigation counter.
      after_fix = render(view)
      assert view.pid == pid
      assert ScreenHost.current_screen(assigns(view)).name == :first
      assert ScreenManager.history(manager(view)) == []

      assert attr(after_fix, "#lvn-screen", "data-lvn-nav") ==
               attr(before, "#lvn-screen", "data-lvn-nav")

      assert %Status{error: nil, notice: {:fixed, _}} = HotReload.status()
      assert HotReload.reload() == :ok
    end

    test "reload/0 returns the error as {:error, message}", %{tmp: tmp} do
      syntax_error!(tmp)
      assert {:error, message} = quietly(&HotReload.reload/0)
      assert message =~ ~r/^#{Regex.escape(@first)}:\d+: /
    end

    test "a view that mounts while the error is shown shows it too", %{conn: conn, tmp: tmp} do
      syntax_error!(tmp)
      assert {:error, _} = quietly(&HotReload.reload/0)

      {:ok, view, _html} = live(conn, @start)
      assert [_] = view |> render() |> doc() |> Floki.find("#lvn-hot-reload")
    end
  end

  describe "a change that needs a restart" do
    test "adding a screen restarts at the start path with fresh state", %{conn: conn, tmp: tmp} do
      boot = Agent.get(HotReloadFixture.Boot, & &1)
      {:ok, view, _html} = live(conn, @start)
      tap(view, "inc")
      tap(view, "next")

      third = path(tmp, "lib/hot_reload_fixture/third.ex")

      File.write!(third, """
      defmodule HotReloadFixture.Third do
        @moduledoc false
        use LiveViewNative.UI.Screen, name: :third, title: "Third"

        @impl true
        def render(_assigns), do: LiveViewNative.UI.Widget.new("Text", [id: "third-title"], ["Third"])
      end
      """)

      host =
        edit!(
          tmp,
          @host,
          "HotReloadFixture.Extra]",
          "HotReloadFixture.Extra, HotReloadFixture.Third]"
        )

      change!([third, host])

      assert await_line("Restarted") == "Restarted: HotReloadFixture.HostLive: :screens changed"

      assert %Result{kind: :restarted, reason: "HotReloadFixture.HostLive: :screens changed"} =
               HotReload.last_result()

      # Only the project's app was restarted; dependencies kept running.
      assert Agent.get(HotReloadFixture.Boot, & &1) != boot
      started = Enum.map(Application.started_applications(), &elem(&1, 0))

      assert :phoenix in started and :phoenix_live_view in started and
               :live_view_native in started

      assert endpoint = Process.whereis(LiveViewNativeTest.Endpoint)
      assert Process.alive?(endpoint)

      # The view goes to the start path; the new view starts fresh.
      flash = assert_redirect(view, @start)
      assert flash["lvn_hot_reload"] == "Restarted: HotReloadFixture.HostLive: :screens changed"

      {:ok, fresh, html} =
        follow_redirect({:error, {:live_redirect, %{to: @start, flash: flash}}}, conn)

      assert ScreenHost.current_screen(assigns(fresh)).name == :first
      assert ScreenManager.history(manager(fresh)) == []
      assert screen_assigns(fresh, :first).count == 0

      assert text(render(fresh), "#lvn-announcer") ==
               "Restarted: HotReloadFixture.HostLive: :screens changed"

      _ = html

      # The new screen can be reached: the fresh manager knows it, and a
      # push makes it current.
      assert Map.has_key?(manager(fresh).screens, :third)
      pushed = ScreenManager.push(manager(fresh), :third)
      assert ScreenManager.current(pushed).name == :third
    end

    test "changing a screen's options restarts and names the option", %{conn: conn, tmp: tmp} do
      {:ok, view, _html} = live(conn, @start)
      change!([edit!(tmp, @second, ~s(title: "Second"), ~s(title: "Second, renamed"))])

      assert await_line("Restarted") ==
               "Restarted: HotReloadFixture.Second: screen options changed (title)"

      assert_redirect(view, @start)
    end

    test "removing a module a view uses restarts once and does not loop", %{conn: conn, tmp: tmp} do
      {:ok, view, _html} = live(conn, @start)
      File.rm!(path(tmp, @extra))
      host = edit!(tmp, @host, ", HotReloadFixture.Extra]", "]")
      change!([path(tmp, @extra), host])

      assert await_line("Restarted") == "Restarted: HotReloadFixture.Extra was removed"
      flash = assert_redirect(view, @start)

      {:ok, fresh, _html} =
        follow_redirect({:error, {:live_redirect, %{to: @start, flash: flash}}}, conn)

      assert ScreenHost.current_screen(assigns(fresh)).name == :first
      refute_receive {:hot_reload_line, "Restarted" <> _}, 200
      assert HotReload.last_result().kind == :restarted
    end

    test "a view that rejoins with the id it had before a restart goes to the start path",
         %{conn: conn} do
      # The static render gives the id the client joins, and rejoins, with.
      conn = get(conn, @start)
      [id] = conn |> html_response(200) |> attr("[data-phx-main]", "id")

      # In a real restart the view's process dies with the app's endpoint,
      # so it never answers. A process that ignores every message stands
      # in for it.
      gone = spawn(fn -> Process.sleep(:infinity) end)
      HotReload.register(gone, %{id: id, view: HotReloadFixture.HostLive, modules: []})
      assert HotReload.restart() == :ok

      # The client rejoins with the same id and is sent to the start path,
      # once.
      assert {:error, {:live_redirect, %{to: @start, flash: flash}}} = live(conn)

      assert {:ok, view, _html} =
               follow_redirect({:error, {:live_redirect, %{to: @start, flash: flash}}}, conn)

      assert text(render(view), "#lvn-announcer") == "Restarted"
      assert HotReload.take_pending_restart(id) == :error
      Process.exit(gone, :kill)
    end

    test "changing mix.exs or config prints one line and changes nothing",
         %{conn: conn, tmp: tmp} do
      {:ok, view, _html} = live(conn, @start)
      tap(view, "inc")
      pid = view.pid

      File.write!(path(tmp, "mix.exs"), File.read!(path(tmp, "mix.exs")) <> "\n")

      File.write!(
        path(tmp, "config/config.exs"),
        File.read!(path(tmp, "config/config.exs")) <> "\n"
      )

      change!([path(tmp, "mix.exs"), path(tmp, "config/config.exs")])

      assert await_line("mix.exs") ==
               "mix.exs or config changed; stop and start mix ui.run again to apply it"

      Process.sleep(50)
      assert %Result{kind: :config_changed, files: []} = HotReload.last_result()
      refute_received {:hot_reload_line, "Reloaded" <> _}
      assert view.pid == pid
      assert view |> sync() |> render() |> text("#count") == "1"
    end
  end

  describe "reload/0 and restart/0" do
    test "reload/0 recompiles and updates views, like the r key", %{conn: conn, tmp: tmp} do
      {:ok, view, _html} = live(conn, @start)
      edit!(tmp, @first, ~s("First screen"), ~s("First screen, edited"))
      assert HotReload.reload() == :ok
      assert view |> sync() |> render() |> text("#first-title") == "First screen, edited"
    end

    test "restart/0 starts over with fresh state, like the R key", %{conn: conn} do
      {:ok, view, _html} = live(conn, @start)
      tap(view, "inc")
      tap(view, "next")

      assert HotReload.restart() == :ok
      assert await_line("Restarted") == "Restarted"
      flash = assert_redirect(view, @start)

      {:ok, fresh, _html} =
        follow_redirect({:error, {:live_redirect, %{to: @start, flash: flash}}}, conn)

      assert ScreenHost.current_screen(assigns(fresh)).name == :first
      assert ScreenManager.history(manager(fresh)) == []
      assert screen_assigns(fresh, :first).count == 0
      assert text(render(fresh), "#lvn-announcer") == "Restarted"
    end
  end

  describe "keys" do
    test "r reloads and R restarts through the key reader", %{conn: conn, tmp: tmp} do
      {:ok, view, _html} = live(conn, @start)
      tap(view, "inc")
      tap(view, "next")

      edit!(tmp, @second, ~s("Second screen"), ~s("Second screen, by r"))
      {:ok, device} = StringIO.open("r")
      assert KeyReader.run(device, stop: fn -> flunk("q was not pressed") end) == :ok
      assert await_line("Reloaded ") =~ ~r/^Reloaded 1 file\(s\) in \d+ ms$/
      assert view |> sync() |> render() |> text("#second-text") == "Second screen, by r"
      assert screen_assigns(view, :first).count == 1

      {:ok, device} = StringIO.open("R")
      assert KeyReader.run(device, stop: fn -> flunk("q was not pressed") end) == :ok
      assert await_line("Restarted") == "Restarted"
      flash = assert_redirect(view, @start)

      {:ok, fresh, _html} =
        follow_redirect({:error, {:live_redirect, %{to: @start, flash: flash}}}, conn)

      assert ScreenHost.current_screen(assigns(fresh)).name == :first
      assert ScreenManager.history(manager(fresh)) == []
      assert screen_assigns(fresh, :first).count == 0
    end
  end

  describe "hotkeys" do
    test "the page gains no hotkey, apart from Escape while the error is shown",
         %{conn: conn, tmp: tmp} do
      {:ok, view, _html} = live(conn, @start)
      on = view |> render() |> hotkeys()
      assert on == ["Alt+Shift+N"]

      syntax_error!(tmp)
      assert {:error, _} = quietly(&HotReload.reload/0)
      assert view |> sync() |> render() |> hotkeys() |> Enum.sort() == Enum.sort(["Escape" | on])

      stop_supervised!(HotReload)
      {:ok, off_view, _html} = live(conn, @start)
      assert off_view |> render() |> hotkeys() == on
    end
  end

  describe "the panel" do
    test "passes assert_accessible/1 with the panel shown", %{conn: conn, tmp: tmp} do
      {:ok, view, _html} = live(conn, @start)
      syntax_error!(tmp)
      assert {:error, _} = quietly(&HotReload.reload/0)
      assert [_] = view |> sync() |> render() |> doc() |> Floki.find("#lvn-hot-reload")
      assert_accessible(view)
    end
  end
end
