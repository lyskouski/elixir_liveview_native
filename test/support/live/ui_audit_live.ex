defmodule LiveViewNativeTest.UI.AuditAppLive do
  @moduledoc false
  # Not routed; mounted with `live_isolated/3` and
  # `session: %{"entry" => {module, state}}` (docs/adr/R-035.md, D4). It
  # shows the tree of one `LiveViewNative.UI.AccessibilityCatalog` entry
  # with the entry's keymap, and changes the tree the way an app that
  # stores every value would: a change sets `checked` or `value`, a
  # dismissal, close, result or action closes the overlay, a selection sets
  # the bar's `selected`, and a press flips a toggle chip's `selected`.
  # The App has no platform check: it uses only the widget tree.
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Audit"

  alias LiveViewNative.UI.{AccessibilityCatalog, Event, Widget}

  @impl Phoenix.LiveView
  def mount(_params, %{"entry" => {module, state}}, socket) do
    entry = AccessibilityCatalog.entry!(module, state)

    {:ok,
     socket
     |> assign(tree: entry.tree, keymap: AccessibilityCatalog.keymap(entry))
     |> stream(:notes, [%{id: 1, title: "Milk"}, %{id: 2, title: "Bread"}])}
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap

  @impl LiveViewNative.UI.App
  def widget_tree(assigns), do: assigns.tree

  @impl LiveViewNative.UI.App
  def list_item("notes", note, _assigns),
    do: Widget.new("Text", [id: "note-#{note.id}"], [note.title])

  @impl Phoenix.LiveView
  def handle_event(_name, %Event{} = event, socket) do
    tree = socket.assigns.tree |> update(event) |> open_overlays(event)
    {:noreply, assign(socket, :tree, tree)}
  end

  # A press on an overlay's opener opens it, as `OverlayScreens` does.
  defp open_overlays(%Widget{props: %{opener: id} = props} = widget, %Event{
         event: :on_press,
         widget_id: id
       }),
       do: %{widget | props: Map.put(props, :open, true)}

  defp open_overlays(%Widget{children: children} = widget, event),
    do: %{widget | children: Enum.map(children, &open_overlays(&1, event))}

  defp open_overlays(text, _event), do: text

  defp update(%Widget{id: id} = widget, %Event{widget_id: id} = event),
    do: %{widget | props: change(widget, event)}

  defp update(%Widget{children: children} = widget, event),
    do: %{widget | children: Enum.map(children, &update(&1, event))}

  defp update(text, _event), do: text

  defp change(%Widget{type: type, props: props}, %Event{event: :on_change, value: value}) do
    case type do
      t when t in ["Checkbox", "Switch"] -> Map.put(props, :checked, value)
      "Radio" -> Map.put(props, :checked, true)
      _input -> Map.put(props, :value, value)
    end
  end

  defp change(%Widget{props: props}, %Event{event: event})
       when event in [:on_dismiss, :on_close, :on_result, :on_action],
       do: Map.put(props, :open, false)

  defp change(%Widget{type: type, props: props}, %Event{event: :on_select, value: value})
       when type in ["TabBar", "BottomNavigationBar", "Drawer"],
       do: Map.put(props, :selected, value)

  defp change(%Widget{type: "Chip", props: %{selected: selected} = props}, %Event{
         event: :on_press
       })
       when is_boolean(selected),
       do: Map.put(props, :selected, not selected)

  defp change(%Widget{props: props}, _event), do: props
end
