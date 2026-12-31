defmodule GalleryWeb.Screens.Adaptive do
  @moduledoc """
  The `Adaptive` screen: a mail list and a message, in one column on a
  compact screen and side by side on an expanded one.
  """
  use GalleryWeb.WidgetScreen, name: :adaptive, title: "Adaptive"

  @impl GalleryWeb.WidgetScreen
  @doc """
  Renders an `Adaptive` with a default (compact) layout and an
  `AdaptiveLayout` with `min_width: :expanded`.
  """
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("Adaptive", [id: "mail-layout"], [
        Widget.new("AdaptiveLayout", [id: "compact-layout"], [
          Widget.new("Column", [id: "compact-column", spacing: :s], [
            Widget.new("Text", [id: "compact-text"], ["Compact layout: one column"]),
            Widget.new("Text", [id: "compact-inbox"], ["Inbox: 3 messages"]),
            Widget.new("Text", [id: "compact-message"], ["Select a message to read it."])
          ])
        ]),
        Widget.new("AdaptiveLayout", [id: "expanded-layout", min_width: :expanded], [
          Widget.new("Row", [id: "expanded-row", spacing: :l], [
            Widget.new("Text", [id: "expanded-text"], ["Expanded layout: two columns"]),
            Widget.new("Text", [id: "expanded-inbox"], ["Inbox: 3 messages"]),
            Widget.new("Text", [id: "expanded-message"], ["Select a message to read it."])
          ])
        ])
      ])
    ]
  end
end
