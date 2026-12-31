defmodule GalleryWeb.Screens.ScrollView do
  @moduledoc "The `ScrollView` screen: release notes in a region of fixed height that scrolls."
  use GalleryWeb.WidgetScreen, name: :scroll_view, title: "ScrollView"

  @notes [
    "Version 1.8 adds a dark theme.",
    "Version 1.7 makes search faster.",
    "Version 1.6 adds hotkeys to every main action.",
    "Version 1.5 adds a gallery of every widget.",
    "Version 1.4 lets you remap hotkeys.",
    "Version 1.3 adds bottom sheets.",
    "Version 1.2 adds date pickers.",
    "Version 1.1 fixes the login screen.",
    "Version 1.0 is the first release."
  ]

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a `ScrollView` named \"Release notes\", 160 px high, holding nine texts."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    notes =
      for {note, index} <- Enum.with_index(@notes, 1) do
        Widget.new("Text", [id: "note-#{index}"], [note])
      end

    [
      Widget.new("ScrollView", [id: "release-notes", label: "Release notes", height: 160], [
        Widget.new("Column", [id: "notes-column", spacing: :s], notes)
      ])
    ]
  end
end
