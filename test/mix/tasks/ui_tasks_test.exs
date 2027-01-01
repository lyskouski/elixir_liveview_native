defmodule Mix.Tasks.UiTasksTest do
  # R-092 (docs/adr/R-092.md D5, D6, D8). The tasks run inside the fixture
  # project test/fixtures/ui_project, which has a valid manifest. Entering it
  # changes the working directory, so the tests are not async. The end-to-end
  # runs of `mix ui.run web` and `mix ui.package web` are in the examples'
  # own suites (tag :ui_task).
  use ExUnit.Case, async: false

  @fixture Path.expand("../../fixtures/ui_project", __DIR__)
  @six ~w(web linux windows macos android ios)
  @not_yet [
    {"macos", ["R-044"]},
    {"android", ["R-087"]},
    {"ios", ["R-088"]}
  ]

  # The tasks compile the fixture, which prunes the code path to its own
  # (empty) deps. Everything the tasks call must be loaded before that.
  setup_all do
    for app <- [:live_view_native, :phoenix, :plug],
        module <- Application.spec(app, :modules) || [] do
      Code.ensure_loaded(module)
    end

    :ok
  end

  setup do
    env = Application.get_all_env(:live_view_native)
    phoenix = Application.fetch_env(:phoenix, :serve_endpoints)

    on_exit(fn ->
      for {key, _} <- Application.get_all_env(:live_view_native),
          not Keyword.has_key?(env, key) do
        Application.delete_env(:live_view_native, key)
      end

      for {key, value} <- env, do: Application.put_env(:live_view_native, key, value)

      case phoenix do
        {:ok, value} -> Application.put_env(:phoenix, :serve_endpoints, value)
        :error -> Application.delete_env(:phoenix, :serve_endpoints)
      end
    end)

    :ok
  end

  defp in_fixture(fun) do
    build = Path.join(System.tmp_dir!(), "lvn_r092_#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf(build) end)

    # Compiling the fixture prunes the code path to the fixture's own (empty)
    # deps, which would hide this suite's modules from later tests.
    paths = :code.get_path()
    protocols = loaded_protocols()

    try do
      Mix.Project.in_project(:ui_fixture, @fixture, [build_path: build], fn _ -> fun.() end)
    after
      :code.set_path(paths)
      restore_protocols(protocols)
    end
  end

  # Compiling the fixture also consolidates its protocols and loads them into
  # this VM. They know only the fixture's implementations, so a later test
  # that inspects, for example, a LiveViewNative.UI.Desktop struct would get
  # the default Inspect output with the token in it. Every protocol whose
  # loaded file changed is loaded again from the file it had before.
  defp loaded_protocols do
    for {module, file} <- :code.all_loaded(),
        is_list(file),
        function_exported?(module, :__protocol__, 1),
        do: {module, file}
  end

  defp restore_protocols(protocols) do
    for {module, file} <- protocols, :code.which(module) != file do
      :code.purge(module)
      {:module, ^module} = :code.load_abs(:filename.rootname(file))
    end
  end

  defp raise_message(task, args) do
    in_fixture(fn ->
      error = assert_raise Mix.Error, fn -> Mix.Task.rerun(task, args) end
      error.message
    end)
  end

  describe "mix ui.package" do
    test "without an argument prints the usage" do
      assert raise_message("ui.package", []) =~
               "usage: mix ui.package <web|linux|windows|macos|android|ios>"
    end

    test "with two arguments prints the usage" do
      assert raise_message("ui.package", ["web", "linux"]) =~ "usage: mix ui.package"
    end

    test "tv lists the six valid platforms" do
      message = raise_message("ui.package", ["tv"])
      assert message =~ ~s(unknown platform "tv")
      for name <- @six, do: assert(message =~ name)
    end

    test "each platform not built yet names its roadmap item" do
      for {platform, items} <- @not_yet do
        message = raise_message("ui.package", [platform])
        assert message =~ "#{platform} is not available yet"
        for item <- items, do: assert(message =~ item)
      end
    end

    test "linux on a host that is not Linux raises one line naming the task (R-042)" do
      Application.put_env(:live_view_native, :host_os, {:unix, :darwin})
      target = Application.fetch_env(:live_view_native, :target)

      message = raise_message("ui.package", ["linux"])

      assert message ==
               "mix ui.package linux runs only on Linux; this machine is {:unix, :darwin}"

      refute message =~ "R-042"
      assert Application.fetch_env(:live_view_native, :target) == target
    end

    test "linux outside MIX_ENV=prod raises one line naming the task, and builds nothing (R-042)" do
      Application.put_env(:live_view_native, :host_os, {:unix, :linux})
      target = Application.fetch_env(:live_view_native, :target)

      message = raise_message("ui.package", ["linux"])

      assert message == "mix ui.package linux must run with MIX_ENV=prod"
      refute message =~ "R-042"
      assert Application.fetch_env(:live_view_native, :target) == target
    end

    test "mix help ui.package describes mix ui.package linux (R-042)" do
      help =
        ExUnit.CaptureIO.capture_io(fn -> Mix.Task.rerun("help", ["ui.package"]) end)
        |> String.replace(~r/\e\[[0-9;]*m/, "")
        |> String.replace(~r/\s+/, " ")

      assert help =~ "mix ui.package linux"
      assert help =~ "_build/prod/ui/linux/<app>-<version>-linux-<arch>.tar.gz"
      assert help =~ "bin/<app>-desktop"
      assert help =~ "share/applications/<id>.desktop"
      assert help =~ "libwebkit2gtk-4.1-0"
      refute help =~ "linux packaging is not available"
    end

    test "R-043 windows on a Linux host raises exactly one line naming the task" do
      Application.put_env(:live_view_native, :host_os, {:unix, :linux})
      target = Application.fetch_env(:live_view_native, :target)

      message = raise_message("ui.package", ["windows"])

      assert message ==
               "mix ui.package windows runs only on Windows; this machine is {:unix, :linux}"

      refute message =~ "R-043"
      assert Application.fetch_env(:live_view_native, :target) == target
    end

    test "R-043 windows outside MIX_ENV=prod raises exactly one line and writes nothing" do
      Application.put_env(:live_view_native, :host_os, {:win32, :nt})
      target = Application.fetch_env(:live_view_native, :target)

      {message, ui_dir} =
        in_fixture(fn ->
          error = assert_raise Mix.Error, fn -> Mix.Task.rerun("ui.package", ["windows"]) end
          {error.message, Path.join(Mix.Project.build_path(), "ui")}
        end)

      assert message == "mix ui.package windows must run with MIX_ENV=prod"
      refute File.exists?(ui_dir)
      refute File.exists?(Path.join(ui_dir, "windows"))
      assert Application.fetch_env(:live_view_native, :target) == target
    end

    test "R-043 mix help ui.package describes mix ui.package windows" do
      help =
        ExUnit.CaptureIO.capture_io(fn -> Mix.Task.rerun("help", ["ui.package"]) end)
        |> String.replace(~r/\e\[[0-9;]*m/, "")
        |> String.replace(~r/\s+/, " ")

      assert help =~ "mix ui.package windows"
      assert help =~ "WebView2"
      assert help =~ "_build/prod/ui/windows/<app>-<version>-windows-<arch>.zip"
      assert help =~ "bin\\<app>-desktop.cmd"
      assert help =~ "WEBVIEW2_USER_DATA_FOLDER"
      assert help =~ "LVN_LOG_LEVEL"
      assert help =~ "Visual C++"
      refute help =~ "windows is not available"
    end

    test "web outside MIX_ENV=prod says so, and builds nothing" do
      assert raise_message("ui.package", ["web"]) =~ "MIX_ENV=prod"
      assert Application.get_env(:live_view_native, :target) in [nil, :web]
    end
  end

  describe "mix ui.run" do
    test "tv lists the six valid platforms" do
      message = raise_message("ui.run", ["tv"])
      assert message =~ ~s(unknown platform "tv")
      for name <- @six, do: assert(message =~ name)
    end

    test "each platform not built yet names its roadmap item" do
      for {platform, items} <- @not_yet do
        message = raise_message("ui.run", [platform])
        assert message =~ "#{platform} is not available yet"
        for item <- items, do: assert(message =~ item)
      end
    end

    test "linux on a host that is not Linux raises one line and changes nothing (R-041)" do
      Application.put_env(:live_view_native, :host_os, {:unix, :darwin})
      target = Application.fetch_env(:live_view_native, :target)

      message = raise_message("ui.run", ["linux", "--halt"])

      assert message == "mix ui.run linux runs only on Linux; this machine is {:unix, :darwin}"
      assert Application.fetch_env(:live_view_native, :target) == target
      assert Process.whereis(LiveViewNative.UI.Desktop) == nil
    end

    test "R-043 windows on a Linux host raises exactly one line naming the task" do
      Application.put_env(:live_view_native, :host_os, {:unix, :linux})
      target = Application.fetch_env(:live_view_native, :target)

      message = raise_message("ui.run", ["windows", "--halt"])

      assert message == "mix ui.run windows runs only on Windows; this machine is {:unix, :linux}"
      assert Application.fetch_env(:live_view_native, :target) == target
      assert Process.whereis(LiveViewNative.UI.Desktop) == nil
    end

    test "R-043 mix help ui.run describes mix ui.run windows" do
      help =
        ExUnit.CaptureIO.capture_io(fn -> Mix.Task.rerun("help", ["ui.run"]) end)
        |> String.replace(~r/\e\[[0-9;]*m/, "")
        |> String.replace(~r/\s+/, " ")

      assert help =~ "mix ui.run windows"
      assert help =~ "Windows desktop"
      assert help =~ "WebView2 Runtime"
      assert help =~ "runs only on Windows"
      refute help =~ "`windows`, `macos`, `android` and `ios` are not available yet"
    end

    test "the hot reload notice is printed only for desktop targets that would reload (R-041)" do
      notice = "Hot reload is off for desktop targets"

      for target <- [:linux, :windows, :macos] do
        assert Mix.Tasks.Ui.Run.hot_reload_notice(target, true) == :ok
        assert_received {:mix_shell, :info, [^notice]}
        Mix.Tasks.Ui.Run.hot_reload_notice(target, false)
        refute_received {:mix_shell, :info, [^notice]}
      end

      for target <- [:web, :android, :ios] do
        Mix.Tasks.Ui.Run.hot_reload_notice(target, true)
        refute_received {:mix_shell, :info, [^notice]}
      end
    end

    test "mix help ui.run describes mix ui.run linux (R-041)" do
      help =
        ExUnit.CaptureIO.capture_io(fn -> Mix.Task.rerun("help", ["ui.run"]) end)
        |> String.replace(~r/\e\[[0-9;]*m/, "")
        |> String.replace(~r/\s+/, " ")

      assert help =~ "mix ui.run linux"
      assert help =~ "Linux desktop"
      assert help =~ "exits with status 0 when the window is closed"
      assert help =~ "--halt"
      assert help =~ "runs only on Linux"
      assert help =~ "cannot open a desktop window"
      refute help =~ "The other platforms are not available yet"
    end

    test "extra arguments or an unknown option print the usage" do
      assert raise_message("ui.run", ["web", "extra"]) =~ "usage: mix ui.run"
      assert raise_message("ui.run", ["--bogus"]) =~ "usage: mix ui.run"
    end

    test "parse_args/1 defaults to web and keeps running unless --halt" do
      assert Mix.Tasks.Ui.Run.parse_args([]) == {:web, [halt: false]}
      assert Mix.Tasks.Ui.Run.parse_args(["web", "--halt"]) == {:web, [halt: true]}
      assert Mix.Tasks.Ui.Run.parse_args(["ios"]) == {:ios, [halt: false]}
    end

    test "parse_args/1 accepts --no-hot-reload; an unknown option still prints the usage (R-095)" do
      assert {:web, opts} = Mix.Tasks.Ui.Run.parse_args(["--no-hot-reload"])
      assert Enum.sort(opts) == [halt: false, hot_reload: false]

      assert {:web, opts} = Mix.Tasks.Ui.Run.parse_args(["web", "--no-hot-reload", "--halt"])
      assert Enum.sort(opts) == [halt: true, hot_reload: false]

      assert raise_message("ui.run", ["--no-hot-reload", "--bogus"]) =~ "usage: mix ui.run"
    end

    test "the moduledoc documents the keys and --no-hot-reload (R-095)" do
      {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(Mix.Tasks.Ui.Run)

      for text <- [
            "--no-hot-reload",
            "`r` - reload",
            "`R` - restart",
            "`h` - print",
            "`q` - stop"
          ] do
        assert doc =~ text
      end
    end

    test "an invalid manifest is reported one line per field" do
      # The root project of this repository declares no ui:.
      error = assert_raise Mix.Error, fn -> Mix.Tasks.Ui.Run.load_project!() end
      assert error.message =~ "invalid ui: manifest in mix.exs"
      assert error.message =~ "ui.ui: "
    end
  end
end
