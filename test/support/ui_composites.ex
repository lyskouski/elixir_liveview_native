# Composite widgets for the tests of R-036 (docs/adr/R-036.md, D9).
#
# `SettingRow` is the documented example. Its source, from the line after
# `defmodule` to the closing `end`, must stay equal to the snippet in the
# `LiveViewNative.UI.WidgetDef` moduledoc ("Composite widgets") and in
# `docs/implementation-flow/R-036.md`; `composite_test.exs` compares them.
# The other modules are fixtures for the error and edge cases.

defmodule LiveViewNative.UI.TestComposites.SettingRow do
  use LiveViewNative.UI.WidgetDef, type: "SettingRow", composite: true

  alias LiveViewNative.UI.Widget

  prop(:title, :string, required: true)
  prop(:description, :string)
  prop(:checked, :boolean, default: false)
  prop(:disabled, :boolean, default: false)
  prop(:action, :string)
  event(:on_change, value: :boolean)

  @impl true
  def build(%Widget{id: id, props: props, events: events}) do
    switch =
      Widget.new("Switch",
        id: "#{id}-switch",
        label: props.title,
        checked: props.checked,
        disabled: props.disabled,
        action: props[:action],
        events: Map.take(events, [:on_change])
      )

    Widget.new("Column", [], [switch | description(id, props[:description])])
  end

  defp description(id, text) when is_binary(text) do
    if String.trim(text) == "",
      do: [],
      else: [Widget.new("Text", [id: "#{id}-description", style: :caption], [text])]
  end

  defp description(_id, _none), do: []
end

defmodule LiveViewNative.UI.TestComposites.Section do
  @moduledoc false
  # Passes its children through: a heading built by the composite, then
  # the children the app wrote, which keep their own ids.
  use LiveViewNative.UI.WidgetDef, type: "Section", composite: true

  alias LiveViewNative.UI.Widget

  prop(:title, :string, required: true)

  @impl true
  def build(%Widget{id: id, props: props, children: children}) do
    heading = Widget.new("Text", [id: id && "#{id}-title", style: :title], [props.title])
    Widget.new("Column", [], [heading | children])
  end
end

defmodule LiveViewNative.UI.TestComposites.WifiSetting do
  @moduledoc false
  # A composite whose build/1 returns another composite.
  use LiveViewNative.UI.WidgetDef, type: "WifiSetting", composite: true

  alias LiveViewNative.UI.Widget

  prop(:checked, :boolean, default: false)
  event(:on_change, value: :boolean)

  @impl true
  def build(%Widget{id: id, props: props, events: events}) do
    Widget.new("SettingRow",
      id: "#{id}-row",
      title: "Wi-Fi",
      checked: props.checked,
      events: events
    )
  end
end

defmodule LiveViewNative.UI.TestComposites.BadBuild do
  @moduledoc false
  use LiveViewNative.UI.WidgetDef, type: "BadBuild", composite: true

  @impl true
  def build(_widget), do: :oops
end

defmodule LiveViewNative.UI.TestComposites.Loop do
  @moduledoc false
  # Builds itself, so expansion never ends without the depth limit.
  use LiveViewNative.UI.WidgetDef, type: "Loop", composite: true

  alias LiveViewNative.UI.Widget

  @impl true
  def build(%Widget{id: id}), do: Widget.new("Loop", id: id)
end

defmodule LiveViewNative.UI.TestComposites.BadId do
  @moduledoc false
  # Gives an inner widget an id that does not start with the composite id.
  use LiveViewNative.UI.WidgetDef, type: "BadId", composite: true

  alias LiveViewNative.UI.Widget

  @impl true
  def build(%Widget{}) do
    Widget.new("Column", [], [Widget.new("Switch", id: "switch", label: "Wi-Fi")])
  end
end

defmodule LiveViewNative.UI.TestComposites.BrokenInside do
  @moduledoc false
  # Builds a Text with an unknown prop, to show how validation errors of a
  # built tree are moved to the composite.
  use LiveViewNative.UI.WidgetDef, type: "BrokenInside", composite: true

  alias LiveViewNative.UI.Widget

  @impl true
  def build(%Widget{}) do
    Widget.new("Column", [], [Widget.new("Text", [colour: :red], ["x"])])
  end
end

defmodule LiveViewNative.UI.TestComposites.CoreName do
  @moduledoc false
  # A composite that takes the type of a core widget.
  use LiveViewNative.UI.WidgetDef, type: "Button", composite: true

  alias LiveViewNative.UI.Widget

  @impl true
  def build(%Widget{}), do: Widget.new("Text", [], ["x"])
end

defmodule LiveViewNative.UI.TestComposites.Spy do
  @moduledoc false
  # Records the argument of build/1 in the calling process, so a test can
  # check that build/1 gets only the %Widget{}.
  use LiveViewNative.UI.WidgetDef, type: "Spy", composite: true

  alias LiveViewNative.UI.Widget

  prop(:label, :string, default: "Spy")

  @impl true
  def build(%Widget{} = widget) do
    Process.put(:composite_spy_arg, widget)
    Widget.new("Text", [], [widget.props.label])
  end
end
