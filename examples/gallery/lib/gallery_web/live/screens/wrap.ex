defmodule GalleryWeb.Screens.Wrap do
  @moduledoc "The `Wrap` screen: tags that flow onto a new line on a narrow screen."
  use GalleryWeb.WidgetScreen, name: :wrap, title: "Wrap"

  @tags ~w(Elixir Phoenix LiveView Erlang OTP Accessibility Testing Design)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a `Wrap` of static `Chip`s."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new(
        "Wrap",
        [id: "tags", spacing: 8, run_spacing: 8],
        for(tag <- @tags, do: Widget.new("Chip", id: "tag-#{String.downcase(tag)}", label: tag))
      )
    ]
  end
end
