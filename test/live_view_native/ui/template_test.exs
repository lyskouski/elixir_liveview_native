# A second definition of "Text", used to check that two definitions of one
# type raise. Defined before the test module, because async tests may start
# as soon as their module is compiled.
defmodule LiveViewNative.UI.TemplateTest.OtherText do
  @moduledoc false
  use LiveViewNative.UI.WidgetDef, type: "Text"
  accessibility(role: :text, name: :children)
end

defmodule LiveViewNative.UI.TemplateTest do
  use ExUnit.Case, async: true
  doctest LiveViewNative.UI.Template

  import LiveViewNative.Component, only: [sigil_LVN: 2]

  alias LiveViewNative.UI.{Template, TestWidgets, Widget}

  @widgets TestWidgets.all()

  # The defaults validation fills in on every `Text` (docs/adr/R-024.md).
  @text_defaults [style: :body, weight: :regular, italic: false]

  defp convert(template), do: Template.to_widget(template, widgets: @widgets)

  defp markup(rendered), do: rendered |> Phoenix.HTML.Safe.to_iodata() |> IO.iodata_to_binary()

  defp summary(errors), do: Enum.map(errors, &{&1.path, &1.field, &1.reason, &1[:attribute]})

  # A local function component. `~LVN` calls components with the assigns and
  # the client interface, so it has arity 2.
  defp row(assigns, _interface) do
    ~LVN"""
    <Row spacing="4"><Text>{@title}</Text></Row>
    """
  end

  describe "basics" do
    test "a ~LVN template and the same markup as a binary give equal results" do
      assigns = %{label: "Save"}

      rendered = ~LVN"""
      <Column spacing="8"><Text>Hi</Text><Button id="save" label={@label} /></Column>
      """

      assert {:ok, %Widget{}} = from_rendered = convert(rendered)
      assert convert(markup(rendered)) == from_rendered
    end

    test "raises ArgumentError for programmer errors" do
      assert_raise ArgumentError, ~r/requires the :widgets option/, fn ->
        Template.to_widget("<Text>Hi</Text>", [])
      end

      assert_raise ArgumentError, ~r/:widgets to be a list/, fn ->
        Template.to_widget("<Text>Hi</Text>", widgets: :x)
      end

      assert_raise ArgumentError, ~r/is not a widget definition/, fn ->
        Template.to_widget("<Text>Hi</Text>", widgets: [String])
      end

      assert_raise ArgumentError, ~r/both define type "Text"/, fn ->
        Template.to_widget("<Text>Hi</Text>",
          widgets: [TestWidgets.Text, LiveViewNative.UI.TemplateTest.OtherText]
        )
      end

      assert_raise ArgumentError, ~r/unknown option/, fn ->
        Template.to_widget("<Text>Hi</Text>", widgets: @widgets, strict: true)
      end

      assert_raise ArgumentError, ~r/keyword list/, fn ->
        Template.to_widget("<Text>Hi</Text>", :widgets)
      end

      assert_raise ArgumentError, ~r/Rendered/, fn ->
        Template.to_widget(:not_markup, widgets: @widgets)
      end
    end

    test "bad template input never raises" do
      inputs = [
        "<Column><Text></Column>",
        <<0xFF>>,
        "<Column>" <> <<0xFF>> <> "</Column>",
        "<!doctype html",
        "<Column></Column><Row></Row>",
        "text",
        "",
        "<!-- c -->",
        "<Unknown />",
        ~s(<Column spacing="8px"><Button disabled="yes" variant="huge" /></Column>),
        ~s(<Button label="a" class="x" phx-click="go" />),
        ~s(<Bag a="x" m="{}" l="[]" li="[1]" />),
        "<Column",
        "<Column a=\"",
        "<",
        "</Column>"
      ]

      for input <- inputs do
        assert {:error, [_ | _]} = convert(input), "expected an error for #{inspect(input)}"
      end
    end
  end

  describe "random input" do
    test "random markup fragments never raise" do
      pieces =
        ~w(< > / = " ' ! -- <! <!doctype & &lt; &#39; ; { } - \\ Column Text Button Bag) ++
          [" ", "\n", "label", "disabled", "spacing", "n", "8", "1.5e400", "é", "</", "/>"]

      :rand.seed(:exsss, {4, 0, 4})

      for _ <- 1..3_000 do
        input = Enum.map_join(1..:rand.uniform(16), fn _ -> Enum.random(pieces) end)

        result =
          try do
            convert(input)
          rescue
            exception -> flunk("#{inspect(input)} raised #{Exception.message(exception)}")
          end

        assert match?({:ok, %Widget{}}, result) or match?({:error, [_ | _]}, result),
               "unexpected result for #{inspect(input)}: #{inspect(result)}"
      end
    end
  end

  describe "nesting" do
    test "a three-level template gives the matching tree" do
      assigns = %{}

      rendered = ~LVN"""
      <Column><Row spacing="2"><Text>A</Text><Button label="Go" /></Row><Text>B</Text></Column>
      """

      expected =
        Widget.new("Column", [], [
          Widget.new("Row", [spacing: 2], [
            Widget.new("Text", @text_defaults, ["A"]),
            Widget.new("Button", [label: "Go", disabled: false, variant: :filled], [])
          ]),
          Widget.new("Text", @text_defaults, ["B"])
        ])

      assert convert(rendered) == {:ok, expected}

      {:ok, tree} = convert(rendered)
      [row, text_b] = tree.children
      assert row.type == "Row"
      assert Enum.map(row.children, & &1.type) == ["Text", "Button"]
      assert text_b.children == ["B"]
    end

    test "self-closing and empty elements have no children" do
      assert {:ok, %Widget{type: "Divider", children: []}} = convert("<Divider />")
      assert {:ok, %Widget{type: "Column", children: []}} = convert("<Column></Column>")

      assigns = %{}

      assert {:ok, %Widget{children: [%Widget{type: "Divider", children: []}]}} =
               convert(~LVN"""
               <Column><Divider /></Column>
               """)
    end
  end

  describe "attributes" do
    test "id becomes the widget id, not a prop" do
      assert {:ok, widget} = convert(~s(<Button id="save" label="Save" />))
      assert widget.id == "save"
      refute Map.has_key?(widget.props, :id)
    end

    test "values are converted by the declared type" do
      assert {:ok, button} = convert(~s(<Button label="Save" variant="outlined" width="1.5" />))
      assert button.props.label == "Save"
      assert button.props.variant == :outlined
      assert button.props.width === 1.5

      assert {:ok, button} = convert(~s(<Button label="Save" width="2" />))
      assert button.props.width === 2

      assert {:ok, column} = convert(~s(<Column spacing="8"></Column>))
      assert column.props.spacing === 8

      assert {:ok, bag} = convert(~s(<Bag f="2" n="2.5" s="" x="anything" />))
      assert bag.props == %{f: 2.0, n: 2.5, s: "", x: "anything"}
      assert bag.props.f === 2.0

      assert {:ok, bag} = convert(~s(<Bag f="1.0e20" n="-3" />))
      assert bag.props.f === 1.0e20
      assert bag.props.n === -3
    end

    test "typed values from assigns round-trip" do
      assigns = %{spacing: 8, width: 1.5, variant: :outlined}

      assert {:ok, %Widget{props: %{spacing: 8}, children: [button]}} =
               convert(~LVN"""
               <Column spacing={@spacing}><Button label="x" width={@width} variant={@variant} /></Column>
               """)

      assert button.props.width === 1.5
      assert button.props.variant == :outlined
    end

    test "boolean forms" do
      for form <- ["disabled", ~s(disabled=""), ~s(disabled="true")] do
        assert {:ok, button} = convert(~s(<Button label="a" #{form} />))
        assert button.props.disabled == true, "expected #{form} to give true"
      end

      assert {:ok, button} = convert(~s(<Button label="a" disabled="false" />))
      assert button.props.disabled == false

      assert {:ok, button} = convert(~s(<Button label="a" />))
      assert button.props.disabled == false
    end

    test "boolean assigns render as \"true\" and \"false\"" do
      for value <- [true, false] do
        assigns = %{disabled: value}

        assert {:ok, button} =
                 convert(~LVN"""
                 <Button label="a" disabled={@disabled} />
                 """)

        assert button.props.disabled == value
      end
    end

    test "a nil assign drops the attribute" do
      assigns = %{width: nil}

      assert {:ok, button} =
               convert(~LVN"""
               <Button label="a" width={@width} />
               """)

      refute Map.has_key?(button.props, :width)
    end

    test "dashes in attribute names match underscores in prop names" do
      assert {:ok, %Widget{props: %{font_size: 12}}} = convert(~s(<Text font-size="12">a</Text>))
      assert {:ok, %Widget{props: %{font_size: 12}}} = convert(~s(<Text font_size="12">a</Text>))
    end

    test "two attributes for the same prop give :duplicate_attribute for the later one" do
      assert {:error, [error]} = convert(~s(<Text font-size="12" font_size="14">a</Text>))

      assert {error.path, error.field, error.reason, error.attribute} ==
               {[], :props, :duplicate_attribute, "font_size"}

      assert {:error, [error]} = convert(~s(<Button id="a" id="b" label="x" />))
      assert {error.reason, error.attribute} == {:duplicate_attribute, "id"}
    end

    test "attribute values from assigns arrive decoded" do
      assigns = %{label: ~s(a < b & "c" 'd' > e)}

      assert {:ok, button} =
               convert(~LVN"""
               <Button label={@label} />
               """)

      assert button.props.label == assigns.label
    end

    test "class and phx-click are unknown attributes" do
      assigns = %{}

      rendered = ~LVN"""
      <Column><Text>a</Text><Button label="Save" class="x" /></Column>
      """

      assert {:error, [error]} = convert(rendered)

      assert %{reason: :unknown_attribute, attribute: "class", path: [1], field: :props} =
               error

      rendered = ~LVN"""
      <Column><Text>a</Text><Button label="Save" phx-click="save" /></Column>
      """

      assert {:error, [error]} = convert(rendered)

      assert %{reason: :unknown_attribute, attribute: "phx-click", path: [1], field: :props} =
               error

      assert error.message =~ ~s(attribute "phx-click" is not a prop of "Button")
      assert error.message =~ ":label"
    end

    test "values that do not convert give :invalid_attribute_value" do
      cases = [
        {~s(<Column spacing="8px"></Column>), "spacing"},
        {~s(<Column spacing=""></Column>), "spacing"},
        {~s(<Column spacing="1.0"></Column>), "spacing"},
        {~s(<Button label="a" disabled="yes" />), "disabled"},
        {~s(<Button label="a" disabled="1" />), "disabled"},
        {~s(<Button label="a" variant="huge" />), "variant"},
        {~s(<Button label="a" width="wide" />), "width"},
        {~s(<Bag f="x" />), "f"},
        {~s(<Bag n="" />), "n"}
      ]

      for {input, attribute} <- cases do
        assert {:error, [error]} = convert(input)

        assert {error.path, error.field, error.reason, error.attribute} ==
                 {[], :props, :invalid_attribute_value, attribute},
               "unexpected error for #{input}"
      end

      assert {:error, [error]} =
               convert(~s(<Column><Divider /><Column spacing="8px"></Column></Column>))

      assert {error.path, error.reason, error.attribute} ==
               {[1], :invalid_attribute_value, "spacing"}
    end

    test "props of types that cannot be set from a template give :invalid_attribute_value" do
      assert {:error, errors} = convert(~s(<Bag a="x" m="{}" l="[]" li="[1,2]" />))

      assert summary(errors) == [
               {[], :props, :invalid_attribute_value, "a"},
               {[], :props, :invalid_attribute_value, "m"},
               {[], :props, :invalid_attribute_value, "l"},
               {[], :props, :invalid_attribute_value, "li"}
             ]

      assert Enum.at(errors, 3).message =~ "{:list, :integer}"
    end

    test "an unknown tag is reported and its children are still converted" do
      assert {:error, errors} =
               convert(
                 ~s(<Column><Text>a</Text><Unknown x="1"><Column spacing="z"></Column></Unknown></Column>)
               )

      assert summary(errors) == [
               {[1], :type, :unknown_widget_type, nil},
               {[1, 0], :props, :invalid_attribute_value, "spacing"}
             ]

      assert hd(errors).message =~ ~s(no widget definition for type "Unknown")
    end

    test "errors from WidgetDef.validate_tree/2 are returned" do
      assert {:error, [error]} = convert(~s(<Column><Button /></Column>))
      assert {error.path, error.reason, error.prop} == {[0], :missing_required_prop, :label}

      assert {:error, [error]} =
               convert(~s(<Column><Text id="a">x</Text><Text id="a">y</Text></Column>))

      assert {error.path, error.reason} == {[1], :duplicate_id}
    end

    test "all conversion errors are returned in pre-order" do
      assigns = %{}

      rendered = ~LVN"""
      <Column><Row><Button label="a" class="x" /></Row><Row spacing="wide"></Row><Text><Bogus /></Text></Column>
      """

      assert {:error, errors} = convert(rendered)

      assert summary(errors) == [
               {[0, 0], :props, :unknown_attribute, "class"},
               {[1], :props, :invalid_attribute_value, "spacing"},
               {[2, 0], :type, :unknown_widget_type, nil}
             ]
    end
  end

  describe "text" do
    test "text is a binary child" do
      assert {:ok, %Widget{children: ["Hello"]}} = convert("<Text>Hello</Text>")
    end

    test "interpolated text arrives as one binary" do
      assigns = %{name: "Ann"}

      assert {:ok, %Widget{children: ["Hello Ann!"]}} =
               convert(~LVN"""
               <Text>Hello {@name}!</Text>
               """)
    end

    test "mixed content keeps order and is not trimmed" do
      assert {:ok,
              %Widget{children: ["Before", %Widget{type: "Text", children: ["In"]}, "After"]}} =
               convert("<Column>Before<Text>In</Text>After</Column>")

      assert {:ok, %Widget{children: [" a b "]}} = convert("<Text> a b </Text>")
    end

    test "whitespace-only text and comments give no children" do
      assert {:ok, %Widget{children: [%Widget{type: "Text"}, %Widget{type: "Divider"}]}} =
               convert("""
               <Column>
                 <!-- a comment -->
                 <Text>x</Text>
                 <Divider />
               </Column>
               """)
    end

    test "text from an assign arrives decoded" do
      assigns = %{text: "1 < 2 > 0 & done"}

      assert {:ok, %Widget{children: ["1 < 2 > 0 & done"]}} =
               convert(~LVN"""
               <Text>{@text}</Text>
               """)
    end
  end

  describe "comprehensions and conditionals" do
    test ":for gives one child per item in order" do
      assigns = %{items: ["a", "b", "c"]}

      assert {:ok, tree} =
               convert(~LVN"""
               <Column><Text :for={item <- @items}>{item}</Text></Column>
               """)

      assert Enum.map(tree.children, &{&1.type, &1.children}) ==
               [{"Text", ["a"]}, {"Text", ["b"]}, {"Text", ["c"]}]
    end

    test "an empty comprehension gives no children" do
      assigns = %{items: []}

      assert {:ok, %Widget{type: "Column", children: []}} =
               convert(~LVN"""
               <Column><Text :for={item <- @items}>{item}</Text></Column>
               """)
    end

    test "nested comprehensions give a two-level tree" do
      assigns = %{rows: [["a", "b"], ["c"]]}

      assert {:ok, tree} =
               convert(~LVN"""
               <Column><Row :for={cells <- @rows}><Text :for={cell <- cells}>{cell}</Text></Row></Column>
               """)

      expected =
        Widget.new("Column", [], [
          Widget.new("Row", [], [
            Widget.new("Text", @text_defaults, ["a"]),
            Widget.new("Text", @text_defaults, ["b"])
          ]),
          Widget.new("Row", [], [Widget.new("Text", @text_defaults, ["c"])])
        ])

      assert tree == expected
    end

    test "<%= for %> gives the same tree as :for" do
      assigns = %{items: ["a", "b"]}

      eex = ~LVN"""
      <Column><%= for item <- @items do %><Text>{item}</Text><% end %></Column>
      """

      attr = ~LVN"""
      <Column><Text :for={item <- @items}>{item}</Text></Column>
      """

      assert {:ok, tree} = convert(attr)
      assert convert(eex) == {:ok, tree}
      assert length(tree.children) == 2
    end

    test ":if and <%= if %> give the same trees" do
      for show <- [true, false] do
        assigns = %{show: show}

        attr = ~LVN"""
        <Column><Text :if={@show}>yes</Text><Divider /></Column>
        """

        eex = ~LVN"""
        <Column><%= if @show do %><Text>yes</Text><% end %><Divider /></Column>
        """

        assert {:ok, tree} = convert(attr)
        assert convert(eex) == {:ok, tree}

        types = Enum.map(tree.children, & &1.type)
        assert types == if(show, do: ["Text", "Divider"], else: ["Divider"])
      end
    end

    test "generated ids are unique, and a repeated id gives :duplicate_id" do
      assigns = %{items: ["a", "b"]}

      assert {:ok, tree} =
               convert(~LVN"""
               <Column><Text :for={item <- @items} id={"item-#{item}"}>{item}</Text></Column>
               """)

      assert Enum.map(tree.children, & &1.id) == ["item-a", "item-b"]

      assigns = %{items: ["a", "a"]}

      assert {:error, [error]} =
               convert(~LVN"""
               <Column><Text :for={item <- @items} id={"item-#{item}"}>{item}</Text></Column>
               """)

      assert {error.path, error.reason} == {[1], :duplicate_id}
    end

    test "a function component is converted to the widgets it renders" do
      assigns = %{}

      assert {:ok, tree} =
               convert(~LVN"""
               <Column><.row title="One" /><.row title="Two" /></Column>
               """)

      expected =
        Widget.new("Column", [], [
          Widget.new("Row", [spacing: 4], [Widget.new("Text", @text_defaults, ["One"])]),
          Widget.new("Row", [spacing: 4], [Widget.new("Text", @text_defaults, ["Two"])])
        ])

      assert tree == expected
    end
  end

  describe "root and parse errors" do
    test "anything but one root element gives a single :invalid_root" do
      for input <- [
            "<Column></Column><Row></Row>",
            "<Column></Column>text",
            "text<Column></Column>",
            "only text",
            "",
            "<!-- c -->",
            "  \n  "
          ] do
        assert {:error, [error]} = convert(input)

        assert {error.path, error.field, error.reason, error.attribute, error.range} ==
                 {[], :type, :invalid_root, nil, nil},
               "unexpected result for #{inspect(input)}"
      end
    end

    test "malformed markup gives a single :parse_error with a range" do
      assert {:error, [error]} = convert("<Column><Text></Column>")
      assert {error.path, error.field, error.reason} == {[], :type, :parse_error}
      assert error.range != nil
      assert error.attribute == nil
    end

    test "content after a stray closing tag or /> at the top level is not dropped" do
      for input <- [
            "<Column></Column></Row><Text>lost</Text>",
            "<Column></Column></Column>",
            "<Column></Column>/>text",
            "<Column><Text>a</Text></Column>\n</Column>\n"
          ] do
        assert {:error, [error]} = convert(input), "expected an error for #{inspect(input)}"
        assert {error.path, error.field, error.reason} == {[], :type, :parse_error}
        assert error.range != nil
        assert String.starts_with?(error.message, "widget at path ")
      end
    end

    test "markup that ends early gives a :parse_error" do
      for input <- ["<Column>", "<Column", "<Column a=\"x", "<!-- c", "<Column><Text>a"] do
        assert {:error, [error]} = convert(input), "expected an error for #{inspect(input)}"
        assert error.reason == :parse_error
      end
    end

    test "out-of-range numbers do not raise" do
      big = String.duplicate("9", 400)
      assert {:ok, bag} = convert(~s(<Bag n="#{big}" />))
      assert bag.props.n == String.to_integer(big)

      for {input, attribute} <- [
            {~s(<Bag f="1.0e400" />), "f"},
            {~s(<Bag n="1.0e400" />), "n"},
            {~s(<Bag f="#{big}" />), "f"}
          ] do
        assert {:error, [error]} = convert(input), "expected an error for #{input}"
        assert {error.reason, error.attribute} == {:invalid_attribute_value, attribute}
      end
    end

    test "invalid UTF-8 and parser crashes give a :parse_error" do
      for input <- [<<0xFF>>, "<!doctype html"] do
        assert {:error, [error]} = convert(input)
        assert error.reason == :parse_error
        assert error.range == [start: [line: 1, column: 1], end: [line: 1, column: 1]]
      end
    end

    test "every message starts with \"widget at path \"" do
      inputs = [
        "<Column><Text></Column>",
        <<0xFF>>,
        "<!doctype html",
        "<Column></Column><Row></Row>",
        "<Unknown />",
        ~s(<Text font-size="1" font_size="2">a</Text>),
        ~s(<Column spacing="8px"><Button disabled="yes" variant="huge" class="x" /></Column>),
        ~s(<Bag a="x" />),
        "<Column><Button /></Column>",
        ~s(<Column><Text id="a">x</Text><Text id="a">y</Text></Column>)
      ]

      for input <- inputs do
        assert {:error, [_ | _] = errors} = convert(input)

        for error <- errors do
          assert is_binary(error.message) and error.message != ""
          assert String.starts_with?(error.message, "widget at path "), error.message
        end
      end
    end
  end

  describe "accessibility" do
    test "the accessible name survives conversion" do
      assert {:ok, button} = convert(~s(<Button label="Save" />))
      assert TestWidgets.Button.__widget_def__().accessibility.name == {:prop, :label}
      assert button.props.label == "Save"

      assert {:ok, text} = convert("<Text>Total: 5</Text>")
      assert TestWidgets.Text.__widget_def__().accessibility.name == :children
      assert text.children == ["Total: 5"]
    end

    test "state survives conversion" do
      assert {:ok, button} = convert(~s(<Button label="Save" disabled />))

      assert TestWidgets.Button.__widget_def__().accessibility.state ==
               %{disabled: {:prop, :disabled}}

      assert button.props.disabled == true
    end

    test "reading order is the template order" do
      assigns = %{items: ["first", "second", "third"]}

      assert {:ok, tree} =
               convert(~LVN"""
               <Column><Text>title</Text><Button :for={item <- @items} label={item} /><Divider /></Column>
               """)

      assert Enum.map(tree.children, &(&1.props[:label] || &1.type)) ==
               ["Text", "first", "second", "third", "Divider"]
    end
  end

  describe "events" do
    alias LiveViewNative.UI.Widgets

    defp convert_core(template), do: Template.to_widget(template, widgets: Widgets.core())

    test "a declared event attribute becomes an entry in events, not a prop" do
      for attr <- ["on_press", "on-press"] do
        assert {:ok, button} = convert_core(~s(<Button id="inc" label="+" #{attr}="inc" />))
        assert button.events == %{on_press: "inc"}
        refute Map.has_key?(button.props, :on_press)
        assert button.props.label == "+"
      end
    end

    test "events also work with the test widgets" do
      assert {:ok, button} = convert(~s(<Button id="b" label="+" on_press="go" />))
      assert button.events == %{on_press: "go"}
    end

    test "an empty handler gives :invalid_attribute_value" do
      assert {:error, [error]} = convert_core(~s(<Button id="inc" label="+" on_press="" />))

      assert %{reason: :invalid_attribute_value, attribute: "on_press", path: [], field: :props} =
               error

      assert error.message =~ "non-empty handler name for event :on_press"
    end

    test "the same event twice gives :duplicate_attribute for the later one" do
      assert {:error, [error]} =
               convert_core(~s(<Button id="inc" label="+" on_press="a" on-press="b" />))

      assert %{reason: :duplicate_attribute, attribute: "on-press"} = error
      assert error.message =~ "event :on_press"
    end

    test "phx-click is still an unknown attribute" do
      assert {:error, [error]} = convert_core(~s(<Button id="inc" label="+" phx-click="x" />))
      assert %{reason: :unknown_attribute, attribute: "phx-click"} = error
      assert error.message =~ ":on_press"
      assert error.message =~ "not phx-*"
    end

    test "an event a widget does not declare is an unknown attribute" do
      assert {:error, [error]} = convert_core(~s(<Text id="t" on_press="x">a</Text>))
      assert %{reason: :unknown_attribute, attribute: "on_press"} = error
    end

    test "~LVN with a dynamic handler keeps the handler" do
      assigns = %{h: "save"}

      assert {:ok, tree} =
               convert_core(~LVN"""
               <Column><Button id="s" label="Save" on_press={@h} /></Column>
               """)

      assert [%Widget{events: %{on_press: "save"}}] = tree.children
    end

    test "a widget without event attributes has no events" do
      assert {:ok, button} = convert_core(~s(<Button id="b" label="+" />))
      assert button.events == %{}
    end

    test "an undeclared on_* attribute creates no atom" do
      name = "on_zz" <> Integer.to_string(System.unique_integer([:positive]))
      assert_raise ArgumentError, fn -> String.to_existing_atom(name) end

      assert {:error, [%{reason: :unknown_attribute}]} =
               convert_core(~s(<Button id="b" label="+" #{name}="x" />))

      assert_raise ArgumentError, fn -> String.to_existing_atom(name) end
    end

    test "__convert_value__/3 never raises and returns :error for non-binaries" do
      assert Template.__convert_value__(:integer, "on_change", "8") == {:ok, 8}
      assert Template.__convert_value__(:integer, "on_change", "x") == :error
      assert Template.__convert_value__(:integer, "on_change", %{}) == :error
      assert Template.__convert_value__(:string, "on_change", nil) == :error
      assert Template.__convert_value__(:float, "on_change", "1.0e400") == :error
      assert Template.__convert_value__(:boolean, "on_change", "on_change") == {:ok, true}
      assert Template.__convert_value__({:one_of, [:a, :b]}, "on_change", "b") == {:ok, :b}
      assert Template.__convert_value__(:map, "on_change", "{}") == :error
    end

    test "{:or, types} tries each type in order (R-029)" do
      space = {:or, [:integer, {:one_of, [:xs, :s, :m, :l, :xl]}]}

      assert Template.__convert_value__(space, "spacing", "16") == {:ok, 16}
      assert Template.__convert_value__(space, "spacing", "m") == {:ok, :m}
      assert Template.__convert_value__(space, "spacing", "huge") == :error
      assert Template.__convert_value__({:or, [:atom, :map]}, "x", "a") == :error
      assert Template.__convert_value__({:or, [:atom, :string]}, "x", "a") == {:ok, "a"}
    end

    test "spacing on Column and Row takes an integer or a token from a template (R-029)" do
      core = LiveViewNative.UI.Widgets.core()

      assert {:ok, %Widget{props: %{spacing: 16}}} =
               Template.to_widget(~s(<Column spacing="16"></Column>), widgets: core)

      assert {:ok, %Widget{props: %{spacing: :m}}} =
               Template.to_widget(~s(<Row spacing="m"></Row>), widgets: core)

      assert {:ok, %Widget{props: %{padding: :xl, padding_x: 4.5}}} =
               Template.to_widget(~s(<Padding padding="xl" padding_x="4.5"></Padding>),
                 widgets: core
               )

      assert {:error,
              [%{reason: :invalid_attribute_value, attribute: "spacing", message: message}]} =
               Template.to_widget(~s(<Column spacing="huge"></Column>), widgets: core)

      assert message =~ ~s(must be a whole integer such as "8", or must be one of)
    end
  end
end

defmodule LiveViewNative.UI.TemplateAtomTest do
  # Synchronous, so that no other test creates atoms during the measurement.
  use ExUnit.Case, async: false

  alias LiveViewNative.UI.{Template, TestWidgets}

  defp markup_with_new_attributes(count) do
    attrs =
      Enum.map_join(1..count, " ", fn _ ->
        name = "x-#{System.unique_integer([:positive])}"
        value = "v-#{System.unique_integer([:positive])}"
        ~s(#{name}="#{value}")
      end)

    ~s(<Button label="a" #{attrs} />)
  end

  test "template input creates no atoms" do
    widgets = TestWidgets.all()

    # Warm up, so lazily loaded modules and their atoms already exist.
    {:error, _} = Template.to_widget(markup_with_new_attributes(100), widgets: widgets)

    markup = markup_with_new_attributes(100)
    before = :erlang.system_info(:atom_count)
    result = Template.to_widget(markup, widgets: widgets)
    after_count = :erlang.system_info(:atom_count)

    assert after_count == before
    assert {:error, errors} = result
    assert length(errors) == 100
    assert Enum.all?(errors, &(&1.reason == :unknown_attribute))
  end
end
