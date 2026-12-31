defmodule GalleryWeb.Screens.GridView do
  @moduledoc "The `GridView` screen: the days of a week in a grid of three columns."
  use GalleryWeb.WidgetScreen, name: :grid_view, title: "GridView"

  @days ~w(Monday Tuesday Wednesday Thursday Friday Saturday Sunday)

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a three-column `GridView` named \"Days of the week\"."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    cells =
      for day <- @days do
        Widget.new("Container", [id: "day-#{String.downcase(day)}", padding: 8, border: 1], [
          Widget.new("Text", [id: "day-text-#{String.downcase(day)}"], [day])
        ])
      end

    [
      Widget.new(
        "GridView",
        [id: "week", label: "Days of the week", columns: 3, spacing: 8, run_spacing: 8],
        cells
      )
    ]
  end
end
