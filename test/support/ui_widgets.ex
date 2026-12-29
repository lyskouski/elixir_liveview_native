defmodule LiveViewNative.UI.TestWidgets do
  @moduledoc false
  # Test-only widget definitions for `LiveViewNative.UI.Template` (R-004).
  # The real core widgets are roadmap item R-007.

  defmodule Column do
    @moduledoc false
    use LiveViewNative.UI.WidgetDef, type: "Column"
    prop(:spacing, :integer)
    accessibility(role: :generic)
  end

  defmodule Row do
    @moduledoc false
    use LiveViewNative.UI.WidgetDef, type: "Row"
    prop(:spacing, :integer)
    accessibility(role: :generic)
  end

  defmodule Text do
    @moduledoc false
    use LiveViewNative.UI.WidgetDef, type: "Text"
    prop(:font_size, :integer)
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
