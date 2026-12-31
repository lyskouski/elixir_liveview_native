defmodule LiveViewNative.UI.ContrastAuditTest do
  # The contrast, focus-visibility and zoom audit of the stylesheet
  # (docs/adr/R-035.md, D3 and D9). It ties every color pair the stylesheet
  # puts on screen to a pair `LiveViewNative.UI.Theme` validates, so a
  # custom theme that passes `Theme.new/1` cannot fail in a widget. See
  # docs/accessibility.md.
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.{AccessibilityCatalog, Contrast, HTMLRenderer, Theme}

  @css_path Path.expand("../../../priv/static/live_view_native_ui.css", __DIR__)
  @external_resource @css_path
  @css File.read!(@css_path)

  # One row per CSS rule that puts a foreground token on a background
  # token, as `{selector, foreground, background, minimum}`: 4.5 for text
  # (1.4.3), 3.0 for borders, focus rings, fills and other non-text parts
  # (1.4.11). A container rule (`.lvn-app-bar`, `.lvn-drawer`, ...) stands
  # for the controls drawn inside it. Kept by hand (ticket assumption): add
  # a row when a rule with a new pair is added. Disabled-state rules (1.4.3
  # "incidental") and the decorative `.lvn-dialog__scrim` are left out.
  @pairs [
    # Text (1.4.3)
    {".lvn-app", :text, :background, 4.5},
    {".lvn-text", :text, :background, 4.5},
    {".lvn-dialog__panel", :text, :background, 4.5},
    {".lvn-button--filled", :on_primary, :primary, 4.5},
    {".lvn-button--elevated", :on_primary, :primary, 4.5},
    {".lvn-button--fab", :on_primary, :primary, 4.5},
    {".lvn-container--primary", :on_primary, :primary, 4.5},
    {".lvn-badge__count", :on_primary, :primary, 4.5},
    {".lvn-avatar", :on_primary, :primary, 4.5},
    {".lvn-button--outlined", :primary, :background, 4.5},
    {".lvn-button--text", :primary, :background, 4.5},
    {".lvn-app-bar", :primary, :surface, 4.5},
    {".lvn-drawer", :primary, :surface, 4.5},
    {".lvn-container--surface", :primary, :surface, 4.5},
    {".lvn-app-bar", :text, :surface, 4.5},
    {".lvn-bottom-nav", :text, :surface, 4.5},
    {".lvn-drawer", :text, :surface, 4.5},
    {".lvn-container--surface", :text, :surface, 4.5},
    {".lvn-snackbar--open", :text, :surface, 4.5},
    {".lvn-tooltip__bubble", :text, :surface, 4.5},
    {".lvn-list-tile--selected", :text, :surface, 4.5},
    {".lvn-chip--selected", :text, :surface, 4.5},
    {".lvn-form__error", :error, :background, 4.5},
    {".lvn-form__summary", :error, :background, 4.5},
    # Non-text (1.4.11, 2.4.7)
    {".lvn-button--outlined", :border, :background, 3.0},
    {".lvn-button--icon", :primary, :background, 3.0},
    {".lvn-text-field__input", :border, :background, 3.0},
    {".lvn-dropdown__select", :border, :background, 3.0},
    {".lvn-date-picker__input", :border, :background, 3.0},
    {".lvn-switch__input", :border, :background, 3.0},
    {".lvn-switch__input:checked", :primary, :background, 3.0},
    {".lvn-checkbox__input", :primary, :background, 3.0},
    {".lvn-radio__input", :primary, :background, 3.0},
    {".lvn-slider__input", :primary, :background, 3.0},
    {~s(.lvn-text-field__input[aria-invalid="true"]), :error, :background, 3.0},
    {".lvn-chip", :border, :background, 3.0},
    {".lvn-card", :border, :background, 3.0},
    {".lvn-dialog__action", :border, :background, 3.0},
    {".lvn-gesture-detector__action", :border, :background, 3.0},
    {".lvn-tooltip__bubble", :border, :background, 3.0},
    {".lvn-tab--selected", :primary, :background, 3.0},
    {".lvn-nav-item--current .lvn-icon", :primary, :surface, 3.0},
    {".lvn-bottom-nav", :border, :surface, 3.0},
    {".lvn-drawer__close", :border, :surface, 3.0},
    {".lvn-snackbar__close", :border, :surface, 3.0},
    {".lvn-app-bar", :border, :surface, 3.0},
    {".lvn-linear-progress__track", :border, :background, 3.0},
    {".lvn-linear-progress__track", :border, :surface, 3.0},
    {".lvn-linear-progress__fill", :primary, :surface, 3.0},
    {".lvn-circular-progress__fill", :primary, :surface, 3.0},
    {".lvn-button:focus-visible", :focus, :background, 3.0},
    {".lvn-snackbar__action:focus-visible", :focus, :surface, 3.0},
    {".lvn-tab:focus-visible", :focus, :background, 3.0},
    {".lvn-drawer__close:focus-visible", :focus, :surface, 3.0}
  ]

  # Pairs the audit found that `Theme` does not check at their minimum, and
  # that this item could not close without changing an existing test or
  # the ADR's decision (docs/accessibility.md, "Audit R-035", open gaps).
  # They pass with the default theme only. Fixing one moves its row to
  # @pairs, and the test below then fails, so the row must be moved.
  @open_gaps [
    # The TextField placeholder is text in `border` (checked at 3:1 only).
    {".lvn-text-field__input::placeholder", :border, :background, 4.5}
  ]

  @focusable ~s(button, input, select, textarea, a[href], [tabindex="0"])

  defp css_name(token), do: "--lvn-color-" <> String.replace(Atom.to_string(token), "_", "-")

  # Every CSS rule as `{selectors, body}`, comments removed.
  defp rules do
    css = Regex.replace(~r{/\*.*?\*/}s, @css, "")

    for [selectors, body] <- Regex.scan(~r/([^{}]+)\{([^{}]*)\}/, css, capture: :all_but_first) do
      {selectors |> String.split(",") |> Enum.map(&String.trim/1), body}
    end
  end

  # The `{:class, name}` and `{:role, name}` keys that have a
  # `:focus-visible` rule with an outline of at least 2px in the focus
  # color (or on-primary on primary fills).
  defp focus_keys do
    for {selectors, body} <- rules(),
        outline = Regex.run(~r/outline:\s*(\d+)px\s+solid\s+var\((--lvn-color-[a-z-]+)\)/, body),
        [_, px, color] = outline,
        String.to_integer(px) >= 2,
        color in ["--lvn-color-focus", "--lvn-color-on-primary"],
        selector <- selectors,
        key <- focus_key(selector),
        into: MapSet.new(),
        do: key
  end

  defp focus_key(selector) do
    cond do
      match = Regex.run(~r/^\.(lvn-[a-z0-9_-]+)(?:\[[^\]]*\])?:focus-visible$/, selector) ->
        [{:class, Enum.at(match, 1)}]

      match = Regex.run(~r/^\[role="([a-z]+)"\](?:\[[^\]]*\])*:focus-visible$/, selector) ->
        [{:role, Enum.at(match, 1)}]

      true ->
        []
    end
  end

  defp element_keys(element) do
    classes =
      element
      |> Floki.attribute("class")
      |> Enum.flat_map(&String.split/1)
      |> Enum.filter(&String.starts_with?(&1, "lvn-"))

    Enum.map(classes, &{:class, &1}) ++ Enum.map(Floki.attribute(element, "role"), &{:role, &1})
  end

  describe "tokens" do
    test "the :root light and dark tokens equal Theme.default/0" do
      theme = Theme.default()
      light = Contrast.colors(@css)
      dark = Contrast.dark_colors(@css)

      for {token, hex} <- theme.colors.light do
        assert light[css_name(token)] == hex, "light #{token}"
      end

      for {token, hex} <- theme.colors.dark do
        assert dark[css_name(token)] == hex, "dark #{token}"
      end

      assert map_size(dark) == map_size(theme.colors.dark)
    end
  end

  describe "pair table" do
    test "every selector of the table occurs in the stylesheet" do
      for {selector, _fg, _bg, _min} <- @pairs do
        assert String.contains?(@css, selector), "#{selector} is not in the stylesheet"
      end
    end

    test "every row reaches its minimum in both default variants (1.4.3, 1.4.11)" do
      for variant <- [:light, :dark], {selector, fg, bg, minimum} <- @pairs do
        colors = Theme.effective_colors(Theme.default(), variant)
        ratio = Theme.contrast_ratio(colors[fg], colors[bg])
        assert ratio >= minimum, "#{variant} #{selector}: #{fg} on #{bg} is #{ratio}"
      end
    end

    test "every row is a pair Theme validates, at the same or a higher minimum" do
      for {selector, fg, bg, minimum} <- @pairs do
        assert Enum.any?(Theme.contrast_pairs(), fn {f, b, m, _kind} ->
                 f == fg and b == bg and m >= minimum
               end),
               "#{selector}: Theme does not check #{fg} on #{bg} at #{minimum}:1"
      end
    end

    test "open gaps pass with the default theme and are still not checked by Theme" do
      for {selector, fg, bg, minimum} <- @open_gaps do
        assert String.contains?(@css, selector)

        for variant <- [:light, :dark] do
          colors = Theme.effective_colors(Theme.default(), variant)
          assert Theme.contrast_ratio(colors[fg], colors[bg]) >= minimum
        end

        refute Enum.any?(Theme.contrast_pairs(), fn {f, b, m, _} ->
                 f == fg and b == bg and m >= minimum
               end),
               "#{selector} is now checked by Theme: move it from @open_gaps to @pairs"
      end
    end

    test "a custom primary or border that fails on surface is rejected (1.4.3, 1.4.11)" do
      assert Theme.contrast_ratio("#767676", "#ffffff") >= 4.5
      assert Theme.contrast_ratio("#767676", "#f3f3f3") < 4.5

      assert {:error, [%{reason: :insufficient_contrast, pair: {:primary, :surface}} | _]} =
               Theme.new(colors: %{light: %{primary: "#767676"}})

      assert Theme.contrast_ratio("#8f8f8f", "#ffffff") >= 3.0
      assert Theme.contrast_ratio("#8f8f8f", "#f3f3f3") < 3.0

      assert {:error, [%{reason: :insufficient_contrast, pair: {:border, :surface}} | _]} =
               Theme.new(colors: %{light: %{border: "#8f8f8f"}})
    end
  end

  describe "focus visible (2.4.7)" do
    test "every focusable element of every catalog entry has a 2px focus outline rule" do
      covered = focus_keys()

      gaps =
        for entry <- AccessibilityCatalog.entries(),
            {:ok, state} =
              HTMLRenderer.render(entry.tree, keymap: AccessibilityCatalog.keymap(entry)),
            element <- Floki.find(Floki.parse_fragment!(HTMLRenderer.html(state)), @focusable),
            Floki.attribute(element, "disabled") == [],
            Floki.attribute(element, "tabindex") != ["-1"],
            keys = element_keys(element),
            not Enum.any?(keys, &MapSet.member?(covered, &1)),
            uniq: true do
          "#{inspect(entry.module)} #{entry.state}: <#{elem(element, 0)} #{inspect(keys)}>"
        end

      assert gaps == [], "no :focus-visible outline for:\n" <> Enum.join(gaps, "\n")
    end
  end

  describe "text size and zoom (1.4.4, 1.4.10)" do
    test "no font-size in px anywhere in the stylesheet" do
      refute @css =~ ~r/font-size:\s*[\d.]+px/
    end

    test "nothing under lib/ or priv/ blocks zoom" do
      files =
        Path.wildcard(
          Path.expand("../../../{lib,priv}/**/*.{ex,exs,eex,heex,html,js,css}", __DIR__)
        )

      assert files != []

      for file <- files do
        content = File.read!(file)
        refute content =~ ~r/maximum-scale/, "#{file} sets maximum-scale"
        refute content =~ ~r/user-scalable\s*=\s*no/, "#{file} sets user-scalable=no"
      end
    end
  end
end
