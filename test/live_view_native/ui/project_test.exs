defmodule LiveViewNative.UI.ProjectTest do
  # R-092 (docs/adr/R-092.md D1). Every call passes `root:`, so the working
  # directory is never changed and the tests run async.
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.Project
  alias LiveViewNativeTest.UIProject.{CounterRouter, ScreensRouter}

  doctest Project

  @root "test/fixtures/ui_project"

  @base_ui [
    name: "Fixture",
    id: "dev.phexalia.fixture",
    icon: "assets/icon.svg",
    start: "/",
    router: CounterRouter,
    permissions: []
  ]

  defp config(ui, top \\ []) do
    Keyword.merge([app: :ui_fixture, version: "0.1.0", ui: ui], top)
  end

  defp load(config), do: Project.load(config, root: @root)

  defp fields(config) do
    assert {:error, errors} = load(config)
    Enum.map(errors, & &1.field)
  end

  defp assert_field(config, field) do
    assert {:error, errors} = load(config)
    assert [%{field: ^field, message: message}] = errors, inspect(errors)
    assert is_binary(message) and message != ""
    message
  end

  # Reads the literal `ui:` block of an example's mix.exs, with `router:`
  # replaced by a test router that has the same routes.
  defp example_ui(example, router) do
    path = Path.join(["examples", example, "mix.exs"])

    {_ast, ui} =
      path
      |> File.read!()
      |> Code.string_to_quoted!()
      |> Macro.prewalk(nil, fn
        {:ui, list} = node, nil when is_list(list) -> {node, list}
        node, acc -> {node, acc}
      end)

    assert ui, "no ui: block in #{path}"

    ui
    |> Enum.map(fn
      {:router, {:__aliases__, _, _}} -> {:router, router}
      {key, value} -> {key, value}
    end)
  end

  describe "the examples' manifests" do
    test "examples/counter is accepted" do
      ui = example_ui("counter", CounterRouter)

      assert {:ok, project} =
               Project.load([app: :counter, version: "0.1.0", ui: ui], root: "examples/counter")

      assert %Project{
               app: :counter,
               name: "Counter",
               id: "dev.phexalia.counter",
               version: "0.1.0",
               icon: "assets/icon.svg",
               start: "/",
               router: CounterRouter,
               permissions: []
             } = project
    end

    test "examples/screens is accepted" do
      ui = example_ui("screens", ScreensRouter)

      assert {:ok, project} =
               Project.load([app: :screens, version: "0.1.0", ui: ui], root: "examples/screens")

      assert %Project{
               app: :screens,
               name: "Screens",
               id: "dev.phexalia.screens",
               icon: "assets/icon.svg",
               start: "/screens",
               router: ScreensRouter,
               permissions: []
             } = project
    end

    test "the example manifests name the real routers" do
      assert File.read!("examples/counter/mix.exs") =~ "router: CounterWeb.Router"
      assert File.read!("examples/screens/mix.exs") =~ "router: ScreensWeb.Router"
    end
  end

  describe "load/2 accepts" do
    test "a full manifest with permissions" do
      ui =
        Keyword.put(@base_ui, :permissions,
          camera: "Scan a document",
          network: "Load the notes"
        )

      assert {:ok, %Project{permissions: [camera: "Scan a document", network: "Load the notes"]}} =
               load(config(ui))
    end

    test "a manifest without permissions, which default to []" do
      assert {:ok, %Project{permissions: []}} =
               @base_ui |> Keyword.delete(:permissions) |> config() |> load()
    end

    test "load/1 reads the icon relative to the working directory" do
      ui = Keyword.put(@base_ui, :icon, Path.join(@root, "assets/icon.svg"))
      assert {:ok, %Project{}} = Project.load(config(ui))
    end
  end

  describe "load/2 rejects, with the right field" do
    test "a missing name" do
      @base_ui |> Keyword.delete(:name) |> config() |> assert_field(:name)
    end

    test "a blank or non-string name" do
      for name <- ["", "   ", :Counter, 1, <<0xFF>>] do
        @base_ui |> Keyword.put(:name, name) |> config() |> assert_field(:name)
      end
    end

    test "a bad id" do
      for id <- [
            "Counter",
            "dev..x",
            "1dev.x",
            "dev",
            "dev.x.",
            ".dev.x",
            "dev.X",
            "dev.x\n",
            :dev
          ] do
        @base_ui |> Keyword.put(:id, id) |> config() |> assert_field(:id)
      end

      @base_ui |> Keyword.delete(:id) |> config() |> assert_field(:id)
    end

    test "a non-semver :version" do
      for version <- ["0.1", "0.4.0-rc.1", "v1.0.0", "1.0.0\n", nil, 1] do
        @base_ui |> config(version: version) |> assert_field(:version)
      end
    end

    test "a missing icon file" do
      message =
        @base_ui |> Keyword.put(:icon, "assets/missing.svg") |> config() |> assert_field(:icon)

      assert message =~ "not found"
    end

    test "a non-SVG icon" do
      message =
        @base_ui |> Keyword.put(:icon, "bad_icons/icon.png") |> config() |> assert_field(:icon)

      assert message =~ "not an SVG"

      message =
        @base_ui
        |> Keyword.put(:icon, "bad_icons/no_svg_tag.svg")
        |> config()
        |> assert_field(:icon)

      assert message =~ "not an SVG"
    end

    test "an icon without a viewBox" do
      message =
        @base_ui
        |> Keyword.put(:icon, "bad_icons/no_viewbox.svg")
        |> config()
        |> assert_field(:icon)

      assert message =~ "viewBox"
    end

    test "a non-square icon" do
      message =
        @base_ui
        |> Keyword.put(:icon, "bad_icons/not_square.svg")
        |> config()
        |> assert_field(:icon)

      assert message =~ "not square"
    end

    test "an icon path that leaves the project or is absolute" do
      for icon <- ["../x.svg", "assets/../../x.svg", "/etc/icon.svg", "", 1] do
        @base_ui |> Keyword.put(:icon, icon) |> config() |> assert_field(:icon)
      end

      @base_ui |> Keyword.delete(:icon) |> config() |> assert_field(:icon)
    end

    test "a start with no matching route" do
      message = @base_ui |> Keyword.put(:start, "/nope") |> config() |> assert_field(:start)
      assert message =~ "route"
    end

    test "a start that is not a path" do
      for start <- ["nope", "", :root] do
        @base_ui |> Keyword.put(:start, start) |> config() |> assert_field(:start)
      end
    end

    test "an unknown router; start then cannot be checked" do
      ui = Keyword.put(@base_ui, :router, LiveViewNativeTest.NoSuchRouter)
      assert {:error, errors} = load(config(ui))
      assert Enum.map(errors, & &1.field) == [:start, :router]
      assert Enum.find(errors, &(&1.field == :start)).message =~ "could not be checked"

      # A loaded module that is not a router.
      @base_ui
      |> Keyword.put(:router, Enum)
      |> config()
      |> fields()
      |> Kernel.==([:start, :router])
      |> assert()
    end

    test "an unknown permission" do
      message =
        @base_ui
        |> Keyword.put(:permissions, telepathy: "x")
        |> config()
        |> assert_field(:permissions)

      for name <- ~w(network camera microphone location notifications files) do
        assert message =~ name
      end
    end

    test "a permission without a reason" do
      for permissions <- [[camera: ""], [camera: "  "], [camera: nil], [camera: :scan]] do
        message =
          @base_ui
          |> Keyword.put(:permissions, permissions)
          |> config()
          |> assert_field(:permissions)

        assert message =~ "reason"
      end
    end

    test "permissions that are not a keyword list, or repeat a permission" do
      for permissions <- [[:camera], "camera", %{camera: "x"}, [camera: "x", camera: "y"]] do
        @base_ui
        |> Keyword.put(:permissions, permissions)
        |> config()
        |> assert_field(:permissions)
      end
    end

    test "version inside ui:" do
      message =
        @base_ui |> Keyword.put(:version, "1.0.0") |> config() |> assert_field(:ui)

      assert message =~ "mix.exs :version"
    end

    test "an unknown or repeated ui: key" do
      @base_ui |> Keyword.put(:permisions, []) |> config() |> assert_field(:ui)
      (@base_ui ++ [name: "Again"]) |> config() |> assert_field(:ui)
    end

    test "a missing or malformed ui:" do
      assert {:error, [%{field: :ui} | _]} = load(app: :x, version: "1.0.0")
      assert {:error, [%{field: :ui} | _]} = load(config("ui"))
      assert {:error, [%{field: :ui}]} = load(:not_a_list)
      assert {:error, [%{field: :ui}]} = load(%{ui: @base_ui})
    end

    test "a missing or bad :app" do
      for app <- [nil, "counter", true] do
        @base_ui |> config(app: app) |> assert_field(:app)
      end
    end
  end

  test "several errors come back together, in struct field order" do
    ui =
      @base_ui
      |> Keyword.put(:permissions, telepathy: "x")
      |> Keyword.put(:start, "/nope")
      |> Keyword.put(:id, "dev..x")
      |> Keyword.delete(:name)
      |> Keyword.put(:permisions, [])

    assert fields(config(ui, version: "0.1", app: "x")) ==
             [:ui, :app, :name, :id, :version, :start, :permissions]
  end

  test "no message contains the value that was given" do
    for {ui, top, value} <- [
          {Keyword.put(@base_ui, :id, "dev..secretid"), [], "secretid"},
          {Keyword.put(@base_ui, :name, :secret_name), [], "secret_name"},
          {Keyword.put(@base_ui, :start, "/secret-path"), [], "secret-path"},
          {Keyword.put(@base_ui, :icon, "assets/secret.svg"), [], "secret"},
          {Keyword.put(@base_ui, :permissions, secret_perm: "x"), [], "secret_perm"},
          {Keyword.put(@base_ui, :secret_key, 1), [], "secret_key"},
          {@base_ui, [version: "9.9.secret"], "secret"}
        ] do
      assert {:error, errors} = load(config(ui, top))

      for %{message: message} <- errors do
        refute message =~ value, message
      end
    end
  end

  describe "never raises" do
    @atoms [
      :name,
      :id,
      :icon,
      :start,
      :router,
      :permissions,
      :ui,
      :app,
      :version,
      :camera,
      nil,
      true
    ]

    defp random_term(0), do: random_leaf()

    defp random_term(depth) do
      case :rand.uniform(9) do
        1 ->
          Enum.map(1..:rand.uniform(4), fn _ -> random_term(depth - 1) end)

        2 ->
          Map.new(1..:rand.uniform(3), fn _ -> {random_leaf(), random_term(depth - 1)} end)

        3 ->
          {random_term(depth - 1), random_term(depth - 1)}

        4 ->
          Enum.map(1..:rand.uniform(4), fn _ -> {Enum.random(@atoms), random_term(depth - 1)} end)

        5 ->
          config(random_ui(depth - 1), random_top())

        6 ->
          random_ui(depth - 1)

        _ ->
          random_leaf()
      end
    end

    defp random_ui(depth) do
      Enum.flat_map(@base_ui, fn {key, value} ->
        case :rand.uniform(4) do
          1 -> []
          2 -> [{key, random_term(depth)}]
          _ -> [{key, value}]
        end
      end)
    end

    defp random_top do
      Enum.random([[], [version: random_leaf()], [app: random_leaf()], [ui: random_leaf()]])
    end

    defp random_leaf do
      case :rand.uniform(9) do
        1 -> Enum.random(@atoms)
        2 -> :rand.uniform(1000) - 500
        3 -> :rand.uniform()
        4 -> :crypto.strong_rand_bytes(:rand.uniform(8))
        5 -> Enum.random(["", "/", "..", "a.b", "0.1.0", "assets/icon.svg", "dev.x.y", "/nope"])
        6 -> Enum.random([[], %{}, {}, self(), make_ref(), fn -> :ok end])
        7 -> Enum.random(["../../etc/passwd", "bad_icons/not_square.svg", "bad_icons/icon.png"])
        8 -> [camera: Enum.random(["", "x", nil, 1])]
        _ -> "s" <> Integer.to_string(:rand.uniform(1000))
      end
    end

    test "for 2 000 random terms" do
      :rand.seed(:exsss, {92, 1, 7})

      for _ <- 1..2_000 do
        term = random_term(3)

        result =
          try do
            load(term)
          rescue
            error -> flunk("raised #{inspect(error)} for #{inspect(term)}")
          end

        assert match?({:ok, %Project{}}, result) or match?({:error, [_ | _]}, result),
               inspect({term, result})
      end
    end

    test "with a bad :root option" do
      for opts <- [[root: 1], :bad, [root: nil], [1, 2]] do
        assert {:error, [_ | _]} = Project.load(config(@base_ui), opts)
      end
    end
  end
end
