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

    accessibility(
      role: :button,
      name: {:prop, :label},
      state: [disabled: {:prop, :disabled}]
    )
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
