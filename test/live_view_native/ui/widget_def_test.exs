defmodule LiveViewNative.UI.WidgetDefTest.Button do
  use LiveViewNative.UI.WidgetDef, type: "Button"

  prop(:label, :string, required: true)
  prop(:disabled, :boolean, default: false)
  prop(:variant, {:one_of, [:filled, :outlined, :text]}, default: :filled)
  prop(:width, :number)
  event(:on_press)

  accessibility(role: :button, name: {:prop, :label}, state: [disabled: {:prop, :disabled}])
end

defmodule LiveViewNative.UI.WidgetDefTest.Column do
  use LiveViewNative.UI.WidgetDef, type: "Column"

  prop(:spacing, :integer, default: 0, doc: "Space between children.")

  accessibility(role: :generic)
end

defmodule LiveViewNative.UI.WidgetDefTest.OtherColumn do
  use LiveViewNative.UI.WidgetDef, type: "Column"

  accessibility(role: :generic)
end

defmodule LiveViewNative.UI.WidgetDefTest.Card do
  use LiveViewNative.UI.WidgetDef, type: "Card"

  prop(:label, :string, required: true)
  prop(:variant, {:one_of, [:flat, :raised]})
  prop(:title, :string, required: true)

  accessibility(role: :group, name: {:prop, :title})
end

defmodule LiveViewNative.UI.WidgetDefTest.AllTypes do
  use LiveViewNative.UI.WidgetDef, type: "AllTypes"

  prop(:any, :any)
  prop(:string, :string)
  prop(:integer, :integer)
  prop(:float, :float)
  prop(:number, :number)
  prop(:boolean, :boolean)
  prop(:atom, :atom)
  prop(:map, :map)
  prop(:list, :list)
  prop(:integers, {:list, :integer})
  prop(:one_of, {:one_of, [1, "one", :one]})

  accessibility(:decorative)
end

