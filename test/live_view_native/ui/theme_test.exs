defmodule LiveViewNative.UI.ThemeTest do
  # LiveViewNative.UI.Theme (docs/adr/R-029.md, D1): defaults, overrides,
  # validation errors, the contrast pairs, and the helpers the renderers use.
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.{Contrast, Theme, Widget}

  doctest Theme

  @tokens [:text, :background, :primary, :on_primary, :border, :focus, :surface, :error]

  # The pairs of the ticket's Scope item 2, `{foreground, background, minimum}`.
  @pairs [
    {:text, :background, 4.5},
    {:text, :surface, 4.5},
    {:on_primary, :primary, 4.5},
    {:primary, :background, 4.5},
    {:error, :background, 4.5},
    {:error, :surface, 4.5},
    {:border, :background, 3.0},
    {:focus, :background, 3.0},
    {:focus, :surface, 3.0},
    {:on_primary, :primary, 3.0}
  ]

  defp reasons(errors), do: Enum.map(errors, &{&1.field, &1.reason})

  describe "default/0" do
    test "light colors, dark colors, type scale, spacing and brightness" do
      theme = Theme.default()

      assert theme.colors.light == %{
               text: "#1f1f1f",
               background: "#ffffff",
               primary: "#0b57d0",
               on_primary: "#ffffff",
               border: "#767676",
               focus: "#0b57d0",
               surface: "#f3f3f3",
               error: "#b3261e"
             }

      assert theme.colors.dark == %{
               text: "#e3e3e3",
               background: "#131314",
               primary: "#a8c7fa",
               on_primary: "#062e6f",
               border: "#8e918f",
               focus: "#a8c7fa",
               surface: "#1f1f1f",
               error: "#f2b8b5"
             }

      assert theme.typography == %{
               font_family: nil,
               monospace_family: "ui-monospace, monospace",
               display: %{size: 36, line_height: 1.2},
               headline: %{size: 28, line_height: 1.25},
               title: %{size: 22, line_height: 1.3},
               body: %{size: 16, line_height: 1.5},
               label: %{size: 14, line_height: 1.4},
               caption: %{size: 12, line_height: 1.4}
             }

      assert theme.spacing == %{xs: 4, s: 8, m: 16, l: 24, xl: 32}
      assert theme.brightness == :system
      assert Theme.new([]) == {:ok, theme}
      assert Theme.new(%{}) == {:ok, theme}
      assert Theme.validate(theme) == :ok
    end

    test "every contrast pair holds in both variants (1.4.3, 1.4.11, 2.4.7)" do
      for variant <- [:light, :dark], {fg, bg, minimum} <- @pairs do
        colors = Theme.effective_colors(Theme.default(), variant)
        ratio = Contrast.ratio(colors[fg], colors[bg])
        assert ratio >= minimum, "#{variant} #{fg} on #{bg}: #{ratio}"
      end
    end

    test "contrast_ratio/2 equals the test helper's WCAG formula" do
      for a <- ["#000000", "#ffffff", "#767676", "#0b57d0", "#a8c7fa"],
          b <- ["#ffffff", "#131314", "#f3f3f3"] do
        assert_in_delta Theme.contrast_ratio(a, b), Contrast.ratio(a, b), 1.0e-9
      end
    end
  end

  describe "contrast_pairs/0 and the R-035 surface pairs (docs/adr/R-035.md, D5)" do
    test "the list keeps the R-029 pairs in order and adds the surface pairs" do
      assert Theme.contrast_pairs() == [
               {:text, :background, 4.5, :text},
               {:text, :surface, 4.5, :text},
               {:on_primary, :primary, 4.5, :text},
               {:primary, :background, 4.5, :text},
               {:primary, :surface, 4.5, :text},
               {:error, :background, 4.5, :text},
               {:error, :surface, 4.5, :text},
               {:border, :background, 3.0, :non_text},
               {:border, :surface, 3.0, :non_text},
               {:focus, :background, 3.0, :non_text},
               {:focus, :surface, 3.0, :non_text},
               {:on_primary, :primary, 3.0, :non_text},
               {:primary, :surface, 3.0, :non_text}
             ]

      for {fg, bg, minimum} <- @pairs do
        assert Enum.any?(Theme.contrast_pairs(), &match?({^fg, ^bg, ^minimum, _}, &1))
      end
    end

    test "the defaults meet both new pairs in both variants" do
      for variant <- [:light, :dark] do
        colors = Theme.effective_colors(Theme.default(), variant)
        assert Theme.contrast_ratio(colors.primary, colors.surface) >= 4.5
        assert Theme.contrast_ratio(colors.border, colors.surface) >= 3.0
      end
    end

    # Audit R-035: these themes passed `new/1` before, and their primary
    # text, progress fills and outlined borders failed on surface.
    test "a primary that passes on background but fails on surface is rejected (1.4.3)" do
      assert Theme.contrast_ratio("#767676", "#ffffff") >= 4.5
      assert Theme.contrast_ratio("#767676", "#f3f3f3") < 4.5

      assert {:error, [%{reason: :insufficient_contrast, pair: {:primary, :surface}} = error | _]} =
               Theme.new(colors: %{light: %{primary: "#767676"}})

      assert error.variant == :light
      assert error.message =~ "4.5:1 WCAG 2.1 AA minimum for text content"
    end

    test "a border that passes on background but fails on surface is rejected (1.4.11)" do
      assert Theme.contrast_ratio("#8f8f8f", "#ffffff") >= 3.0
      assert Theme.contrast_ratio("#8f8f8f", "#f3f3f3") < 3.0

      assert {:error, [%{reason: :insufficient_contrast, pair: {:border, :surface}} = error | _]} =
               Theme.new(colors: %{light: %{border: "#8f8f8f"}})

      assert error.message =~ "3.0:1 WCAG 2.1 AA minimum for non-text content"
    end
  end

  describe "new/1 and merge/2" do
    test "the #777777 dark text example fails text on background first (1.4.3)" do
      assert {:error, [first | _] = errors} = Theme.new(colors: %{dark: %{text: "#777777"}})

      assert %{
               field: [:colors, :dark],
               reason: :insufficient_contrast,
               variant: :dark,
               pair: {:text, :background},
               ratio: ratio
             } = first

      assert ratio == Float.floor(Theme.contrast_ratio("#777777", "#131314") * 100) / 100
      assert ratio < 4.5
      assert Enum.all?(errors, &(&1.variant == :dark))
      assert {:text, :surface} in Enum.map(errors, & &1.pair)
    end

    test "the ratio is truncated to 2 decimals, so a failing 4.495 shows as 4.49" do
      exact = Theme.contrast_ratio("#008676", "#ffffff")
      assert exact >= 4.495 and exact < 4.5

      assert {:error, [%{pair: {:text, :background}, ratio: 4.49} | _]} =
               Theme.new(colors: %{light: %{text: "#008676"}})
    end

    test "each pair is checked: a failing focus color on surface is reported (2.4.7)" do
      # #b0b0b0 is 2.14:1 on white: it fails the focus pairs, nothing else.
      assert {:error, errors} = Theme.new(colors: %{light: %{focus: "#b0b0b0"}})

      assert Enum.map(errors, & &1.pair) == [{:focus, :background}, {:focus, :surface}]
    end

    test "a pair is reported once even when it fails both minimums" do
      assert {:error, errors} = Theme.new(colors: %{light: %{on_primary: "#0b57d0"}})
      assert Enum.count(errors, &(&1.pair == {:on_primary, :primary})) == 1
    end

    test "bad inputs give the documented reason and field" do
      table = [
        {[colors: %{light: %{text: "red"}}], [{[:colors, :light, :text], :invalid_color}]},
        {[colors: %{light: %{text: "#fff"}}], [{[:colors, :light, :text], :invalid_color}]},
        {[colors: %{dark: %{error: "#gggggg"}}], [{[:colors, :dark, :error], :invalid_color}]},
        {[colors: %{light: %{text: :red}}], [{[:colors, :light, :text], :invalid_color}]},
        {[colors: %{light: %{secondary: "#000000"}}],
         [{[:colors, :light, :secondary], :unknown_token}]},
        {%{"colors" => %{}}, [{[], :unknown_token}]},
        {[shadows: 1], [{[:shadows], :unknown_token}]},
        {[spacing: %{m: -1}], [{[:spacing, :m], :out_of_range}]},
        {[spacing: %{m: 1.5}], [{[:spacing, :m], :out_of_range}]},
        {[typography: %{body: %{size: 0}}], [{[:typography, :body, :size], :out_of_range}]},
        {[typography: %{body: %{size: 12.5}}], [{[:typography, :body, :size], :out_of_range}]},
        {[typography: %{title: %{line_height: 0}}],
         [{[:typography, :title, :line_height], :out_of_range}]},
        {[typography: %{title: %{line_height: -1}}],
         [{[:typography, :title, :line_height], :out_of_range}]},
        {[typography: %{font_family: "Inter; color: red"}],
         [{[:typography, :font_family], :invalid_font}]},
        {[typography: %{monospace_family: ""}],
         [{[:typography, :monospace_family], :invalid_font}]},
        {[typography: %{font_family: String.duplicate("a", 201)}],
         [{[:typography, :font_family], :invalid_font}]},
        # An unclosed quote would swallow every later declaration of the
        # inline style the theme is written to.
        {[typography: %{font_family: "'Open Sans, serif"}],
         [{[:typography, :font_family], :invalid_font}]},
        {[typography: %{monospace_family: "Fira'Code"}],
         [{[:typography, :monospace_family], :invalid_font}]},
        {[brightness: :dim], [{[:brightness], :out_of_range}]},
        {[colors: 5], [{[:colors], :invalid_shape}]},
        {[colors: %{light: [1, 2]}], [{[:colors, :light], :invalid_shape}]},
        {:dark, [{[], :invalid_shape}]},
        {[1, 2], [{[], :invalid_shape}]}
      ]

      for {overrides, expected} <- table do
        assert {:error, errors} = Theme.new(overrides), inspect(overrides)
        assert reasons(errors) == expected, inspect(overrides)
      end
    end

    test "errors come in token order and contrast is checked only without other errors" do
      assert {:error, errors} =
               Theme.new(spacing: [xl: -1, xs: -1], colors: %{light: %{text: "#ffffff"}})

      assert reasons(errors) == [
               {[:spacing, :xs], :out_of_range},
               {[:spacing, :xl], :out_of_range}
             ]
    end

    test "nested groups may be keyword lists, and color case is normalized" do
      assert {:ok, theme} =
               Theme.new(colors: [light: [primary: "#00507A"]], typography: [body: [size: 18]])

      assert theme.colors.light.primary == "#00507a"
      assert theme.typography.body == %{size: 18, line_height: 1.5}
    end

    test "a font family may hold closed quotes" do
      assert {:ok, theme} = Theme.new(typography: %{font_family: "'Open Sans', sans-serif"})
      assert theme.typography.font_family == "'Open Sans', sans-serif"
    end

    test "never raises for any term, and no message holds the rejected value" do
      values = [
        nil,
        true,
        -7,
        0,
        1.0e300,
        "red",
        "#12",
        ~c"abc",
        :wat,
        {1, 2},
        %{},
        [],
        [1],
        self(),
        make_ref(),
        fn -> :ok end,
        %Widget{type: "Text"},
        "bad;value:here"
      ]

      shapes = fn value ->
        [
          value,
          [colors: value],
          [colors: %{light: value}],
          [colors: %{dark: %{text: value}}],
          [typography: value],
          [typography: %{body: value}],
          [typography: %{body: %{size: value, line_height: value}}],
          [typography: %{font_family: value}],
          [spacing: %{m: value}],
          [brightness: value],
          %{value => value}
        ]
      end

      for value <- values, overrides <- shapes.(value) do
        for result <- [Theme.new(overrides), Theme.merge(Theme.default(), overrides)] do
          case result do
            {:ok, %Theme{}} ->
              :ok

            {:error, [_ | _] = errors} ->
              for error <- errors, error.reason != :insufficient_contrast do
                assert is_list(error.field)
                assert is_binary(error.message)
                refute String.contains?(error.message, inspect(value)), error.message
              end
          end
        end
      end
    end

    test "merge/2 keeps every token it is not given" do
      {:ok, base} =
        Theme.new(
          colors: %{light: %{primary: "#00507a"}},
          spacing: %{m: 20},
          brightness: :dark
        )

      assert {:ok, merged} = Theme.merge(base, typography: %{title: %{size: 24}})

      assert merged.colors == base.colors
      assert merged.spacing == base.spacing
      assert merged.brightness == :dark
      assert merged.typography.title == %{size: 24, line_height: 1.3}

      assert Map.delete(merged.typography, :title) == Map.delete(base.typography, :title)
    end

    test "merge/2 rejects a broken base struct instead of raising" do
      assert {:error, [%{reason: :invalid_shape}]} =
               Theme.merge(%Theme{spacing: nil}, spacing: %{m: 1})

      assert {:error, [%{reason: :invalid_shape}]} = Theme.merge(:theme, [])
    end
  end

  describe "validate/1" do
    test "accepts built themes and rejects anything else" do
      {:ok, theme} = Theme.new(brightness: :light)
      assert Theme.validate(theme) == :ok

      assert {:error, [%{reason: :invalid_shape}]} = Theme.validate(:dark)
      assert {:error, [%{reason: :invalid_shape}]} = Theme.validate(%Theme{spacing: %{m: 4}})

      broken = put_in(Theme.default().colors.light.text, "#eeeeee")
      assert {:error, [%{reason: :insufficient_contrast} | _]} = Theme.validate(broken)
    end
  end

  describe "apply_widget/3 and at/3" do
    test ":inherit keeps the brightness, :light and :dark force it" do
      {:ok, dark} = Theme.new(brightness: :dark)

      assert {:ok, %Theme{brightness: :dark}} = Theme.apply_widget(dark, %{}, :inherit)
      assert {:ok, %Theme{brightness: :light}} = Theme.apply_widget(dark, %{}, :light)

      assert {:ok, %Theme{brightness: :dark}} =
               Theme.apply_widget(Theme.default(), [], :dark)

      assert {:ok, %Theme{brightness: :system}} =
               Theme.apply_widget(Theme.default(), [], :inherit)
    end

    test "brightness in overrides is an unknown token; a failing merge is a contrast error" do
      assert {:error,
              {:invalid_theme_override, [%{field: [:brightness], reason: :unknown_token}]}} =
               Theme.apply_widget(Theme.default(), %{brightness: :dark}, :inherit)

      {:ok, parent} = Theme.new(colors: %{light: %{background: "#dddddd"}})

      # #6b6b6b passes on the default white background (5.33:1) but fails on
      # the background the parent set (3.92:1).
      assert {:ok, _theme} =
               Theme.apply_widget(
                 Theme.default(),
                 %{colors: %{light: %{text: "#6b6b6b"}}},
                 :inherit
               )

      assert {:error, {:insufficient_contrast, [%{pair: {:text, :background}, ratio: 3.92}]}} =
               Theme.apply_widget(parent, %{colors: %{light: %{text: "#6b6b6b"}}}, :inherit)
    end

    test "at/3 merges every Theme widget on the path, two levels deep" do
      text = Widget.new("Text", [], ["Hi"])
      inner = Widget.new("Theme", [overrides: %{spacing: %{s: 6}}, brightness: :light], [text])

      outer =
        Widget.new("Theme", [overrides: %{spacing: %{m: 20}}, brightness: :dark], [
          Widget.new("Column", [], [inner])
        ])

      assert {:ok, at_text} = Theme.at(outer, Theme.default(), [0, 0, 0])
      assert at_text.spacing == %{xs: 4, s: 6, m: 20, l: 24, xl: 32}
      assert at_text.brightness == :light

      assert {:ok, %Theme{brightness: :dark, spacing: %{s: 8}}} =
               Theme.at(outer, Theme.default(), [0])

      assert Theme.at(outer, Theme.default(), [3]) == :error
      assert Theme.at(outer, Theme.default(), [0, 0, 0, 0, 1]) == :error
      assert Theme.at(outer, Theme.default(), [:x]) == :error
    end
  end

  test "no platform term in theme.ex or widgets/theme.ex" do
    for path <- ~w(lib/live_view_native/ui/theme.ex lib/live_view_native/ui/widgets/theme.ex) do
      source = File.read!(path)
      refute source =~ ~r/:web|:ios|:android|:desktop|:macos|:windows|:linux/, path
    end
  end

  test "the color tokens are the eight the stylesheet uses" do
    assert Map.keys(Theme.default().colors.light) |> Enum.sort() == Enum.sort(@tokens)
    assert Map.keys(Theme.default().colors.dark) |> Enum.sort() == Enum.sort(@tokens)
  end
end
