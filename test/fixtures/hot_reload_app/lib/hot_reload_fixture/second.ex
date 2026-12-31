defmodule HotReloadFixture.Second do
  @moduledoc false
  use LiveViewNative.UI.Screen, name: :second, title: "Second", children: [:inner]

  alias LiveViewNative.UI.{Screen, ScreenManager, Widget}

  @impl true
  def mount(params, screen) do
    inner =
      Enum.reduce(
        [HotReloadFixture.InnerList, HotReloadFixture.InnerItem],
        ScreenManager.new(),
        fn
          module, manager ->
            {:ok, child} = Screen.new(module, params)
            ScreenManager.add(manager, child)
        end
      )

    {:ok, assign(screen, :inner, inner)}
  end

  @impl true
  def render(assigns) do
    notes = for i <- 1..6, do: Widget.new("Text", [id: "note-#{i}"], ["Note #{i}"])

    Widget.new("Column", [], [
      Widget.new("Text", [id: "second-text"], ["Second screen"]),
      Widget.new("ScrollView", [id: "scroll", label: "Notes", height: 120], [
        Widget.new("Column", [id: "notes"], notes)
      ]),
      Widget.new("Button", id: "second-back", label: "Back", events: [on_press: "back"]),
      ScreenManager.render(assigns.inner)
    ])
  end

  @impl true
  def handle_event("back", _event, screen), do: {:pop, screen}
end
