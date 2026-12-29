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
