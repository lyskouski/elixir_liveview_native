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
    {"linux", ["R-041", "R-042"]},
    {"windows", ["R-043"]},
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

    try do
      Mix.Project.in_project(:ui_fixture, @fixture, [build_path: build], fn _ -> fun.() end)
    after
      :code.set_path(paths)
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
