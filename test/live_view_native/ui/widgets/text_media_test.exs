defmodule LiveViewNative.UI.Widgets.TextMediaTest do
  # Text styles, RichText and Span, Image and Icon (docs/adr/R-024.md):
  # definitions, template use, exact HTML, render errors, accessibility,
  # keyboard and hotkeys.
  use ExUnit.Case, async: true

  import LiveViewNative.Component, only: [sigil_LVN: 2]
  import LiveViewNative.UI.Test, only: [assert_widget: 2]

  alias LiveViewNative.UI.{HTMLRenderer, Icons, Template, TestRenderer, Widget, Widgets}
  alias LiveViewNative.UI.Widgets.{Icon, Image, RichText, Span, Text}

  @modules [Text, RichText, Span, Image, Icon]
  @styles [:display, :headline, :title, :body, :label, :caption]
  @fits [:contain, :cover, :fill, :none, :scale_down]
  @close ~s(<path d="M18 6 6 18" /><path d="m6 6 12 12" />)
  @evil "<b>&\""
  @evil_escaped "&lt;b&gt;&amp;&quot;"

  defp html!(tree) do
    assert {:ok, html} = HTMLRenderer.render_to_string(tree)
    html
  end

  defp errors!(tree) do
    assert {:error, errors} = HTMLRenderer.render_to_string(tree)
    errors
  end

  defp summary(errors), do: Enum.map(errors, &{&1.path, &1.field, &1.reason, &1[:prop]})

  defp text(props \\ [], children \\ ["Hi"]), do: Widget.new("Text", props, children)
  defp span(props, children), do: Widget.new("Span", props, children)
  defp rich(props \\ [], children), do: Widget.new("RichText", props, children)
  defp image(props), do: Widget.new("Image", props)
  defp icon(props), do: Widget.new("Icon", props)

  defp state(tree) do
    {:ok, state} = TestRenderer.render(tree, defs: Widgets.core())
    state
  end

  describe "definitions" do
    test "Text keeps font_size first and adds style, weight, italic and align" do
      props = Text.__widget_def__().props

      assert Enum.map(props, &{&1.name, &1.type, &1.default}) == [
               {:font_size, :integer, nil},
               {:style, {:one_of, @styles}, :body},
               {:weight, {:one_of, [:regular, :medium, :bold]}, :regular},
               {:italic, :boolean, false},
               {:align, {:one_of, [:start, :center, :end, :justify]}, nil}
             ]
    end

    test "RichText, Span, Image and Icon declare their props in order" do
      names = fn module -> Enum.map(module.__widget_def__().props, & &1.name) end

      assert names.(RichText) == [:style, :align]
      assert names.(Span) == [:weight, :italic, :monospace]
      assert names.(Image) == [:asset, :url, :alt, :decorative, :fit, :width, :height]
      assert names.(Icon) == [:name, :label, :decorative, :size]

      assert Image.validate_props(%{}) == {:ok, %{decorative: false, fit: :contain}}

      assert Span.validate_props(%{}) ==
               {:ok, %{weight: :regular, italic: false, monospace: false}}

      assert Icon.validate_props(%{name: "close"}) ==
               {:ok, %{name: "close", decorative: false, size: 24}}
    end

    test "Text.validate_props/1 fills the defaults and keeps font_size working" do
      assert Text.validate_props(%{}) == {:ok, %{style: :body, weight: :regular, italic: false}}

      assert Text.validate_props(%{font_size: 20}) ==
               {:ok, %{font_size: 20, style: :body, weight: :regular, italic: false}}

      assert {:error, [%{reason: :invalid_prop_value, prop: :style}]} =
               Text.validate_props(%{style: :huge})
    end

    test "Icon rejects a name that is not bundled and requires one" do
      assert {:error, [%{reason: :invalid_prop_value, prop: :name}]} =
               Icon.validate_props(%{name: "no_such_icon"})

      assert {:error, [%{reason: :missing_required_prop, prop: :name}]} = Icon.validate_props(%{})
    end

    test "accessibility declarations" do
      a11y = fn module -> module.__widget_def__().accessibility end

      assert a11y.(Text) == %{
               decorative: false,
               role: :text,
               name: :children,
               value: nil,
               state: %{}
             }

      assert a11y.(RichText) == %{
               decorative: false,
               role: :text,
               name: :text_content,
               value: nil,
               state: %{}
             }

      assert a11y.(Span) == %{
               decorative: false,
               role: :generic,
               name: nil,
               value: nil,
               state: %{}
             }

      assert a11y.(Image) == %{
               decorative: false,
               role: :image,
               name: {:prop, :alt},
               value: nil,
               state: %{},
               hidden: {:prop, :decorative}
             }

      assert a11y.(Icon) == %{
               decorative: false,
               role: :image,
               name: {:prop, :label},
               value: nil,
               state: %{},
               hidden: {:prop, :decorative}
             }
    end

    test "core/0 has SafeArea, RichText, Span, Image, Icon in order (R-025 adds five buttons after them)" do
      assert Enum.slice(Widgets.core(), 20, 5) == [Widgets.SafeArea, RichText, Span, Image, Icon]
    end

    test "templates convert style, bare decorative and integer sizes" do
      assigns = %{}

      rendered = ~LVN"""
      <Column><Text style="title" weight="bold">Hi</Text><Image asset="a.png" decorative width="120" /><Icon name="close" label="Close" size="16" /></Column>
      """

      assert {:ok, %Widget{children: [text, image, icon]}} =
               Template.to_widget(rendered, widgets: Widgets.core())

      assert text.props.style == :title
      assert text.props.weight == :bold
      assert image.props.decorative == true
      assert image.props.width == 120
      assert icon.props.size == 16
    end
  end

  describe "HTML for Text" do
    test "a default Text is unchanged" do
      assert html!(text()) == ~s(<span class="lvn-text">Hi</span>)
    end

    test "each style; :body adds no class" do
      for style <- @styles do
        expected =
          if style == :body,
            do: ~s(<span class="lvn-text">Hi</span>),
            else: ~s(<span class="lvn-text lvn-text--#{style}">Hi</span>)

        assert html!(text(style: style)) == expected
      end
    end

    test "weight, italic and align" do
      assert html!(text(weight: :bold)) == ~s(<span class="lvn-text lvn-text--bold">Hi</span>)
      assert html!(text(weight: :medium)) == ~s(<span class="lvn-text lvn-text--medium">Hi</span>)
      assert html!(text(weight: :regular)) == ~s(<span class="lvn-text">Hi</span>)
      assert html!(text(italic: true)) == ~s(<span class="lvn-text lvn-text--italic">Hi</span>)

      assert html!(text(align: :center)) ==
               ~s(<span class="lvn-text lvn-text--align-center">Hi</span>)

      assert html!(text(style: :caption, weight: :bold, italic: true, align: :end)) ==
               ~s(<span class="lvn-text lvn-text--caption lvn-text--bold lvn-text--italic ) <>
                 ~s(lvn-text--align-end">Hi</span>)
    end

    test "font_size overrides the style size" do
      assert html!(text(style: :title, font_size: 20)) ==
               ~s(<span class="lvn-text lvn-text--title" style="font-size:1.25rem">Hi</span>)
    end
  end

  describe "HTML for RichText and Span" do
    test "a paragraph of text and two spans" do
      tree =
        rich(["Hello ", span([weight: :bold], ["bold"]), " and ", span([monospace: true], ["x"])])

      assert html!(tree) ==
               ~s(<p class="lvn-rich-text">Hello <span class="lvn-span lvn-text--bold">bold</span>) <>
                 ~s( and <span class="lvn-span lvn-span--monospace">x</span></p>)
    end

    test "style, align and italic classes" do
      tree = rich([style: :headline, align: :center], [span([italic: true], ["a"])])

      assert html!(tree) ==
               ~s(<p class="lvn-rich-text lvn-text--headline lvn-text--align-center">) <>
                 ~s(<span class="lvn-span lvn-text--italic">a</span></p>)
    end
  end

  describe "HTML for Image" do
    test "an asset and a url, for each fit" do
      for fit <- @fits do
        class = "lvn-image lvn-image--#{String.replace(Atom.to_string(fit), "_", "-")}"

        assert html!(image(asset: "images/logo.png", alt: "Logo", fit: fit)) ==
                 ~s(<img class="#{class}" src="/images/logo.png" alt="Logo">)

        assert html!(image(url: "https://example.com/a.png", alt: "Logo", fit: fit)) ==
                 ~s(<img class="#{class}" src="https://example.com/a.png" alt="Logo">)
      end
    end

    test "the default fit is contain, and scale_down becomes scale-down" do
      assert html!(image(asset: "a.png", alt: "A")) ==
               ~s(<img class="lvn-image lvn-image--contain" src="/a.png" alt="A">)

      assert html!(image(asset: "a.png", alt: "A", fit: :scale_down)) =~ "lvn-image--scale-down"
    end

    test "width and height are written in rem" do
      assert html!(image(asset: "a.png", alt: "A", width: 120)) ==
               ~s(<img class="lvn-image lvn-image--contain" src="/a.png" alt="A" ) <>
                 ~s(style="--lvn-width:7.5rem">)

      assert html!(image(asset: "a.png", alt: "A", width: 120, height: 80)) =~
               ~s(style="--lvn-width:7.5rem;--lvn-height:5rem")
    end

    test "a decorative image gets alt=\"\" and no ARIA" do
      assert html!(image(asset: "bg.png", decorative: true)) ==
               ~s(<img class="lvn-image lvn-image--contain" src="/bg.png" alt="">)
    end

    test "an id comes first" do
      assert html!(image(id: "logo", asset: "a.png", alt: "A")) ==
               ~s(<img id="logo" class="lvn-image lvn-image--contain" src="/a.png" alt="A">)
    end
  end

  describe "HTML for Icon" do
    test "a labelled icon" do
      assert html!(icon(name: "close", label: "Close")) ==
               ~s(<svg class="lvn-icon" viewBox="0 0 24 24" focusable="false" role="img" ) <>
                 ~s(aria-label="Close" style="--lvn-icon-size:1.5rem">#{@close}</svg>)
    end

    test "a decorative icon" do
      assert html!(icon(name: "close", decorative: true, size: 16)) ==
               ~s(<svg class="lvn-icon" viewBox="0 0 24 24" focusable="false" ) <>
                 ~s(aria-hidden="true" style="--lvn-icon-size:1rem">#{@close}</svg>)
    end

    test "the glyph is the bundled markup" do
      assert html!(icon(name: "menu", label: "Menu")) =~ Icons.svg("menu")
    end
  end

  describe "escaping" do
    test "text, alt, label and src are escaped" do
      assert html!(text([], [@evil])) == ~s(<span class="lvn-text">#{@evil_escaped}</span>)
      assert html!(rich([span([], [@evil])])) =~ ">#{@evil_escaped}</span>"
      assert html!(image(asset: "a.png", alt: @evil)) =~ ~s(alt="#{@evil_escaped}")
      assert html!(icon(name: "close", label: @evil)) =~ ~s(aria-label="#{@evil_escaped}")
      assert html!(image(asset: "i/#{@evil}.png", alt: "A")) =~ ~s(src="/i/#{@evil_escaped}.png")

      assert html!(image(url: "https://example.com/a.png?x=1&y=2", alt: "A")) =~
               ~s(src="https://example.com/a.png?x=1&amp;y=2")
    end
  end

  describe "render errors" do
    test "a Span outside a RichText is :not_in_rich_text" do
      assert summary(errors!(span([], ["x"]))) == [{[], :type, :not_in_rich_text, nil}]

      assert summary(errors!(Widget.new("Column", [], [span([], ["x"])]))) ==
               [{[0], :type, :not_in_rich_text, nil}]
    end

    test "a Span with a widget child is :children_not_allowed, once" do
      tree = rich([span([], [text(), text()])])
      assert summary(errors!(tree)) == [{[0], :children, :children_not_allowed, nil}]
    end

    test "a Span in a Span" do
      tree = rich([span([], [span([], ["x"])])])

      assert summary(errors!(tree)) == [
               {[0], :children, :children_not_allowed, nil},
               {[0, 0], :type, :not_in_rich_text, nil}
             ]
    end

    test "a RichText with a Column child is :invalid_rich_text_child" do
      [error] = errors!(rich(["a", Widget.new("Column", [], [])]))
      assert {error.path, error.field, error.reason} == {[], :children, :invalid_rich_text_child}
      assert error.message =~ "child 1 of a RichText is a Column"
    end

    test "invalid image sources" do
      url = "javascript:alert(1)"

      for props <- [
            [asset: "a.png", url: "https://example.com/a.png"],
            [],
            [asset: "/etc/x.png"],
            [asset: "../x.png"],
            [asset: "a\\b.png"],
            [asset: "  "],
            [asset: "\n/example.com/x.png"],
            [asset: "\t/example.com/x.png"],
            [asset: ".\t./x.png"],
            [asset: "images/x\u0000.png"],
            [asset: "http://example.com/a.png"],
            [url: url],
            [url: "data:image/png;base64,AA"],
            [url: "file:///etc/passwd"],
            [url: "//example.com/x.png"],
            [url: "https:///x"]
          ] do
        errors = errors!(image([alt: "A"] ++ props))

        assert summary(errors) == [{[], :props, :invalid_image_source, nil}], inspect(props)
        refute hd(errors).message =~ "javascript"
        refute hd(errors).message =~ "example.com"
      end
    end

    test "an upper-case https scheme is accepted" do
      assert html!(image(url: "HTTPS://example.com/x.png", alt: "A")) =~
               ~s(src="HTTPS://example.com/x.png")
    end

    test "a missing or blank name is :missing_alt" do
      for {tree, prop} <- [
            {image(asset: "a.png"), :alt},
            {image(asset: "a.png", alt: "  "), :alt},
            {icon(name: "close"), :label},
            {icon(name: "close", label: ""), :label}
          ] do
        assert summary(errors!(tree)) == [{[], :props, :missing_alt, prop}]
      end
    end

    test "a decorative widget with a name is :conflicting_alt" do
      assert summary(errors!(image(asset: "a.png", decorative: true, alt: "A"))) ==
               [{[], :props, :conflicting_alt, :alt}]

      assert summary(errors!(icon(name: "close", decorative: true, label: "Close"))) ==
               [{[], :props, :conflicting_alt, :label}]
    end

    test "negative sizes and an icon size of 0 are :out_of_range" do
      assert summary(errors!(image(asset: "a.png", alt: "A", width: -1))) ==
               [{[], :props, :out_of_range, :width}]

      assert summary(errors!(image(asset: "a.png", alt: "A", height: -1))) ==
               [{[], :props, :out_of_range, :height}]

      assert summary(errors!(icon(name: "close", label: "C", size: 0))) ==
               [{[], :props, :out_of_range, :size}]
    end

    test "an Image or Icon with a child is :children_not_allowed" do
      assert summary(errors!(Widget.new("Image", [asset: "a.png", alt: "A"], ["x"]))) ==
               [{[], :children, :children_not_allowed, nil}]

      assert summary(errors!(Widget.new("Icon", [name: "close", label: "C"], [text()]))) ==
               [{[], :children, :children_not_allowed, nil}]
    end
  end

  describe "screen readers (1.1.1, 1.3.1, 4.1.2)" do
    defp a11y_tree do
      Widget.new("Column", [], [
        text([id: "t", style: :headline], ["Title"]),
        rich([id: "r"], ["Hello ", span([id: "s", weight: :bold], ["bold"]), " world"]),
        image(id: "img", asset: "a.png", alt: "Logo"),
        image(id: "deco", asset: "b.png", decorative: true),
        icon(id: "ic", name: "close", label: "Close"),
        icon(id: "dic", name: "close", decorative: true)
      ])
    end

    test "TestRenderer reports roles, names and hidden" do
      by_id = state(a11y_tree()) |> TestRenderer.accessibility() |> Map.new(&{&1.id, &1})

      assert Map.take(by_id["t"], [:role, :name, :hidden]) ==
               %{role: :text, name: "Title", hidden: false}

      assert Map.take(by_id["r"], [:role, :name, :hidden]) ==
               %{role: :text, name: "Hello bold world", hidden: false}

      assert Map.take(by_id["s"], [:role, :hidden]) == %{role: :generic, hidden: false}

      assert Map.take(by_id["img"], [:role, :name, :hidden]) ==
               %{role: :image, name: "Logo", hidden: false}

      assert Map.take(by_id["ic"], [:role, :name, :hidden]) ==
               %{role: :image, name: "Close", hidden: false}

      for id <- ["deco", "dic"] do
        assert Map.take(by_id[id], [:role, :name, :hidden]) ==
                 %{role: nil, name: nil, hidden: true}
      end

      for {_id, info} <- by_id, info.type != "Column" do
        assert info.value == nil
        assert info.state == %{}
      end
    end

    test "assert_widget/2 passes for each report" do
      state = state(a11y_tree())

      assert_widget(state, id: "t", role: :text, name: "Title", value: nil, state: [])
      assert_widget(state, id: "r", role: :text, name: "Hello bold world")
      assert_widget(state, id: "s", role: :generic, name: nil)
      assert_widget(state, id: "img", role: :image, name: "Logo", value: nil)
      assert_widget(state, id: "ic", role: :image, name: "Close")
      assert_widget(state, id: "deco", role: nil, name: nil)
      assert_widget(state, id: "dic", role: nil, name: nil)
    end

    test "the RichText name equals the joined span text and the HTML text" do
      tree = rich([id: "r"], ["Hello ", span([weight: :bold], ["bold"]), " world"])
      [info, _span] = tree |> state() |> TestRenderer.accessibility()

      html_text = tree |> html!() |> Floki.parse_fragment!() |> Floki.find("p") |> Floki.text()

      assert info.name == "Hello bold world"
      assert info.name == html_text
    end

    test "TestRenderer.text/1 lists the span text in tree order" do
      tree = rich(["Hello ", span([], ["bold"]), " world"])
      assert TestRenderer.text(state(tree)) == "Hello  bold  world"
    end

    test "a decorative Image cannot take focus" do
      assert TestRenderer.focus(state(a11y_tree()), "deco") == {:error, :not_focusable}
      assert TestRenderer.focus(state(a11y_tree()), "dic") == {:error, :not_focusable}
      assert {:ok, _state} = TestRenderer.focus(state(a11y_tree()), "img")
    end

    test "native alt, role=img with aria-label, aria-hidden; no ARIA on text" do
      html = html!(a11y_tree())
      doc = Floki.parse_fragment!(html)

      assert Floki.attribute(doc, "img", "alt") == ["Logo", ""]
      assert Floki.attribute(doc, "svg", "role") == ["img"]
      assert Floki.attribute(doc, "svg", "aria-label") == ["Close"]
      assert Floki.attribute(doc, "svg", "aria-hidden") == ["true"]

      for selector <- ["span", "p", "img"], element <- Floki.find(doc, selector) do
        {_tag, attrs, _children} = element
        names = Enum.map(attrs, &elem(&1, 0))
        refute "role" in names
        refute Enum.any?(names, &String.starts_with?(&1, "aria-"))
      end
    end
  end

  describe "keyboard and focus (2.1.1, 2.1.2, 2.4.3, 2.4.7)" do
    test "no tabindex and no phx-* attribute on any of the widgets" do
      for tree <- [
            text(style: :title),
            rich([span([weight: :bold], ["a"])]),
            image(asset: "a.png", alt: "A"),
            image(asset: "a.png", decorative: true),
            icon(name: "close", label: "Close"),
            icon(name: "close", decorative: true)
          ] do
        html = html!(tree)
        refute html =~ "tabindex"
        refute html =~ "phx-"
      end
    end

    test "every icon svg has focusable=\"false\"" do
      for name <- Icons.names() do
        assert html!(icon(name: name, decorative: true)) =~
                 ~s(<svg class="lvn-icon" viewBox="0 0 24 24" focusable="false")
      end
    end

    test "buttons next to the widgets keep tree order" do
      tree =
        Widget.new("Row", [], [
          icon(name: "add", decorative: true),
          Widget.new("Button", id: "first", label: "First"),
          image(asset: "a.png", alt: "A"),
          rich(["x"]),
          Widget.new("Button", id: "second", label: "Second")
        ])

      doc = tree |> html!() |> Floki.parse_fragment!()
      assert Floki.attribute(doc, "button", "id") == ["first", "second"]

      state = state(tree)
      assert {:ok, _} = TestRenderer.focus(state, "first")
      assert {:ok, _} = TestRenderer.focus(state, "second")
    end
  end

  describe "hotkeys (2.1.4)" do
    test "no widget declares an event or an :action prop" do
      for module <- @modules do
        definition = module.__widget_def__()
        assert definition.events == %{}
        refute Enum.any?(definition.props, &(&1.name == :action))
      end
    end
  end

  describe "single code base" do
    test "no widget module or the icon set names a platform" do
      sources = [
        "lib/live_view_native/ui/widgets/text.ex",
        "lib/live_view_native/ui/widgets/rich_text.ex",
        "lib/live_view_native/ui/widgets/span.ex",
        "lib/live_view_native/ui/widgets/image.ex",
        "lib/live_view_native/ui/widgets/icon.ex",
        "lib/live_view_native/ui/icons.ex"
      ]

      for path <- sources do
        refute File.read!(path) =~ ~r/:web\b|:ios\b|:android\b|:macos\b|:windows\b|:linux\b/,
               path
      end
    end
  end
end
