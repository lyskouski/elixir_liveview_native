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

      # R-033 adds the one entry animation of the AnimatedSwitcher child.
      assert frames |> Map.keys() |> Enum.sort() ==
               Enum.sort(
                 Enum.map(@transition_classes, &"lvn-transition-#{&1}") ++
                   ["lvn-animated-switcher-fade"]
               )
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

      # R-033 adds the two implicit animation classes, which may be
      # rendered outside an App (docs/adr/R-033.md, D5).
      assert selectors |> String.split(",") |> Enum.map(&String.trim/1) ==
               [
                 ".lvn-app",
                 ".lvn-app *",
                 ".lvn-app *::before",
                 ".lvn-app *::after",
                 ".lvn-animated",
                 ".lvn-animated-switcher__child"
               ]

      assert declarations =~ ~r/animation:\s*none\s*!important;/
      assert declarations =~ ~r/transition:\s*none\s*!important;/
    end
  end

  describe "implicit animations (R-033)" do
    @curves %{
      "linear" => "linear",
      "ease" => "ease",
      "ease-in" => "ease-in",
      "ease-out" => "ease-out",
      "ease-in-out" => "ease-in-out"
    }

    # The CSS of the commented R-033 section, up to the R-032 section,
    # without comments.
    defp animation_block(css) do
      [_, rest] = String.split(css, "Implicit animations (R-033", parts: 2)
      [block, _] = String.split(rest, "Display widgets (R-032", parts: 2)
      [_comment_end, block] = String.split(block, "*/", parts: 2)
      strip_comments(block)
    end

    test ".lvn-animated sets the duration from the custom property, 300ms by default",
         %{css: css} do
      assert rule(css, ".lvn-animated") =~
               ~r/transition-duration:\s*var\(--lvn-animation-duration,\s*300ms\);/
    end

    test "each of the five curve classes sets the matching timing functions", %{css: css} do
      for {class, function} <- @curves do
        assert rule(css, ".lvn-animated--#{class}") =~
                 ~r/transition-timing-function:\s*#{function};/,
               class

        assert rule(css, ".lvn-animated-switcher__child.lvn-animated--#{class}") =~
                 ~r/animation-timing-function:\s*#{function};/,
               class
      end
    end

    test "AnimatedContainer transitions its size and color properties", %{css: css} do
      assert rule(css, ".lvn-container.lvn-animated") =~
               ~r/transition-property:\s*padding,\s*margin,\s*width,\s*min-height,\s*border-width,\s*border-radius,\s*background-color,\s*color;/
    end

    test "AnimatedOpacity reads --lvn-opacity and transitions only opacity", %{css: css} do
      body = rule(css, ".lvn-animated-opacity")
      assert body =~ ~r/(^|[\s;])opacity:\s*var\(--lvn-opacity,\s*1\);/
      assert body =~ ~r/transition-property:\s*opacity;/
    end

    test "the switcher child fades in once from opacity 0 to 1", %{css: css} do
      body = rule(css, ".lvn-animated-switcher__child")
      assert body =~ ~r/animation-name:\s*lvn-animated-switcher-fade;/
      assert body =~ ~r/animation-duration:\s*var\(--lvn-animation-duration,\s*300ms\);/

      stops = css |> keyframes() |> Map.fetch!("lvn-animated-switcher-fade") |> stops()
      assert [{"from", first}, {"to", last}] = stops
      assert first =~ ~r/opacity:\s*0;/
      assert last =~ ~r/opacity:\s*1;/
    end

    test "nothing in the section loops, waits, keeps a fill mode or hides content (2.2.2, 2.3.1)",
         %{css: css} do
      block = animation_block(css)

      for forbidden <- [
            ~r/animation-fill-mode/,
            ~r/animation-delay/,
            ~r/transition-delay/,
            ~r/infinite/,
            ~r/alternate/,
            ~r/(^|[\s;{])visibility\s*:/,
            ~r/pointer-events/,
            ~r/(^|[\s;{])overflow\s*:/,
            ~r/(^|[\s;{])animation\s*:/
          ] do
        refute block =~ forbidden, inspect(forbidden)
      end

      for [count] <- Regex.scan(~r/animation-iteration-count:\s*([^;]+);/, block) do
        assert String.trim(count) == "1"
      end
    end

    test "the section sets no color, size or focus ring of its own (1.4.3, 1.4.11, 2.4.7)",
         %{css: css} do
      block = animation_block(css)

      refute block =~ ~r/(^|[\s;{])(color|background-color|outline|box-shadow)\s*:/
      refute block =~ ~r/--lvn-color-/
      refute block =~ ~r/:focus/
      refute block =~ ~r/(^|[\s;{])(width|height|min-height|max-width|padding|margin)\s*:/
      refute block =~ ~r/\d+px/
    end

    test "AnimatedContainer shares .lvn-container: reflow and a minimum height (1.4.4, 1.4.10)",
         %{css: css} do
      body = rule(css, ".lvn-container")
      assert body =~ ~r/max-width:\s*100%;/
      assert body =~ ~r/min-height:\s*var\(--lvn-height,\s*auto\);/
      refute body =~ ~r/(^|[\s;])height\s*:/
    end

    test "AnimatedContainer shares the lvn-container--<color> text and focus tokens (1.4.3, 1.4.11)",
         %{css: css} do
      for color <- ~w(background surface primary) do
        body = rule(css, ".lvn-container--#{color}")
        assert body =~ ~r/(^|[\s;])color:/, color
        assert body =~ ~r/--lvn-color-focus:/, color
      end

      # No rule names lvn-animated together with a color class.
      refute css =~ ~r/\.lvn-animated[^{]*\.lvn-container--/
      refute css =~ ~r/\.lvn-container--[a-z]+\.lvn-animated/
    end

    test "the focus ring of a child is unchanged inside the widgets (2.4.7)", %{css: css} do
      body = rule(css, ".lvn-button:focus-visible")
      assert body =~ ~r/outline:\s*2px\s+solid\s+var\(--lvn-color-focus\);/

      for {selectors, _declarations} <- all_rules(css),
          selector <- selectors,
          selector =~ "lvn-animated" do
        refute selector =~ "focus", selector
        refute selector =~ "lvn-button", selector
      end
    end

    test "reduced motion covers both classes outside .lvn-app as well (2.3.3)", %{css: css} do
      body = media(css, "(prefers-reduced-motion: reduce)")

      [{selectors, declarations}] =
        Regex.scan(~r/([^{}]+)\{([^}]*)\}/, body, capture: :all_but_first)
        |> Enum.map(&List.to_tuple/1)

      selectors = selectors |> String.split(",") |> Enum.map(&String.trim/1)

      assert ".lvn-animated" in selectors
      assert ".lvn-animated-switcher__child" in selectors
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

  describe "stack layouts (R-021)" do
    @stack_alignments ~w(top-start top-center top-end center-start center center-end
                         bottom-start bottom-center bottom-end)

    @wrap_alignments %{
      "start" => "flex-start",
      "center" => "center",
      "end" => "flex-end",
      "space-between" => "space-between",
      "space-around" => "space-around",
      "space-evenly" => "space-evenly"
    }

    @wrap_cross %{"start" => "flex-start", "center" => "center", "end" => "flex-end"}

    @stack_classes ["lvn-stack", "lvn-positioned", "lvn-wrap", "lvn-wrap--horizontal"] ++
                     ["lvn-wrap--vertical"] ++
                     Enum.map(@stack_alignments, &"lvn-stack--#{&1}") ++
                     Enum.map(Map.keys(@wrap_alignments), &"lvn-wrap--align-#{&1}") ++
                     Enum.map(Map.keys(@wrap_cross), &"lvn-wrap--cross-#{&1}")

    # `[{selector, body}]` of every top-level rule whose selector names
    # `lvn-stack`, `lvn-positioned` or `lvn-wrap` (with or without a
    # modifier).
    defp stack_rules(css) do
      ~r/(?:^|\n)([^{}\n@][^{}]*?)\s*\{([^{}]*)\}/
      |> Regex.scan(strip_comments(css), capture: :all_but_first)
      |> Enum.filter(fn [selector, _body] ->
        selector =~ ~r/\.lvn-(stack|positioned|wrap)(?![\w])/
      end)
      |> Enum.map(fn [selector, body] -> {String.trim(selector), body} end)
    end

    test "every new class has a rule", %{css: css} do
      for class <- @stack_classes do
        assert css =~ ~r/(^|\n)\.#{class}\s*\{/, class
      end

      # Plus `.lvn-stack > *`, `.lvn-stack > :focus-within`, and the two
      # reset rules.
      assert length(stack_rules(css)) == length(@stack_classes) + 4
    end

    test "a Stack is a one-cell grid that never grows wider than its parent", %{css: css} do
      body = rule(css, ".lvn-stack")
      assert body =~ ~r/display:\s*grid;/
      assert body =~ ~r/position:\s*relative;/
      assert body =~ ~r/max-width:\s*100%;/

      assert rule(css, ".lvn-stack > *") =~ ~r/grid-area:\s*1\s*\/\s*1;/
    end

    test "each Stack alignment sets justify-items and align-items with logical values",
         %{css: css} do
      vertical = %{"top" => "start", "center" => "center", "bottom" => "end"}
      horizontal = %{"start" => "start", "center" => "center", "end" => "end"}

      for alignment <- @stack_alignments do
        {v, h} =
          case String.split(alignment, "-") do
            ["center"] -> {"center", "center"}
            [v, h] -> {v, h}
          end

        body = rule(css, ".lvn-stack--#{alignment}")
        assert body =~ ~r/justify-items:\s*#{horizontal[h]};/, alignment
        assert body =~ ~r/align-items:\s*#{vertical[v]};/, alignment
        refute body =~ ~r/left|right/, alignment
      end
    end

    test "the child that holds focus is raised above later siblings (2.4.7)", %{css: css} do
      assert rule(css, ".lvn-stack > :focus-within") =~ ~r/z-index:\s*1;/
    end

    test "Positioned is absolute with logical insets, min-height and reflow (1.4.4, 1.4.10)",
         %{css: css} do
      body = rule(css, ".lvn-positioned")
      assert body =~ ~r/position:\s*absolute;/
      assert body =~ ~r/inset-block-start:\s*var\(--lvn-top,\s*auto\);/
      assert body =~ ~r/inset-block-end:\s*var\(--lvn-bottom,\s*auto\);/
      assert body =~ ~r/inset-inline-start:\s*var\(--lvn-start,\s*auto\);/
      assert body =~ ~r/inset-inline-end:\s*var\(--lvn-end,\s*auto\);/
      assert body =~ ~r/(^|[\s;])width:\s*var\(--lvn-width,\s*auto\);/
      assert body =~ ~r/min-height:\s*var\(--lvn-height,\s*auto\);/
      assert body =~ ~r/max-width:\s*100%;/
      assert body =~ ~r/box-sizing:\s*border-box;/

      refute body =~ ~r/(^|[\s;])height\s*:/
      refute body =~ ~r/max-height\s*:/
      refute body =~ ~r/(^|[\s;])(top|bottom|left|right|inset)\s*:/
    end

    test "Positioned and Wrap reset their custom properties for the widgets inside",
         %{css: css} do
      body = rule(css, ".lvn-positioned > *")

      for name <- ~w(top bottom start end width height) do
        assert body =~ ~r/--lvn-#{name}:\s*initial;/, name
      end

      body = rule(css, ".lvn-wrap > *")
      assert body =~ ~r/--lvn-spacing:\s*initial;/
      assert body =~ ~r/--lvn-run-spacing:\s*initial;/
    end

    test "Positioned and Wrap ignore the custom properties of their ancestors", %{css: css} do
      # A Wrap in `Column(spacing: 16)` or a Positioned in `SizedBox(width: 100)`
      # would otherwise inherit the ancestor's value. The inline style on the
      # element itself still wins over these class rules.
      body = rule(css, ".lvn-positioned")

      for name <- ~w(top bottom start end width height) do
        assert body =~ ~r/--lvn-#{name}:\s*initial;/, name
      end

      body = rule(css, ".lvn-wrap")
      assert body =~ ~r/--lvn-spacing:\s*initial;/
      assert body =~ ~r/--lvn-run-spacing:\s*initial;/
    end

    test "Wrap wraps, packs runs at the start, and keeps spacing within a run (1.4.10)",
         %{css: css} do
      body = rule(css, ".lvn-wrap")
      assert body =~ ~r/display:\s*flex;/
      assert body =~ ~r/flex-wrap:\s*wrap;/
      assert body =~ ~r/align-content:\s*flex-start;/
      assert body =~ ~r/column-gap:\s*var\(--lvn-spacing,\s*0\);/
      assert body =~ ~r/row-gap:\s*var\(--lvn-run-spacing,\s*0\);/

      assert rule(css, ".lvn-wrap--horizontal") =~ ~r/flex-direction:\s*row;/

      vertical = rule(css, ".lvn-wrap--vertical")
      assert vertical =~ ~r/flex-direction:\s*column;/
      assert vertical =~ ~r/row-gap:\s*var\(--lvn-spacing,\s*0\);/
      assert vertical =~ ~r/column-gap:\s*var\(--lvn-run-spacing,\s*0\);/
    end

    test "Wrap alignment sets justify-content and cross alignment sets align-items",
         %{css: css} do
      for {name, value} <- @wrap_alignments do
        assert rule(css, ".lvn-wrap--align-#{name}") =~ ~r/justify-content:\s*#{value};/, name
      end

      for {name, value} <- @wrap_cross do
        assert rule(css, ".lvn-wrap--cross-#{name}") =~ ~r/align-items:\s*#{value};/, name
      end
    end

    test "no rule reorders, clips, hides, colors or uses px (1.3.2, 2.4.3, 2.4.7, 1.4.1, 1.4.3)",
         %{css: css} do
      rules = stack_rules(css)
      assert rules != []

      for {selector, body} <- rules do
        refute body =~ ~r/(^|[\s;])order\s*:/, selector
        refute body =~ ~r/row-reverse|column-reverse|wrap-reverse/, selector
        refute body =~ ~r/(^|[\s;])outline(-[a-z]+)?\s*:/, selector
        refute body =~ ~r/overflow/, selector
        refute body =~ ~r/visibility\s*:/, selector
        refute body =~ ~r/display:\s*none/, selector
        refute body =~ ~r/\d\s*px\b/, selector
        refute body =~ ~r/(^|[\s;])color\s*:/, selector
        refute body =~ ~r/background/, selector
        refute body =~ ~r/border-color/, selector
        refute body =~ ~r/max-height\s*:/, selector
        refute body =~ ~r/(^|[\s;])height\s*:/, selector

        if selector != ".lvn-stack > :focus-within" do
          refute body =~ ~r/z-index/, selector
        end
      end
    end
  end

  describe "scrolling lists (R-022)" do
    alias LiveViewNative.UI.Contrast

    @list_classes ~w(lvn-scroll-view lvn-scroll-view--vertical lvn-scroll-view--horizontal
                     lvn-list-view lvn-list-view--scroll lvn-list-view__select)

    # `[{selector, body}]` of every top-level rule whose selector names
    # `lvn-scroll-view` or `lvn-list-view` (with or without a modifier).
    defp list_rules(css) do
      ~r/(?:^|\n)([^{}\n@][^{}]*?)\s*\{([^{}]*)\}/
      |> Regex.scan(strip_comments(css), capture: :all_but_first)
      |> Enum.filter(fn [selector, _body] -> selector =~ ~r/\.lvn-(scroll|list)-view/ end)
      |> Enum.map(fn [selector, body] -> {String.trim(selector), body} end)
    end

    # `[{property, value}]` of a rule body.
    defp declarations(body) do
      ~r/([\w-]+)\s*:\s*([^;]+);/
      |> Regex.scan(body, capture: :all_but_first)
      |> Enum.map(fn [property, value] -> {property, String.trim(value)} end)
    end

    test "every new class has a rule, in a commented block", %{css: css} do
      for class <- @list_classes do
        assert css =~ ~r/(^|\n)\.#{class}\s*\{/, class
      end

      assert css =~ ~r/Scrolling lists \(R-022/

      # Plus the two :focus-visible rules, `.lvn-scroll-view--horizontal > *`
      # and the two reset rules.
      assert length(list_rules(css)) == length(@list_classes) + 5
    end

    test "ScrollView scrolls on the axis of its direction, bounded by --lvn-height",
         %{css: css} do
      body = rule(css, ".lvn-scroll-view")
      assert body =~ ~r/max-block-size:\s*var\(--lvn-height,\s*none\);/
      assert body =~ ~r/max-width:\s*100%;/
      assert body =~ ~r/display:\s*flex;/

      vertical = rule(css, ".lvn-scroll-view--vertical")
      assert vertical =~ ~r/flex-direction:\s*column;/
      assert vertical =~ ~r/overflow-y:\s*auto;/
      refute vertical =~ ~r/overflow-x/

      horizontal = rule(css, ".lvn-scroll-view--horizontal")
      assert horizontal =~ ~r/flex-direction:\s*row;/
      assert horizontal =~ ~r/flex-wrap:\s*nowrap;/
      assert horizontal =~ ~r/overflow-x:\s*auto;/
      assert rule(css, ".lvn-scroll-view--horizontal > *") =~ ~r/flex-shrink:\s*0;/
    end

    test "ListView has no bullets, padding or margin, a gap and scrolls only with a height",
         %{css: css} do
      body = rule(css, ".lvn-list-view")
      assert body =~ ~r/list-style:\s*none;/
      assert body =~ ~r/(^|[\s;])margin:\s*0;/
      assert body =~ ~r/(^|[\s;])padding:\s*0;/
      assert body =~ ~r/gap:\s*var\(--lvn-spacing,\s*0\);/
      assert body =~ ~r/max-width:\s*100%;/
      refute body =~ ~r/overflow/

      scroll = rule(css, ".lvn-list-view--scroll")
      assert scroll =~ ~r/max-block-size:\s*var\(--lvn-height,\s*none\);/
      assert scroll =~ ~r/overflow-y:\s*auto;/
    end

    test "the select button fills the item, aligns to the start and inherits font and color",
         %{css: css} do
      body = rule(css, ".lvn-list-view__select")
      assert body =~ ~r/inline-size:\s*100%;/
      assert body =~ ~r/text-align:\s*start;/
      assert body =~ ~r/font:\s*inherit;/
      assert body =~ ~r/(^|[\s;])color:\s*inherit;/
      assert body =~ ~r/background:\s*transparent;/
    end

    test "both focus rings are a 2px outline in --lvn-color-focus (2.4.7)", %{css: css} do
      for selector <- [".lvn-scroll-view:focus-visible", ".lvn-list-view__select:focus-visible"] do
        assert rule(css, selector) =~ ~r/outline:\s*2px\s+solid\s+var\(--lvn-color-focus\);/,
               selector
      end

      # The select ring is drawn inside the button, and scroll areas have
      # padding, so overflow never clips a ring.
      assert rule(css, ".lvn-list-view__select:focus-visible") =~ ~r/outline-offset:\s*-2px;/
      assert rule(css, ".lvn-scroll-view") =~ ~r/padding:\s*0\.25rem;/
      assert rule(css, ".lvn-list-view--scroll") =~ ~r/padding:\s*0\.25rem;/
    end

    test "the focus ring keeps at least 3:1 on every box color (1.4.11)", %{css: css} do
      c = Contrast.colors(css)
      assert Contrast.ratio(c["--lvn-color-focus"], c["--lvn-color-background"]) >= 3.0
      assert Contrast.ratio(c["--lvn-color-focus"], c["--lvn-color-surface"]) >= 3.0
    end

    test "both widgets ignore an ancestor's custom properties and reset them for children",
         %{css: css} do
      assert rule(css, ".lvn-scroll-view") =~ ~r/--lvn-height:\s*initial;/
      assert rule(css, ".lvn-list-view") =~ ~r/--lvn-height:\s*initial;/
      assert rule(css, ".lvn-list-view") =~ ~r/--lvn-spacing:\s*initial;/

      for selector <- [".lvn-scroll-view > *", ".lvn-list-view > *"] do
        body = rule(css, selector)
        assert body =~ ~r/--lvn-height:\s*initial;/, selector
        assert body =~ ~r/--lvn-spacing:\s*initial;/, selector
      end
    end

    test "no rule hides, clips, reorders or colors, and px only in outlines (1.4.3, 1.4.4, 2.4.7)",
         %{css: css} do
      rules = list_rules(css)
      assert rules != []

      for {selector, body} <- rules do
        refute body =~ ~r/outline:\s*(none|0)\b/, selector
        refute body =~ ~r/overflow(-[xy])?:\s*hidden/, selector
        refute body =~ ~r/visibility\s*:/, selector
        refute body =~ ~r/display:\s*none/, selector
        refute body =~ ~r/(^|[\s;])order\s*:/, selector
        refute body =~ ~r/z-index/, selector
        refute body =~ ~r/row-reverse|column-reverse|wrap-reverse/, selector
        refute body =~ ~r/border-color/, selector
        refute body =~ ~r/max-height\s*:/, selector
        refute body =~ ~r/(^|[\s;])height\s*:/, selector

        for {property, value} <- declarations(body) do
          if property == "color", do: assert(value == "inherit", selector)
          if property == "background", do: assert(value == "transparent", selector)
          refute property =~ ~r/^background-/, selector

          unless property in ["outline", "outline-offset"] do
            refute value =~ ~r/\d\s*px\b/, "#{selector} #{property}"
          end
        end
      end
    end
  end

  describe "grids (R-023)" do
    @grid_classes ~w(lvn-grid-view lvn-grid-view--columns lvn-grid-view--extent
                     lvn-grid-view__item)

    @grid_props ~w(--lvn-columns --lvn-max-extent --lvn-spacing --lvn-run-spacing)

    # `[{selector, body}]` of every top-level rule whose selector names
    # `lvn-grid-view` (with or without a modifier or element).
    defp grid_rules(css) do
      ~r/(?:^|\n)([^{}\n@][^{}]*?)\s*\{([^{}]*)\}/
      |> Regex.scan(strip_comments(css), capture: :all_but_first)
      |> Enum.filter(fn [selector, _body] -> selector =~ ~r/\.lvn-grid-view/ end)
      |> Enum.map(fn [selector, body] -> {String.trim(selector), body} end)
    end

    defp grid_declarations(body) do
      ~r/([\w-]+)\s*:\s*([^;]+);/
      |> Regex.scan(body, capture: :all_but_first)
      |> Enum.map(fn [property, value] -> {property, String.trim(value)} end)
    end

    test "every new class has its own rule, plus the reset rule, in a commented block",
         %{css: css} do
      for class <- @grid_classes do
        assert css =~ ~r/(^|\n)\.#{class}\s*\{/, class
      end

      assert css =~ ~r/Grids \(R-023/
      selectors = css |> grid_rules() |> Enum.map(&elem(&1, 0))
      assert selectors == Enum.map(@grid_classes, &".#{&1}") ++ [".lvn-grid-view > *"]
    end

    test ".lvn-grid-view is a bare grid list with gaps from the custom properties",
         %{css: css} do
      assert grid_declarations(rule(css, ".lvn-grid-view")) == [
               {"--lvn-columns", "initial"},
               {"--lvn-max-extent", "initial"},
               {"--lvn-spacing", "initial"},
               {"--lvn-run-spacing", "initial"},
               {"list-style", "none"},
               {"margin", "0"},
               {"padding", "0"},
               {"display", "grid"},
               {"column-gap", "var(--lvn-spacing, 0)"},
               {"row-gap", "var(--lvn-run-spacing, 0)"},
               {"max-width", "100%"},
               {"min-width", "0"}
             ]
    end

    test "the columns layout repeats --lvn-columns shrinkable columns (1.4.10)", %{css: css} do
      assert grid_declarations(rule(css, ".lvn-grid-view--columns")) == [
               {"grid-template-columns", "repeat(var(--lvn-columns), minmax(0, 1fr))"}
             ]
    end

    test "the extent layout auto-fills and falls back to one full-width column (1.4.10)",
         %{css: css} do
      assert [{"grid-template-columns", value}] =
               grid_declarations(rule(css, ".lvn-grid-view--extent"))

      assert value ==
               "repeat(auto-fill, minmax(min(100%, max(0rem, calc((var(--lvn-max-extent) - " <>
                 "var(--lvn-spacing, 0rem)) / 2))), 1fr))"

      assert value =~ "auto-fill"
      assert value =~ "min(100%"
      refute value =~ "auto-fit"
    end

    test "items shrink and wrap long words instead of widening the page (1.4.10)",
         %{css: css} do
      assert grid_declarations(rule(css, ".lvn-grid-view__item")) == [
               {"min-width", "0"},
               {"overflow-wrap", "anywhere"}
             ]
    end

    test "the grid resets its custom properties for its children", %{css: css} do
      assert grid_declarations(rule(css, ".lvn-grid-view > *")) ==
               Enum.map(@grid_props, &{&1, "initial"})
    end

    test "no rule reorders, hides, clips, raises, colors or uses px (1.3.2, 1.4.3, 2.4.7)",
         %{css: css} do
      rules = grid_rules(css)
      assert length(rules) == 5

      for {selector, body} <- rules do
        refute body =~ ~r/(^|[\s;])order\s*:/, selector
        refute body =~ ~r/grid-auto-flow/, selector
        refute body =~ ~r/dense/, selector
        refute body =~ ~r/direction\s*:/, selector
        refute body =~ ~r/overflow(-[xy])?\s*:/, selector
        refute body =~ ~r/visibility\s*:/, selector
        refute body =~ ~r/display:\s*none/, selector
        refute body =~ ~r/outline/, selector
        refute body =~ ~r/z-index/, selector
        refute body =~ ~r/(^|[\s;])color\s*:/, selector
        refute body =~ ~r/background/, selector
        refute body =~ ~r/border-color/, selector
        refute body =~ ~r/(^|[\s;-])height\s*:/, selector
        refute body =~ ~r/aspect-ratio/, selector
        refute body =~ ~r/\d\s*px\b/, selector
      end
    end
  end

  describe "adaptive and safe areas (R-093)" do
    @edges ~w(top right bottom left)

    # `[{selector, body}]` of every rule, nested or not, whose selector names
    # `lvn-adaptive` or `lvn-safe-area` (with or without a modifier).
    defp adaptive_rules(css) do
      for {selectors, body} <- all_rules(css),
          selector <- selectors,
          selector =~ ~r/lvn-adaptive|lvn-safe-area/,
          do: {selector, body}
    end

    test "every class has its own top-level rule, in a commented block", %{css: css} do
      assert css =~ ~r/Adaptive layouts and safe areas \(R-093/

      for class <-
            ~w(lvn-adaptive lvn-adaptive-layout lvn-safe-area) ++
              Enum.map(@edges, &"lvn-safe-area--no-#{&1}") do
        assert css =~ ~r/(^|\n)\.#{class}\s*\{/, class
      end

      # The seven class rules and the four nesting rules.
      assert length(adaptive_rules(css)) == 11
    end

    test ".lvn-safe-area pads each physical edge by max(env(inset), minimum) (1.4.4, 1.4.10)",
         %{css: css} do
      body = rule(css, ".lvn-safe-area")

      for edge <- @edges do
        assert body =~
                 ~r/padding-#{edge}:\s*max\(var\(--lvn-safe-inset-#{edge},\s*env\(safe-area-inset-#{edge},\s*0px\)\),\s*var\(--lvn-safe-minimum,\s*0px\)\);/,
               edge
      end

      assert body =~ ~r/--lvn-safe-minimum:\s*initial;/
      assert body =~ ~r/max-width:\s*100%;/
      assert body =~ ~r/box-sizing:\s*border-box;/
      refute body =~ ~r/padding-(inline|block)/
    end

    test "each .lvn-safe-area--no-<edge> sets that padding to 0", %{css: css} do
      for edge <- @edges do
        assert rule(css, ".lvn-safe-area--no-#{edge}") =~ ~r/^\s*padding-#{edge}:\s*0;\s*$/, edge
      end
    end

    test "an enabled edge sets --lvn-safe-inset-<edge> to 0px below it, so nesting pads once",
         %{css: css} do
      for edge <- @edges do
        body = rule(css, ".lvn-safe-area:not(.lvn-safe-area--no-#{edge}) > *")
        assert body =~ ~r/^\s*--lvn-safe-inset-#{edge}:\s*0px;\s*$/, edge
      end
    end

    test "the adaptive wrappers only keep their width inside the parent (1.4.10)", %{css: css} do
      for selector <- [".lvn-adaptive", ".lvn-adaptive-layout"] do
        body = rule(css, selector)
        assert body =~ ~r/min-width:\s*0;/, selector
        assert body =~ ~r/max-width:\s*100%;/, selector
      end
    end

    test "no rule colors, clips, hides, reorders or outlines (1.4.1, 1.4.3, 1.4.11, 2.4.3, 2.4.7)",
         %{css: css} do
      rules = adaptive_rules(css)
      assert rules != []

      for {selector, body} <- rules do
        refute body =~ ~r/(^|[\s;])color\s*:/, selector
        refute body =~ ~r/background/, selector
        refute body =~ ~r/border-color/, selector
        refute body =~ ~r/overflow/, selector
        refute body =~ ~r/visibility\s*:/, selector
        refute body =~ ~r/(^|[\s;])display\s*:/, selector
        refute body =~ ~r/display:\s*none/, selector
        refute body =~ ~r/(^|[\s;])order\s*:/, selector
        refute body =~ ~r/outline/, selector
        refute body =~ ~r/z-index/, selector
      end
    end

    test "the only px in these rules is 0px (1.4.4)", %{css: css} do
      for {selector, body} <- adaptive_rules(css) do
        for [value] <- Regex.scan(~r/([\d.]+)\s*px\b/, body, capture: :all_but_first) do
          assert value == "0", selector
        end
      end
    end
  end

  describe "text and media (R-024)" do
    alias LiveViewNative.UI.Contrast

    @styles ~w(display headline title body label caption)
    @style_classes ~w(display headline title label caption)
    @media_classes ~w(lvn-rich-text lvn-text--display lvn-text--headline lvn-text--title
                      lvn-text--label lvn-text--caption lvn-text--medium lvn-text--bold
                      lvn-text--italic lvn-text--align-start lvn-text--align-center
                      lvn-text--align-end lvn-text--align-justify lvn-span--monospace
                      lvn-image lvn-image--contain lvn-image--cover lvn-image--fill
                      lvn-image--none lvn-image--scale-down lvn-icon)

    # `[{selector, body}]` of every top-level rule whose selector names a
    # text or media class.
    defp media_rules(css) do
      ~r/(?:^|\n)([^{}\n@][^{}]*?)\s*\{([^{}]*)\}/
      |> Regex.scan(strip_comments(css), capture: :all_but_first)
      |> Enum.filter(fn [selector, _body] ->
        # `lvn-text-field*` is an input (R-026), tested in "inputs (R-026)".
        selector =~ ~r/\.lvn-(text|rich-text|span|image|icon)\b/ and
          not (selector =~ ~r/\.lvn-text-field/)
      end)
      |> Enum.map(fn [selector, body] -> {String.trim(selector), body} end)
    end

    defp text_rule?(selector), do: selector =~ ~r/\.lvn-(text|rich-text|span)\b/

    test "the type scale is on :root, sizes in rem and line heights unitless", %{css: css} do
      root = rule(css, ":root")

      for style <- @styles do
        assert root =~ ~r/--lvn-text-#{style}-size:\s*[\d.]+rem;/, style
        assert root =~ ~r/--lvn-text-#{style}-line-height:\s*[\d.]+;/, style
      end
    end

    test "every new class has its own rule, in a commented block", %{css: css} do
      for class <- @media_classes do
        assert css =~ ~r/(^|\n)\.#{class}\s*\{/, class
      end

      assert css =~ ~r/Text and media \(R-024/
    end

    test ".lvn-text and .lvn-rich-text use the body scale and wrap long words (1.4.10)",
         %{css: css} do
      for selector <- [".lvn-text", ".lvn-rich-text"] do
        decls = declarations(rule(css, selector))
        assert {"color", "var(--lvn-color-text)"} in decls, selector
        assert {"font-size", "var(--lvn-text-body-size)"} in decls, selector
        assert {"line-height", "var(--lvn-text-body-line-height)"} in decls, selector
        assert {"overflow-wrap", "anywhere"} in decls, selector
      end

      assert {"margin", "0"} in declarations(rule(css, ".lvn-rich-text"))
    end

    test "each style class sets the size and line height from the scale", %{css: css} do
      for style <- @style_classes do
        assert declarations(rule(css, ".lvn-text--#{style}")) == [
                 {"font-size", "var(--lvn-text-#{style}-size)"},
                 {"line-height", "var(--lvn-text-#{style}-line-height)"}
               ]
      end
    end

    test "weight, italic, align and monospace rules", %{css: css} do
      assert declarations(rule(css, ".lvn-text--medium")) == [{"font-weight", "500"}]
      assert declarations(rule(css, ".lvn-text--bold")) == [{"font-weight", "700"}]
      assert declarations(rule(css, ".lvn-text--italic")) == [{"font-style", "italic"}]

      for align <- ~w(start center end justify) do
        assert declarations(rule(css, ".lvn-text--align-#{align}")) == [
                 {"display", "block"},
                 {"text-align", align}
               ]
      end

      assert declarations(rule(css, ".lvn-span--monospace")) ==
               [{"font-family", "ui-monospace, monospace"}]
    end

    test ".lvn-image reflows and keeps its aspect ratio (1.4.10)", %{css: css} do
      decls = declarations(rule(css, ".lvn-image"))

      assert {"--lvn-width", "initial"} in decls
      assert {"--lvn-height", "initial"} in decls
      assert {"max-width", "100%"} in decls
      assert {"width", "var(--lvn-width, auto)"} in decls
      assert {"height", "var(--lvn-height, auto)"} in decls

      for fit <- ~w(contain cover fill none scale-down) do
        assert declarations(rule(css, ".lvn-image--#{fit}")) == [{"object-fit", fit}]
      end
    end

    test ".lvn-icon draws with currentColor in rem (1.4.4, 1.4.11)", %{css: css} do
      decls = declarations(rule(css, ".lvn-icon"))

      assert {"stroke", "currentColor"} in decls
      assert {"fill", "none"} in decls
      assert {"width", "var(--lvn-icon-size, 1.5rem)"} in decls
      assert {"height", "var(--lvn-icon-size, 1.5rem)"} in decls
      assert {"--lvn-icon-size", "initial"} in decls
    end

    test "text contrast is at least 4.5:1 on the background and surface (1.4.3)", %{css: css} do
      colors = Contrast.colors(css)
      text = colors["--lvn-color-text"]

      for background <- ["--lvn-color-background", "--lvn-color-surface"] do
        assert Contrast.ratio(text, colors[background]) >= 4.5, background
      end
    end

    test "icon contrast is at least 3:1 (1.4.11)", %{css: css} do
      colors = Contrast.colors(css)

      for {fg, bg} <- [
            {"--lvn-color-text", "--lvn-color-background"},
            {"--lvn-color-text", "--lvn-color-surface"},
            {"--lvn-color-on-primary", "--lvn-color-primary"}
          ] do
        assert Contrast.ratio(colors[fg], colors[bg]) >= 3.0, "#{fg} on #{bg}"
      end
    end

    test "colors come only from --lvn-color-text or inherit, with no opacity (1.4.1, 1.4.3)",
         %{css: css} do
      rules = media_rules(css)
      assert length(rules) >= length(@media_classes)

      for {selector, body} <- rules do
        for {"color", value} <- declarations(body) do
          assert value in ["var(--lvn-color-text)", "inherit"], selector
        end

        refute body =~ ~r/opacity/, selector
      end
    end

    test "no px, nowrap, overflow, z-index or order in these rules (1.4.4, 1.4.10)",
         %{css: css} do
      for {selector, body} <- media_rules(css) do
        refute body =~ ~r/\d\s*px\b/, selector
        refute body =~ ~r/white-space:\s*nowrap/, selector
        refute body =~ ~r/overflow\s*:/, selector
        refute body =~ ~r/z-index/, selector
        refute body =~ ~r/(^|[\s;])order\s*:/, selector
        refute body =~ ~r/outline/, selector
      end
    end

    test "no text rule sets a fixed height, a max-height or a unit on line-height (1.4.12)",
         %{css: css} do
      for {selector, body} <- media_rules(css), text_rule?(selector) do
        refute body =~ ~r/(^|[\s;])height\s*:/, selector
        refute body =~ ~r/max-height/, selector
        refute body =~ ~r/(^|[\s;])width\s*:/, selector

        for {"line-height", value} <- declarations(body) do
          assert value =~ ~r/^var\(--lvn-text-[a-z]+-line-height\)$/, selector
        end
      end
    end
  end

  describe "more buttons (R-025)" do
    alias LiveViewNative.UI.{Contrast, Widget}

    @kinds ~w(elevated text outlined icon fab fab-extended)
    @new_rules ~w(.lvn-button--elevated .lvn-button--text .lvn-button--icon .lvn-button--fab
                  .lvn-button--fab-extended .lvn-button--text:disabled
                  .lvn-button--icon:disabled .lvn-button--elevated:disabled
                  .lvn-button--fab:disabled)
    @quiet "var(--lvn-button-quiet, var(--lvn-color-primary))"

    defp button_widgets do
      [
        Widget.new("ElevatedButton", label: "A"),
        Widget.new("TextButton", label: "A"),
        Widget.new("OutlinedButton", label: "A"),
        Widget.new("IconButton", icon: "add", label: "A"),
        Widget.new("FloatingActionButton", icon: "add", label: "A"),
        Widget.new("FloatingActionButton", icon: "add", label: "A", extended: true)
      ]
    end

    test "every kind has its own top-level rule", %{css: css} do
      for kind <- @kinds do
        assert rule(css, ".lvn-button--#{kind}") != nil, kind
      end

      for selector <- @new_rules do
        assert rule(css, selector) != nil, selector
      end
    end

    test "every kind carries lvn-button, so the shared focus and disabled rules apply (2.4.7, 1.4.1)",
         %{css: css} do
      for widget <- button_widgets() do
        assert {:ok, html} = HTMLRenderer.render_to_string(widget)
        assert [class] = html |> Floki.parse_fragment!() |> Floki.attribute("button", "class")
        assert "lvn-button" in String.split(class), widget.type
      end

      focus = declarations(rule(css, ".lvn-button:focus-visible"))
      assert {"outline", "2px solid var(--lvn-color-focus)"} in focus
      assert {"outline-offset", "2px"} in focus

      assert {"border-style", "dashed"} in declarations(rule(css, ".lvn-button:disabled"))

      # Inside a :primary box the ring is on-primary with the root focus band.
      assert rule(css, ".lvn-container--primary .lvn-button:focus-visible") =~
               "var(--lvn-base-focus)"

      assert {"--lvn-color-focus", "var(--lvn-color-on-primary)"} in declarations(
               rule(css, ".lvn-container--primary")
             )
    end

    test "the new rules come before the shared :focus-visible and :disabled rules", %{css: css} do
      {shared_focus, _} = :binary.match(css, "\n.lvn-button:focus-visible")
      {shared_disabled, _} = :binary.match(css, "\n.lvn-button:disabled")

      for kind <- @kinds do
        {at, _} = :binary.match(css, "\n.lvn-button--#{kind} {")
        assert at < shared_focus, kind
        assert at < shared_disabled, kind
      end
    end

    test "colors of each kind", %{css: css} do
      for selector <- [".lvn-button--elevated", ".lvn-button--fab"] do
        decls = declarations(rule(css, selector))
        assert {"color", "var(--lvn-color-on-primary)"} in decls, selector
        assert {"background-color", "var(--lvn-color-primary)"} in decls, selector
        assert {"border-color", "var(--lvn-color-primary)"} in decls, selector
        assert Enum.any?(decls, &match?({"box-shadow", _}, &1)), selector
      end

      for selector <- [".lvn-button--text", ".lvn-button--icon"] do
        decls = declarations(rule(css, selector))
        assert {"color", @quiet} in decls, selector
        assert {"background-color", "transparent"} in decls, selector
        assert {"border-color", "transparent"} in decls, selector
      end

      outlined = declarations(rule(css, ".lvn-button--outlined"))
      assert {"color", "var(--lvn-color-primary)"} in outlined
      assert {"border-color", "var(--lvn-color-border)"} in outlined
    end

    test "text and icon buttons follow the color container through --lvn-button-quiet (1.4.3)",
         %{css: css} do
      assert {"--lvn-button-quiet", "var(--lvn-color-on-primary)"} in declarations(
               rule(css, ".lvn-container--primary")
             )

      for selector <- [".lvn-container--background", ".lvn-container--surface"] do
        assert {"--lvn-button-quiet", "initial"} in declarations(rule(css, selector)), selector
      end

      # Internal: not a --lvn-color-* token, so the contrast helper ignores it.
      refute Map.has_key?(Contrast.colors(css), "--lvn-button-quiet")
    end

    test "disabled text and icon buttons get a visible dashed border, not color alone (1.4.1)",
         %{css: css} do
      # `--lvn-color-border` on the page; on-primary inside a :primary box,
      # where `--lvn-button-quiet` is set, so the dashes stay visible there.
      dashes = {"border-color", "var(--lvn-button-quiet, var(--lvn-color-border))"}

      for selector <- [".lvn-button--text:disabled", ".lvn-button--icon:disabled"] do
        assert dashes in declarations(rule(css, selector)), selector
      end

      # Disabled filled kinds drop the fill and the shadow, so the dashes show.
      for selector <- [".lvn-button--elevated:disabled", ".lvn-button--fab:disabled"] do
        decls = declarations(rule(css, selector))
        assert {"background-color", "var(--lvn-color-background)"} in decls, selector
        assert {"border-color", "var(--lvn-color-border)"} in decls, selector
        assert {"box-shadow", "none"} in decls, selector
        # The root text color, never the on-primary text of a :primary box.
        assert {"color", "var(--lvn-base-text)"} in decls, selector
      end

      c = Contrast.colors(css)
      assert Contrast.ratio(c["--lvn-color-border"], c["--lvn-color-background"]) >= 3.0
      assert Contrast.ratio(c["--lvn-color-border"], c["--lvn-color-surface"]) >= 3.0
      assert Contrast.ratio(c["--lvn-color-on-primary"], c["--lvn-color-primary"]) >= 3.0
      assert Contrast.ratio(c["--lvn-color-text"], c["--lvn-color-background"]) >= 4.5
    end

    test "label text has at least 4.5:1 against its background (1.4.3)", %{css: css} do
      c = Contrast.colors(css)

      for {fg, bg, kinds} <- [
            {"--lvn-color-on-primary", "--lvn-color-primary", "elevated, fab, quiet in :primary"},
            {"--lvn-color-primary", "--lvn-color-background", "text, outlined, icon"},
            {"--lvn-color-primary", "--lvn-color-surface", "text, outlined, icon on surface"}
          ] do
        assert Contrast.ratio(c[fg], c[bg]) >= 4.5, "#{fg} on #{bg} (#{kinds})"
      end
    end

    test "boundaries, glyphs and the focus ring have at least 3:1 (1.4.11)", %{css: css} do
      c = Contrast.colors(css)

      for {fg, bg, what} <- [
            {"--lvn-color-border", "--lvn-color-background", "outlined boundary"},
            {"--lvn-color-primary", "--lvn-color-background", "elevated and fab fill"},
            {"--lvn-color-primary", "--lvn-color-background", "icon glyph"},
            {"--lvn-color-on-primary", "--lvn-color-primary", "glyph on fab"},
            {"--lvn-color-focus", "--lvn-color-background", "focus ring"},
            {"--lvn-color-on-primary", "--lvn-color-primary", "focus ring in :primary"}
          ] do
        assert Contrast.ratio(c[fg], c[bg]) >= 3.0, what
      end
    end

    test "sizes are rem or em, with no fixed height and no other change (1.4.4, 1.4.10)",
         %{css: css} do
      for selector <- @new_rules do
        body = rule(css, selector)
        refute body =~ ~r/\d\s*px\b/, selector
        refute body =~ ~r/(^|[\s;])height\s*:/, selector
        refute body =~ ~r/opacity/, selector
        refute body =~ ~r/outline/, selector
        refute body =~ ~r/overflow\s*:/, selector
        refute body =~ ~r/z-index/, selector
        refute body =~ ~r/(^|[\s;])order\s*:/, selector
      end

      fab = declarations(rule(css, ".lvn-button--fab"))
      assert {"min-height", "3.5rem"} in fab
      assert {"min-width", "3.5rem"} in fab
      assert {"padding", "0.5em"} in declarations(rule(css, ".lvn-button--icon"))

      # max-width and the 2px border come from the shared rule.
      shared = declarations(rule(css, ".lvn-button"))
      assert {"max-width", "100%"} in shared
      assert {"border-width", "2px"} in shared
      assert {"overflow-wrap", "anywhere"} in shared
    end
  end

  describe "inputs (R-026)" do
    alias LiveViewNative.UI.Contrast

    @input_rules ~w(.lvn-text-field__form .lvn-text-field .lvn-text-field__label
                    .lvn-text-field__input .lvn-text-field__input::placeholder
                    .lvn-text-field__input:focus-visible .lvn-text-field__input:disabled
                    .lvn-checkbox .lvn-checkbox__input .lvn-checkbox__input:focus-visible
                    .lvn-checkbox__input:disabled .lvn-radio .lvn-radio__input
                    .lvn-radio__input:focus-visible .lvn-radio__input:disabled .lvn-switch
                    .lvn-switch__input .lvn-switch__input:checked
                    .lvn-switch__input:focus-visible .lvn-switch__input:disabled)
    @input_controls ~w(.lvn-text-field__input .lvn-checkbox__input .lvn-radio__input
                       .lvn-switch__input)

    test "every rule exists as a top-level rule, in a commented block", %{css: css} do
      for selector <- @input_rules do
        assert rule(css, selector) != nil, selector
      end

      assert css =~ ~r/Inputs \(R-026, docs\/adr\/R-026\.md\)/
    end

    test "each control has a 2px solid --lvn-color-focus outline on :focus-visible (2.4.7)",
         %{css: css} do
      for control <- @input_controls do
        decls = declarations(rule(css, control <> ":focus-visible"))
        assert {"outline", "2px solid var(--lvn-color-focus)"} in decls, control
        assert {"outline-offset", "2px"} in decls, control
      end

      c = Contrast.colors(css)
      assert Contrast.ratio(c["--lvn-color-focus"], c["--lvn-color-background"]) >= 3.0
      assert Contrast.ratio(c["--lvn-color-focus"], c["--lvn-color-surface"]) >= 3.0
      # Inside a :primary box the ring is on-primary.
      assert Contrast.ratio(c["--lvn-color-on-primary"], c["--lvn-color-primary"]) >= 3.0
    end

    test "disabled inputs are dashed, never faded (1.4.1)", %{css: css} do
      for selector <- [".lvn-text-field__input:disabled", ".lvn-switch__input:disabled"] do
        assert {"border-style", "dashed"} in declarations(rule(css, selector)), selector
      end

      for selector <- [".lvn-checkbox__input:disabled", ".lvn-radio__input:disabled"] do
        assert {"outline", "2px dashed var(--lvn-button-quiet, var(--lvn-color-border))"} in declarations(
                 rule(css, selector)
               ),
               selector
      end

      for selector <- @input_rules, selector != ".lvn-text-field__input::placeholder" do
        refute rule(css, selector) =~ "opacity", selector
      end
    end

    test "checkboxes and radios keep the native mark; the switch moves its thumb (1.4.1)",
         %{css: css} do
      for selector <- [".lvn-checkbox__input", ".lvn-radio__input"] do
        decls = declarations(rule(css, selector))
        refute Enum.any?(decls, &match?({"appearance", _}, &1)), selector
        assert {"accent-color", "var(--lvn-button-quiet, var(--lvn-color-primary))"} in decls
      end

      off = declarations(rule(css, ".lvn-switch__input"))
      on = declarations(rule(css, ".lvn-switch__input:checked"))
      assert {"appearance", "none"} in off
      assert {"background-position", "left center"} in off
      assert {"background-position", "right center"} in on
      assert {"background-color", "var(--lvn-color-primary)"} in on

      # With author colors dropped, the native control comes back.
      assert media(css, "(forced-colors: active)") =~
               ~r/\.lvn-switch__input\s*\{\s*appearance:\s*auto;/
    end

    test "text field colors: base text on the background fill, italic placeholder in text color",
         %{css: css} do
      field = declarations(rule(css, ".lvn-text-field__input"))
      assert {"color", "var(--lvn-base-text)"} in field
      assert {"background-color", "var(--lvn-color-background)"} in field
      assert {"border", "2px solid var(--lvn-color-border)"} in field

      placeholder = declarations(rule(css, ".lvn-text-field__input::placeholder"))
      # Audit R-035 (1.4.3): text color, checked by Theme at 4.5:1.
      assert {"color", "var(--lvn-color-text)"} in placeholder
      assert {"font-style", "italic"} in placeholder
      assert {"opacity", "1"} in placeholder

      for selector <- [".lvn-text-field", ".lvn-checkbox", ".lvn-switch", ".lvn-radio"] do
        assert {"color", "var(--lvn-color-text)"} in declarations(rule(css, selector)), selector
      end
    end

    test "label and entered text reach 4.5:1 on background and surface (1.4.3)", %{css: css} do
      c = Contrast.colors(css)

      for bg <- ["--lvn-color-background", "--lvn-color-surface"] do
        assert Contrast.ratio(c["--lvn-color-text"], c[bg]) >= 4.5, bg
      end

      # Entered text and placeholder sit on the field's own background fill.
      assert Contrast.ratio(c["--lvn-color-text"], c["--lvn-color-background"]) >= 4.5
      assert Contrast.ratio(c["--lvn-color-border"], c["--lvn-color-background"]) >= 4.5

      # On a surface (or any color container) the field keeps its own
      # --lvn-color-background fill, because no container redefines that
      # token, so the placeholder and the entered text never sit on the
      # surface color itself.
      for container <- ~w(.lvn-container--background .lvn-container--surface
                          .lvn-container--primary) do
        refute Enum.any?(
                 declarations(rule(css, container)),
                 &match?({"--lvn-color-background", _}, &1)
               ),
               container
      end

      # Labels inside a :primary box.
      assert Contrast.ratio(c["--lvn-color-on-primary"], c["--lvn-color-primary"]) >= 4.5
    end

    test "boundaries, marks and the switch reach 3:1 (1.4.11)", %{css: css} do
      c = Contrast.colors(css)

      for {fg, bg, what} <- [
            {"--lvn-color-border", "--lvn-color-background",
             "field border, switch track and thumb off"},
            {"--lvn-color-border", "--lvn-color-surface", "field border on surface"},
            {"--lvn-color-background", "--lvn-color-primary", "white field fill in :primary"},
            {"--lvn-color-primary", "--lvn-color-background", "checked fill, switch track on"},
            {"--lvn-color-primary", "--lvn-color-surface", "checked fill on surface"},
            {"--lvn-color-on-primary", "--lvn-color-primary", "mark and switch thumb on its fill"}
          ] do
        assert Contrast.ratio(c[fg], c[bg]) >= 3.0, what
      end

      # No new color token, apart from --lvn-color-error (docs/adr/R-028.md).
      assert c |> Map.keys() |> Enum.sort() ==
               Enum.sort(~w(--lvn-color-text --lvn-color-background --lvn-color-primary
                            --lvn-color-on-primary --lvn-color-border --lvn-color-focus
                            --lvn-color-surface --lvn-color-error))
    end

    test "sizes are rem, em or %, no px but 2px borders and outlines, no fixed height (1.4.4, 1.4.10)",
         %{css: css} do
      for selector <- @input_rules do
        body = rule(css, selector)
        without_2px = Regex.replace(~r/\b2px\b/, body, "")
        refute without_2px =~ ~r/\d\s*px\b/, selector
        refute body =~ ~r/(^|[\s;])height\s*:/, selector
        refute body =~ ~r/overflow\s*:/, selector
        refute body =~ ~r/z-index/, selector
        refute body =~ ~r/(^|[\s;])order\s*:/, selector

        for {name, value} <- declarations(body), value =~ "2px" do
          assert name in ["border", "outline", "outline-offset"], "#{selector} #{name}"
        end
      end

      field = declarations(rule(css, ".lvn-text-field__input"))
      assert {"max-width", "100%"} in field
      assert {"min-width", "0"} in field
      assert {"min-height", "2.75em"} in field

      for selector <- [".lvn-text-field", ".lvn-checkbox", ".lvn-switch", ".lvn-radio"] do
        decls = declarations(rule(css, selector))
        assert {"max-width", "100%"} in decls, selector
        assert {"overflow-wrap", "anywhere"} in decls, selector
      end
    end
  end

  describe "choice inputs (R-027)" do
    alias LiveViewNative.UI.Contrast

    @choice_rules ~w(.lvn-slider__form .lvn-dropdown__form .lvn-date-picker__form
                     .lvn-slider .lvn-dropdown .lvn-date-picker
                     .lvn-slider__label .lvn-dropdown__label .lvn-date-picker__label
                     .lvn-slider__input .lvn-slider__value .lvn-dropdown__select
                     .lvn-date-picker__input .lvn-slider__input:focus-visible
                     .lvn-dropdown__select:focus-visible .lvn-date-picker__input:focus-visible
                     .lvn-slider__input:disabled .lvn-dropdown__select:disabled
                     .lvn-date-picker__input:disabled)
    @choice_controls ~w(.lvn-slider__input .lvn-dropdown__select .lvn-date-picker__input)

    # The CSS text of the commented R-027 block, up to the next block comment.
    defp choice_block(css) do
      [_, rest] = String.split(css, "choice inputs (R-027, docs/adr/R-027.md)", parts: 2)
      [_comment_end, rest] = String.split(rest, "*/", parts: 2)
      [block | _] = String.split(rest, "/*", parts: 2)
      block
    end

    test "every rule exists as a top-level rule, in a commented block", %{css: css} do
      for selector <- @choice_rules do
        assert rule(css, selector) != nil, selector
      end

      assert css =~ ~r/choice inputs \(R-027, docs\/adr\/R-027\.md\)/
      block = choice_block(css)

      for selector <- @choice_rules do
        assert block =~ ~r/(^|\n)#{Regex.escape(selector)}\s*\{/, selector
      end
    end

    test "each control has a 2px solid --lvn-color-focus outline on :focus-visible (2.4.7)",
         %{css: css} do
      for control <- @choice_controls do
        decls = declarations(rule(css, control <> ":focus-visible"))
        assert {"outline", "2px solid var(--lvn-color-focus)"} in decls, control
        assert {"outline-offset", "2px"} in decls, control
      end

      c = Contrast.colors(css)
      assert Contrast.ratio(c["--lvn-color-focus"], c["--lvn-color-background"]) >= 3.0
    end

    test "disabled controls are dashed, never faded (1.4.1)", %{css: css} do
      for selector <- [".lvn-dropdown__select:disabled", ".lvn-date-picker__input:disabled"] do
        assert {"border-style", "dashed"} in declarations(rule(css, selector)), selector
      end

      assert {"outline", "2px dashed var(--lvn-button-quiet, var(--lvn-color-border))"} in declarations(
               rule(css, ".lvn-slider__input:disabled")
             )

      for selector <- @choice_rules do
        refute rule(css, selector) =~ "opacity", selector
      end

      refute choice_block(css) =~ "opacity"
    end

    test "colors reuse the tokens: accent, select and date fill, labels (no new token)",
         %{css: css} do
      assert {"accent-color", "var(--lvn-button-quiet, var(--lvn-color-primary))"} in declarations(
               rule(css, ".lvn-slider__input")
             )

      for selector <- [".lvn-dropdown__select", ".lvn-date-picker__input"] do
        decls = declarations(rule(css, selector))
        assert {"color", "var(--lvn-base-text)"} in decls, selector
        assert {"background-color", "var(--lvn-color-background)"} in decls, selector
        assert {"border", "2px solid var(--lvn-color-border)"} in decls, selector
      end

      for selector <- [".lvn-slider", ".lvn-dropdown", ".lvn-date-picker"] do
        assert {"color", "var(--lvn-color-text)"} in declarations(rule(css, selector)), selector
      end

      refute choice_block(css) =~ ~r/#[0-9a-fA-F]{3,8}\b/
      refute choice_block(css) =~ ~r/--lvn-color-[a-z-]+\s*:/
    end

    test "text reaches 4.5:1, borders, accent and focus 3:1 (1.4.3, 1.4.11)", %{css: css} do
      c = Contrast.colors(css)

      for bg <- ["--lvn-color-background", "--lvn-color-surface"] do
        assert Contrast.ratio(c["--lvn-color-text"], c[bg]) >= 4.5, "label and value on #{bg}"
        assert Contrast.ratio(c["--lvn-color-border"], c[bg]) >= 3.0, "border on #{bg}"
      end

      assert Contrast.ratio(c["--lvn-color-primary"], c["--lvn-color-background"]) >= 3.0
      assert Contrast.ratio(c["--lvn-color-focus"], c["--lvn-color-background"]) >= 3.0
    end

    test "sizes: only 2px borders and outlines, no height, max-width 100% (1.4.4, 1.4.10)",
         %{css: css} do
      block = strip_comments(choice_block(css))
      without_2px = Regex.replace(~r/\b2px\b/, block, "")
      refute without_2px =~ ~r/\d\s*px\b/
      refute block =~ ~r/(^|[\s;{])height\s*:/

      for selector <- @choice_rules,
          {name, value} <- declarations(rule(css, selector)),
          value =~ "2px" do
        assert name in ["border", "outline", "outline-offset"], "#{selector} #{name}"
      end

      for selector <- @choice_controls do
        decls = declarations(rule(css, selector))
        assert {"max-width", "100%"} in decls, selector
        assert {"min-width", "0"} in decls, selector
      end

      for selector <- [".lvn-slider", ".lvn-dropdown", ".lvn-date-picker"] do
        decls = declarations(rule(css, selector))
        assert {"max-width", "100%"} in decls, selector
        assert {"overflow-wrap", "anywhere"} in decls, selector
      end
    end
  end

  describe "forms (R-028)" do
    alias LiveViewNative.UI.Contrast

    # The rules of the commented forms block (docs/adr/R-028.md, D8).
    @form_rules ~w(.lvn-form .lvn-form__error .lvn-form__summary .lvn-form__summary-list
                   .lvn-form__summary-link .lvn-form__summary-link:focus-visible .lvn-form__submit)
    @invalid_borders ~w(.lvn-text-field__input .lvn-dropdown__select .lvn-date-picker__input)
    @invalid_outlines ~w(.lvn-checkbox__input .lvn-radio__input .lvn-switch__input
                         .lvn-slider__input)

    # The CSS text of the forms block, up to the next block comment.
    defp form_block(css) do
      [_, rest] = String.split(css, "forms (R-028, docs/adr/R-028.md)", parts: 2)
      [_comment_end, rest] = String.split(rest, "*/", parts: 2)
      [block | _] = String.split(rest, "/*", parts: 2)
      block
    end

    defp invalid(selector), do: selector <> ~s([aria-invalid="true"])

    test "every rule exists as a top-level rule in the commented forms block", %{css: css} do
      block = form_block(css)

      selectors =
        @form_rules ++
          [~s(.lvn-form__submit[aria-disabled="true"])] ++
          Enum.map(@invalid_borders ++ @invalid_outlines, &invalid/1) ++
          Enum.map(@invalid_outlines, &(invalid(&1) <> ":focus-visible"))

      for selector <- selectors do
        assert rule(css, selector) != nil, selector
        assert block =~ ~r/(^|\n)#{Regex.escape(selector)}\s*\{/, selector
      end
    end

    test "--lvn-color-error is a 6-digit hex token with an internal base copy", %{css: css} do
      root = rule(css, ":root")
      assert root =~ ~r/\n\s*--lvn-color-error: #[0-9a-f]{6};/
      assert {"--lvn-base-error", "var(--lvn-color-error)"} in declarations(root)
      assert Contrast.colors(css)["--lvn-color-error"] == "#b3261e"
    end

    test "error text reaches 4.5:1 on background and surface (1.4.3)", %{css: css} do
      c = Contrast.colors(css)

      for bg <- ["--lvn-color-background", "--lvn-color-surface"] do
        assert Contrast.ratio(c["--lvn-color-error"], c[bg]) >= 4.5, bg
      end

      for selector <- [".lvn-form__error", ".lvn-form__summary"] do
        assert {"color", "var(--lvn-color-error)"} in declarations(rule(css, selector)), selector
      end
    end

    test "inside a primary box the error color is on-primary, 4.5:1 against primary (1.4.3)",
         %{css: css} do
      c = Contrast.colors(css)

      assert {"--lvn-color-error", "var(--lvn-color-on-primary)"} in declarations(
               rule(css, ".lvn-container--primary")
             )

      assert Contrast.ratio(c["--lvn-color-on-primary"], c["--lvn-color-primary"]) >= 4.5

      for selector <- [".lvn-container--background", ".lvn-container--surface"] do
        assert {"--lvn-color-error", "var(--lvn-base-error)"} in declarations(rule(css, selector)),
               selector
      end
    end

    test "an invalid border reaches 3:1 and changes style and width, not only color (1.4.1, 1.4.11)",
         %{css: css} do
      c = Contrast.colors(css)
      assert Contrast.ratio(c["--lvn-color-error"], c["--lvn-color-background"]) >= 3.0
      assert Contrast.ratio(c["--lvn-color-error"], c["--lvn-color-surface"]) >= 3.0

      for selector <- @invalid_borders do
        decls = declarations(rule(css, invalid(selector)))
        assert {"border-color", "var(--lvn-color-error)"} in decls, selector
        assert {"border-style", "double"} in decls, selector
        assert {"border-width", "0.25em"} in decls, selector
      end

      for selector <- @invalid_outlines do
        decls = declarations(rule(css, invalid(selector)))
        assert {"outline", "2px solid var(--lvn-color-error)"} in decls, selector

        focus = declarations(rule(css, invalid(selector) <> ":focus-visible"))
        assert {"outline-color", "var(--lvn-color-focus)"} in focus, selector
      end

      assert {"border-style", "dashed"} in declarations(
               rule(css, ~s(.lvn-form__submit[aria-disabled="true"]))
             )
    end

    test "the submit button and the summary links have a 2px focus outline (2.4.7)",
         %{css: css} do
      for selector <- [".lvn-button:focus-visible", ".lvn-form__summary-link:focus-visible"] do
        assert {"outline", "2px solid var(--lvn-color-focus)"} in declarations(
                 rule(css, selector)
               ),
               selector
      end

      refute rule(css, ".lvn-form__submit") =~ "outline"
    end

    test "sizes are rem, em or %, no px but 2px borders and outlines, no height (1.4.4, 1.4.10)",
         %{css: css} do
      block = strip_comments(form_block(css))
      without_2px = Regex.replace(~r/\b2px\b/, block, "")
      refute without_2px =~ ~r/\d\s*px\b/
      refute block =~ ~r/(^|[\s;{])height\s*:/
      refute block =~ "opacity"

      assert {"max-width", "100%"} in declarations(rule(css, ".lvn-form"))
      assert {"overflow-wrap", "anywhere"} in declarations(rule(css, ".lvn-form__error"))
    end
  end

  describe "themes (R-029)" do
    alias LiveViewNative.UI.{Contrast, Theme}

    @theme_tokens ~w(text background primary on-primary border focus surface error)
    @theme_selectors [".lvn-app", ".lvn-theme"]

    defp token_key(css_name), do: css_name |> String.replace("-", "_") |> String.to_atom()

    # The declarations of the first rule for `selector` in `css`, which may
    # be indented (inside `@media`), with comments removed.
    defp decls(css, selector) do
      pattern = ~r/(?:^|\n)\s*#{Regex.escape(selector)}\s*\{([^}]*)\}/

      case Regex.run(pattern, strip_comments(css), capture: :all_but_first) do
        [body] -> declarations(body)
        nil -> flunk("no rule for #{selector}")
      end
    end

    # `%{token => hex}` of the `--lvn-dark-color-<token>: #rrggbb` lines.
    defp dark_colors(css) do
      ~r/--lvn-dark-color-([a-z-]+):\s*(#[0-9a-fA-F]{6});/
      |> Regex.scan(css, capture: :all_but_first)
      |> Map.new(fn [token, hex] -> {token_key(token), String.downcase(hex)} end)
    end

    defp rem_to_px(value) do
      {rem, "rem"} = Float.parse(value)
      round(rem * 16)
    end

    defp number(value) do
      {n, ""} = Float.parse(value)
      n
    end

    test "Theme.default() light colors equal the :root --lvn-color-* values", %{css: css} do
      root =
        css
        |> Contrast.colors()
        |> Map.new(fn {"--lvn-color-" <> token, hex} -> {token_key(token), hex} end)

      assert root == Theme.default().colors.light
    end

    test "Theme.default() dark colors equal the dark block, which meets every pair", %{css: css} do
      dark = dark_colors(css)
      assert dark == Theme.default().colors.dark

      assert css =~ ~r/default dark colors|Default dark colors/
    end

    test "Theme.default() type scale and spacing equal the :root values", %{css: css} do
      root = css |> decls(":root") |> Map.new()
      typography = Theme.default().typography

      for style <- ~w(display headline title body label caption)a do
        assert rem_to_px(root["--lvn-text-#{style}-size"]) == typography[style].size, "#{style}"

        assert number(root["--lvn-text-#{style}-line-height"]) == typography[style].line_height,
               "#{style}"
      end

      for {name, px} <- Theme.default().spacing do
        assert rem_to_px(root["--lvn-space-#{name}"]) == px, "#{name}"
      end
    end

    test ".lvn-app and .lvn-theme define every --lvn-color-* from --lvn-light-color-*", %{
      css: css
    } do
      for selector <- @theme_selectors do
        mapping = decls(css, selector)

        for token <- @theme_tokens do
          assert {"--lvn-color-#{token}",
                  "var(--lvn-light-color-#{token}, var(--lvn-root-color-#{token}))"} in mapping,
                 "#{selector} #{token}"
        end
      end

      root = decls(css, ":root")

      for token <- @theme_tokens do
        assert {"--lvn-root-color-#{token}", "var(--lvn-color-#{token})"} in root, token
      end
    end

    test "prefers-color-scheme: dark and [data-lvn-brightness=\"dark\"] select the dark set",
         %{css: css} do
      body = media(css, "(prefers-color-scheme: dark)")

      for selector <- @theme_selectors do
        media_rule = decls(body, ~s|#{selector}:not([data-lvn-brightness="light"])|)
        forced = decls(css, ~s(#{selector}[data-lvn-brightness="dark"]))

        for dark <- [media_rule, forced] do
          for token <- @theme_tokens do
            assert {"--lvn-color-#{token}", "var(--lvn-dark-color-#{token})"} in dark,
                   "#{selector} #{token}"
          end

          assert {"color-scheme", "dark"} in dark, selector
        end
      end

      # Equal specificity, so the forced rule must come after the media block.
      [media_at] = Regex.run(~r/@media \(prefers-color-scheme: dark\)/, css, return: :index)
      [forced_at] = Regex.run(~r/\n\.lvn-app\[data-lvn-brightness="dark"\]/, css, return: :index)
      assert elem(forced_at, 0) > elem(media_at, 0)
    end

    test "both rules reset the base copies, set color-scheme and paint background and text",
         %{css: css} do
      for selector <- @theme_selectors do
        found = decls(css, selector)

        for expected <- [
              {"--lvn-base-text", "var(--lvn-color-text)"},
              {"--lvn-base-focus", "var(--lvn-color-focus)"},
              {"--lvn-base-error", "var(--lvn-color-error)"},
              {"--lvn-button-quiet", "initial"},
              {"color-scheme", "light"},
              {"background-color", "var(--lvn-color-background)"},
              {"color", "var(--lvn-color-text)"}
            ] do
          assert expected in found, "#{selector}: #{inspect(expected)}"
        end
      end
    end

    test ".lvn-theme sets no display, overflow, outline, order, width or height (1.4.10, 2.4.7)",
         %{css: css} do
      for {selectors, body} <- all_rules(css),
          Enum.any?(selectors, &String.starts_with?(&1, ".lvn-theme")) do
        refute body =~ ~r/(^|[\s;])display\s*:/, inspect(selectors)
        refute body =~ ~r/overflow/, inspect(selectors)
        refute body =~ ~r/outline/, inspect(selectors)
        refute body =~ ~r/(^|[\s;])order\s*:/, inspect(selectors)
        refute body =~ ~r/(^|[\s;])(min-|max-)?(width|height)\s*:/, inspect(selectors)
        refute body =~ ~r/\d\s*px\b/, inspect(selectors)
      end
    end

    test "state signals do not depend on the light or dark set (1.4.1)", %{css: css} do
      for {selectors, body} <- all_rules(css),
          Enum.any?(selectors, &(&1 =~ ~r/:disabled|\[disabled\]|\[aria-invalid|:checked/)) do
        refute body =~ ~r/--lvn-(light|dark)-/, inspect(selectors)
      end

      # Only :root, .lvn-app and .lvn-theme name the per-variant properties.
      for {selectors, body} <- all_rules(css), body =~ ~r/--lvn-(light|dark)-/ do
        for selector <- selectors do
          assert selector == ":root" or selector =~ ~r/^\.lvn-(app|theme)(\[|:not|$)/, selector
        end
      end
    end

    test "Text, RichText and monospace Span read the theme fonts with the current fallbacks",
         %{css: css} do
      for selector <- [".lvn-text", ".lvn-rich-text", ".lvn-app", ".lvn-theme"] do
        assert {"font-family", "var(--lvn-font-family)"} in decls(css, selector), selector
      end

      assert decls(css, ".lvn-span.lvn-span--monospace") == [
               {"font-family", "var(--lvn-font-family-mono, ui-monospace, monospace)"}
             ]
    end

    test "the header says to theme with LiveViewNative.UI.Theme and where overrides still work",
         %{css: css} do
      [header] = Regex.run(~r{\A/\*.*?\*/}s, css)
      assert header =~ "LiveViewNative.UI.Theme"
      assert header =~ "only on :root"
    end
  end

  describe "gestures (R-034)" do
    defp gesture_block(css) do
      [_, rest] = String.split(css, "Gestures (R-034", parts: 2)
      rest
    end

    test "the surface and the part buttons share the 2px focus ring (2.4.7)", %{css: css} do
      body =
        rule(
          css,
          ".lvn-gesture-detector__surface:focus-visible,\n" <>
            ".lvn-gesture-detector__action:focus-visible"
        )

      assert body =~ ~r/outline:\s*2px solid var\(--lvn-color-focus\);/
      assert body =~ "outline-offset: 2px;"
    end

    test "the actions row wraps and uses rem (1.4.4, 1.4.10)", %{css: css} do
      body = rule(css, ".lvn-gesture-detector__actions")
      assert body =~ "display: flex;"
      assert body =~ "flex-wrap: wrap;"
      assert body =~ ~r/gap:\s*[\d.]+rem;/
    end

    test "a part button is a 44px target with a border; disabled is dashed (1.4.1, 1.4.11)", %{
      css: css
    } do
      body = rule(css, ".lvn-gesture-detector__action")
      assert body =~ "min-block-size: 2.75rem;"
      assert body =~ "color: var(--lvn-color-text);"
      assert body =~ "background-color: var(--lvn-color-background);"
      assert body =~ ~r/border:\s*1px solid var\(--lvn-color-border\);/
      assert rule(css, ".lvn-gesture-detector__action:disabled") =~ "border-style: dashed;"
    end

    test "every touch-action modifier keeps pinch zoom or manipulation (1.4.4)", %{css: css} do
      for {modifier, value} <- [
            {"pan-y", "pan-y pinch-zoom"},
            {"pan-x", "pan-x pinch-zoom"},
            {"pinch-zoom", "pinch-zoom"},
            {"manipulation", "manipulation"}
          ] do
        assert rule(css, ".lvn-gesture-detector__surface--#{modifier}") =~
                 "touch-action: #{value};"
      end

      assert rule(css, ".lvn-gesture-detector__surface--long-press") =~ "user-select: none;"
    end

    test "colors only from --lvn-color-*, no px but the ring and border, nothing moves", %{
      css: css
    } do
      block = gesture_block(css)
      refute block =~ ~r/#[0-9a-fA-F]{3,6}\b/
      refute block =~ ~r/rgba?\(/
      refute block =~ ~r/(^|[\s;{])(transition|animation)[a-z-]*\s*:/
      refute block =~ ~r/(^|[\s;{])(height|max-height)\s*:/

      assert Regex.scan(~r/\d+px/, block) |> List.flatten() |> Enum.uniq() |> Enum.sort() == [
               "1px",
               "2px"
             ]
    end

    test "every class the renderer writes has a rule", %{css: css} do
      for selector <-
            ~w(.lvn-gesture-detector .lvn-gesture-detector__surface .lvn-gesture-detector__actions
               .lvn-gesture-detector__action) do
        assert rule(css, selector)
      end

      assert css =~ ".lvn-gesture-detector--disabled .lvn-gesture-detector__surface"
    end
  end
end
