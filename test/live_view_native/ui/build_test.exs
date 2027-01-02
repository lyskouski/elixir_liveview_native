defmodule LiveViewNative.UI.BuildTest do
  # R-092 (docs/adr/R-092.md D4). plan/3 is pure; patch_sys_config/2 works on
  # a temporary directory.
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.{Build, Project}

  @project %Project{
    app: :counter,
    name: "Counter",
    id: "dev.phexalia.counter",
    version: "0.1.0",
    icon: "assets/icon.svg",
    start: "/",
    router: LiveViewNativeTest.UIProject.CounterRouter,
    permissions: []
  }

  @not_yet [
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

  defp linux_run do
    [
      {:require_host, :linux},
      {:put_env, :live_view_native, :target, :linux},
      {:put_env, :live_view_native, :project, env()},
      {:desktop_runtime, :counter},
      {:start_app, :counter},
      {:open_window, :counter},
      {:await_window}
    ]
  end

  defp index(steps, step), do: Enum.find_index(steps, &(&1 == step))

  describe "plan/3 for :linux (R-041)" do
    test "mode: :run returns exactly the desktop steps, runtime before the app" do
      assert {:ok, steps} = Build.plan(@project, :linux, mode: :run)
      assert steps == linux_run()

      assert index(steps, {:desktop_runtime, :counter}) < index(steps, {:start_app, :counter})
      refute Enum.any?(steps, &match?({:serve_endpoints, _}, &1))
      refute Enum.any?(steps, &match?({:print_url, _}, &1))
      refute {:no_halt} in steps
    end

    test "mode: :run with no_halt: false leaves out {:await_window}" do
      assert {:ok, steps} = Build.plan(@project, :linux, mode: :run, no_halt: false)
      assert steps == List.delete(linux_run(), {:await_window})
      assert List.last(steps) == {:open_window, :counter}
    end

    test "hot_reload is ignored for desktop" do
      for no_halt <- [true, false] do
        assert Build.plan(@project, :linux, mode: :run, hot_reload: true, no_halt: no_halt) ==
                 Build.plan(@project, :linux, mode: :run, hot_reload: false, no_halt: no_halt)
      end

      assert {:ok, steps} = Build.plan(@project, :linux, mode: :run, hot_reload: true)
      refute Enum.any?(steps, &match?({:hot_reload, _}, &1))
      refute {:read_keys} in steps
    end

    test "no error message names R-042 or R-043 any more, and macOS still names R-044 (R-043)" do
      for target <- LiveViewNative.UI.Target.all(), mode <- [:run, :package] do
        case Build.plan(@project, target, mode: mode) do
          {:error, message} ->
            refute message =~ "R-042"
            refute message =~ "R-043"

          {:ok, _} ->
            :ok
        end
      end

      for mode <- [:run, :package] do
        assert {:error, message} = Build.plan(@project, :macos, mode: mode)
        assert message =~ "R-044"
        assert {:ok, _} = Build.plan(@project, :windows, mode: mode)
      end
    end

    test "the R-041 message is gone from every target and mode" do
      for target <- LiveViewNative.UI.Target.all(), mode <- [:run, :package] do
        case Build.plan(@project, target, mode: mode) do
          {:error, message} -> refute message =~ "R-041"
          {:ok, _} -> :ok
        end
      end
    end
  end

  describe "plan/3 for :linux packaging (R-042)" do
    defp linux_package do
      [
        {:require_host, :linux},
        {:require_mix_env, :prod},
        {:put_env, :live_view_native, :target, :linux},
        {:put_env, :live_view_native, :project, env()},
        {:desktop_release, :linux, :counter, "0.1.0"},
        {:patch_desktop_sys_config, :linux, :counter, "0.1.0", [target: :linux, project: env()]},
        {:linux_files, @project},
        {:linux_tarball, :counter, "0.1.0"}
      ]
    end

    test "mode: :package returns the desktop package steps in order" do
      assert {:ok, steps} = Build.plan(@project, :linux, mode: :package)
      assert steps == linux_package()

      assert Enum.at(steps, 0) == {:require_host, :linux}
      assert Enum.at(steps, 1) == {:require_mix_env, :prod}

      release = Enum.find_index(steps, &match?({:desktop_release, _, _, _}, &1))
      patch = Enum.find_index(steps, &match?({:patch_desktop_sys_config, _, _, _, _}, &1))
      assert release < patch

      {:patch_desktop_sys_config, :linux, :counter, "0.1.0", entries} = Enum.at(steps, patch)
      assert entries == [target: :linux, project: Project.to_env(@project)]
      assert entries[:project][:name] == "Counter"

      assert List.last(steps) == {:linux_tarball, :counter, "0.1.0"}
    end

    test "hot_reload: and no_halt: do not change the package steps" do
      for hot_reload <- [true, false], no_halt <- [true, false] do
        assert Build.plan(@project, :linux,
                 mode: :package,
                 hot_reload: hot_reload,
                 no_halt: no_halt
               ) ==
                 {:ok, linux_package()}
      end
    end
  end

  describe "plan/3 for :windows (R-043)" do
    defp windows_package do
      [
        {:require_host, :windows},
        {:require_mix_env, :prod},
        {:put_env, :live_view_native, :target, :windows},
        {:put_env, :live_view_native, :project, env()},
        {:desktop_release, :windows, :counter, "0.1.0"},
        {:patch_desktop_sys_config, :windows, :counter, "0.1.0",
         [target: :windows, project: env()]},
        {:windows_files, @project},
        {:windows_zip, :counter, "0.1.0"}
      ]
    end

    defp as_windows(steps) do
      Enum.map(steps, fn step ->
        step
        |> Tuple.to_list()
        |> Enum.map(&if(&1 == :linux, do: :windows, else: &1))
        |> List.to_tuple()
      end)
    end

    test "R-043 mode: :package returns exactly the eight Windows steps in order" do
      assert Build.plan(@project, :windows, mode: :package) == {:ok, windows_package()}
    end

    test "R-043 hot_reload: and no_halt: do not change the Windows package steps" do
      for hot_reload <- [true, false], no_halt <- [true, false] do
        assert Build.plan(@project, :windows,
                 mode: :package,
                 hot_reload: hot_reload,
                 no_halt: no_halt
               ) == {:ok, windows_package()}
      end
    end

    test "R-043 mode: :run returns the Linux desktop run steps with :windows in place of :linux" do
      assert {:ok, steps} = Build.plan(@project, :windows, mode: :run)
      assert steps == as_windows(linux_run())
      refute Enum.any?(steps, &(:linux in Tuple.to_list(&1)))

      for no_halt <- [true, false], hot_reload <- [true, false] do
        {:ok, linux} = Build.plan(@project, :linux, mode: :run, no_halt: no_halt)

        assert Build.plan(@project, :windows,
                 mode: :run,
                 no_halt: no_halt,
                 hot_reload: hot_reload
               ) ==
                 {:ok, as_windows(linux)}
      end
    end
  end

  describe "execute/2 with command: (R-042)" do
    test "the MIX_ENV check names the command that was called" do
      error =
        assert_raise Mix.Error, fn ->
          Build.execute([{:require_mix_env, :prod}], command: "mix ui.package linux")
        end

      assert error.message == "mix ui.package linux must run with MIX_ENV=prod"

      error = assert_raise Mix.Error, fn -> Build.execute([{:require_mix_env, :prod}]) end
      assert error.message == "mix ui.package web must run with MIX_ENV=prod"

      error =
        assert_raise Mix.Error, fn ->
          Build.execute([{:require_mix_env, :prod}], command: "mix ui.package windows")
        end

      assert error.message == "mix ui.package windows must run with MIX_ENV=prod"
    end

    # The host check with a command is in build_desktop_test.exs, because it
    # writes the application env.
  end

  describe "drop_runtime_config/1 (R-042)" do
    test "removes config_provider_init from :elixir and keeps everything else" do
      config = [
        kernel: [logger_level: :info],
        elixir: [ansi_enabled: true, config_provider_init: %{providers: []}, other: 1],
        counter: [key: "v"]
      ]

      assert Build.drop_runtime_config(config) == [
               kernel: [logger_level: :info],
               elixir: [ansi_enabled: true, other: 1],
               counter: [key: "v"]
             ]
    end

    test "returns the config unchanged without the key" do
      for config <- [[], [kernel: []], [elixir: [ansi_enabled: true]]] do
        assert Build.drop_runtime_config(config) == config
      end
    end
  end

  describe "check_host/2 (R-041)" do
    test "a desktop target runs only on its own operating system" do
      assert Build.check_host(:linux, {:unix, :linux}) == :ok
      assert Build.check_host(:windows, {:win32, :nt}) == :ok
      assert Build.check_host(:macos, {:unix, :darwin}) == :ok

      for os <- [{:unix, :darwin}, {:win32, :nt}, {:unix, :freebsd}] do
        assert {:error, message} = Build.check_host(:linux, os)
        assert message =~ "runs only on Linux"
        assert message =~ inspect(os)
        refute message =~ "\n"
      end

      assert {:error, message} = Build.check_host(:macos, {:unix, :linux})
      assert message =~ "macOS"
      assert {:error, message} = Build.check_host(:windows, {:unix, :linux})
      assert message =~ "Windows"
    end
  end

  describe "desktop_endpoint!/2 (R-041)" do
    test "returns the single endpoint" do
      assert Build.desktop_endpoint!(:app, [Some.Endpoint]) == Some.Endpoint
    end

    test "zero endpoints raise one line naming the app" do
      error = assert_raise Mix.Error, fn -> Build.desktop_endpoint!(:app, []) end
      assert error.message =~ ":app has no Phoenix endpoint"
      refute error.message =~ "\n"
    end

    test "two endpoints raise one line naming both" do
      error =
        assert_raise Mix.Error, fn -> Build.desktop_endpoint!(:app, [A.Endpoint, B.Endpoint]) end

      assert error.message =~ ":app has 2 Phoenix endpoints (A.Endpoint, B.Endpoint)"
      assert error.message =~ "needs exactly one"
      refute error.message =~ "\n"
    end
  end

  test "the moduledoc no longer says Linux is not built yet (R-041)" do
    {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(Build)
    refute doc =~ "`:linux`, `:windows`, `:macos`, `:android` and `:ios` are not built"
    assert doc =~ "`:linux` in `mode: :run` follows the desktop steps"
    assert doc =~ "{:await_window}"
  end

  test "the moduledoc describes the Windows steps and no longer says Windows is not built (R-043)" do
    {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(Build)
    refute doc =~ "`:windows`, `:macos`, `:android` and `:ios` are not built"
    assert doc =~ "{:windows_files, project}"
    assert doc =~ "{:windows_zip, app, version}"
    assert doc =~ "WebView2"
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
