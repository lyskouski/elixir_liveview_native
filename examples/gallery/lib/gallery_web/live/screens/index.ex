defmodule GalleryWeb.Screens.Index do
  @moduledoc """
  The first screen (`/gallery`): one `Card` per group, named by the group,
  with one pressable `ListTile` per widget. The tile's title is the widget
  type and its second line the entry's description.

  Pressing a tile pushes that widget's screen with `from_index: true`, so
  Back on the widget screen is a pop and focus returns to the tile
  (WCAG 2.4.3). Every tile is a native button named by a distinct widget
  type (2.4.4, 4.1.2).
  """
  use LiveViewNative.UI.Screen, name: :index, title: "Widget gallery"

  alias GalleryWeb.Catalog
  alias LiveViewNative.UI.{Event, Screen, Widget}

  @impl Screen
  @doc "Renders the `AppBar`, a short intro and one `Card` of tiles per group."
  @spec render(map()) :: Widget.t()
  def render(_assigns) do
    cards =
      for group <- Catalog.groups() do
        tiles =
          for entry <- Catalog.entries(), entry.group == group do
            Widget.new("ListTile",
              id: Catalog.tile_id(entry),
              title: entry.title,
              subtitle: entry.description,
              trailing_icon: "chevron_right",
              events: [on_press: "open"]
            )
          end

        Widget.new("Card", [label: group], tiles)
      end

    Widget.new("Scaffold", [], [
      Widget.new("AppBar", id: "app-bar", title: "Widget gallery"),
      Widget.new(
        "Column",
        [id: "demo", spacing: :m],
        [
          Widget.new("Text", [id: "intro"], [
            "Every core widget on its own screen. Pick one to see it in use."
          ])
          | cards
        ]
      )
    ])
  end

  @impl Screen
  @doc """
  `"open"` pushes the screen of the pressed tile. A tile id that names no
  entry does nothing; no atom is created from the id.
  """
  @spec handle_event(String.t(), Event.t(), Screen.t()) ::
          {:noreply, Screen.t()} | Screen.navigation()
  def handle_event("open", %Event{widget_id: "open-" <> name}, screen) do
    case Catalog.fetch(name) do
      {:ok, entry} -> {:push, entry.name, screen, from_index: true}
      :error -> {:noreply, screen}
    end
  end

  def handle_event(_handler, _event, screen), do: {:noreply, screen}
end