defmodule LiveViewNative.UI.WidgetDefTest do
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.{Widget, WidgetDef}
  alias LiveViewNative.UI.WidgetDefTest.{AllTypes, Button, Card, Column, OtherColumn}

  doctest LiveViewNative.UI.WidgetDef

  @error_keys [:field, :message, :path, :prop, :reason]

  defp summary(error), do: {error.path, error.field, error.reason, error.prop}

  defp single_error(result) do
    assert {:error, [error]} = result
    error
  end

  # Compiles a widget module from source and returns {module_name, message}
  # of the ArgumentError it must raise. Each call needs a unique `name`.
  defp compile_error(name, body, use_opts \\ ~s(, type: "Button")) do
    module = Module.concat(__MODULE__, "Broken" <> name)

    source = """
    defmodule #{inspect(module)} do
      use LiveViewNative.UI.WidgetDef#{use_opts}
      #{body}
    end
    """

    error = assert_raise ArgumentError, fn -> Code.compile_string(source) end
    {inspect(module), error.message}
  end

  describe "__widget_def__/0" do
    test "returns the type and the props in declaration order" do
      assert %{type: "Button", props: props} = Button.__widget_def__()

      assert Enum.map(props, &{&1.name, &1.type, &1.required, &1.default, &1.has_default}) == [
               {:label, :string, true, nil, false},
               {:disabled, :boolean, false, false, true},
               {:variant, {:one_of, [:filled, :outlined, :text]}, false, :filled, true},
               {:width, :number, false, nil, false}
             ]
    end

    test "every prop spec has the documented keys, including :doc" do
      assert [%{doc: "Space between children."}] = Column.__widget_def__().props

      for spec <- Button.__widget_def__().props do
        assert spec |> Map.keys() |> Enum.sort() ==
                 [:default, :doc, :has_default, :name, :required, :type]
      end
    end

    test "a definition without props has an empty list" do
      assert OtherColumn.__widget_def__() == %{
               type: "Column",
               props: [],
               events: %{},
               composite: false,
               accessibility: %{
                 decorative: false,
                 role: :generic,
                 name: nil,
                 value: nil,
                 state: %{}
               }
             }
    end
  end

  describe "compile-time errors" do
    test "missing :type" do
      {module, message} = compile_error("MissingType", "", "")
      assert message =~ module
      assert message =~ ":type"
    end

    test "empty :type" do
      {module, message} = compile_error("EmptyType", "", ~s(, type: ""))
      assert message =~ module
      assert message =~ ":type"
    end

    test "unknown use option" do
      {module, message} = compile_error("UseOption", "", ~s(, type: "X", kind: 1))
      assert message =~ module
      assert message =~ ":kind"
    end

    for name <- [:id, :events, :children] do
      test "reserved prop name #{inspect(name)}" do
        name = unquote(name)
        suffix = "Reserved" <> Macro.camelize(Atom.to_string(name))
        {module, message} = compile_error(suffix, "prop #{inspect(name)}, :string")
        assert message =~ module
        assert message =~ inspect(name)
      end
    end

    test "the reserved names are the ones Widget.validate/1 rejects" do
      for name <- [:id, :events, :children] do
        widget = %Widget{type: "X", props: %{name => 1}}
        assert {:error, [%{reason: :reserved_prop_key}]} = Widget.validate(widget)
      end
    end

    test "prop name that is not an atom" do
      {module, message} = compile_error("StringName", ~s(prop "label", :string))
      assert message =~ module
      assert message =~ ~s("label")
    end

    test "duplicate prop" do
      {module, message} =
        compile_error("Duplicate", """
        prop :label, :string
        prop :label, :integer
        """)

      assert message =~ module
      assert message =~ ":label"
      assert message =~ "more than once"
    end

    test "unknown type :str" do
      {module, message} = compile_error("UnknownType", "prop :label, :str")
      assert message =~ module
      assert message =~ ":label"
      assert message =~ ":str"
    end

    test "unknown type nested in {:list, _}" do
      {module, message} = compile_error("NestedType", "prop :items, {:list, :str}")
      assert message =~ module
      assert message =~ ":items"
    end

    test "unknown option requird:" do
      {module, message} = compile_error("UnknownOption", "prop :label, :string, requird: true")
      assert message =~ module
      assert message =~ ":label"
      assert message =~ ":requird"
    end

    test "required: true together with default:" do
      {module, message} =
        compile_error("RequiredDefault", ~s(prop :label, :string, required: true, default: "x"))

      assert message =~ module
      assert message =~ ":label"
    end

    test "default that does not match the type" do
      {module, message} = compile_error("BadDefault", ~s(prop :count, :integer, default: "x"))
      assert message =~ module
      assert message =~ ":count"
      assert message =~ ~s("x")
    end

    test "{:one_of, []}" do
      {module, message} = compile_error("EmptyOneOf", "prop :variant, {:one_of, []}")
      assert message =~ module
      assert message =~ ":variant"
    end

    test "default that cannot be compiled into the module" do
      {module, message} = compile_error("FunDefault", "prop :fun, :any, default: fn -> 1 end")
      assert message =~ module
      assert message =~ ":fun"
    end

    test "malformed {:one_of, _} and {:list, _} types" do
      {module, message} = compile_error("OneOfNotList", "prop :variant, {:one_of, :filled}")
      assert message =~ module
      assert message =~ ":variant"

      {module, message} = compile_error("ImproperOneOf", "prop :variant, {:one_of, [:a | :b]}")
      assert message =~ module
      assert message =~ ":variant"

      {module, message} = compile_error("ListTuple", "prop :items, {:list, :integer, :x}")
      assert message =~ module
      assert message =~ ":items"
    end

    test ":doc that is not a string" do
      {module, message} = compile_error("DocValue", "prop :label, :string, doc: :label_doc")
      assert message =~ module
      assert message =~ ":label"
      assert message =~ ":doc"
    end

    test "options that are not a keyword list" do
      {module, message} = compile_error("OptsNotKeyword", "prop :label, :string, [:required]")
      assert message =~ module
      assert message =~ ":label"
    end

    test "default: nil is checked like any other default" do
      {module, message} = compile_error("NilDefault", "prop :count, :integer, default: nil")
      assert message =~ module
      assert message =~ ":count"
    end

    test ":required that is not a boolean" do
      {module, message} = compile_error("RequiredValue", "prop :label, :string, required: 1")
      assert message =~ module
      assert message =~ ":label"
    end
  end

  # Compiles a widget module from source that must compile and returns it.
  # Each call needs a unique `name`.
  defp compile_widget(name, body, use_opts \\ ~s(, type: "Button")) do
    module = Module.concat(__MODULE__, "A11y" <> name)

    source = """
    defmodule #{inspect(module)} do
      use LiveViewNative.UI.WidgetDef#{use_opts}
      #{body}
    end
    """

    assert [{^module, _binary}] = Code.compile_string(source)
    module
  end

  @name_required_roles [
    :button,
    :link,
    :checkbox,
    :radio,
    :switch,
    :slider,
    :textbox,
    :combobox,
    :option,
    :tab,
    :menuitem,
    :image,
    :heading,
    :dialog,
    :form,
    :tabpanel,
    :progressbar
  ]

  # The options a role needs besides :name, so that a missing :name is the
  # only problem left in a declaration.
  defp role_extras(role) do
    [
      role in [:slider, :textbox, :combobox] && "value: {:prop, :v}",
      role in [:checkbox, :radio, :switch] && "state: [checked: {:prop, :c}]"
    ]
    |> Enum.filter(& &1)
    |> Enum.map_join(&(", " <> &1))
  end

  describe "accessibility" do
    test "an exposed widget declares role, name, value and state" do
      assert Button.__widget_def__().accessibility == %{
               decorative: false,
               role: :button,
               name: {:prop, :label},
               value: nil,
               state: %{disabled: {:prop, :disabled}}
             }
    end

    test "a decorative widget has no role, name, value or state" do
      assert AllTypes.__widget_def__().accessibility == %{
               decorative: true,
               role: nil,
               name: nil,
               value: nil,
               state: %{}
             }

      module = compile_widget("Decorative", "accessibility :decorative", ~s(, type: "Divider"))

      assert module.__widget_def__().accessibility == %{
               decorative: true,
               role: nil,
               name: nil,
               value: nil,
               state: %{}
             }
    end

    test "placing accessibility before the props gives the same definition" do
      props = """
      prop :label, :string, required: true
      prop :disabled, :boolean, default: false
      """

      declaration =
        "accessibility role: :button, name: {:prop, :label}, " <>
          "state: [disabled: {:prop, :disabled}]"

      before = compile_widget("Before", declaration <> "\n" <> props)
      after_ = compile_widget("After", props <> "\n" <> declaration)

      assert before.__widget_def__() == after_.__widget_def__()
      assert before.__widget_def__().accessibility.name == {:prop, :label}
    end

    test "a progressbar without :value compiles (indeterminate)" do
      module =
        compile_widget(
          "Progress",
          "prop :label, :string\naccessibility role: :progressbar, name: {:prop, :label}",
          ~s(, type: "Progress")
        )

      assert %{role: :progressbar, value: nil} = module.__widget_def__().accessibility
    end

    test "a progressbar and a slider take a numeric :value" do
      module =
        compile_widget(
          "Slider",
          """
          prop :label, :string
          prop :level, :float
          accessibility role: :slider, name: {:prop, :label}, value: {:prop, :level}
          """,
          ~s(, type: "Slider")
        )

      assert module.__widget_def__().accessibility.value == {:prop, :level}

      progress =
        compile_widget(
          "ProgressValue",
          """
          prop :label, :string
          prop :percent, :integer
          accessibility role: :progressbar, name: {:prop, :label}, value: {:prop, :percent}
          """,
          ~s(, type: "Progress")
        )

      assert progress.__widget_def__().accessibility.value == {:prop, :percent}
    end

    test "a checkbox accepts a tri-state or a boolean :checked prop" do
      for {suffix, type} <- [
            {"TriState", "{:one_of, [:mixed, true, false]}"},
            {"TwoState", ":boolean"}
          ] do
        module =
          compile_widget(
            "Checkbox" <> suffix,
            """
            prop :label, :string
            prop :checked, #{type}
            accessibility role: :checkbox,
                          name: {:prop, :label},
                          state: [checked: {:prop, :checked}]
            """,
            ~s(, type: "Checkbox")
          )

        assert module.__widget_def__().accessibility.state == %{checked: {:prop, :checked}}
      end
    end

    test "name: :children takes the name from text children" do
      module =
        compile_widget("Text", "accessibility role: :text, name: :children", ~s(, type: "Text"))

      assert module.__widget_def__().accessibility.name == :children
    end

    test "role: :generic alone keeps a layout container's children exposed" do
      module = compile_widget("Row", "accessibility role: :generic", ~s(, type: "Row"))

      assert module.__widget_def__().accessibility == %{
               decorative: false,
               role: :generic,
               name: nil,
               value: nil,
               state: %{}
             }
    end

    test "validate_props/1 and validate/1 are unaffected" do
      assert {:ok, _} = Button.validate_props(%{label: "Save"})
      assert {:ok, _} = AllTypes.validate(Widget.new("AllTypes"))
    end
  end

  describe "role :option (R-027)" do
    test "a widget with role: :option and a name compiles; :option needs a name" do
      module =
        compile_widget(
          "OptionRole",
          """
          prop :label, :string, required: true
          prop :disabled, :boolean, default: false
          accessibility role: :option, name: {:prop, :label}, state: [disabled: {:prop, :disabled}]
          """,
          ~s(, type: "Choice")
        )

      assert module.__widget_def__().accessibility == %{
               decorative: false,
               role: :option,
               name: {:prop, :label},
               value: nil,
               state: %{disabled: {:prop, :disabled}}
             }

      assert :option in WidgetDef.name_required_roles()

      {name, message} =
        compile_error("OptionNoName", "prop :label, :string\naccessibility role: :option")

      assert message =~ name
      assert message =~ ":name"
    end

    test "an :option may not declare :value" do
      {name, message} =
        compile_error(
          "OptionValue",
          """
          prop :label, :string
          prop :v, :string
          accessibility role: :option, name: {:prop, :label}, value: {:prop, :v}
          """
        )

      assert message =~ name
      assert message =~ ":value"
    end
  end

  describe "role :form, :description and {:present, _} (R-028)" do
    test "a widget with role: :form and a name compiles; :form needs a name" do
      module =
        compile_widget(
          "FormRole",
          """
          prop :label, :string, required: true
          accessibility role: :form, name: {:prop, :label}
          """,
          ~s(, type: "MyForm")
        )

      assert module.__widget_def__().accessibility == %{
               decorative: false,
               role: :form,
               name: {:prop, :label},
               value: nil,
               state: %{}
             }

      {name, message} =
        compile_error("FormNoName", "prop :label, :string\naccessibility role: :form")

      assert message =~ name
      assert message =~ ":name"
    end

    test "description: {:prop, p} and an invalid: {:present, p} state compile for a string prop" do
      module =
        compile_widget(
          "Described",
          """
          prop :label, :string, required: true
          prop :error, :string
          accessibility role: :textbox, name: {:prop, :label}, value: {:prop, :label},
            description: {:prop, :error}, state: [invalid: {:present, :error}]
          """,
          ~s(, type: "Described")
        )

      assert %{description: {:prop, :error}, state: %{invalid: {:present, :error}}} =
               module.__widget_def__().accessibility
    end

    test "a widget without :description has no :description key" do
      refute Map.has_key?(Button.__widget_def__().accessibility, :description)
    end

    test "a non-string, undeclared or non-{:prop, _} description raises" do
      for {suffix, decl, expected} <- [
            {"DescNumber", "prop :n, :number\n", "description: {:prop, :n}"},
            {"DescMissing", "", "description: {:prop, :nope}"},
            {"DescLiteral", "", ~s(description: "text")}
          ] do
        {name, message} =
          compile_error(
            suffix,
            """
            prop :label, :string
            #{decl}accessibility role: :button, name: {:prop, :label}, #{expected}
            """
          )

        assert message =~ name, suffix
        assert message =~ ":description", suffix
      end
    end

    test "{:present, p} on a boolean prop, an undeclared prop, or for :checked raises" do
      for {suffix, body} <- [
            {"PresentBool",
             "prop :label, :string\nprop :b, :boolean\n" <>
               "accessibility role: :button, name: {:prop, :label}, state: [invalid: {:present, :b}]"},
            {"PresentMissing",
             "prop :label, :string\n" <>
               "accessibility role: :button, name: {:prop, :label}, state: [invalid: {:present, :x}]"},
            {"PresentChecked",
             "prop :label, :string\nprop :e, :string\n" <>
               "accessibility role: :checkbox, name: {:prop, :label}, state: [checked: {:present, :e}]"}
          ] do
        {name, message} = compile_error(suffix, body)
        assert message =~ name, suffix
        assert message =~ ":present" or message =~ ":checked", suffix
      end
    end
  end

  describe "name_required_roles/0" do
    test "returns the \":name is required\" roles of the Rules per role table" do
      assert WidgetDef.name_required_roles() == @name_required_roles
    end

    test "lists exactly the roles whose declaration is rejected without :name" do
      all_roles = [
        :button,
        :link,
        :checkbox,
        :radio,
        :switch,
        :slider,
        :textbox,
        :combobox,
        :option,
        :tab,
        :tablist,
        :tabpanel,
        :menu,
        :menuitem,
        :list,
        :listitem,
        :image,
        :heading,
        :text,
        :progressbar,
        :status,
        :alert,
        :dialog,
        :form,
        :toolbar,
        :navigation,
        :group,
        :generic
      ]

      rejected =
        Enum.filter(all_roles, fn role ->
          module = Module.concat(__MODULE__, "NameRule" <> Macro.camelize(Atom.to_string(role)))

          source = """
          defmodule #{inspect(module)} do
            use LiveViewNative.UI.WidgetDef, type: "X"
            prop :v, :string
            prop :c, :boolean
            accessibility role: #{inspect(role)}#{role_extras(role)}
          end
          """

          try do
            Code.compile_string(source)
            false
          rescue
            error in ArgumentError -> error.message =~ ":name"
          end
        end)

      assert Enum.sort(rejected) == Enum.sort(WidgetDef.name_required_roles())
    end
  end

  describe "accessibility compile-time errors" do
    test "no accessibility call" do
      {module, message} = compile_error("NoA11y", "prop :label, :string")
      assert message =~ module
      assert message =~ "role:"
      assert message =~ ":decorative"
    end

    test "accessibility called twice" do
      {module, message} =
        compile_error("TwiceA11y", """
        accessibility :decorative
        accessibility :decorative
        """)

      assert message =~ module
      assert message =~ "more than once"
    end

    test ":decorative combined with other options" do
      {module, message} =
        compile_error("DecorativeRole", "accessibility [:decorative, role: :button]")

      assert message =~ module
      assert message =~ ":decorative"
    end

    test "an argument that is neither :decorative nor a keyword list" do
      {module, message} = compile_error("StringA11y", ~s(accessibility "button"))
      assert message =~ module
      assert message =~ ~s("button")
    end

    test "an unknown option" do
      {module, message} =
        compile_error("UnknownA11yOption", """
        prop :label, :string
        accessibility role: :button, nmae: {:prop, :label}
        """)

      assert message =~ module
      assert message =~ ":nmae"
      assert message =~ ":name"
    end

    test "an option given twice" do
      {module, message} = compile_error("RepeatedRole", "accessibility role: :group, role: :list")
      assert message =~ module
      assert message =~ ":role"
    end

    test "a missing :role" do
      {module, message} =
        compile_error("MissingRole", "prop :label, :string\naccessibility name: {:prop, :label}")

      assert message =~ module
      assert message =~ ":role"
    end

    test "an unknown role lists the allowed roles" do
      {module, message} =
        compile_error(
          "UnknownRole",
          "prop :label, :string\naccessibility role: :buton, name: {:prop, :label}"
        )

      assert message =~ module
      assert message =~ ":buton"
      assert message =~ ":button"
      assert message =~ ":generic"
    end

    for role <- @name_required_roles do
      test "role #{inspect(role)} without :name" do
        role = unquote(role)
        extra = role_extras(role)

        {module, message} =
          compile_error(
            "NoName" <> Macro.camelize(Atom.to_string(role)),
            """
            prop :v, :string
            prop :c, :boolean
            accessibility role: #{inspect(role)}#{extra}
            """
          )

        assert message =~ module
        assert message =~ inspect(role)
        assert message =~ ":name"
      end
    end

    test "every role in the name-required loop compiles once :name is given" do
      for role <- @name_required_roles do
        extra = role_extras(role)

        module =
          compile_widget(
            "WithName" <> Macro.camelize(Atom.to_string(role)),
            """
            prop :label, :string
            prop :v, :string
            prop :c, :boolean
            accessibility role: #{inspect(role)}, name: {:prop, :label}#{extra}
            """
          )

        assert module.__widget_def__().accessibility.role == role
      end
    end

    test "a slider without :value" do
      {module, message} =
        compile_error("SliderNoValue", """
        prop :label, :string
        accessibility role: :slider, name: {:prop, :label}
        """)

      assert message =~ module
      assert message =~ ":value"
    end

    test "a button with :value" do
      {module, message} =
        compile_error("ButtonValue", """
        prop :label, :string
        prop :x, :string
        accessibility role: :button, name: {:prop, :label}, value: {:prop, :x}
        """)

      assert message =~ module
      assert message =~ ":value"
    end

    test "a checkbox without the :checked state" do
      {module, message} =
        compile_error("CheckboxNoChecked", """
        prop :label, :string
        accessibility role: :checkbox, name: {:prop, :label}
        """)

      assert message =~ module
      assert message =~ ":checked"
    end

    test "a switch with a tri-state :checked prop" do
      {module, message} =
        compile_error("SwitchTriState", """
        prop :label, :string
        prop :on, {:one_of, [true, false, :mixed]}
        accessibility role: :switch, name: {:prop, :label}, state: [checked: {:prop, :on}]
        """)

      assert message =~ module
      assert message =~ ":checked"
      assert message =~ ":on"
    end

    test "a checkbox :checked prop with other values than true, false and :mixed" do
      {module, message} =
        compile_error("CheckboxTwoValues", """
        prop :label, :string
        prop :on, {:one_of, [true, false]}
        accessibility role: :checkbox, name: {:prop, :label}, state: [checked: {:prop, :on}]
        """)

      assert message =~ module
      assert message =~ ":on"
    end

    test "a name prop that is not declared" do
      {module, message} =
        compile_error("MissingNameProp", "accessibility role: :button, name: {:prop, :missing}")

      assert message =~ module
      assert message =~ ":missing"
      assert message =~ ":name"
    end

    test "a name prop that is not a :string" do
      {module, message} =
        compile_error("IntegerName", """
        prop :count, :integer
        accessibility role: :button, name: {:prop, :count}
        """)

      assert message =~ module
      assert message =~ ":count"
      assert message =~ ":name"
    end

    test "a value prop that is not numeric or a string" do
      {module, message} =
        compile_error("BooleanValue", """
        prop :label, :string
        prop :on, :boolean
        accessibility role: :slider, name: {:prop, :label}, value: {:prop, :on}
        """)

      assert message =~ module
      assert message =~ ":on"
      assert message =~ ":value"
    end

    test "a fixed string name" do
      {module, message} =
        compile_error("FixedName", ~s(accessibility role: :button, name: "Save"))

      assert message =~ module
      assert message =~ ":name"
    end

    test "a value that is not {:prop, name}" do
      {module, message} =
        compile_error("ChildrenValue", """
        prop :label, :string
        accessibility role: :slider, name: {:prop, :label}, value: :children
        """)

      assert message =~ module
      assert message =~ ":value"
    end

    test "a state prop that is not a :boolean" do
      {module, message} =
        compile_error("StringState", """
        prop :label, :string
        accessibility role: :button, name: {:prop, :label}, state: [disabled: {:prop, :label}]
        """)

      assert message =~ module
      assert message =~ ":label"
      assert message =~ ":disabled"
    end

    test "an unknown state key lists the allowed keys" do
      {module, message} =
        compile_error("UnknownState", """
        prop :x, :boolean
        accessibility role: :group, state: [hovered: {:prop, :x}]
        """)

      assert message =~ module
      assert message =~ ":hovered"
      assert message =~ ":disabled"
      assert message =~ ":readonly"
    end

    test "a state key given twice" do
      {module, message} =
        compile_error("TwiceState", """
        prop :d, :boolean
        accessibility role: :group, state: [disabled: {:prop, :d}, disabled: {:prop, :d}]
        """)

      assert message =~ module
      assert message =~ ":disabled"
      assert message =~ "more than once"
    end

    test "a state source that is not {:prop, name}" do
      {module, message} =
        compile_error("LiteralState", "accessibility role: :group, state: [disabled: true]")

      assert message =~ module
      assert message =~ ":disabled"
    end
  end

  describe "validate_props/1" do
    test "fills in defaults and leaves out optional props without one" do
      assert Button.validate_props(%{label: "Save"}) ==
               {:ok, %{label: "Save", disabled: false, variant: :filled}}
    end

    test "keeps given values" do
      assert Button.validate_props(%{label: "Save", disabled: true, width: 1.5}) ==
               {:ok, %{label: "Save", disabled: true, variant: :filled, width: 1.5}}
    end

    test "nil counts as absent" do
      assert Button.validate_props(%{label: "Save", disabled: nil, width: nil}) ==
               {:ok, %{label: "Save", disabled: false, variant: :filled}}
    end

    test "a misspelled prop suggests the close name" do
      error = single_error(Button.validate_props(%{label: "Save", labl: "x"}))

      assert summary(error) == {[], :props, :unknown_prop, :labl}
      assert error.message =~ ":label"
      assert error.message =~ "did you mean"
    end

    test "an unrelated unknown prop lists the declared props without a suggestion" do
      error = single_error(Button.validate_props(%{label: "Save", foo: 1}))

      assert summary(error) == {[], :props, :unknown_prop, :foo}
      assert error.message =~ "[:label, :disabled, :variant, :width]"
      refute error.message =~ "did you mean"
    end

    test "a string key is unknown with prop: nil and is not turned into an atom" do
      error = single_error(Button.validate_props(%{"label" => "Save", label: "Save"}))

      assert summary(error) == {[], :props, :unknown_prop, nil}
      assert error.message =~ ~s("label")
      assert error.message =~ "did you mean :label?"
    end

    test "a wrong value type names the expected type and the value" do
      error = single_error(Button.validate_props(%{label: 3}))

      assert summary(error) == {[], :props, :invalid_prop_value, :label}
      assert error.message =~ ":string"
      assert error.message =~ "3"
    end

    test "a false value of the wrong type is reported" do
      error = single_error(Button.validate_props(%{label: false}))
      assert summary(error) == {[], :props, :invalid_prop_value, :label}
    end

    test "a value outside {:one_of, _} lists the allowed values" do
      error = single_error(Button.validate_props(%{label: "Save", variant: :big}))

      assert summary(error) == {[], :props, :invalid_prop_value, :variant}
      assert error.message =~ ":filled"
      assert error.message =~ ":outlined"
      assert error.message =~ ":text"
      assert error.message =~ ":big"
    end

    test "a missing or nil required prop is reported" do
      for props <- [%{}, %{label: nil}] do
        error = single_error(Button.validate_props(props))

        assert summary(error) == {[], :props, :missing_required_prop, :label}
        assert error.message =~ ":label"
      end
    end

    test "returns every error in order: unknown, invalid, missing" do
      assert {:error, errors} = Card.validate_props(%{labl: 1, label: 2, variant: :big})

      assert Enum.map(errors, &{&1.reason, &1.prop}) == [
               {:unknown_prop, :labl},
               {:invalid_prop_value, :label},
               {:invalid_prop_value, :variant},
               {:missing_required_prop, :title}
             ]
    end

    test "unknown props are listed in sorted key order" do
      assert {:error, errors} = Button.validate_props(%{label: "x", zz: 1, aa: 1, mm: 1})
      assert Enum.map(errors, & &1.prop) == [:aa, :mm, :zz]
    end

    @accepted [
      any: [{1, "x"}, "x", false],
      string: ["", "text"],
      integer: [0, -3],
      float: [1.5],
      number: [1, 1.5],
      boolean: [true, false],
      atom: [:a, true],
      map: [%{}, %{a: 1}, URI.parse("http://x")],
      list: [[], [1, "a"]],
      integers: [[], [1, 2]],
      one_of: [1, "one", :one]
    ]

    @rejected [
      string: [:text, 1],
      integer: [1.0, "1"],
      float: [1, "1.5"],
      number: ["1"],
      boolean: [:yes, 1],
      atom: ["a"],
      map: [[a: 1]],
      list: [%{}, [1 | 2]],
      integers: [[1, "2"], 1],
      one_of: [1.0, "One", :two]
    ]

    test "each built-in type accepts matching values" do
      for {name, values} <- @accepted, value <- values do
        assert {:ok, %{^name => ^value}} = AllTypes.validate_props(%{name => value}),
               "expected #{inspect(name)} to accept #{inspect(value)}"
      end
    end

    test "each built-in type rejects other values" do
      for {name, values} <- @rejected, value <- values do
        assert {:error, [error]} = AllTypes.validate_props(%{name => value}),
               "expected #{inspect(name)} to reject #{inspect(value)}"

        assert summary(error) == {[], :props, :invalid_prop_value, name}
      end
    end

    test ":any accepts terms no other type accepts" do
      pid = self()
      assert {:ok, %{any: ^pid}} = AllTypes.validate_props(%{any: pid})
    end

    test "{:list, :integer} names the type in its message" do
      error = single_error(AllTypes.validate_props(%{integers: [1, "2"]}))
      assert error.message =~ "{:list, :integer}"
    end

    test "every error has exactly the documented keys and a non-empty message" do
      results = [
        Button.validate_props(%{labl: 1}),
        Button.validate_props(%{label: 3, variant: :big}),
        Button.validate_props(%{}),
        Button.validate_props(nil),
        Button.validate(Widget.new("Text")),
        Button.validate(:not_a_widget),
        WidgetDef.validate_tree(Widget.new("Image"), [Button])
      ]

      errors = Enum.flat_map(results, fn {:error, errors} -> errors end)
      assert length(errors) == 9

      for error <- errors do
        assert error |> Map.keys() |> Enum.sort() == @error_keys
        assert is_binary(error.message) and error.message != ""
      end
    end

    test "never raises" do
      for props <- [[label: "Save"], %{"label" => "Save"}, nil, "label", 42, %URI{}] do
        assert {:error, [_ | _]} = Button.validate_props(props)
      end

      error = single_error(Button.validate_props(label: "Save"))
      assert summary(error) == {[], :props, :invalid_props, nil}
    end

    test "a struct is not a props map" do
      error = single_error(Button.validate_props(%URI{}))
      assert summary(error) == {[], :props, :invalid_props, nil}
      assert error.message =~ "struct"
    end
  end

  describe "event/2" do
    alias LiveViewNative.UI.Widgets

    test "core widgets declare their events" do
      assert Widgets.Button.__widget_def__().events == %{on_press: %{name: :on_press, value: nil}}

      for module <- [Widgets.Text, Widgets.Column, Widgets.Row] do
        assert module.__widget_def__().events == %{}
      end
    end

    test "an event value type is stored" do
      assert LiveViewNative.UI.TestWidgets.Field.__widget_def__().events ==
               %{on_change: %{name: :on_change, value: :string}}

      assert LiveViewNative.UI.TestWidgets.Stepper.__widget_def__().events ==
               %{on_change: %{name: :on_change, value: :integer}}
    end

    test "every allowed value type compiles" do
      for {type, i} <-
            Enum.with_index([
              ":string",
              ":integer",
              ":float",
              ":number",
              ":boolean",
              "{:one_of, [:a, 1]}"
            ]) do
        module = Module.concat(__MODULE__, "EventValue#{i}")

        Code.compile_string("""
        defmodule #{inspect(module)} do
          use LiveViewNative.UI.WidgetDef, type: "X"
          event :on_change, value: #{type}
          accessibility role: :generic
        end
        """)

        assert %{on_change: %{value: _}} = module.__widget_def__().events
      end
    end

    test "a name that does not start with on_ raises" do
      {module, message} = compile_error("EventPress", "event :press")
      assert message =~ module
      assert message =~ "event :press"
      assert message =~ "on_"
    end

    test "other invalid names raise" do
      for {body, i} <- Enum.with_index([~s(event :on_), ~s(event :onPress), ~s(event "on_press")]) do
        {module, message} = compile_error("EventName#{i}", body)
        assert message =~ module
        assert message =~ "event "
      end
    end

    test "a duplicate event raises" do
      {module, message} =
        compile_error("EventTwice", "event :on_press\nevent :on_press")

      assert message =~ module
      assert message =~ "event :on_press"
      assert message =~ "more than once"
    end

    test "an invalid value type raises" do
      {module, message} = compile_error("EventNope", "event :on_press, value: :nope")
      assert message =~ module
      assert message =~ "event :on_press"
      assert message =~ ":nope"
    end

    test "value types that cannot be converted from a string raise" do
      for {type, i} <- Enum.with_index([":map", ":any", ":atom", ":list", "{:list, :string}"]) do
        {module, message} =
          compile_error("EventValueType#{i}", "event :on_change, value: #{type}")

        assert message =~ module
        assert message =~ "event :on_change"
        assert message =~ "not allowed"
      end
    end

    test "an unknown option raises" do
      {module, message} = compile_error("EventOption", "event :on_press, foo: 1")
      assert message =~ module
      assert message =~ "event :on_press"
      assert message =~ ":foo"
    end

    test "options that are not a keyword list raise" do
      {module, message} = compile_error("EventOpts", "event :on_press, [:value]")
      assert message =~ module
      assert message =~ "event :on_press"
    end

    test "an event with the name of a prop raises, in either order" do
      {module, message} =
        compile_error("EventAfterProp", "prop :on_press, :string\nevent :on_press")

      assert message =~ module
      assert message =~ "event :on_press"
      assert message =~ "prop with the same name"

      {module, message} =
        compile_error("PropAfterEvent", "event :on_press\nprop :on_press, :string")

      assert message =~ module
      assert message =~ "prop :on_press"
      assert message =~ "event with the same name"
    end

    test "validate_tree/2 reports an undeclared event" do
      tree = Widget.new("Text", events: [on_press: "x"])

      assert {:error, [error]} = WidgetDef.validate_tree(tree, Widgets.core())

      assert %{path: [], field: :events, reason: :unknown_event, event: :on_press, prop: nil} =
               error

      assert error.message =~ ~s(event :on_press is not declared for "Text")
    end

    test "validate_tree/2 reports undeclared events at their path, in sorted order" do
      tree =
        Widget.new("Column", [], [
          Widget.new("Button", label: "a", events: [on_zz: "z", on_aa: "a", on_press: "p"])
        ])

      assert {:error, errors} = WidgetDef.validate_tree(tree, Widgets.core())

      assert Enum.map(errors, &{&1.path, &1.reason, &1.event}) ==
               [{[0], :unknown_event, :on_aa}, {[0], :unknown_event, :on_zz}]
    end

    test "validate_tree/2 accepts declared events" do
      tree = Widget.new("Button", id: "b", label: "a", events: [on_press: "p"])

      assert {:ok, %Widget{events: %{on_press: "p"}}} =
               WidgetDef.validate_tree(tree, Widgets.core())
    end

    test "validate/1 reports an undeclared event" do
      widget = Widget.new("Button", label: "a", events: [on_change: "c"])
      error = single_error(Widgets.Button.validate(widget))

      assert %{field: :events, reason: :unknown_event, event: :on_change, prop: nil, path: []} =
               error
    end

    test "prop errors come before event errors on one node" do
      widget = Widget.new("Button", label: 1, events: [on_change: "c"])
      assert {:error, errors} = Widgets.Button.validate(widget)
      assert Enum.map(errors, & &1.reason) == [:invalid_prop_value, :unknown_event]

      assert {:error, errors} = WidgetDef.validate_tree(widget, Widgets.core())
      assert Enum.map(errors, & &1.reason) == [:invalid_prop_value, :unknown_event]
    end
  end

  describe "validate/1" do
    test "returns the widget with defaults filled in" do
      assert {:ok, widget} = Button.validate(Widget.new("Button", label: "Save"))

      assert widget.props.disabled == false
      assert widget.props == %{label: "Save", disabled: false, variant: :filled}
    end

    test "keeps id, events and children" do
      widget = Widget.new("Button", [id: "b", label: "Save", events: [on_press: "save"]], ["x"])

      assert {:ok, validated} = Button.validate(widget)

      assert {validated.id, validated.events, validated.children} ==
               {"b", %{on_press: "save"}, ["x"]}
    end

    test "rejects a node of another type without checking props" do
      error = single_error(Button.validate(Widget.new("Text", label: "x")))

      assert summary(error) == {[], :type, :type_mismatch, nil}
      assert error.message =~ ~s("Button")
      assert error.message =~ ~s("Text")
    end

    test "returns prop errors for a node of the right type" do
      error = single_error(Button.validate(Widget.new("Button", label: 1)))
      assert summary(error) == {[], :props, :invalid_prop_value, :label}
    end

    test "rejects a value that is not a widget" do
      for other <- [nil, %{type: "Button"}, "Button"] do
        error = single_error(Button.validate(other))
        assert summary(error) == {[], :type, :not_a_widget, nil}
      end
    end
  end

  describe "validate_tree/2" do
    test "returns every error of a three-level tree in pre-order" do
      tree =
        Widget.new("Column", [], [
          Widget.new("Column", [], [
            Widget.new("Button", label: "Ok"),
            Widget.new("Button", label: 3)
          ]),
          Widget.new("Image", [], [Widget.new("Button", label: :bad)])
        ])

      assert {:error, errors} = WidgetDef.validate_tree(tree, [Column, Button])

      assert Enum.map(errors, &{&1.path, &1.reason}) == [
               {[0, 1], :invalid_prop_value},
               {[1], :unknown_widget_type},
               {[1, 0], :invalid_prop_value}
             ]

      unknown = Enum.at(errors, 1)
      assert unknown.field == :type
      assert unknown.message =~ ~s("Image")
      assert unknown.message =~ ~s(["Button", "Column"])
    end

    test "returns structural errors unchanged and no prop errors" do
      tree =
        Widget.new("Column", [id: "a"], [
          Widget.new("Button", id: "a", label: 3),
          Widget.new("Image")
        ])

      assert {:error, _} = expected = Widget.validate(tree)
      assert WidgetDef.validate_tree(tree, [Column, Button]) == expected
    end

    test "returns a structural error for a non-widget" do
      assert WidgetDef.validate_tree(:nope, [Button]) == Widget.validate(:nope)
    end

    test "fills in defaults on every node and leaves text children unchanged" do
      tree =
        Widget.new("Column", [id: "root"], [
          "Header",
          Widget.new("Button", [label: "Save"], ["Save"]),
          Widget.new("Column", [spacing: 4], [Widget.new("Button", label: "x", disabled: true)])
        ])

      assert {:ok, result} = WidgetDef.validate_tree(tree, [Column, Button])

      assert result.id == "root"
      assert result.props == %{spacing: 0}
      assert [text, button, column] = result.children
      assert text == "Header"
      assert button.props == %{label: "Save", disabled: false, variant: :filled}
      assert button.children == ["Save"]
      assert column.props == %{spacing: 4}
      assert [%Widget{props: %{label: "x", disabled: true, variant: :filled}}] = column.children
    end

    test "raises for two definitions with the same type" do
      error =
        assert_raise ArgumentError, fn ->
          WidgetDef.validate_tree(Widget.new("Column"), [Column, Button, OtherColumn])
        end

      assert error.message =~ inspect(Column)
      assert error.message =~ inspect(OtherColumn)
      assert error.message =~ ~s("Column")
    end

    test "raises for defs that are not widget definitions" do
      assert_raise ArgumentError, ~r/not a widget definition/, fn ->
        WidgetDef.validate_tree(Widget.new("Column"), [Column, String])
      end

      assert_raise ArgumentError, ~r/list of widget definition modules/, fn ->
        WidgetDef.validate_tree(Widget.new("Column"), Column)
      end
    end
  end

  describe "per-instance hidden and :text_content (docs/adr/R-024.md)" do
    test "hidden: {:prop, name} naming a :boolean prop compiles and is in the map" do
      module =
        compile_widget("HiddenOk", """
        prop :alt, :string
        prop :decorative, :boolean, default: false
        accessibility role: :image, name: {:prop, :alt}, hidden: {:prop, :decorative}
        """)

      assert module.__widget_def__().accessibility.hidden == {:prop, :decorative}
    end

    test "a widget without hidden: has no :hidden key" do
      refute Map.has_key?(Button.__widget_def__().accessibility, :hidden)
    end

    test "hidden: naming an undeclared prop raises and names the module" do
      {module, message} =
        compile_error("HiddenUndeclared", """
        prop :alt, :string
        accessibility role: :image, name: {:prop, :alt}, hidden: {:prop, :decorative}
        """)

      assert message =~ module
      assert message =~ ":hidden uses prop :decorative, which is not declared"
    end

    test "hidden: naming a prop that is not :boolean raises and names the module" do
      {module, message} =
        compile_error("HiddenString", """
        prop :alt, :string
        prop :decorative, :string
        accessibility role: :image, name: {:prop, :alt}, hidden: {:prop, :decorative}
        """)

      assert message =~ module
      assert message =~ ":hidden needs a :boolean prop"
    end

    test "hidden: that is not {:prop, name} raises" do
      {module, message} =
        compile_error("HiddenTrue", """
        prop :alt, :string
        accessibility role: :image, name: {:prop, :alt}, hidden: true
        """)

      assert message =~ module
      assert message =~ ":hidden must be {:prop, prop_name}"
    end

    test "hidden: as a list of {:prop, _} and {:equals, _, _} compiles and is in the map (R-033)" do
      module =
        compile_widget("HiddenList", """
        prop :opacity, :number, default: 1
        prop :decorative, :boolean, default: false
        accessibility role: :generic, hidden: [{:prop, :decorative}, {:equals, :opacity, 0}]
        """)

      definition = module.__widget_def__()

      assert definition.accessibility.hidden == [{:prop, :decorative}, {:equals, :opacity, 0}]

      hidden? = &WidgetDef.hidden?(definition, Widget.new("Button", &1))
      assert hidden?.(opacity: 0)
      assert hidden?.(opacity: 0.0)
      assert hidden?.(decorative: true)
      assert hidden?.(opacity: 1, decorative: true)
      refute hidden?.(opacity: 1)
      refute hidden?.(opacity: 0.5)
      # The defaults (opacity 1, decorative false) are used when absent.
      refute hidden?.([])
    end

    test "hidden: {:equals, _, _} on an undeclared prop raises and names the module" do
      {module, message} =
        compile_error("HiddenEqualsUndeclared", """
        accessibility role: :generic, hidden: [{:equals, :opacity, 0}]
        """)

      assert message =~ module
      assert message =~ ":hidden {:equals, _, _} uses prop :opacity, which is not declared"
    end

    test "hidden: {:equals, _, _} with a value that does not fit the prop's type raises" do
      {module, message} =
        compile_error("HiddenEqualsType", """
        prop :opacity, :number
        accessibility role: :generic, hidden: [{:equals, :opacity, "zero"}]
        """)

      assert message =~ module
      assert message =~ "needs a declared prop whose type fits value"
    end

    test "hidden: a list with a {:prop, _} that is not :boolean raises" do
      {_module, message} =
        compile_error("HiddenListString", """
        prop :decorative, :string
        accessibility role: :generic, hidden: [{:prop, :decorative}]
        """)

      assert message =~ ":hidden needs a :boolean prop"
    end

    test "hidden: an empty list, or a list with an unknown source, raises" do
      for {name, hidden} <- [
            {"HiddenEmpty", "[]"},
            {"HiddenBadSource", "[{:present, :label}]"},
            {"HiddenImproper", "[{:prop, :decorative} | {:prop, :decorative}]"}
          ] do
        {_module, message} =
          compile_error(name, """
          prop :label, :string
          prop :decorative, :boolean
          accessibility role: :generic, hidden: #{hidden}
          """)

        assert message =~ ":hidden must be {:prop, prop_name}", name
        assert message =~ "{:equals, prop_name, value}", name
      end
    end

    test "hidden_in_tree?/3 looks at the widget and every ancestor (R-033)" do
      button = Widget.new("Button", id: "save", label: "Save")
      wrap = &Widget.new("AnimatedOpacity", &1, [Widget.new("Column", [], [button])])
      core = LiveViewNative.UI.Widgets.core()

      assert WidgetDef.hidden_in_tree?(wrap.(opacity: 0), "save", core)
      assert WidgetDef.hidden_in_tree?(wrap.(decorative: true), "save", core)
      refute WidgetDef.hidden_in_tree?(wrap.(opacity: 1), "save", core)
      refute WidgetDef.hidden_in_tree?(wrap.(opacity: 0), "missing", core)
      # Without the definition, nothing is hidden.
      refute WidgetDef.hidden_in_tree?(wrap.(opacity: 0), "save", [Button])
    end

    test "hidden: cannot be combined with :decorative" do
      {module, message} =
        compile_error("HiddenDecorative", """
        prop :decorative, :boolean
        accessibility [:decorative, {:hidden, {:prop, :decorative}}]
        """)

      assert message =~ module
      assert message =~ "`:decorative` cannot be combined with other options"
    end

    test "name: :text_content compiles" do
      module =
        compile_widget("TextContent", "accessibility role: :text, name: :text_content")

      assert module.__widget_def__().accessibility.name == :text_content
    end

    test "hidden?/2 reads the prop, its default, and decorative kinds" do
      alias LiveViewNative.UI.Widgets.{Image, Spacer, Text}

      image = Image.__widget_def__()
      assert WidgetDef.hidden?(image, Widget.new("Image", decorative: true))
      refute WidgetDef.hidden?(image, Widget.new("Image", decorative: false))
      refute WidgetDef.hidden?(image, Widget.new("Image", []))
      assert WidgetDef.hidden?(Spacer.__widget_def__(), Widget.new("Spacer", []))
      refute WidgetDef.hidden?(Text.__widget_def__(), Widget.new("Text", []))

      hidden_by_default =
        compile_widget("HiddenDefault", """
        prop :decorative, :boolean, default: true
        accessibility role: :generic, hidden: {:prop, :decorative}
        """)

      definition = hidden_by_default.__widget_def__()
      assert WidgetDef.hidden?(definition, Widget.new("Button", []))
      assert WidgetDef.hidden?(definition, Widget.new("Button", decorative: nil))
      refute WidgetDef.hidden?(definition, Widget.new("Button", decorative: false))
    end
  end

  describe "{:or, types} (R-029)" do
    test "a value matching any item is valid; anything else names every item" do
      gap =
        compile_widget("OrGap", """
        prop :gap, {:or, [:integer, {:one_of, [:s, :m]}]}, default: :m
        accessibility role: :generic
        """)

      assert {:ok, %{gap: :m}} = gap.validate_props(%{})
      assert {:ok, %{gap: 8}} = gap.validate_props(%{gap: 8})
      assert {:ok, %{gap: :s}} = gap.validate_props(%{gap: :s})

      for bad <- [:l, "m", 1.5, [8]] do
        assert {:error, [%{reason: :invalid_prop_value, message: message}]} =
                 gap.validate_props(%{gap: bad}),
               inspect(bad)

        assert message =~ "must be of type :integer or be one of [:s, :m]", inspect(bad)
      end
    end

    test "an invalid union raises ArgumentError while the module compiles" do
      for {name, type} <- [
            {"OrOne", "{:or, [:integer]}"},
            {"OrEmpty", "{:or, []}"},
            {"OrAny", "{:or, [:integer, :any]}"},
            {"OrNested", "{:or, [:integer, {:or, [:string, :float]}]}"},
            {"OrUnknown", "{:or, [:integer, :color]}"},
            {"OrNotList", "{:or, :integer}"}
          ] do
        {_module, message} = compile_error(name, "prop :gap, #{type}")
        assert message =~ "unknown type", name
        assert message =~ "{:or, types}", name
      end

      {_module, message} =
        compile_error("OrDefault", "prop :gap, {:or, [:integer, :string]}, default: :m")

      assert message =~ ":default must be of type :integer or be of type :string"
    end
  end

  # docs/adr/R-032.md, D2
  describe "R-032 declaration options" do
    test "role: :separator compiles, with orientation from a horizontal/vertical prop" do
      module =
        compile_widget(
          "Separator",
          """
          prop :axis, {:one_of, [:vertical, :horizontal]}, default: :horizontal
          accessibility role: :separator, orientation: {:prop, :axis}
          """,
          ~s(, type: "Sep")
        )

      assert %{role: :separator, orientation: {:prop, :axis}} =
               module.__widget_def__().accessibility

      assert :separator in WidgetDef.name_required_roles() == false
    end

    test "role: :progressbar without :name raises ArgumentError at compile time" do
      assert :progressbar in WidgetDef.name_required_roles()

      {name, message} =
        compile_error("ProgressNoName", "prop :v, :number\naccessibility role: :progressbar")

      assert message =~ name
      assert message =~ "role :progressbar requires :name"
    end

    test "orientation is rejected for another role, a wrong source or a wrong prop type" do
      cases = [
        {"OrientButton",
         "prop :l, :string\nprop :axis, {:one_of, [:horizontal, :vertical]}\n" <>
           "accessibility role: :button, name: {:prop, :l}, orientation: {:prop, :axis}",
         "only for role :separator"},
        {"OrientSource", "accessibility role: :separator, orientation: :axis",
         ":orientation must be {:prop, prop_name}"},
        {"OrientType",
         "prop :axis, :atom\naccessibility role: :separator, orientation: {:prop, :axis}",
         ":orientation needs a {:one_of, [:horizontal, :vertical]} prop"},
        {"OrientMissing", "accessibility role: :separator, orientation: {:prop, :axis}",
         "which is not declared"}
      ]

      for {name, body, expected} <- cases do
        {_module, message} = compile_error(name, body)
        assert message =~ expected, name
      end
    end

    test "role_if and else_role must come together, with a known condition and a plain role" do
      base = "prop :l, :string\nevent :on_press\n"

      cases = [
        {"RoleIfAlone",
         "accessibility role: :button, name: {:prop, :l}, role_if: {:bound, :on_press}",
         ":role_if needs :else_role"},
        {"ElseAlone", "accessibility role: :button, name: {:prop, :l}, else_role: :text",
         ":else_role needs :role_if"},
        {"ElseRole",
         "accessibility role: :button, name: {:prop, :l}, role_if: {:bound, :on_press}, else_role: :button",
         ":else_role must be one of [:text, :generic, :group]"},
        {"RoleIfShape",
         "accessibility role: :button, name: {:prop, :l}, role_if: :on_press, else_role: :text",
         ":role_if must be {:bound, event} or {:present, prop_name}"},
        {"RoleIfEvent",
         "accessibility role: :button, name: {:prop, :l}, role_if: {:bound, :on_tap}, else_role: :text",
         "names an event that is not declared"},
        {"RoleIfProp",
         "prop :n, :integer\naccessibility role: :group, name: {:prop, :l}, role_if: {:present, :n}, else_role: :generic",
         ":role_if {:present, _} uses prop :n of type :integer"}
      ]

      for {name, body, expected} <- cases do
        {_module, message} = compile_error(name, base <> body)
        assert message =~ expected, name
      end
    end

    test "{:absent, prop} is a state source for any key but :checked" do
      module =
        compile_widget(
          "Absent",
          """
          prop :label, :string
          prop :value, :number
          accessibility role: :progressbar, name: {:prop, :label}, value: {:prop, :value},
                        state: [busy: {:absent, :value}]
          """,
          ~s(, type: "Busy")
        )

      assert module.__widget_def__().accessibility.state == %{busy: {:absent, :value}}

      {_module, message} =
        compile_error(
          "AbsentChecked",
          "prop :l, :string\nprop :c, :boolean\naccessibility role: :checkbox, name: {:prop, :l}, " <>
            "state: [checked: {:absent, :c}]"
        )

      assert message =~ "state :checked must be {:prop, prop_name}"

      {_module, message} =
        compile_error(
          "AbsentMissing",
          "prop :l, :string\naccessibility role: :group, name: {:prop, :l}, state: [busy: {:absent, :x}]"
        )

      assert message =~ "uses prop :x, which is not declared"
    end

    test "an event part is checked at compile time" do
      ok =
        compile_widget(
          "Part",
          """
          prop :l, :string
          prop :dl, :string
          prop :da, :string
          prop :dd, :boolean, default: false
          event :on_delete, part: [role: :button, name: {:prop, :dl}, action: :da, disabled: {:prop, :dd}]
          accessibility role: :text, name: {:prop, :l}
          """,
          ~s(, type: "Parted")
        )

      assert ok.__widget_def__().events.on_delete.part ==
               %{role: :button, name: {:prop, :dl}, action: :da, disabled: {:prop, :dd}}

      refute Map.has_key?(Button.__widget_def__().events[:on_press] || %{}, :part)

      base = "prop :l, :string\nprop :dl, :string\nprop :n, :integer\n"
      a11y = "\naccessibility role: :text, name: {:prop, :l}"

      cases = [
        {"PartList", "event :on_delete, part: :x", ":part must be a keyword list"},
        {"PartKey", "event :on_delete, part: [role: :button, name: {:prop, :dl}, label: 1]",
         ":part has unknown option :label"},
        {"PartRole", "event :on_delete, part: [role: :link, name: {:prop, :dl}]",
         ":part needs `role: :button`"},
        {"PartName", "event :on_delete, part: [role: :button]",
         ":part needs `name: {:prop, prop_name}`"},
        {"PartNameType", "event :on_delete, part: [role: :button, name: {:prop, :n}]",
         ":part :name uses prop :n of type :integer"},
        {"PartAction", "event :on_delete, part: [role: :button, name: {:prop, :dl}, action: :zz]",
         ":part :action uses prop :zz, which is not declared"},
        {"PartDisabled",
         "event :on_delete, part: [role: :button, name: {:prop, :dl}, disabled: {:prop, :dl}]",
         ":part :disabled uses prop :dl of type :string"}
      ]

      for {name, body, expected} <- cases do
        {_module, message} = compile_error(name, base <> body <> a11y)
        assert message =~ expected, name
      end
    end

    test "role/2 follows role_if for bound, unbound, labelled and unlabelled instances" do
      alias LiveViewNative.UI.Widgets

      tile = Widgets.ListTile.__widget_def__()
      card = Widgets.Card.__widget_def__()

      assert WidgetDef.role(
               tile,
               Widget.new("ListTile", id: "t", title: "A", events: [on_press: "x"])
             ) ==
               :button

      assert WidgetDef.role(tile, Widget.new("ListTile", title: "A")) == :text
      assert WidgetDef.role(card, Widget.new("Card", label: "Billing")) == :group
      assert WidgetDef.role(card, Widget.new("Card", label: "  ")) == :generic
      assert WidgetDef.role(card, Widget.new("Card")) == :generic
      assert WidgetDef.role(AllTypes.__widget_def__(), Widget.new("AllTypes")) == nil
      assert WidgetDef.role(Button.__widget_def__(), Widget.new("Button", label: "Go")) == :button
    end
  end

  # Composite widgets (docs/adr/R-036.md, D1).
  describe "composite widgets" do
    alias LiveViewNative.UI.TestComposites.SettingRow

    test "a composite compiles with composite: true and accessibility: nil" do
      definition = SettingRow.__widget_def__()

      assert definition.type == "SettingRow"
      assert definition.composite == true
      assert definition.accessibility == nil
      assert Map.keys(definition.events) == [:on_change]
      assert definition.events.on_change.value == :boolean

      assert Enum.map(definition.props, & &1.name) ==
               [:title, :description, :checked, :disabled, :action]

      assert WidgetDef.composite?(SettingRow)
      assert WidgetDef.composite?(definition)
    end

    test "every core widget has composite: false" do
      for module <- LiveViewNative.UI.Widgets.core() do
        assert module.__widget_def__().composite == false, inspect(module)
        refute WidgetDef.composite?(module)
      end

      assert Button.__widget_def__().composite == false
    end

    test "validate_props/1 validates the composite's props like any widget's" do
      assert SettingRow.validate_props(%{title: "Wi-Fi"}) ==
               {:ok, %{checked: false, disabled: false, title: "Wi-Fi"}}

      assert [%{reason: :missing_required_prop, prop: :title}] =
               SettingRow.validate_props(%{}) |> elem(1)

      assert [%{reason: :invalid_prop_value, prop: :checked}] =
               SettingRow.validate_props(%{title: "Wi-Fi", checked: "yes"}) |> elem(1)

      assert [%{reason: :unknown_prop, prop: :tittle} = error] =
               SettingRow.validate_props(%{title: "Wi-Fi", tittle: "x"}) |> elem(1)

      assert error.message =~ "did you mean :title?"
    end

    test "role/2 is nil and hidden?/2 is false for a composite definition" do
      node = Widget.new("SettingRow", id: "wifi", title: "Wi-Fi")
      assert WidgetDef.role(SettingRow.__widget_def__(), node) == nil
      refute WidgetDef.hidden?(SettingRow.__widget_def__(), node)
    end

    test "composite: true without build/1 does not compile" do
      {module, message} =
        compile_error("NoBuild", "prop :title, :string", ~s(, type: "Row1", composite: true))

      assert message =~ module
      assert message =~ "must define build/1"
    end

    test "composite: true with accessibility/1 does not compile" do
      {module, message} =
        compile_error(
          "CompositeA11y",
          """
          accessibility role: :generic
          def build(w), do: w
          """,
          ~s(, type: "Row2", composite: true)
        )

      assert message =~ module
      assert message =~ "must not call accessibility/1"
    end

    test "composite: true with an event that declares part: does not compile" do
      {module, message} =
        compile_error(
          "CompositePart",
          """
          prop :delete_label, :string
          event :on_delete, part: [role: :button, name: {:prop, :delete_label}]
          def build(w), do: w
          """,
          ~s(, type: "Row3", composite: true)
        )

      assert message =~ module
      assert message =~ "event :on_delete"
      assert message =~ "part:"
    end

    test "a :composite value that is not a boolean does not compile" do
      {module, message} =
        compile_error(
          "CompositeYes",
          "def build(w), do: w",
          ~s(, type: "Row4", composite: "yes")
        )

      assert message =~ module
      assert message =~ ~s(:composite must be true or false, got: "yes")
    end

    test "a widget that is not a composite still needs accessibility/1 (1.3.1, 4.1.2)" do
      for {name, use_opts} <- [
            {"NoA11yPlain", ~s(, type: "Row5")},
            {"NoA11yNotComposite", ~s(, type: "Row6", composite: false)}
          ] do
        {module, message} = compile_error(name, "", use_opts)

        assert message =~ module
        assert message =~ "every widget must declare accessibility"
      end
    end
  end
end
