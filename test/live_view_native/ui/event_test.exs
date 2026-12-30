defmodule LiveViewNative.UI.EventTest do
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.{Event, TestWidgets, Widget, WidgetTreeGen, Widgets}

  doctest Event

  @widgets Widgets.core() ++ [TestWidgets.Field, TestWidgets.Stepper]

  defp tree(opts \\ []) do
    disabled = Keyword.get(opts, :disabled, false)

    Widget.new("Column", [], [
      Widget.new("Text", [id: "count"], ["0"]),
      Widget.new("Button", id: "dec", label: "-", events: [on_press: "dec"]),
      Widget.new("Button", id: "inc", label: "+", disabled: disabled, events: [on_press: "inc"]),
      Widget.new("Button", id: "plain", label: "No handler"),
      Widget.new("Row", [], [
        Widget.new("Field", id: "name", label: "Name", events: [on_change: "rename"]),
        Widget.new("Stepper", id: "n", events: [on_change: "step"])
      ])
    ])
  end

  defp params(widget, event, extra \\ %{}) do
    Map.merge(%{"lvn_widget" => widget, "lvn_event" => event}, extra)
  end

  describe "decode/3" do
    test "decodes an on_press into the struct and the bound handler" do
      assert Event.decode(tree(), @widgets, params("inc", "on_press")) ==
               {:ok, "inc",
                %Event{event: :on_press, widget_id: "inc", widget_type: "Button", value: nil}}

      assert {:ok, "dec", %Event{widget_id: "dec"}} =
               Event.decode(tree(), @widgets, params("dec", "on_press"))
    end

    test "an extra lvn_hotkey param does not change the result (R-061)" do
      for {widget, event, extra} <- [
            {"inc", "on_press", %{}},
            {"nope", "on_press", %{}},
            {"plain", "on_press", %{}},
            {"n", "on_change", %{"value" => "x"}}
          ] do
        assert Event.decode(tree(), @widgets, params(widget, event, extra)) ==
                 Event.decode(
                   tree(),
                   @widgets,
                   params(widget, event, Map.put(extra, "lvn_hotkey", "Control+S"))
                 )
      end

      assert Event.decode(
               tree(disabled: true),
               @widgets,
               params("inc", "on_press", %{"lvn_hotkey" => "Control+S"})
             ) == {:error, :disabled}
    end

    test "ignores the value of an event that declares none" do
      # Real browsers send "value" => "" with every button click.
      for value <- ["", "x", %{"a" => 1}] do
        assert {:ok, "inc", %Event{value: nil}} =
                 Event.decode(tree(), @widgets, params("inc", "on_press", %{"value" => value}))
      end
    end

    test "converts a :string value" do
      assert Event.decode(tree(), @widgets, params("name", "on_change", %{"value" => "Ann"})) ==
               {:ok, "rename",
                %Event{event: :on_change, widget_id: "name", widget_type: "Field", value: "Ann"}}

      assert {:ok, "rename", %Event{value: ""}} =
               Event.decode(tree(), @widgets, params("name", "on_change", %{"value" => ""}))
    end

    test "converts an :integer value" do
      assert {:ok, "step", %Event{value: 8, widget_type: "Stepper"}} =
               Event.decode(tree(), @widgets, params("n", "on_change", %{"value" => "8"}))
    end

    test "a value that does not convert is :invalid_value" do
      for value <- ["x", "1.5", ""] do
        assert Event.decode(tree(), @widgets, params("n", "on_change", %{"value" => value})) ==
                 {:error, :invalid_value}
      end
    end

    test "a missing or non-binary value is :invalid_value" do
      assert Event.decode(tree(), @widgets, params("name", "on_change")) ==
               {:error, :invalid_value}

      for value <- [%{"a" => "b"}, ["x"], 1, nil] do
        assert Event.decode(tree(), @widgets, params("name", "on_change", %{"value" => value})) ==
                 {:error, :invalid_value}
      end
    end

    test "an id that is not in the tree is :unknown_widget" do
      assert Event.decode(tree(), @widgets, params("nope", "on_press")) ==
               {:error, :unknown_widget}
    end

    test "params without a usable lvn_widget are :unknown_widget" do
      for bad <- [
            %{},
            %{"lvn_event" => "on_press"},
            %{"lvn_widget" => "", "lvn_event" => "on_press"},
            %{"lvn_widget" => 1, "lvn_event" => "on_press"},
            %{"lvn_widget" => ["inc"], "lvn_event" => "on_press"},
            nil,
            "inc",
            [lvn_widget: "inc"]
          ] do
        assert Event.decode(tree(), @widgets, bad) == {:error, :unknown_widget}
      end
    end

    test "a tree that is not a widget is :unknown_widget" do
      assert Event.decode(nil, @widgets, params("inc", "on_press")) == {:error, :unknown_widget}

      assert Event.decode("text", @widgets, params("inc", "on_press")) ==
               {:error, :unknown_widget}
    end

    test "an event the widget does not bind is :unbound_event" do
      # Declared by Button, but this Button binds no handler.
      assert Event.decode(tree(), @widgets, params("plain", "on_press")) ==
               {:error, :unbound_event}

      # A Text declares no events at all.
      assert Event.decode(tree(), @widgets, params("count", "on_press")) ==
               {:error, :unbound_event}
    end

    test "a bound but undeclared event is :unbound_event" do
      tree = Widget.new("Button", id: "b", label: "B", events: [on_change: "c"])

      assert Event.decode(tree, @widgets, params("b", "on_change", %{"value" => "x"})) ==
               {:error, :unbound_event}
    end

    test "an unknown or malformed event is :unbound_event" do
      for event <- ["on_nope", "press", "", "ON_PRESS", nil, 1, %{}] do
        assert Event.decode(tree(), @widgets, params("inc", event)) == {:error, :unbound_event}
      end

      assert Event.decode(tree(), @widgets, %{"lvn_widget" => "inc"}) == {:error, :unbound_event}
    end

    test "a widget type with no definition is :unbound_event" do
      assert Event.decode(tree(), Widgets.core(), params("n", "on_change", %{"value" => "1"})) ==
               {:error, :unbound_event}
    end

    test "a disabled Button is :disabled" do
      assert Event.decode(tree(disabled: true), @widgets, params("inc", "on_press")) ==
               {:error, :disabled}

      assert {:ok, "dec", _} =
               Event.decode(tree(disabled: true), @widgets, params("dec", "on_press"))
    end

    test "a disabled Field is :disabled before its value is checked" do
      tree = Widget.new("Field", id: "f", label: "F", disabled: true, events: [on_change: "c"])
      assert Event.decode(tree, @widgets, params("f", "on_change")) == {:error, :disabled}
    end

    test "a tree that is not validated decodes with prop defaults" do
      tree = %Widget{type: "Button", id: "b", props: %{label: "B"}, events: %{on_press: "p"}}
      assert {:ok, "p", %Event{}} = Event.decode(tree, @widgets, params("b", "on_press"))
    end

    test "an unknown event string creates no atom" do
      name = "on_nonexistent_xyz" <> Integer.to_string(System.unique_integer([:positive]))
      assert_raise ArgumentError, fn -> String.to_existing_atom(name) end

      assert Event.decode(tree(), @widgets, params("inc", name)) == {:error, :unbound_event}

      assert_raise ArgumentError, fn -> String.to_existing_atom(name) end
    end

    test "raises ArgumentError for a widgets list that is not definitions" do
      assert_raise ArgumentError, ~r/expects a list of widget definition modules/, fn ->
        Event.decode(tree(), :nope, params("inc", "on_press"))
      end

      assert_raise ArgumentError, ~r/String is not a widget definition/, fn ->
        Event.decode(tree(), [String], params("inc", "on_press"))
      end
    end

    test "never raises for random params on random core trees" do
      trees = 20_240_529 |> WidgetTreeGen.core_trees(50) |> Enum.map(&bind_buttons/1)
      seed = :rand.seed_s(:exsss, {1, 2, 3})

      strings = ["", "k0", "k1", "k2", "k3", "on_press", "on_change", "value", "true", "1"]

      Enum.reduce(trees, seed, fn tree, state ->
        Enum.reduce(1..20, state, fn _, state ->
          {widget, state} = pick([nil, 1, %{} | strings], state)
          {event, state} = pick([nil, :on_press | strings], state)
          {value, state} = pick([nil, [], %{"x" => 1} | strings], state)
          params = %{"lvn_widget" => widget, "lvn_event" => event, "value" => value}

          result = Event.decode(tree, Widgets.core(), params)

          assert match?({:ok, handler, %Event{}} when is_binary(handler), result) or
                   match?(
                     {:error, reason}
                     when reason in [:unknown_widget, :unbound_event, :disabled, :invalid_value],
                     result
                   )

          state
        end)
      end)
    end
  end

  # Binds `on_press` to the id of every keyed Button.
  defp bind_buttons(%Widget{type: "Button", id: id} = widget) when is_binary(id),
    do: %{widget | events: %{on_press: id}}

  defp bind_buttons(%Widget{children: children} = widget),
    do: %{widget | children: Enum.map(children, &bind_buttons/1)}

  defp bind_buttons(text), do: text

  defp pick(list, state) do
    {n, state} = :rand.uniform_s(length(list), state)
    {Enum.at(list, n - 1), state}
  end

  describe "decode/3 for the input widgets (R-026)" do
    defp input_tree(disabled) do
      Widget.new("Column", [], [
        Widget.new("TextField",
          id: "name",
          label: "Name",
          disabled: disabled,
          events: [on_change: "set", on_submit: "save"]
        ),
        Widget.new("Checkbox", id: "c", label: "C", disabled: disabled, events: [on_change: "c"]),
        Widget.new("Switch", id: "s", label: "S", disabled: disabled, events: [on_change: "s"]),
        Widget.new("Radio",
          id: "r",
          label: "R",
          group: "g",
          value: "m",
          disabled: disabled,
          events: [on_change: "r"]
        )
      ])
    end

    test "a TextField's on_change and on_submit carry the text" do
      for {event, handler} <- [{"on_change", "set"}, {"on_submit", "save"}] do
        assert Event.decode(
                 input_tree(false),
                 Widgets.core(),
                 params("name", event, %{"value" => "abc"})
               ) ==
                 {:ok, handler,
                  %Event{
                    event: String.to_existing_atom(event),
                    widget_id: "name",
                    widget_type: "TextField",
                    value: "abc"
                  }}
      end
    end

    test "Checkbox and Switch decode \"true\" and \"false\"; Radio gives its value" do
      for {id, type} <- [{"c", "Checkbox"}, {"s", "Switch"}],
          {raw, value} <- [{"true", true}, {"false", false}] do
        assert {:ok, ^id, %Event{event: :on_change, widget_type: ^type, value: ^value}} =
                 Event.decode(
                   input_tree(false),
                   Widgets.core(),
                   params(id, "on_change", %{"value" => raw})
                 )
      end

      assert {:ok, "r",
              %Event{event: :on_change, widget_id: "r", widget_type: "Radio", value: "m"}} =
               Event.decode(
                 input_tree(false),
                 Widgets.core(),
                 params("r", "on_change", %{"value" => "m"})
               )
    end

    test "LiveView's form keys (_target, _unused_*) are ignored" do
      extra = %{"value" => "abc", "_target" => ["value"], "_unused_value" => ""}

      assert {:ok, "set", %Event{value: "abc"}} =
               Event.decode(input_tree(false), Widgets.core(), params("name", "on_change", extra))
    end

    test "a non-boolean Checkbox value is :invalid_value; any disabled input is :disabled" do
      assert Event.decode(
               input_tree(false),
               Widgets.core(),
               params("c", "on_change", %{"value" => "maybe"})
             ) ==
               {:error, :invalid_value}

      for {id, event, value} <- [
            {"name", "on_change", "abc"},
            {"name", "on_submit", "abc"},
            {"c", "on_change", "true"},
            {"s", "on_change", "true"},
            {"r", "on_change", "m"}
          ] do
        assert Event.decode(
                 input_tree(true),
                 Widgets.core(),
                 params(id, event, %{"value" => value})
               ) ==
                 {:error, :disabled},
               "#{id} #{event}"
      end
    end
  end

  describe "decode/3 for the choice inputs (R-027)" do
    defp choice_tree(disabled) do
      Widget.new("Column", [], [
        Widget.new("Slider",
          id: "vol",
          label: "Volume",
          step: 0.5,
          disabled: disabled,
          events: [on_change: "vol"]
        ),
        Widget.new(
          "Dropdown",
          [id: "size", label: "Size", disabled: disabled, events: [on_change: "size"]],
          [Widget.new("DropdownItem", label: "Medium", value: "m")]
        ),
        Widget.new("DatePicker",
          id: "start",
          label: "Start",
          disabled: disabled,
          events: [on_change: "start"]
        )
      ])
    end

    test "a Slider gives an integer for \"70\" and a float for \"2.5\"" do
      for {raw, value} <- [{"70", 70}, {"2.5", 2.5}] do
        assert Event.decode(
                 choice_tree(false),
                 Widgets.core(),
                 params("vol", "on_change", %{"value" => raw})
               ) ==
                 {:ok, "vol",
                  %Event{event: :on_change, widget_id: "vol", widget_type: "Slider", value: value}}
      end
    end

    test "a Dropdown gives the item value and a DatePicker the ISO date" do
      assert {:ok, "size", %Event{widget_type: "Dropdown", value: "m"}} =
               Event.decode(
                 choice_tree(false),
                 Widgets.core(),
                 params("size", "on_change", %{"value" => "m"})
               )

      assert {:ok, "start", %Event{widget_type: "DatePicker", value: "2027-01-15"}} =
               Event.decode(
                 choice_tree(false),
                 Widgets.core(),
                 params("start", "on_change", %{"value" => "2027-01-15"})
               )
    end

    test "a slider value of \"abc\" is :invalid_value; any disabled choice input is :disabled" do
      assert Event.decode(
               choice_tree(false),
               Widgets.core(),
               params("vol", "on_change", %{"value" => "abc"})
             ) ==
               {:error, :invalid_value}

      for {id, value} <- [{"vol", "40"}, {"size", "m"}, {"start", "2027-01-15"}] do
        assert Event.decode(
                 choice_tree(true),
                 Widgets.core(),
                 params(id, "on_change", %{"value" => value})
               ) ==
                 {:error, :disabled},
               id
      end
    end
  end

  describe "decode/3 inside a Form (R-028)" do
    defp form_tree do
      Widget.new(
        "Form",
        [id: "f", label: "F", submit_label: "Send", events: [on_submit: "save"]],
        [
          Widget.new("TextField", id: "email", label: "Email", events: [on_change: "email"]),
          Widget.new("Slider", id: "vol", label: "Volume", events: [on_change: "vol"])
        ]
      )
    end

    test "lvn_value_name names the form field that holds the value" do
      extra = %{"lvn_value_name" => "email", "email" => "a@b.c", "vol" => "40"}

      assert Event.decode(form_tree(), Widgets.core(), params("email", "on_change", extra)) ==
               {:ok, "email",
                %Event{
                  event: :on_change,
                  widget_id: "email",
                  widget_type: "TextField",
                  value: "a@b.c"
                }}

      extra = %{"lvn_value_name" => "vol", "email" => "a@b.c", "vol" => "40"}

      assert {:ok, "vol", %Event{widget_type: "Slider", value: 40}} =
               Event.decode(form_tree(), Widgets.core(), params("vol", "on_change", extra))
    end

    test "an explicit \"value\" wins; a missing or non-string named field is :invalid_value" do
      extra = %{"value" => "explicit", "lvn_value_name" => "email", "email" => "named"}

      assert {:ok, "email", %Event{value: "explicit"}} =
               Event.decode(form_tree(), Widgets.core(), params("email", "on_change", extra))

      for extra <- [
            %{"lvn_value_name" => "email"},
            %{"lvn_value_name" => "email", "email" => ["a"]},
            %{"lvn_value_name" => 1, "email" => "a"}
          ] do
        assert Event.decode(form_tree(), Widgets.core(), params("email", "on_change", extra)) ==
                 {:error, :invalid_value},
               inspect(extra)
      end
    end

    test "the Form's on_submit has no value and ignores the form fields" do
      extra = %{"email" => "a@b.c", "vol" => "40"}

      assert Event.decode(form_tree(), Widgets.core(), params("f", "on_submit", extra)) ==
               {:ok, "save",
                %Event{event: :on_submit, widget_id: "f", widget_type: "Form", value: nil}}
    end
  end
end
