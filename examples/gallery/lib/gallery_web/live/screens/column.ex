defmodule GalleryWeb.Screens.Column do
  @moduledoc "The `Column` screen: three steps of a recipe, one below the other."
  use GalleryWeb.WidgetScreen, name: :column, title: "Column"

  @impl GalleryWeb.WidgetScreen
  @doc "Renders a `Column` of three texts with small spacing."
  @spec demo(map()) :: [Widget.t()]
  def demo(_assigns) do
    [
      Widget.new("Text", [id: "column-intro"], [
        "A Column places its children one below the other."
      ]),
      Widget.new("Column", [id: "steps", spacing: :s], [
        Widget.new("Text", [id: "step-1"], ["1. Boil the water."]),
        Widget.new("Text", [id: "step-2"], ["2. Add the pasta."]),
        Widget.new("Text", [id: "step-3"], ["3. Cook for ten minutes."])
      ])
    ]
  end
end
