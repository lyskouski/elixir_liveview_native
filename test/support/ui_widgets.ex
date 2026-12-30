defmodule LiveViewNative.UI.TestWidgets do
  @moduledoc false
  # Test-only widget definitions for `LiveViewNative.UI.Template` (R-004).
  # The real core widgets are roadmap item R-007.

  # `spacing` mirrors the core definition, which also takes a spacing token
  # since R-029 (docs/adr/R-029.md, D4).
  defmodule Column do
    @moduledoc false
    use LiveViewNative.UI.WidgetDef, type: "Column"
    prop(:spacing, {:or, [:integer, {:one_of, [:xs, :s, :m, :l, :xl]}]})
    accessibility(role: :generic)
  end

  defmodule Row do
    @moduledoc false
    use LiveViewNative.UI.WidgetDef, type: "Row"
    prop(:spacing, {:or, [:integer, {:one_of, [:xs, :s, :m, :l, :xl]}]})
    accessibility(role: :generic)
  end

  defmodule Text do
    @moduledoc false
    use LiveViewNative.UI.WidgetDef, type: "Text"
    prop(:font_size, :integer)

    prop(:style, {:one_of, [:display, :headline, :title, :body, :label, :caption]},
      default: :body
    )

    prop(:weight, {:one_of, [:regular, :medium, :bold]}, default: :regular)
    prop(:italic, :boolean, default: false)
    prop(:align, {:one_of, [:start, :center, :end, :justify]})
    accessibility(role: :text, name: :children)
  end

  defmodule Button do
    @moduledoc false
    use LiveViewNative.UI.WidgetDef, type: "Button"
    prop(:label, :string, required: true)
    prop(:disabled, :boolean, default: false)
    prop(:variant, {:one_of, [:filled, :outlined]}, default: :filled)
    prop(:width, :number)
    prop(:action, :string)
    event(:on_press)

    accessibility(
      role: :button,
      name: {:prop, :label},
      state: [disabled: {:prop, :disabled}]
    )
  end

  # Not in `all/0`: an input-like widget that emits `on_change` with a
  # string value (R-009). No core widget emits `on_change` yet.
  defmodule Field do
    @moduledoc false
    use LiveViewNative.UI.WidgetDef, type: "Field"
    prop(:label, :string, required: true)
    prop(:text, :string, default: "")
    prop(:disabled, :boolean, default: false)
    event(:on_change, value: :string)

    accessibility(
      role: :textbox,
      name: {:prop, :label},
      value: {:prop, :text},
      state: [disabled: {:prop, :disabled}]
    )
  end

  # Not in `all/0`: emits `on_change` with an integer value (R-009).
  defmodule Stepper do
    @moduledoc false
    use LiveViewNative.UI.WidgetDef, type: "Stepper"
    event(:on_change, value: :integer)
    accessibility(role: :generic)
  end

  # Not in `all/0`: a button that also has a gesture no keyboard can
  # trigger, so `assert_accessible/1` reports it as pointer-only (R-062).
  defmodule LongPress do
    @moduledoc false
    use LiveViewNative.UI.WidgetDef, type: "LongPress"
    prop(:label, :string, required: true)
    event(:on_press)
    event(:on_long_press)
    accessibility(role: :button, name: {:prop, :label})
  end

  defmodule Divider do
    @moduledoc false
    use LiveViewNative.UI.WidgetDef, type: "Divider"
    accessibility(:decorative)
  end

  defmodule Bag do
    @moduledoc false
    use LiveViewNative.UI.WidgetDef, type: "Bag"
    prop(:a, :atom)
    prop(:m, :map)
    prop(:l, :list)
    prop(:li, {:list, :integer})
    prop(:f, :float)
    prop(:n, :number)
    prop(:s, :string)
    prop(:x, :any)
    accessibility(:decorative)
  end

  @doc false
  def all, do: [Column, Row, Text, Button, Divider, Bag]
end
