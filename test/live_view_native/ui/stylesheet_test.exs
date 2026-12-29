defmodule LiveViewNative.UI.StylesheetTest do
  # The stylesheet rules for screen switches (docs/adr/R-063.md). A separate
  # file, because the `rule/2` helper in html_renderer_test.exs matches
  # top-level rules only and cannot see a rule inside `@media`.
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.HTMLRenderer

  setup do
    %{css: File.read!(HTMLRenderer.stylesheet_path())}
  end

  # The body of the top-level rule for `selector`.
  defp rule(css, selector) do
    pattern = ~r/(?:^|\n)#{Regex.escape(selector)}\s*\{([^}]*)\}/

    case Regex.run(pattern, css, capture: :all_but_first) do
      [body] -> body
      nil -> flunk("no rule for #{selector}")
    end
  end

  # The body of the `@media <query>` block, with its nested rules.
  defp media(css, query) do
    pattern = ~r/@media\s*#{Regex.escape(query)}\s*\{((?:[^{}]*\{[^}]*\})*)\s*\}/

    case Regex.run(pattern, css, capture: :all_but_first) do
      [body] -> body
      nil -> flunk("no @media #{query} block")
    end
  end

  describe ".lvn-visually-hidden (1.3.1, 4.1.3)" do
    test "uses the clip pattern", %{css: css} do
      body = rule(css, ".lvn-visually-hidden")

      for declaration <- [
            ~r/position:\s*absolute;/,
            ~r/(^|[\s;])width:\s*1px;/,
            ~r/(^|[\s;])height:\s*1px;/,
            ~r/overflow:\s*hidden;/,
            ~r/(^|[\s;])clip:\s*rect\(0 0 0 0\);/,
            ~r/white-space:\s*nowrap;/
          ] do
        assert body =~ declaration, inspect(declaration)
      end
    end

    test "is neither display: none nor visibility: hidden, so screen readers read it",
         %{css: css} do
      body = rule(css, ".lvn-visually-hidden")
      refute body =~ ~r/display:\s*none/
      refute body =~ ~r/visibility:\s*hidden/
    end
  end

  describe ".lvn-screen:focus (2.4.7)" do
    test "removes the outline of the screen container only", %{css: css} do
      assert rule(css, ".lvn-screen:focus") =~ ~r/outline:\s*none;/
    end

    test ".lvn-button:focus-visible keeps its 2px outline", %{css: css} do
      body = rule(css, ".lvn-button:focus-visible")
      assert body =~ ~r/outline:\s*2px\s+solid\s+var\(--lvn-color-focus\);/
      assert body =~ ~r/outline-offset:\s*2px;/
    end
  end

  # Screen transitions (docs/adr/R-016.md)

  @transition_classes ~w(fade slide-left slide-right slide-up slide-down swap)

  defp strip_comments(css), do: Regex.replace(~r{/\*.*?\*/}s, css, "")

  # `%{name => body}` of every `@keyframes name { ... }` block.
  defp keyframes(css) do
    ~r/@keyframes\s+([\w-]+)\s*\{((?:[^{}]*\{[^}]*\})*)\s*\}/
    |> Regex.scan(strip_comments(css), capture: :all_but_first)
    |> Map.new(fn [name, body] -> {name, body} end)
  end

  # `[{stop, declarations}]` of one keyframes body, in order.
  defp stops(body) do
    ~r/([^{}]+)\{([^}]*)\}/
    |> Regex.scan(body, capture: :all_but_first)
    |> Enum.map(fn [stop, declarations] -> {String.trim(stop), declarations} end)
  end

  # `[{selectors, declarations}]` of every rule outside `@keyframes`,
  # including the rules nested in `@media` blocks. `selectors` is a list.
  defp all_rules(css) do
    css = strip_comments(css)
    css = Regex.replace(~r/@keyframes\s+[\w-]+\s*\{(?:[^{}]*\{[^}]*\})*\s*\}/, css, "")
    css = Regex.replace(~r/@media[^{]*\{/, css, "")

    ~r/([^{}]+)\{([^}]*)\}/
    |> Regex.scan(css, capture: :all_but_first)
    |> Enum.map(fn [selectors, declarations] ->
      {selectors |> String.split(",") |> Enum.map(&String.trim/1), declarations}
    end)
  end

  defp transition_rules(css) do
    Enum.filter(all_rules(css), fn {selectors, _} ->
      Enum.any?(selectors, &String.contains?(&1, "lvn-transition"))
    end)
  end

  describe "screen transitions (R-016)" do
    test "every rule naming an lvn-transition class starts with .lvn-app (2.3.3)",
         %{css: css} do
      rules = transition_rules(css)
      assert length(rules) == 1 + length(@transition_classes)

      for {selectors, _} <- rules, selector <- selectors do
        assert String.starts_with?(selector, ".lvn-app "), selector
      end
    end

    test "every transition class has its keyframes and the duration custom property",
         %{css: css} do
      frames = keyframes(css)

      assert rule(css, ".lvn-app .lvn-transition") =~
               ~r/animation-duration:\s*var\(--lvn-transition-duration,\s*400ms\);/

      for class <- @transition_classes do
        body = rule(css, ".lvn-app .lvn-transition--#{class}")
        assert body =~ ~r/animation-name:\s*lvn-transition-#{class};/, class
        assert body =~ ~r/animation-duration:\s*var\(--lvn-transition-duration,\s*400ms\);/
        assert Map.has_key?(frames, "lvn-transition-#{class}"), class
      end

      assert frames |> Map.keys() |> Enum.sort() ==
               Enum.sort(Enum.map(@transition_classes, &"lvn-transition-#{&1}"))
    end

    test "every transition keyframes block ends at opacity: 1 and transform: none (1.4.3, 1.4.11, 2.4.7)",
         %{css: css} do
      for {name, body} <- keyframes(css) do
        {last, declarations} = List.last(stops(body))
        assert last in ["to", "100%"], name
        assert declarations =~ ~r/(^|[\s;])opacity:\s*1;/, name
        assert declarations =~ ~r/transform:\s*none;/, name
      end
    end

    test "keyframes change only opacity and transform (1.4.10)", %{css: css} do
      for {name, body} <- keyframes(css), {_stop, declarations} <- stops(body) do
        properties =
          ~r/([\w-]+)\s*:/
          |> Regex.scan(declarations, capture: :all_but_first)
          |> List.flatten()

        assert properties != [], name

        assert Enum.all?(properties, &(&1 in ["opacity", "transform"])),
               "#{name}: #{inspect(properties)}"

        refute declarations =~
                 ~r/(^|[\s;])(width|height|left|top|right|bottom|margin[\w-]*)\s*:/,
               name
      end
    end

    test "the fade rises once to opacity 1 with no intermediate stop (2.3.1)", %{css: css} do
      stops = css |> keyframes() |> Map.fetch!("lvn-transition-fade") |> stops()
      assert Enum.map(stops, &elem(&1, 0)) == ["from", "to"]
      [{"from", from}, {"to", _to}] = stops
      [opacity] = Regex.run(~r/opacity:\s*([\d.]+);/, from, capture: :all_but_first)
      {opacity, ""} = Float.parse(opacity)
      assert opacity < 1
    end

    test "no transition rule sets a fill mode, pointer-events or visibility", %{css: css} do
      for {selectors, declarations} <- transition_rules(css) do
        refute declarations =~ ~r/animation-fill-mode\s*:/, inspect(selectors)
        refute declarations =~ ~r/(^|[\s;])animation\s*:/, inspect(selectors)
        refute declarations =~ ~r/animation-delay\s*:/, inspect(selectors)
        refute declarations =~ ~r/pointer-events\s*:/, inspect(selectors)
        refute declarations =~ ~r/visibility\s*:/, inspect(selectors)
      end
    end

    test "no rule sets overflow on .lvn-app or .lvn-screen, so focus outlines are not clipped (2.4.7)",
         %{css: css} do
      for {selectors, declarations} <- all_rules(css),
          Enum.any?(selectors, &Regex.match?(~r/\.lvn-(app|screen)(\s|:|$)/, &1 <> " ")) do
        refute declarations =~ ~r/overflow(-x|-y)?\s*:\s*(hidden|scroll|clip)/,
               inspect(selectors)
      end
    end

    test "the reduced-motion block still turns off animation under .lvn-app", %{css: css} do
      assert media(css, "(prefers-reduced-motion: reduce)") =~
               ~r/animation:\s*none\s*!important;/
    end
  end

  describe "@media (prefers-reduced-motion: reduce) (2.3.3)" do
    test "turns off animation and transition under .lvn-app", %{css: css} do
      body = media(css, "(prefers-reduced-motion: reduce)")

      assert [{selectors, declarations}] =
               Regex.scan(~r/([^{}]+)\{([^}]*)\}/, body, capture: :all_but_first)
               |> Enum.map(fn [s, d] -> {s, d} end)

      assert selectors |> String.split(",") |> Enum.map(&String.trim/1) ==
               [".lvn-app", ".lvn-app *", ".lvn-app *::before", ".lvn-app *::after"]

      assert declarations =~ ~r/animation:\s*none\s*!important;/
      assert declarations =~ ~r/transition:\s*none\s*!important;/
    end
  end
end
