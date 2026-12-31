defmodule GalleryWeb.Screens.Chip do
  @moduledoc """
  The `Chip` screen: a toggle chip with a remove button, a static chip,
  and the state of both as text, so the state is never shown by color
  alone.
  """
  use GalleryWeb.WidgetScreen, name: :chip, title: "Chip"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with the filter on and the tag present."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, selected: true, removed: false)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders the chips and their state, or a restore button once the tag is removed."
  @spec demo(map()) :: [Widget.t()]
  def demo(%{removed: true}) do
    [
      Widget.new("Text", [id: "chip-state"], ["Tag Elixir removed"]),
      Widget.new("Button", id: "restore", label: "Restore tag", events: [on_press: "restore"])
    ]
  end

  def demo(assigns) do
    [
      Widget.new("Row", [id: "chips", spacing: :s], [
        Widget.new("Chip",
          id: "elixir",
          label: "Elixir",
          icon: "filter_list",
          selected: assigns.selected,
          delete_label: "Remove Elixir",
          events: [on_press: "toggle", on_delete: "remove"]
        ),
        Widget.new("Chip", id: "static-chip", label: "Beginner friendly")
      ]),
      Widget.new("Text", [id: "chip-state"], [
        "Filter Elixir: #{if assigns.selected, do: "on", else: "off"}"
      ])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"toggle\"` flips the filter, `\"remove\"` removes the tag and `\"restore\"` brings it back."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("toggle", _event, screen), do: {:noreply, update(screen, :selected, &(not &1))}
  def demo_event("remove", _event, screen), do: {:noreply, assign(screen, removed: true)}
  def demo_event("restore", _event, screen), do: {:noreply, assign(screen, removed: false)}
end
