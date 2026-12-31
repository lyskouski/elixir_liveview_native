defmodule GalleryWeb.WidgetScreen do
  @moduledoc """
  The shell shared by every widget screen of the gallery.

      defmodule GalleryWeb.Screens.Slider do
        use GalleryWeb.WidgetScreen, name: :slider, title: "Slider"

        @impl GalleryWeb.WidgetScreen
        def init(screen), do: assign(screen, volume: 40)

        @impl GalleryWeb.WidgetScreen
        def demo(assigns) do
          [Widget.new("Slider", id: "volume", label: "Volume", value: assigns.volume,
             events: [on_change: "volume"])]
        end

        @impl GalleryWeb.WidgetScreen
        def demo_event("volume", event, screen), do: {:noreply, assign(screen, volume: event.value)}
      end

  `use GalleryWeb.WidgetScreen, name: name, title: title` makes the module
  a `LiveViewNative.UI.Screen` with `lazy: true` (it is mounted on its
  first entry, not on every page load) and renders:

      Scaffold
      ├── AppBar(title: title)  [actions(assigns) ++ [Back]]
      ├── Column(id: "demo")    demo(assigns)
      └── slots(assigns)        Drawer, BottomNavigationBar, FloatingActionButton

  so every page has one `main` landmark (the `Scaffold` body), one banner
  (the `AppBar`) and one level 1 heading, the screen's title (WCAG 1.3.1,
  2.4.6). The `Scaffold` sorts the slots, so the reading and focus order is
  always bar, drawer, body, bottom bar, floating action button (2.4.3).

  **Back** is a `Button` with id `"back"` and the keymap action `"back"`
  (`Alt+Shift+ArrowLeft`, see `GalleryWeb.GalleryLive`). When the index
  opened the screen (`from_index: true`, set by the index's push), Back
  pops, so focus returns to the tile that opened it. When the screen was
  opened by a link, the history is empty, so Back switches to the index
  instead of doing nothing (docs/adr/R-037.md, Option 4A).

  A screen module defines `c:demo/1` and, when it needs them,
  `c:actions/1`, `c:slots/1`, `c:init/1` and `c:demo_event/3`. The
  `"back"` handler is reserved. `LiveViewNative.UI.Event`,
  `LiveViewNative.UI.Screen` and `LiveViewNative.UI.Widget` are aliased.
  """

  alias LiveViewNative.UI.{Event, Screen, Widget}

  @doc "Returns the body children of the screen: the widget in a short, realistic use."
  @callback demo(assigns :: map()) :: [Widget.t()]

  @doc "Returns extra `AppBar` actions, placed before Back. The default is `[]`."
  @callback actions(assigns :: map()) :: [Widget.t()]

  @doc """
  Returns `Drawer`, `BottomNavigationBar` or `FloatingActionButton` children
  of the screen's `Scaffold`. The default is `[]`.
  """
  @callback slots(assigns :: map()) :: [Widget.t()]

  @doc "Sets the demo's initial assigns on mount. The default returns `screen` unchanged."
  @callback init(screen :: Screen.t()) :: Screen.t()

  @doc """
  Handles every event of the screen except `"back"`. The default ignores
  the event.
  """
  @callback demo_event(handler :: String.t(), event :: Event.t(), screen :: Screen.t()) ::
              {:noreply, Screen.t()} | Screen.navigation()

  @optional_callbacks actions: 1, slots: 1, init: 1, demo_event: 3

  @doc """
  Turns a module into a gallery widget screen. `opts` must hold the
  literal `:name` (an atom) and `:title` (the widget type), which go to
  `use LiveViewNative.UI.Screen` unchanged.
  """
  @spec __using__(keyword()) :: Macro.t()
  defmacro __using__(opts) do
    name = Keyword.fetch!(opts, :name)
    title = Keyword.fetch!(opts, :title)

    quote do
      use LiveViewNative.UI.Screen, name: unquote(name), title: unquote(title), lazy: true

      @behaviour GalleryWeb.WidgetScreen

      alias LiveViewNative.UI.{Event, Screen, Widget}

      @impl GalleryWeb.WidgetScreen
      @doc false
      def actions(_assigns), do: []

      @impl GalleryWeb.WidgetScreen
      @doc false
      def slots(_assigns), do: []

      @impl GalleryWeb.WidgetScreen
      @doc false
      def init(screen), do: screen

      @impl GalleryWeb.WidgetScreen
      @doc false
      def demo_event(_handler, _event, screen), do: {:noreply, screen}

      defoverridable actions: 1, slots: 1, init: 1, demo_event: 3

      @impl LiveViewNative.UI.Screen
      @doc "Starts as not opened from the index, then sets the demo's assigns."
      @spec mount(map(), Screen.t()) :: {:ok, Screen.t()}
      def mount(_params, screen), do: {:ok, screen |> assign(:from_index, false) |> init()}

      @impl LiveViewNative.UI.Screen
      @doc "Renders the `Scaffold` with the `AppBar`, Back, the demo and the slots."
      @spec render(map()) :: Widget.t()
      def render(assigns) do
        GalleryWeb.WidgetScreen.scaffold(
          unquote(title),
          actions(assigns),
          demo(assigns),
          slots(assigns)
        )
      end

      @impl LiveViewNative.UI.Screen
      @doc "`\"back\"` goes back to the index; every other event goes to `demo_event/3`."
      @spec handle_event(String.t(), Event.t(), Screen.t()) ::
              {:noreply, Screen.t()} | Screen.navigation()
      def handle_event("back", _event, screen), do: GalleryWeb.WidgetScreen.back(screen)
      def handle_event(handler, event, screen), do: demo_event(handler, event, screen)
    end
  end

  @doc """
  Builds the page of a widget screen: a `Scaffold` holding the `AppBar`
  (with `actions` and then Back), a `Column` with id `"demo"` holding
  `demo`, and the `slots`.

      iex> tree = GalleryWeb.WidgetScreen.scaffold("Slider", [], [], [])
      iex> [bar, body] = tree.children
      iex> {tree.type, bar.type, bar.props.title, body.id}
      {"Scaffold", "AppBar", "Slider", "demo"}
      iex> [back] = bar.children
      iex> {back.id, back.props.action}
      {"back", "back"}

  """
  @spec scaffold(String.t(), [Widget.t()], [Widget.t()], [Widget.t()]) :: Widget.t()
  def scaffold(title, actions, demo, slots) do
    Widget.new(
      "Scaffold",
      [],
      [
        Widget.new("AppBar", [id: "app-bar", title: title], actions ++ [back_button()]),
        Widget.new("Column", [id: "demo", spacing: :m], demo)
      ] ++ slots
    )
  end

  @doc """
  The Back button of every widget screen: id `"back"`, label `"Back"`, the
  keymap action `"back"` and the handler `"back"`.
  """
  @spec back_button() :: Widget.t()
  def back_button do
    Widget.new("Button",
      id: "back",
      label: "Back",
      variant: :outlined,
      action: "back",
      events: [on_press: "back"]
    )
  end

  @doc """
  The navigation request of Back: a pop when the index opened the screen,
  else a switch to the index.

      iex> screen = %LiveViewNative.UI.Screen{module: M, name: :slider, title: "Slider"}
      iex> {:pop, _} = GalleryWeb.WidgetScreen.back(LiveViewNative.UI.Screen.assign(screen, from_index: true))
      iex> {:switch_to, :index, _} = GalleryWeb.WidgetScreen.back(screen)

  """
  @spec back(Screen.t()) :: Screen.navigation()
  def back(%Screen{assigns: %{from_index: true}} = screen), do: {:pop, screen}
  def back(%Screen{} = screen), do: {:switch_to, :index, screen}
end
