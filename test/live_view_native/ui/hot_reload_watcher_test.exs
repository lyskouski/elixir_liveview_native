defmodule LiveViewNative.UI.HotReloadWatcherTest do
  # R-095 (docs/adr/R-095.md, D2): the file watchers and the debounce of
  # LiveViewNative.UI.HotReload.
  use ExUnit.Case, async: false

  alias LiveViewNative.UI.HotReload
  alias LiveViewNative.UI.HotReload.Watcher

  @interval 50

  setup do
    tmp = Path.join(System.tmp_dir!(), "lvn_watcher_#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(tmp, "lib/app"))
    File.mkdir_p!(Path.join(tmp, "config"))
    on_exit(fn -> File.rm_rf(tmp) end)
    {:ok, tmp: tmp}
  end

  # Collects every change message for `ms` milliseconds.
  defp changes(ms) do
    receive do
      {:lvn_hot_reload_watcher, paths} -> paths ++ changes(ms)
    after
      ms -> []
    end
  end

  describe "Watcher.Poll" do
    test "reports a changed, an added and a removed file within two intervals", %{tmp: tmp} do
      changed = Path.join(tmp, "lib/app/screen.ex")
      removed = Path.join(tmp, "lib/app/old.ex")
      File.write!(changed, "defmodule A do end")
      File.write!(removed, "defmodule B do end")

      {:ok, _pid} = Watcher.Poll.start_link([Path.join(tmp, "lib")], self(), interval: @interval)
      assert changes(2 * @interval) == []

      File.write!(changed, "defmodule A do def x, do: 1 end")
      assert changes(3 * @interval) == [changed]

      added = Path.join(tmp, "lib/app/new.heex")
      File.write!(added, "<p>new</p>")
      assert changes(3 * @interval) == [added]

      File.rm!(removed)
      assert changes(3 * @interval) == [removed]
    end

    test "ignores files that are not .ex, .exs or .heex", %{tmp: tmp} do
      {:ok, _pid} = Watcher.Poll.start_link([Path.join(tmp, "lib")], self(), interval: @interval)
      File.write!(Path.join(tmp, "lib/app/notes.md"), "# notes")
      File.write!(Path.join(tmp, "lib/app/app.js"), "1")
      assert changes(3 * @interval) == []
    end

    test "watches mix.exs and config/*.exs passed as paths", %{tmp: tmp} do
      mix = Path.join(tmp, "mix.exs")
      config = Path.join(tmp, "config/config.exs")
      File.write!(mix, "# mix")
      File.write!(config, "# config")

      {:ok, _pid} =
        Watcher.Poll.start_link([mix, Path.join(tmp, "config")], self(), interval: @interval)

      File.write!(mix, "# mix, changed")
      File.write!(config, "# config, changed")
      assert Enum.sort(changes(3 * @interval)) == Enum.sort([mix, config])
    end
  end

  describe "Watcher.Manual" do
    test "reports exactly the paths it is given, expanded", %{tmp: tmp} do
      {:ok, pid} = Watcher.Manual.start_link([tmp], self(), [])
      assert Watcher.Manual.change(pid, [Path.join(tmp, "lib/../lib/a.ex")]) == :ok
      assert_received {:lvn_hot_reload_watcher, [path]}
      assert path == Path.join(tmp, "lib/a.ex")
    end
  end

  describe "default/0" do
    test "picks the file system watcher when :file_system is loaded" do
      assert Code.ensure_loaded?(FileSystem)
      assert Watcher.default() == Watcher.FileSystem
    end

    test "watched?/2 accepts only .ex, .exs and .heex files under the paths", %{tmp: tmp} do
      lib = Path.join(tmp, "lib")
      assert Watcher.watched?(Path.join(lib, "a.ex"), [lib])
      assert Watcher.watched?(Path.join(lib, "a/b.heex"), [lib])
      refute Watcher.watched?(Path.join(lib, "a.css"), [lib])
      refute Watcher.watched?(Path.join(tmp, "libx/a.ex"), [lib])
    end
  end

  describe "debounce" do
    setup %{tmp: tmp} do
      File.write!(Path.join(tmp, "mix.exs"), """
      defmodule HotReloadWatcherEmpty.MixProject do
        use Mix.Project
        def project, do: [app: :hot_reload_watcher_empty, version: "0.1.0", deps: []]
      end
      """)

      test = self()

      start_supervised!(
        {HotReload,
         app: :hot_reload_watcher_empty,
         root: tmp,
         paths: [Path.join(tmp, "lib")],
         in_project:
           LiveViewNativeTest.HotReloadHelpers.in_project(:hot_reload_watcher_empty, tmp),
         compile: fn ->
           send(test, :compiled)
           {:ok, []}
         end,
         watcher: Watcher.Manual,
         debounce: 100,
         env: :dev,
         start_path: "/",
         print: fn line -> send(test, {:line, line}) end}
      )

      :ok
    end

    test "a burst of five changes within the debounce makes one reload", %{tmp: tmp} do
      watcher = HotReload.__watcher__()

      for i <- 1..5 do
        Watcher.Manual.change(watcher, [Path.join(tmp, "lib/app/file_#{i}.ex")])
        Process.sleep(10)
      end

      assert_receive :compiled, 1000
      refute_receive :compiled, 300
    end

    test "changes outside the watched paths are ignored", %{tmp: tmp} do
      Watcher.Manual.change(HotReload.__watcher__(), [Path.join(tmp, "priv/static/app.css")])
      refute_receive :compiled, 300
    end

    test "only mix.exs and config change: one line, nothing compiled", %{tmp: tmp} do
      Watcher.Manual.change(HotReload.__watcher__(), [
        Path.join(tmp, "mix.exs"),
        Path.join(tmp, "config/dev.exs")
      ])

      assert_receive {:line,
                      "mix.exs or config changed; stop and start mix ui.run again to apply it"},
                     1000

      refute_receive :compiled, 300
      assert HotReload.last_result().kind == :config_changed
    end

    test "config and code together: the code reloads and the line is printed", %{tmp: tmp} do
      Watcher.Manual.change(HotReload.__watcher__(), [
        Path.join(tmp, "config/config.exs"),
        Path.join(tmp, "lib/app/a.ex")
      ])

      assert_receive {:line,
                      "mix.exs or config changed; stop and start mix ui.run again to apply it"},
                     1000

      assert_receive :compiled, 1000
    end
  end
end
