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

  describe "box layout (R-020)" do
    alias LiveViewNative.UI.Contrast

    @alignments ~w(top-start top-center top-end center-start center center-end bottom-start
                   bottom-center bottom-end)

    @box_classes ~w(lvn-container lvn-container--background lvn-container--surface
                    lvn-container--primary lvn-padding lvn-sized-box lvn-align lvn-spacer
                    lvn-expanded lvn-flexible--loose lvn-flexible--tight) ++
                   Enum.map(@alignments, &"lvn-align--#{&1}")

    # `[{selector, body}]` of every top-level rule whose selector names a box
    # layout class.
    defp box_rules(css) do
      ~r/(?:^|\n)([^{}\n@][^{}]*?)\s*\{([^{}]*)\}/
      |> Regex.scan(strip_comments(css), capture: :all_but_first)
      |> Enum.filter(fn [selector, _body] ->
        Enum.any?(@box_classes ++ ["lvn-flexible"], fn class ->
          selector =~ ~r/\.#{class}(?![\w-])/
        end)
      end)
      |> Enum.map(fn [selector, body] -> {String.trim(selector), body} end)
    end

    test "every box layout class has a rule", %{css: css} do
      for class <- @box_classes do
        assert css =~ ~r/(^|\n)\.#{class}\s*\{/, class
      end

      assert length(box_rules(css)) >= length(@box_classes) + 2
    end

    test "--lvn-color-surface is a 6-digit hex on its own line", %{css: css} do
      assert css =~ ~r/\n\s*--lvn-color-surface:\s*#[0-9a-fA-F]{6};\s*\n/
      assert Contrast.colors(css)["--lvn-color-surface"] == "#f3f3f3"
    end

    test "every color token's text has at least 4.5:1 against its background (1.4.3)",
         %{css: css} do
      c = Contrast.colors(css)
      assert Contrast.ratio(c["--lvn-color-text"], c["--lvn-color-background"]) >= 4.5
      assert Contrast.ratio(c["--lvn-color-text"], c["--lvn-color-surface"]) >= 4.5
      assert Contrast.ratio(c["--lvn-color-on-primary"], c["--lvn-color-primary"]) >= 4.5
    end

    test "borders and focus rings have at least 3:1 on every box color (1.4.11, 2.4.7)",
         %{css: css} do
      c = Contrast.colors(css)
      assert Contrast.ratio(c["--lvn-color-border"], c["--lvn-color-background"]) >= 3.0
      assert Contrast.ratio(c["--lvn-color-border"], c["--lvn-color-surface"]) >= 3.0
      assert Contrast.ratio(c["--lvn-color-focus"], c["--lvn-color-surface"]) >= 3.0
      # Inside a :primary box the focus ring is on-primary.
      assert Contrast.ratio(c["--lvn-color-on-primary"], c["--lvn-color-primary"]) >= 3.0
    end

    test "each color class sets the background and the text and focus colors inside",
         %{css: css} do
      root = rule(css, ":root")
      assert root =~ ~r/--lvn-base-text:\s*var\(--lvn-color-text\);/
      assert root =~ ~r/--lvn-base-focus:\s*var\(--lvn-color-focus\);/

      for {class, background} <- [background: "background", surface: "surface"] do
        body = rule(css, ".lvn-container--#{class}")
        assert body =~ ~r/background-color:\s*var\(--lvn-color-#{background}\);/
        assert body =~ ~r/(^|[\s;])color:\s*var\(--lvn-base-text\);/
        assert body =~ ~r/--lvn-color-text:\s*var\(--lvn-base-text\);/
        assert body =~ ~r/--lvn-color-focus:\s*var\(--lvn-base-focus\);/
      end

      body = rule(css, ".lvn-container--primary")
      assert body =~ ~r/background-color:\s*var\(--lvn-color-primary\);/
      assert body =~ ~r/(^|[\s;])color:\s*var\(--lvn-color-on-primary\);/
      assert body =~ ~r/--lvn-color-text:\s*var\(--lvn-color-on-primary\);/
      assert body =~ ~r/--lvn-color-focus:\s*var\(--lvn-color-on-primary\);/
    end

    test "a focused Button in a :primary box gets a root-focus band outside the ring (2.4.7)",
         %{css: css} do
      body = rule(css, ".lvn-container--primary .lvn-button:focus-visible")
      assert body =~ ~r/box-shadow:\s*0\s+0\s+0\s+0\.375rem\s+var\(--lvn-base-focus\);/
      refute body =~ ~r/(^|[\s;])outline/

      # The band (root focus color) is visible against the page background,
      # the white ring against the :primary fill.
      c = Contrast.colors(css)
      assert Contrast.ratio(c["--lvn-color-focus"], c["--lvn-color-background"]) >= 3.0
      assert Contrast.ratio(c["--lvn-color-on-primary"], c["--lvn-color-primary"]) >= 3.0

      # The pinned outline rule is unchanged.
      assert rule(css, ".lvn-button:focus-visible") =~
               ~r/outline:\s*2px solid var\(--lvn-color-focus\);/
    end

    test "the Container border uses the border token and a 0 default", %{css: css} do
      body = rule(css, ".lvn-container")
      assert body =~ ~r/border:\s*var\(--lvn-border,\s*0\)\s+solid\s+var\(--lvn-color-border\);/
      assert body =~ ~r/border-radius:\s*var\(--lvn-radius,\s*0\);/
    end

    test "padding and margin use logical properties with 0 fallbacks", %{css: css} do
      for selector <- [".lvn-container", ".lvn-padding"] do
        body = rule(css, selector)

        assert body =~
                 ~r/padding-inline:\s*var\(--lvn-padding-x,\s*var\(--lvn-padding,\s*0\)\);/

        assert body =~ ~r/padding-block:\s*var\(--lvn-padding-y,\s*var\(--lvn-padding,\s*0\)\);/
      end

      body = rule(css, ".lvn-container")
      assert body =~ ~r/margin-inline:\s*var\(--lvn-margin-x,\s*var\(--lvn-margin,\s*0\)\);/
      assert body =~ ~r/margin-block:\s*var\(--lvn-margin-y,\s*var\(--lvn-margin,\s*0\)\);/
    end

    test "boxes reflow at 320px: max-width 100% and border-box (1.4.10)", %{css: css} do
      for selector <- [".lvn-container", ".lvn-padding", ".lvn-sized-box"] do
        body = rule(css, selector)
        assert body =~ ~r/max-width:\s*100%;/, selector
        assert body =~ ~r/box-sizing:\s*border-box;/, selector
      end
    end

    test "height is a min-height, never a fixed or max height (1.4.4)", %{css: css} do
      for selector <- [".lvn-container", ".lvn-sized-box"] do
        body = rule(css, selector)
        assert body =~ ~r/min-height:\s*var\(--lvn-height,\s*auto\);/, selector
        assert body =~ ~r/(^|[\s;])width:\s*var\(--lvn-width,\s*auto\);/, selector
      end

      for {selector, body} <- box_rules(css) do
        refute body =~ ~r/(^|[\s;])height\s*:/, selector
        refute body =~ ~r/max-height\s*:/, selector
      end
    end

    test "no box rule reorders, clips, hides or uses px (1.3.2, 2.4.3, 2.4.7, 1.4.4)",
         %{css: css} do
      for {selector, body} <- box_rules(css) do
        refute body =~ ~r/(^|[\s;])order\s*:/, selector
        refute body =~ ~r/row-reverse|column-reverse/, selector
        refute body =~ ~r/(^|[\s;])outline(-[a-z]+)?\s*:/, selector
        refute body =~ ~r/overflow/, selector
        refute body =~ ~r/\d\s*px\b/, selector
        refute body =~ ~r/visibility\s*:/, selector
        refute body =~ ~r/display:\s*none/, selector
      end
    end

    test "each alignment class sets justify-content and align-items", %{css: css} do
      axis = %{"start" => "flex-start", "center" => "center", "end" => "flex-end"}
      cross = %{"top" => "flex-start", "center" => "center", "bottom" => "flex-end"}

      assert rule(css, ".lvn-align") =~ ~r/display:\s*flex;/

      for alignment <- @alignments do
        {vertical, horizontal} =
          case String.split(alignment, "-") do
            ["center"] -> {"center", "center"}
            [v, h] -> {v, h}
          end

        body = rule(css, ".lvn-align--#{alignment}")
        assert body =~ ~r/justify-content:\s*#{axis[horizontal]};/, alignment
        assert body =~ ~r/align-items:\s*#{cross[vertical]};/, alignment
      end
    end

    test "Spacer, Expanded and Flexible take their flex share", %{css: css} do
      spacer = rule(css, ".lvn-spacer")
      assert spacer =~ ~r/flex:\s*var\(--lvn-flex,\s*1\)\s+1\s+0;/
      assert spacer =~ ~r/min-width:\s*0;/
      assert spacer =~ ~r/min-height:\s*0;/

      for selector <- [".lvn-expanded", ".lvn-flexible--tight"] do
        body = rule(css, selector)
        assert body =~ ~r/flex:\s*var\(--lvn-flex,\s*1\)\s+1\s+0;/, selector
        assert body =~ ~r/display:\s*flex;/, selector
        assert rule(css, "#{selector} > *") =~ ~r/flex:\s*1\s+1\s+auto;/, selector
      end

      loose = rule(css, ".lvn-flexible--loose")
      assert loose =~ ~r/flex:\s*var\(--lvn-flex,\s*1\)\s+1\s+auto;/
      refute loose =~ ~r/display/
    end
  end
end
