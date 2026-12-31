defmodule LiveViewNative.UI.TargetTest do
  # R-092 (docs/adr/R-092.md D2). Writes the application env, so not async.
  use ExUnit.Case, async: false

  alias LiveViewNative.UI.Target

  doctest Target

  @names ["web", "linux", "windows", "macos", "android", "ios"]

  setup do
    previous = Application.fetch_env(:live_view_native, :target)

    on_exit(fn ->
      case previous do
        {:ok, value} -> Application.put_env(:live_view_native, :target, value)
        :error -> Application.delete_env(:live_view_native, :target)
      end
    end)

    Application.delete_env(:live_view_native, :target)
    :ok
  end

  test "all/0 lists the six targets in order" do
    assert Target.all() == [:web, :linux, :windows, :macos, :android, :ios]
  end

  describe "current/0" do
    test "is :web when the env key is unset" do
      assert Application.fetch_env(:live_view_native, :target) == :error
      assert Target.current() == :web
    end

    test "is the configured value when set" do
      Application.put_env(:live_view_native, :target, :ios)
      assert Target.current() == :ios
    end

    test "raises for a configured value outside all/0" do
      Application.put_env(:live_view_native, :target, :tv)
      assert_raise ArgumentError, ~r/:live_view_native, :target/, fn -> Target.current() end
    end
  end

  describe "family" do
    test "family/1 maps every member of all/0" do
      assert Enum.map(Target.all(), &Target.family/1) ==
               [:web, :desktop, :desktop, :desktop, :mobile, :mobile]
    end

    test "family/1 raises for anything else" do
      assert_raise FunctionClauseError, fn -> Target.family(:tv) end
    end

    test "family/0 follows current/0" do
      assert Target.family() == :web
      Application.put_env(:live_view_native, :target, :android)
      assert Target.family() == :mobile
      Application.put_env(:live_view_native, :target, :linux)
      assert Target.family() == :desktop
    end
  end

  describe "parse/1" do
    test "accepts each name of all/0" do
      for target <- Target.all() do
        assert Target.parse(Atom.to_string(target)) == {:ok, target}
      end
    end

    test "rejects \"tv\" with a message that lists all six" do
      assert {:error, message} = Target.parse("tv")
      assert message =~ ~s(unknown platform "tv")

      for name <- @names do
        assert message =~ name
      end
    end

    test "is exact and case-sensitive, and rejects non-strings" do
      for input <- ["Web", " web", "web ", "", "WEB", 123, nil, :web, ~c"web"] do
        assert {:error, message} = Target.parse(input), inspect(input)
        assert message =~ "valid platforms are: web, linux, windows, macos, android, ios"
      end
    end

    test "creates no atoms" do
      :rand.seed(:exsss, {92, 2, 1})

      inputs =
        for _ <- 1..1_000 do
          "lvn_r092_" <> Integer.to_string(:rand.uniform(1_000_000_000_000))
        end

      before = :erlang.system_info(:atom_count)

      for input <- inputs do
        assert {:error, _} = Target.parse(input)
      end

      assert :erlang.system_info(:atom_count) == before
    end
  end
end
