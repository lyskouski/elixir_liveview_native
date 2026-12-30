defmodule LiveViewNative.UI.EnvironmentTest do
  # The screen environment (docs/adr/R-093.md, D1).
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.Environment

  doctest Environment

  @zero %{top: 0, right: 0, bottom: 0, left: 0}

  describe "width_class/1" do
    test "is :compact below 600, :medium from 600 to below 840, :expanded from 840" do
      for width <- [0, 320, 360, 599, 599.9],
          do: assert(Environment.width_class(width) == :compact)

      for width <- [600, 800, 839, 839.5], do: assert(Environment.width_class(width) == :medium)
      for width <- [840, 1280, 3840.0], do: assert(Environment.width_class(width) == :expanded)
    end

    test "raises FunctionClauseError for a negative width or a non-number" do
      for bad <- [-1, "360", nil, :wide] do
        assert_raise FunctionClauseError, fn -> Environment.width_class(bad) end
      end
    end
  end

  describe "default/0" do
    test "is 360 wide, :compact, :touch, with zero insets" do
      assert %Environment{width: 360, width_class: :compact, input: :touch, insets: @zero} =
               Environment.default()

      assert Environment.default() == %Environment{}
    end
  end

  describe "new/1" do
    test "computes the width class and fills defaults" do
      assert {:ok, %Environment{width: 800, width_class: :medium, input: :touch, insets: @zero}} =
               Environment.new(width: 800)

      assert {:ok, env} = Environment.new([])
      assert env == Environment.default()

      assert {:ok, %Environment{width_class: :expanded, input: :pointer}} =
               Environment.new(input: :pointer, width: 1280)
    end

    test "fills a partial insets map with 0" do
      assert {:ok, %Environment{insets: %{top: 47, right: 0, bottom: 34, left: 0}}} =
               Environment.new(width: 360, insets: %{top: 47, bottom: 34})
    end

    test "returns {:error, _} for bad input and never raises" do
      cases = [
        {[width: -1], :width},
        {[width: "360"], :width},
        {[width: nil], :width},
        {[input: :mouse], :input},
        {[input: "touch"], :input},
        {[insets: []], :insets},
        {[insets: "none"], :insets},
        {[insets: %{top: -1}], :insets},
        {[insets: %{top: "1"}], :insets},
        {[insets: %{notch: 1}], :insets},
        {[depth: 3], :opts},
        {[width: 1, width: 2], :opts},
        {:not_a_list, :opts},
        {%{width: 360}, :opts},
        {[1, 2], :opts}
      ]

      for {opts, field} <- cases do
        assert {:error, %{field: ^field, message: message}} = Environment.new(opts),
               inspect(opts)

        assert is_binary(message)
      end
    end

    test "error messages never contain the value, so they can be logged" do
      for {opts, value} <- [
            {[width: -12_345], "-12345"},
            {[input: :mouse_pen], "mouse_pen"},
            {[insets: %{top: -777}], "777"},
            {[insets: %{secret_edge: 1}], "secret_edge"}
          ] do
        {:error, %{message: message}} = Environment.new(opts)
        refute message =~ value, message
      end
    end
  end
end
