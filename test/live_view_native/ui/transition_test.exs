defmodule LiveViewNative.UI.TransitionTest do
  # Screen transitions as data (docs/adr/R-016.md).
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.Transition

  alias LiveViewNative.UI.Transition.{
    FadeTransition,
    NoTransition,
    SlideTransition,
    SwapTransition
  }

  doctest LiveViewNative.UI.Transition
  doctest LiveViewNative.UI.Transition.NoTransition
  doctest LiveViewNative.UI.Transition.FadeTransition
  doctest LiveViewNative.UI.Transition.SlideTransition
  doctest LiveViewNative.UI.Transition.SwapTransition

  @timed [FadeTransition, SlideTransition, SwapTransition]

  describe "new/1 defaults (Kivy)" do
    test "durations are 0, 400, 400 and 400, and a slide goes :left" do
      assert NoTransition.new([]) == %NoTransition{duration: 0}
      assert FadeTransition.new([]) == %FadeTransition{duration: 400}
      assert SlideTransition.new([]) == %SlideTransition{direction: :left, duration: 400}
      assert SwapTransition.new([]) == %SwapTransition{duration: 400}
    end

    test "new/0 equals new([])" do
      for module <- Transition.modules() do
        assert module.new() == module.new([])
      end
    end
  end

  describe "SlideTransition.new/1 :direction" do
    test "accepts :left, :right, :up and :down" do
      for direction <- [:left, :right, :up, :down] do
        assert %SlideTransition{direction: ^direction, duration: 400} =
                 SlideTransition.new(direction: direction)
      end
    end

    test "raises for :diagonal, naming the allowed directions" do
      error = assert_raise ArgumentError, fn -> SlideTransition.new(direction: :diagonal) end
      assert error.message =~ "SlideTransition.new/1"
      assert error.message =~ ":direction"
      assert error.message =~ "[:left, :right, :up, :down]"
      assert error.message =~ ":diagonal"
    end
  end

  describe "new/1 :duration" do
    test "accepts 0 and 5000 for every timed transition" do
      for module <- @timed, duration <- [0, 250, 5000] do
        assert %{duration: ^duration} = module.new(duration: duration)
      end
    end

    test "raises for -1, 5001, 1.5 and \"400\", naming the option and the value (2.2.2)" do
      for module <- @timed, bad <- [-1, 5001, 1.5, "400"] do
        error = assert_raise ArgumentError, fn -> module.new(duration: bad) end
        short = module |> Module.split() |> List.last()
        assert error.message =~ "#{short}.new/1", inspect({module, bad})
        assert error.message =~ ":duration"
        assert error.message =~ "from 0 to 5000"
        assert error.message =~ inspect(bad)
      end
    end

    test "NoTransition accepts only duration: 0" do
      assert NoTransition.new(duration: 0) == %NoTransition{}

      error = assert_raise ArgumentError, fn -> NoTransition.new(duration: 300) end
      assert error.message == "NoTransition.new/1 expects :duration to be 0, got: 300"
    end
  end

  describe "new/1 other options" do
    test "an unknown option raises, naming the option and the value" do
      error = assert_raise ArgumentError, fn -> FadeTransition.new(speed: 3) end

      assert error.message ==
               "FadeTransition.new/1 got the unknown option :speed, allowed options are: " <>
                 "[:duration]"

      error = assert_raise ArgumentError, fn -> SlideTransition.new(angle: 45) end
      assert error.message =~ ":angle"
      assert error.message =~ "[:direction, :duration]"

      for module <- [NoTransition, SwapTransition] do
        assert_raise ArgumentError, ~r/unknown option :direction/, fn ->
          module.new(direction: :left)
        end
      end
    end

    test "a value that is not a keyword list raises" do
      assert_raise ArgumentError, ~r/FadeTransition.new\/1 expects a keyword list/, fn ->
        FadeTransition.new(%{duration: 3})
      end
    end
  end

  describe "transition?/1" do
    test "is true for valid structs" do
      for transition <- [
            NoTransition.new(),
            FadeTransition.new(),
            SlideTransition.new(direction: :down),
            SwapTransition.new(duration: 0)
          ] do
        assert Transition.transition?(transition)
      end
    end

    test "is false for other values and hand-built structs with invalid fields" do
      for value <- [
            :fade,
            nil,
            %{duration: 400},
            %SlideTransition{direction: :diagonal},
            %FadeTransition{duration: -5},
            %SwapTransition{duration: 5001},
            %FadeTransition{duration: 1.5},
            %NoTransition{duration: 100}
          ] do
        refute Transition.transition?(value), inspect(value)
      end
    end
  end

  describe "reverse/1" do
    test "maps a slide left<->right and up<->down and keeps the duration" do
      for {from, to} <- [left: :right, right: :left, up: :down, down: :up] do
        assert Transition.reverse(SlideTransition.new(direction: from, duration: 250)) ==
                 %SlideTransition{direction: to, duration: 250}
      end
    end

    test "returns NoTransition, FadeTransition and SwapTransition unchanged" do
      for transition <- [
            NoTransition.new(),
            FadeTransition.new(duration: 10),
            SwapTransition.new()
          ] do
        assert Transition.reverse(transition) == transition
      end
    end

    test "raises for a value that is not a transition" do
      assert_raise ArgumentError, ~r/reverse\/1 expects/, fn -> Transition.reverse(:fade) end
    end
  end
end
