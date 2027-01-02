defmodule LiveViewNative.UI.ProjectCurrentTest do
  # R-092 (docs/adr/R-092.md D1, D3). These tests write the application env,
  # enter the fixture Mix project (which changes the working directory) or
  # count atoms, so they are not async.
  use ExUnit.Case, async: false

  alias LiveViewNative.UI.Project
  alias LiveViewNativeTest.UIProject.CounterRouter

  @fixture Path.expand("../../fixtures/ui_project", __DIR__)

  setup_all do
    for app <- [:live_view_native, :phoenix, :plug],
        module <- Application.spec(app, :modules) || [] do
      Code.ensure_loaded(module)
    end

    :ok
  end

  setup do
    previous = Application.fetch_env(:live_view_native, :project)

    on_exit(fn ->
      case previous do
        {:ok, value} -> Application.put_env(:live_view_native, :project, value)
        :error -> Application.delete_env(:live_view_native, :project)
      end
    end)

    Application.delete_env(:live_view_native, :project)
    :ok
  end

  defp in_fixture(fun) do
    build = Path.join(System.tmp_dir!(), "lvn_r092_#{System.unique_integer([:positive])}")
    on_exit(fn -> File.rm_rf(build) end)

    # Entering a Mix project may change the code path; restore it so the
    # suite's modules stay loadable for later tests.
    paths = :code.get_path()

    try do
      Mix.Project.in_project(:ui_fixture, @fixture, [build_path: build], fn _ -> fun.() end)
    after
      :code.set_path(paths)
    end
  end

  @env [
    app: :counter,
    name: "Counter",
    id: "dev.phexalia.counter",
    version: "0.1.0",
    icon: "assets/icon.svg",
    start: "/",
    router: CounterRouter,
    permissions: []
  ]

  test "current/0 builds the struct from the env, as in a release" do
    Application.put_env(:live_view_native, :project, @env)

    assert %Project{app: :counter, name: "Counter", start: "/", permissions: []} =
             Project.current()
  end

  test "to_env/1 round-trips through current/0" do
    Application.put_env(:live_view_native, :project, @env)
    project = Project.current()
    assert Project.to_env(project) == @env
  end

  test "current/0 loads the Mix project's manifest once and caches it" do
    project = in_fixture(fn -> Project.current() end)

    assert %Project{app: :ui_fixture, name: "Fixture", id: "dev.phexalia.fixture"} = project
    assert Application.get_env(:live_view_native, :project)[:name] == "Fixture"

    # Outside the fixture the cached manifest is still returned.
    assert Project.current() == project
  end

  test "current/0 raises with the errors when the Mix project has no valid manifest" do
    # The root project of this repository declares no ui:.
    error = assert_raise RuntimeError, fn -> Project.current() end
    assert error.message =~ "mix ui.run"
    assert error.message =~ "ui.ui:"
  end

  test "load/2 creates no atoms" do
    :rand.seed(:exsss, {92, 3, 5})

    configs =
      for _ <- 1..500 do
        word = "lvn_r092_perm_" <> Integer.to_string(:rand.uniform(1_000_000_000_000))

        [
          app: :ui_fixture,
          version: word,
          ui: [
            name: word,
            id: word,
            icon: word <> ".svg",
            start: "/" <> word,
            router: CounterRouter,
            permissions: [{word, word}, camera: word]
          ]
        ]
      end

    before = :erlang.system_info(:atom_count)

    for config <- configs do
      assert {:error, _} = Project.load(config, root: @fixture)
    end

    assert :erlang.system_info(:atom_count) == before
  end
end
