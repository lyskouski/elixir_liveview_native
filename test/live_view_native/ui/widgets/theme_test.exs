defmodule LiveViewNative.UI.Widgets.ThemeTest do
  # The "Theme" widget (docs/adr/R-029.md, D2 and D3): definition, exact
  # HTML, render errors in both renderers, and accessibility.
  use ExUnit.Case, async: true
  use LiveViewNative.UI.Test

  import LiveViewNative.UI.Snapshot, only: [assert_snapshot: 2]

  alias LiveViewNative.UI.{Action, HTMLRenderer, TestRenderer, Theme, Widget, Widgets}
  alias LiveViewNative.UI.Action.Keymap

  @override %{colors: %{light: %{primary: "#00507a"}}}

  defp text(children \\ ["Hi"]), do: Widget.new("Text", [], children)

  defp theme(props, children \\ [text()]), do: Widget.new("Theme", props, children)

  defp html!(tree, opts \\ []) do
    {:ok, state} = HTMLRenderer.render(tree, opts)
    HTMLRenderer.html(state)
  end

  defp go_keymap do
    {:ok, keymap} =
      Keymap.new([Action.new!(id: :go, label: "Dark mode", hotkeys: %{web: "Ctrl+G"})])

    keymap
  end

  defp dark_switch(extra \\ []) do
    Widget.new(
      "Switch",
      Keyword.merge(
        [id: "dark-mode", label: "Dark mode", action: "go", events: [on_change: "dark"]],
        extra
      )
    )
  end

  describe "definition" do
    test "props, no events, role :generic and the last place in core/0" do
      def = Widgets.Theme.__widget_def__()
      assert def.type == "Theme"

      assert Enum.map(def.props, &{&1.name, &1.type, &1.required, &1.default}) == [
               {:overrides, :map, false, %{}},
               {:brightness, {:one_of, [:inherit, :light, :dark]}, false, :inherit}
             ]

      assert def.events == %{}
      assert def.accessibility.role == :generic
      assert def.accessibility.decorative == false
      # R-030 appends the app structure widgets right after Theme, and
      # R-031 the overlays after them, R-032 the display widgets and R-033
      # the implicit animations and R-034 the GestureDetector.
      assert Enum.drop_while(Widgets.core(), &(&1 != Widgets.Theme)) == [
               Widgets.Theme,
               Widgets.Scaffold,
               Widgets.AppBar,
               Widgets.TabBar,
               Widgets.Tab,
               Widgets.BottomNavigationBar,
               Widgets.Drawer,
               Widgets.NavigationItem,
               Widgets.Dialog,
               Widgets.DialogAction,
               Widgets.BottomSheet,
               Widgets.Snackbar,
               Widgets.Tooltip,
               Widgets.Card,
               Widgets.ListTile,
               Widgets.Divider,
               Widgets.Chip,
               Widgets.Badge,
               Widgets.Avatar,
               Widgets.LinearProgress,
               Widgets.CircularProgress,
               Widgets.AnimatedContainer,
               Widgets.AnimatedOpacity,
               Widgets.AnimatedSwitcher,
               Widgets.GestureDetector
             ]
    end

    test "the moduledoc has an Accessibility section and points at the ADR" do
      {:docs_v1, _, _, _, %{"en" => doc}, _, _} = Code.fetch_docs(Widgets.Theme)
      assert doc =~ "## Accessibility"
      assert doc =~ "docs/adr/R-029.md"
    end

    test "brightness can come from a ~LVN attribute; overrides cannot" do
      alias LiveViewNative.UI.Template

      assert {:ok, %Widget{type: "Theme", props: %{brightness: :dark}}} =
               Template.to_widget(~s(<Theme brightness="dark"></Theme>), widgets: Widgets.core())

      assert {:error, [%{reason: :invalid_attribute_value}]} =
               Template.to_widget(~s(<Theme overrides="{}"></Theme>), widgets: Widgets.core())
    end
  end

  describe "HTML" do
    test "the acceptance override renders exactly (snapshot)" do
      html = html!(theme(overrides: @override))

      assert html ==
               ~s(<div class="lvn-theme" style="--lvn-light-color-primary:#00507a"><span class="lvn-text">Hi</span></div>)

      assert_snapshot(html, "theme_override")
    end

    test "brightness: :dark adds data-lvn-brightness after style (snapshot)" do
      html = html!(theme(overrides: @override, brightness: :dark))

      assert html ==
               ~s(<div class="lvn-theme" style="--lvn-light-color-primary:#00507a" data-lvn-brightness="dark"><span class="lvn-text">Hi</span></div>)

      assert_snapshot(html, "theme_override_dark")
    end

    test "no overrides and :inherit under :system give a bare div; an id is kept" do
      assert html!(theme([])) == ~s(<div class="lvn-theme"><span class="lvn-text">Hi</span></div>)

      assert html!(Widget.new("Theme", [id: "t"], [])) == ~s(<div id="t" class="lvn-theme"></div>)
    end

    test "a nested :inherit theme writes the brightness forced above it (Option 5A)" do
      tree = theme([brightness: :dark], [theme([], [theme(brightness: :light)])])

      assert html!(tree) ==
               ~s(<div class="lvn-theme" data-lvn-brightness="dark">) <>
                 ~s(<div class="lvn-theme" data-lvn-brightness="dark">) <>
                 ~s(<div class="lvn-theme" data-lvn-brightness="light">) <>
                 ~s(<span class="lvn-text">Hi</span></div></div></div>)

      {:ok, app_dark} = Theme.new(brightness: :dark)

      assert html!(theme([]), theme: app_dark) ==
               ~s(<div class="lvn-theme" data-lvn-brightness="dark"><span class="lvn-text">Hi</span></div>)
    end

    test "style holds only the overridden tokens, in the theme_attrs/1 order, in rem" do
      overrides = %{
        spacing: %{xl: 40, xs: 2},
        typography: %{caption: %{line_height: 2}, body: %{size: 18}, font_family: "Inter"},
        colors: %{dark: %{error: "#FFB4AB"}, light: %{text: "#123456"}}
      }

      assert html!(theme(overrides: overrides)) =~
               ~s(style="--lvn-light-color-text:#123456;--lvn-dark-color-error:#ffb4ab;) <>
                 ~s(--lvn-font-family:Inter;--lvn-text-body-size:1.125rem;) <>
                 ~s(--lvn-text-caption-line-height:2;--lvn-space-xs:0.125rem;) <>
                 ~s(--lvn-space-xl:2.5rem")
    end

    test "a token equal to the inherited value is still written, because it was set" do
      assert html!(theme(overrides: %{spacing: %{m: 16}})) =~ ~s(style="--lvn-space-m:1rem")
    end

    test "a nil font family writes initial, so the stylesheet fallback applies" do
      {:ok, app} = Theme.new(typography: %{monospace_family: "Fira Code"})

      assert html!(theme(overrides: %{typography: %{monospace_family: nil}}), theme: app) =~
               ~s(style="--lvn-font-family-mono:initial")
    end
  end

  describe "render errors" do
    test ":too_many_children for two children, text or widget" do
      for children <- [[text(), text()], ["a", "b"]] do
        assert {:error, [%{path: [], field: :children, reason: :too_many_children}]} =
                 HTMLRenderer.render(theme([], children), [])
      end
    end

    test ":invalid_theme_override wraps the Theme errors" do
      for {overrides, field, reason} <- [
            {%{brightness: :dark}, [:brightness], :unknown_token},
            {%{colors: %{light: %{text: "red"}}}, [:colors, :light, :text], :invalid_color},
            {%{spacing: %{m: -4}}, [:spacing, :m], :out_of_range}
          ] do
        assert {:error,
                [
                  %{
                    path: [0],
                    field: :props,
                    reason: :invalid_theme_override,
                    prop: :overrides,
                    errors: [%{field: ^field, reason: ^reason}]
                  }
                ]} =
                 HTMLRenderer.render(Widget.new("Column", [], [theme(overrides: overrides)]), [])
      end
    end

    test ":too_many_children comes before :invalid_theme_override" do
      assert {:error, [%{reason: :too_many_children}, %{reason: :invalid_theme_override}]} =
               HTMLRenderer.render(theme([overrides: %{x: 1}], [text(), text()]), [])
    end

    test ":insufficient_contrast for a token the override sets (1.4.3)" do
      assert {:error, errors} =
               HTMLRenderer.render(theme(overrides: %{colors: %{dark: %{text: "#777777"}}}), [])

      assert [
               %{
                 path: [],
                 field: :props,
                 reason: :insufficient_contrast,
                 prop: :overrides,
                 variant: :dark,
                 pair: {:text, :background},
                 ratio: ratio
               }
               | _
             ] = errors

      assert ratio < 4.5
    end

    test ":insufficient_contrast when the failing token comes from an ancestor Theme (1.4.3)" do
      inner = theme(overrides: %{colors: %{light: %{text: "#6b6b6b"}}})
      outer = theme([overrides: %{colors: %{light: %{background: "#dddddd"}}}], [inner])

      # Alone, the inner override passes.
      assert {:ok, _state} = HTMLRenderer.render(inner, [])

      assert {:error,
              [
                %{
                  path: [0],
                  reason: :insufficient_contrast,
                  variant: :light,
                  pair: {:text, :background}
                }
              ]} = HTMLRenderer.render(outer, [])
    end

    # Audit R-035: primary and border on surface were not checked, so these
    # overrides rendered primary text, fills and outlines below the minimum
    # inside surface containers.
    test ":insufficient_contrast for primary or border on surface (1.4.3, 1.4.11)" do
      for {token, color, pair} <- [
            {:primary, "#767676", {:primary, :surface}},
            {:border, "#8f8f8f", {:border, :surface}}
          ] do
        tree = theme(overrides: %{colors: %{light: %{token => color}}})

        assert {:error, [%{path: [], reason: :insufficient_contrast, pair: ^pair} | _]} =
                 HTMLRenderer.render(tree, [])
      end
    end

    test "the app theme is the ancestor at the root" do
      {:ok, app} = Theme.new(colors: %{light: %{background: "#dddddd"}})
      inner = theme(overrides: %{colors: %{light: %{text: "#6b6b6b"}}})

      assert {:error, [%{path: [], reason: :insufficient_contrast}]} =
               HTMLRenderer.render(inner, theme: app)
    end

    test "after a bad override the subtree is checked against the parent, so one error" do
      bad = theme([overrides: %{colors: %{light: %{text: "red"}}}], [theme(overrides: %{})])

      assert {:error, [%{path: [], reason: :invalid_theme_override}]} =
               HTMLRenderer.render(bad, [])
    end

    test "both variants are checked even under a forced brightness" do
      tree = theme(overrides: %{colors: %{dark: %{text: "#777777"}}}, brightness: :light)
      assert {:error, [%{variant: :dark} | _]} = HTMLRenderer.render(tree, [])
    end

    test "TestRenderer returns the same errors with the same fields and paths" do
      trees = [
        theme([], [text(), text()]),
        Widget.new("Column", [], [theme(overrides: %{spacing: %{m: -4}})]),
        theme([overrides: %{colors: %{light: %{background: "#dddddd"}}}], [
          theme(overrides: %{colors: %{light: %{text: "#6b6b6b"}}})
        ])
      ]

      for tree <- trees do
        assert {:error, html_errors} = HTMLRenderer.render(tree, [])
        assert {:error, test_errors} = TestRenderer.render(tree, defs: Widgets.core())
        assert {:error, ^test_errors} = TestRenderer.render(tree, [])
        assert test_errors == html_errors
      end
    end
  end

  describe "accessibility" do
    defp state!(tree, opts \\ []) do
      {:ok, state} = TestRenderer.render(tree, Keyword.put(opts, :defs, Widgets.core()))
      state
    end

    defp info(state, id), do: Enum.find(TestRenderer.accessibility(state), &(&1.id == id))

    test "the child's role, name and assert_accessible/1 result are the same with and without the wrapper (1.3.1, 4.1.2)" do
      child =
        Widget.new("Column", [], [
          Widget.new("Text", [id: "title"], ["Settings"]),
          Widget.new("Button", id: "save", label: "Save", events: [on_press: "save"]),
          Widget.new("Switch", id: "wifi", label: "Wi-Fi", events: [on_change: "wifi"])
        ])

      bare = state!(child)
      wrapped = state!(theme([overrides: @override, brightness: :dark], [child]))

      assert assert_accessible(bare) == bare
      assert assert_accessible(wrapped) == wrapped
      assert accessibility_problems(wrapped) == accessibility_problems(bare)

      for id <- ~w(title save wifi) do
        a = info(bare, id)
        b = info(wrapped, id)

        assert {b.role, b.name, b.value, b.state, b.hidden} ==
                 {a.role, a.name, a.value, a.state, a.hidden}
      end

      assert %{role: :generic, name: nil, hidden: false} =
               Enum.find(TestRenderer.accessibility(wrapped), &(&1.type == "Theme"))
    end

    test "the theme snapshots have no ARIA, tabindex, key handler or hotkey (4.1.2, 2.1.1)" do
      alias LiveViewNative.UI.Snapshot

      snapshots = Enum.filter(Snapshot.all(), fn {name, _html} -> name =~ ~r/^theme_/ end)
      assert Enum.map(snapshots, &elem(&1, 0)) == ["theme_override", "theme_override_dark"]

      for {name, html} <- snapshots do
        for word <- ~w(role= aria- tabindex onkey accesskey phx-key) do
          refute html =~ word, name
        end
      end
    end

    test "the wrapper adds no role, aria-*, tabindex or key handler, and keeps the tab order (2.1.1, 2.4.3)" do
      inputs =
        Widget.new("Row", [], [
          Widget.new("Button", id: "a", label: "A", events: [on_press: "a"]),
          dark_switch()
        ])

      wrapped =
        html!(theme([overrides: @override, brightness: :dark], [inputs]), keymap: go_keymap())

      bare = html!(inputs, keymap: go_keymap())

      [opening] = Regex.run(~r/^<div class="lvn-theme"[^>]*>/, wrapped)
      refute opening =~ ~r/role=|aria-|tabindex|phx-|onkey/

      assert String.trim_leading(wrapped, opening) == bare <> "</div>"

      ids = fn html ->
        html
        |> Floki.parse_fragment!()
        |> Floki.find("button, input")
        |> Enum.flat_map(&Floki.attribute(&1, "id"))
      end

      assert ids.(wrapped) == ids.(bare)
    end

    test "a Switch with an action inside a Theme keeps aria-keyshortcuts and the lvn-hotkey hint (2.1.4)" do
      html = html!(theme([brightness: :dark], [dark_switch()]), keymap: go_keymap())
      doc = Floki.parse_fragment!(html)

      assert Floki.attribute(doc, "input#dark-mode", "aria-keyshortcuts") == ["Control+G"]
      assert html =~ ~s(<kbd class="lvn-hotkey" aria-hidden="true">Ctrl+G</kbd>)
    end
  end
end
