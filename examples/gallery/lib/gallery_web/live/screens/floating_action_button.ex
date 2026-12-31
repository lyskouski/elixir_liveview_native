defmodule GalleryWeb.Screens.FloatingActionButton do
  @moduledoc """
  The `FloatingActionButton` screen: a "New note" button in the screen's
  `Scaffold` slot, after the body in reading and focus order.
  """
  use GalleryWeb.WidgetScreen, name: :floating_action_button, title: "FloatingActionButton"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with no notes."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, notes: 0)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the note count."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("Text", [id: "fab-intro"], [
        "The floating button is the main action of this page. It comes last in focus order."
      ]),
      Widget.new("Text", [id: "note-count"], ["Notes created: #{assigns.notes}"])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "Puts an extended `FloatingActionButton` into the `Scaffold`."
  @spec slots(map()) :: [Widget.t()]
  def slots(_assigns) do
    [
      Widget.new("FloatingActionButton",
        id: "new-note",
        icon: "add",
        label: "New note",
        extended: true,
        events: [on_press: "new_note"]
      )
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"new_note\"` counts one new note."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("new_note", _event, screen), do: {:noreply, update(screen, :notes, &(&1 + 1))}
end
