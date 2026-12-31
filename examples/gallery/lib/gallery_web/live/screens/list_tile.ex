defmodule GalleryWeb.Screens.ListTile do
  @moduledoc """
  The `ListTile` screen: a pressable Wi-Fi row that can be selected, and a
  static contact row with a decorative avatar.
  """
  use GalleryWeb.WidgetScreen, name: :list_tile, title: "ListTile"

  @impl GalleryWeb.WidgetScreen
  @doc "Starts with Wi-Fi not selected."
  @spec init(Screen.t()) :: Screen.t()
  def init(screen), do: assign(screen, selected: false)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a pressable `ListTile`, a static one and the selection as text."
  @spec demo(map()) :: [Widget.t()]
  def demo(assigns) do
    [
      Widget.new("ListTile",
        id: "wifi",
        title: "Wi-Fi",
        subtitle: "Home network",
        leading_icon: "settings",
        trailing_text: "Connected",
        selected: assigns.selected,
        events: [on_press: "wifi"]
      ),
      Widget.new("ListTile", [id: "contact", title: "Ada Lovelace", subtitle: "Mathematician"], [
        Widget.new("Avatar", id: "contact-avatar", initials: "AL", decorative: true)
      ]),
      Widget.new("Text", [id: "wifi-selected"], [
        "Wi-Fi selected: #{if assigns.selected, do: "yes", else: "no"}"
      ])
    ]
  end

  @impl GalleryWeb.WidgetScreen
  @doc "`\"wifi\"` flips the selection."
  @spec demo_event(String.t(), Event.t(), Screen.t()) :: {:noreply, Screen.t()}
  def demo_event("wifi", _event, screen), do: {:noreply, update(screen, :selected, &(not &1))}
end
