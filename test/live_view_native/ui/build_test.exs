defmodule LiveViewNative.UI.BuildTest do
  # R-092 (docs/adr/R-092.md D4). plan/3 is pure; patch_sys_config/2 works on
  # a temporary directory.
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.{Build, Project}

  @project %Project{
    app: :counter,
    name: "Counter",
    id: "dev.livien.counter",
    version: "0.1.0",
    icon: "assets/icon.svg",
    start: "/",
    router: LiveViewNativeTest.UIProject.CounterRouter,
    permissions: []
  }

  @not_yet [
    linux: ["R-041", "R-042"],
    windows: ["R-043"],
    macos: ["R-044"],
    android: ["R-087"],
    ios: ["R-088"]
  ]

  defp env, do: Project.to_env(@project)

  describe "plan/3 for :web" do
    test "mode: :run starts the app with its server on and keeps running" do
      assert Build.plan(@project, :web, mode: :run) ==
               {:ok,
                [
                  {:put_env, :live_view_native, :target, :web},
                  {:put_env, :live_view_native, :project, env()},
                  {:serve_endpoints, :counter},
                  {:start_app, :counter},
                  {:print_url, "/"},
                  {:no_halt}
                ]}
    end

    test "mode: :run with no_halt: false returns once started" do
      assert {:ok, steps} = Build.plan(@project, :web, mode: :run, no_halt: false)
      refute {:no_halt} in steps
      assert List.last(steps) == {:print_url, "/"}
    end

    test "mode: :run with hot_reload: true starts hot reload and reads keys (R-095)" do
      assert Build.plan(@project, :web, mode: :run, hot_reload: true) ==
               {:ok,
                [
                  {:put_env, :live_view_native, :target, :web},
                  {:put_env, :live_view_native, :project, env()},
                  {:serve_endpoints, :counter},
                  {:hot_reload, :counter},
                  {:start_app, :counter},
                  {:print_url, "/"},
                  {:read_keys}
                ]}
    end

    test "mode: :run with hot_reload: false returns exactly the steps without it (R-095)" do
      assert Build.plan(@project, :web, mode: :run, hot_reload: false) ==
               Build.plan(@project, :web, mode: :run)

      assert {:ok, steps} = Build.plan(@project, :web, mode: :run, hot_reload: false)
      assert {:no_halt} in steps
      refute Enum.any?(steps, &match?({:hot_reload, _}, &1))
      refute {:read_keys} in steps
    end

    test "hot_reload: true with no_halt: false starts hot reload but reads no keys (R-095)" do
      assert {:ok, steps} =
               Build.plan(@project, :web, mode: :run, hot_reload: true, no_halt: false)

      assert {:hot_reload, :counter} in steps
      refute {:read_keys} in steps
      refute {:no_halt} in steps
    end

    test "mode: :package never holds a hot reload or key step (R-095)" do
      for hot_reload <- [true, false] do
        assert {:ok, steps} = Build.plan(@project, :web, mode: :package, hot_reload: hot_reload)
        refute Enum.any?(steps, &match?({:hot_reload, _}, &1))
        refute {:read_keys} in steps
        assert {:ok, steps} == Build.plan(@project, :web, mode: :package)
      end
    end

    test "mode: :package builds a prod release and patches its sys.config" do
      assert {:ok, steps} = Build.plan(@project, :web, mode: :package)

      assert steps == [
               {:require_mix_env, :prod},
               {:put_env, :live_view_native, :target, :web},
               {:put_env, :live_view_native, :project, env()},
               {:release, :counter},
               {:patch_sys_config, :counter, "0.1.0", [target: :web, project: env()]}
             ]

      {:patch_sys_config, _, _, entries} = List.last(steps)
      assert entries[:project][:name] == "Counter"
    end
  end

  describe "plan/3 for platforms not built yet" do
    test "returns {:error, message} naming the roadmap item, in both modes" do
      for {target, items} <- @not_yet, mode <- [:run, :package] do
        assert {:error, message} = Build.plan(@project, target, mode: mode)
        assert message =~ "#{target} is not available yet"
        for item <- items, do: assert(message =~ item, message)
      end
    end
  end

  test "plan/3 raises for a target outside Target.all/0" do
    assert_raise FunctionClauseError, fn -> Build.plan(@project, :tv, mode: :run) end
  end

  # Only the keys the steps write are compared. Other async tests lazily cache
  # unrelated keys (such as :plugins_map) in the :live_view_native env, so
  # comparing the whole env races with them.
  defp watched_env do
    {Application.fetch_env(:live_view_native, :target),
     Application.fetch_env(:live_view_native, :project),
     Application.fetch_env(:phoenix, :serve_endpoints), Application.get_all_env(:counter)}
  end

  test "plan/3 touches no env" do
    before = watched_env()

    for target <- LiveViewNative.UI.Target.all(), mode <- [:run, :package] do
      Build.plan(@project, target, mode: mode)
    end

    assert watched_env() == before
  end

  describe "patch_sys_config/2" do
    setup do
      dir = Path.join(System.tmp_dir!(), "lvn_r092_sys_#{System.unique_integer([:positive])}")
      File.mkdir_p!(dir)
      on_exit(fn -> File.rm_rf(dir) end)
      {:ok, path: Path.join(dir, "sys.config")}
    end

    test "adds a :live_view_native entry and keeps the others", %{path: path} do
      File.write!(path, ~s([{kernel,[{logger_level,info}]},{counter,[{key,<<"v">>}]}].\n))

      assert :ok = Build.patch_sys_config(path, target: :web, project: env())

      assert {:ok, [config]} = :file.consult(String.to_charlist(path))
      assert config[:kernel] == [logger_level: :info]
      assert config[:counter] == [key: "v"]
      assert config[:live_view_native][:target] == :web
      assert config[:live_view_native][:project][:name] == "Counter"
      assert config[:live_view_native][:project] == env()
    end

    test "merges into an existing :live_view_native entry", %{path: path} do
      File.write!(path, ~s([{live_view_native,[{other,1},{target,linux}]}].\n))

      Build.patch_sys_config(path, target: :web, project: env())

      assert {:ok, [config]} = :file.consult(String.to_charlist(path))
      assert config[:live_view_native][:other] == 1
      assert config[:live_view_native][:target] == :web
    end

    test "writes non-ASCII names as UTF-8", %{path: path} do
      File.write!(path, "[].\n")
      project = Keyword.put(env(), :name, "Zähler")

      Build.patch_sys_config(path, project: project)

      assert {:ok, [config]} = :file.consult(String.to_charlist(path))
      assert config[:live_view_native][:project][:name] == "Zähler"
    end

    test "a missing file raises Mix.Error naming the path", %{path: path} do
      error = assert_raise Mix.Error, fn -> Build.patch_sys_config(path, target: :web) end
      assert error.message =~ path
    end

    test "a file that is not one list raises Mix.Error naming the path", %{path: path} do
      File.write!(path, "{not_a_list}.\n")
      error = assert_raise Mix.Error, fn -> Build.patch_sys_config(path, target: :web) end
      assert error.message =~ path
    end
  end
end
