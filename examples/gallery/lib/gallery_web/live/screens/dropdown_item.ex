defmodule GalleryWeb.Screens.DropdownItem do
  @moduledoc """
  The `DropdownItem` screen: the items of a `Dropdown`, the only parent a
  `DropdownItem` can have, with one item disabled.
  """
  use GalleryWeb.WidgetScreen, name: :dropdown_item, title: "DropdownItem"

  @sizes [
    {"s", "Small", false},
    {"m", "Medium", false},
    {"l", "Large", false},
    {"xl", "Extra large (sold out)", true}
  ]

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with the medium size."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, size: "m")

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a `Dropdown` of four `DropdownItem`s, the last one disabled, and the choice."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    items =
      for {value, label, disabled} <- @sizes do
        Widget.new("DropdownItem",
          id: "size-#{value}",
          label: label,
          value: value,
          disabled: disabled
        )
      end

    {_value, label, _disabled} = List.keyfind(@sizes, assigns.size, 0)

    [
      Widget.new(
        "Dropdown",
        [id: "size", label: "Size", value: assigns.size, events: [on_change: "size"]],
        items
      ),
      Widget.new("Text", [id: "size-value"], ["Size: #{label}"])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"size\"` keeps the chosen size; an unknown or disabled value is ignored."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("size", %Event{value: value}, screen) do
    case List.keyfind(@sizes, value, 0) do
      {_value, _label, false} -> {:noreply, assign(screen, size: value)}
      _other -> {:noreply, screen}
    end
  end
end
