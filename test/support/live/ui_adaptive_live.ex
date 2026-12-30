# The adaptive layout fixture (R-093). See `docs/adr/R-093.md`.

defmodule LiveViewNativeTest.UI.AdaptiveAppLive do
  @moduledoc false
  # Routed at /ui/adaptive. One screen for phone, tablet and desktop sizes,
  # inside a SafeArea:
  #
  #   * default (compact): a single column with the title, the notes list
  #     and the Save button;
  #   * min_width :medium: the same column with the detail pane below the
  #     list;
  #   * min_width :expanded: the list and the detail pane side by side;
  #   * min_width :expanded, input :pointer: side by side, plus a visible
  #     hint for the Save hotkey.
  #
  # Each layout has a marker Text (`layout-default`, `layout-medium`,
  # `layout-expanded`, `layout-expanded-pointer`), so tests can tell which
  # one is on screen. "save", "title", "notes" and "detail" are the same
  # ids in every layout, and "save" names the action :save (Ctrl+S) in
  # each. `{:observe, pid}` makes the view report every handled "save" and,
  # from its own process only, every `widget_tree/1` call with the width
  # class it rendered for.
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Notes"

  alias LiveViewNative.UI.{Action, Event, Widget}
  alias LiveViewNative.UI.Action.Keymap

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, assign(socket, owner: self(), observer: nil, keymap: keymap())}
  end

  @doc false
  def keymap do
    {:ok, keymap} =
      Keymap.new([Action.new!(id: :save, label: "Save", hotkeys: %{web: "Ctrl+S"})])

    keymap
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap

  @impl LiveViewNative.UI.App
  def widget_tree(assigns) do
    if assigns[:observer] && self() == assigns[:owner] do
      send(assigns.observer, {:widget_tree_called, assigns.lvn_environment.width_class})
    end

    tree()
  end

  @doc false
  # The tree, also used directly by the TestRenderer and HTMLRenderer tests.
  def tree do
    Widget.new("SafeArea", [id: "safe"], [
      Widget.new("Adaptive", [id: "main"], [
        Widget.new("AdaptiveLayout", [], [
          Widget.new("Column", [spacing: 8], [
            marker("layout-default"),
            title(),
            notes(),
            save()
          ])
        ]),
        Widget.new("AdaptiveLayout", [min_width: :medium], [
          Widget.new("Column", [spacing: 16], [
            marker("layout-medium"),
            title(),
            notes(),
            detail(),
            save()
          ])
        ]),
        Widget.new("AdaptiveLayout", [min_width: :expanded], [
          Widget.new("Row", [spacing: 24], [
            notes(),
            Widget.new("Column", [spacing: 16], [marker("layout-expanded"), detail(), save()])
          ])
        ]),
        Widget.new("AdaptiveLayout", [min_width: :expanded, input: :pointer], [
          Widget.new("Row", [spacing: 24], [
            notes(),
            Widget.new("Column", [spacing: 16], [
              marker("layout-expanded-pointer"),
              detail(),
              Widget.new("Text", [id: "hint"], ["Press Ctrl+S to save"]),
              save()
            ])
          ])
        ])
      ])
    ])
  end

  defp marker(id), do: Widget.new("Text", [id: id], [id])
  defp title, do: Widget.new("Text", [id: "title", font_size: 24], ["Notes"])
  defp detail, do: Widget.new("Text", [id: "detail"], ["Milk: 2 litres"])

  defp notes do
    Widget.new("ListView", [id: "notes", label: "Notes"], [
      Widget.new("Text", [id: "note-1"], ["Milk"]),
      Widget.new("Text", [id: "note-2"], ["Bread"])
    ])
  end

  defp save do
    Widget.new("Button", id: "save", label: "Save", action: "save", events: [on_press: "save"])
  end

  @impl Phoenix.LiveView
  def handle_event("save", %Event{} = event, socket) do
    if pid = socket.assigns.observer, do: send(pid, {:lvn_event, "save", event})
    {:noreply, socket}
  end

  @impl Phoenix.LiveView
  def handle_info({:observe, pid}, socket), do: {:noreply, assign(socket, :observer, pid)}
end
