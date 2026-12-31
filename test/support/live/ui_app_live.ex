# Fixtures for `LiveViewNative.UI.App` (R-008, R-009). See
# `docs/adr/R-008.md` and `docs/adr/R-009.md`.

defmodule LiveViewNativeTest.UI.EventHandlers do
  @moduledoc false
  # The `handle_event/3` and `handle_info/2` clauses shared by the two
  # counter fixtures. `send(view.pid, {:observe, self()})` makes the view
  # report every event it handles to the test process.

  defmacro __using__(_opts) do
    quote do
      alias LiveViewNative.UI.Event

      @impl Phoenix.LiveView
      def handle_event("inc", %Event{} = event, socket) do
        notify(socket, {:lvn_event, "inc", event})
        {:noreply, update(socket, :count, &(&1 + 1))}
      end

      def handle_event("dec", %Event{} = event, socket) do
        notify(socket, {:lvn_event, "dec", event})
        {:noreply, update(socket, :count, &(&1 - 1))}
      end

      def handle_event("reply", %Event{} = event, socket) do
        notify(socket, {:lvn_event, "reply", event})
        {:reply, %{ok: true}, socket}
      end

      def handle_event("other", params, socket) do
        notify(socket, {:raw_event, "other", params})
        {:noreply, socket}
      end

      defp notify(socket, message) do
        if pid = socket.assigns[:observer], do: send(pid, message)
        :ok
      end

      @impl Phoenix.LiveView
      def handle_info({:set, n}, socket), do: {:noreply, assign(socket, :count, n)}

      def handle_info({:disable, id}, socket),
        do: {:noreply, update(socket, :disabled, &MapSet.put(&1, id))}

      def handle_info({:enable, id}, socket),
        do: {:noreply, update(socket, :disabled, &MapSet.delete(&1, id))}

      def handle_info({:observe, pid}, socket), do: {:noreply, assign(socket, :observer, pid)}
      def handle_info(:show_reply, socket), do: {:noreply, assign(socket, :reply_button, true)}
    end
  end
end

defmodule LiveViewNativeTest.UI.CounterAppLive do
  @moduledoc false
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Counter"
  use LiveViewNativeTest.UI.EventHandlers

  alias LiveViewNative.UI.Widget

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, assign(socket, count: 0, disabled: MapSet.new(), observer: nil, reply_button: false)}
  end

  @impl LiveViewNative.UI.App
  def widget_tree(assigns) do
    reply = if assigns[:reply_button], do: [button("reply", "Reply", assigns.disabled)], else: []

    Widget.new(
      "Column",
      [],
      [
        Widget.new("Text", [id: "count"], [to_string(assigns.count)]),
        button("dec", "-", assigns.disabled),
        button("inc", "+", assigns.disabled)
      ] ++ reply
    )
  end

  defp button(id, label, disabled) do
    Widget.new("Button",
      id: id,
      label: label,
      disabled: MapSet.member?(disabled, id),
      events: [on_press: id]
    )
  end
end

defmodule LiveViewNativeTest.UI.LvnAppLive do
  @moduledoc false
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Counter"
  use LiveViewNativeTest.UI.EventHandlers

  import LiveViewNative.Component, only: [sigil_LVN: 2]

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       count: 0,
       disabled: MapSet.new(),
       buttons: [{"dec", "-"}, {"inc", "+"}],
       page_title: "Counter (LVN)",
       observer: nil,
       reply_button: false
     )}
  end

  @impl LiveViewNative.UI.App
  def widget_tree(assigns) do
    ~LVN"""
    <Column><Text id="count">{@count}</Text><Button :for={{id, label} <- @buttons} id={id} label={label} disabled={MapSet.member?(@disabled, id)} on_press={id} /><Button :if={@reply_button} id="reply" label="Reply" on_press="reply" /></Column>
    """
  end
end

defmodule LiveViewNativeTest.UI.BrokenAppLive do
  @moduledoc false
  use Phoenix.LiveView
  use LiveViewNative.UI.App

  alias LiveViewNative.UI.Widget

  def mount(params, _session, socket) do
    {:ok, assign(socket, broken: params["broken"] == "1")}
  end

  def widget_tree(assigns) do
    label = if assigns.broken, do: "  ", else: "OK"
    Widget.new("Column", [], [Widget.new("Button", label: label)])
  end

  def handle_info(:break, socket), do: {:noreply, assign(socket, :broken, true)}
end

defmodule LiveViewNativeTest.UI.LimitedAppLive do
  @moduledoc false
  # Not routed. Its :widgets allow only "Column" and "Text", and its template
  # uses a "Button", so render/1 raises RenderError.
  use Phoenix.LiveView

  use LiveViewNative.UI.App,
    widgets: [LiveViewNative.UI.TestWidgets.Column, LiveViewNative.UI.TestWidgets.Text]

  import LiveViewNative.Component, only: [sigil_LVN: 2]

  def mount(_params, _session, socket), do: {:ok, socket}

  def widget_tree(assigns) do
    ~LVN"""
    <Column><Text>Hi</Text><Button label="No" /></Column>
    """
  end
end

defmodule LiveViewNativeTest.UI.HotkeyAppLive do
  @moduledoc false
  # Routed at /ui/hotkeys (R-061). A Button bound to the action :save, whose
  # :web hotkey is Ctrl+S. The handle_info clauses change the keymap or the
  # button the way an app would. See docs/adr/R-061.md.
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Hotkeys"

  alias LiveViewNative.UI.{Action, Event, Widget}
  alias LiveViewNative.UI.Action.Keymap

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, assign(socket, keymap: default_keymap(), observer: nil, button_disabled: false)}
  end

  @doc false
  def default_keymap do
    {:ok, keymap} =
      Keymap.new([
        Action.new!(id: :save, label: "Save", hotkeys: %{web: "Ctrl+S"}),
        Action.new!(id: :open, label: "Open", hotkeys: %{web: "Ctrl+O"})
      ])

    keymap
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap

  @impl LiveViewNative.UI.App
  def widget_tree(assigns) do
    Widget.new("Column", [], [
      Widget.new("Text", [id: "title"], ["Document"]),
      Widget.new("Button",
        id: "save",
        label: "Save",
        action: "save",
        disabled: assigns.button_disabled,
        events: [on_press: "save"]
      )
    ])
  end

  @impl Phoenix.LiveView
  def handle_event("save", %Event{} = event, socket) do
    if pid = socket.assigns.observer, do: send(pid, {:lvn_event, "save", event})
    {:noreply, socket}
  end

  @impl Phoenix.LiveView
  def handle_info({:observe, pid}, socket), do: {:noreply, assign(socket, :observer, pid)}

  def handle_info({:remap, id, hotkey}, socket) do
    {:ok, keymap} = Keymap.remap(socket.assigns.keymap, id, :web, hotkey)
    {:noreply, assign(socket, :keymap, keymap)}
  end

  def handle_info({:disable_hotkey, id}, socket) do
    {:ok, keymap} = Keymap.disable(socket.assigns.keymap, id, :web)
    {:noreply, assign(socket, :keymap, keymap)}
  end

  def handle_info({:set_enabled, id, enabled}, socket) do
    {:ok, keymap} = Keymap.set_enabled(socket.assigns.keymap, id, enabled)
    {:noreply, assign(socket, :keymap, keymap)}
  end

  def handle_info({:disable_button, disabled}, socket),
    do: {:noreply, assign(socket, :button_disabled, disabled)}

  # R-095: replaces the whole keymap, for example with one that remaps the
  # hot reload Hide action.
  def handle_info({:keymap, %Keymap{} = keymap}, socket),
    do: {:noreply, assign(socket, :keymap, keymap)}
end

defmodule LiveViewNativeTest.UI.NilKeymapAppLive do
  @moduledoc false
  # Not routed. Defines keymap/1 but returns nil, so it renders like an app
  # without hotkeys (R-061, A1).
  use Phoenix.LiveView
  use LiveViewNative.UI.App

  alias LiveViewNative.UI.Widget

  def mount(_params, _session, socket), do: {:ok, socket}

  def keymap(_assigns), do: nil

  def widget_tree(_assigns) do
    Widget.new("Column", [], [
      Widget.new("Button", id: "ok", label: "OK", events: [on_press: "ok"])
    ])
  end
end

defmodule LiveViewNativeTest.UI.BadKeymapAppLive do
  @moduledoc false
  # Not routed. keymap/1 returns a value that is not a keymap (R-061).
  use Phoenix.LiveView
  use LiveViewNative.UI.App

  alias LiveViewNative.UI.Widget

  def mount(_params, _session, socket), do: {:ok, socket}

  def keymap(_assigns), do: :bad

  def widget_tree(_assigns), do: Widget.new("Column")
end

defmodule LiveViewNativeTest.UI.RedirectAppLive do
  @moduledoc false
  # Routed at /ui/redirect (R-010). Pressing "nav" live-navigates and
  # pressing "out" redirects, so the tests can check that
  # LiveViewNative.UI.Test.tap/2 returns the redirect tuple unchanged.
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Redirect"

  alias LiveViewNative.UI.{Event, Widget}

  @impl Phoenix.LiveView
  def mount(_params, _session, socket), do: {:ok, socket}

  @impl LiveViewNative.UI.App
  def widget_tree(_assigns) do
    Widget.new("Column", [], [
      Widget.new("Button", id: "nav", label: "Go to counter", events: [on_press: "nav"]),
      Widget.new("Button", id: "out", label: "Leave", events: [on_press: "out"])
    ])
  end

  @impl Phoenix.LiveView
  def handle_event("nav", %Event{}, socket),
    do: {:noreply, push_navigate(socket, to: "/ui/counter")}

  def handle_event("out", %Event{}, socket), do: {:noreply, redirect(socket, to: "/")}
end

defmodule LiveViewNativeTest.UI.TextInputDef do
  @moduledoc false
  # A "Text" that also declares a string on_change and a disabled state
  # (R-010). Only `LiveViewNativeTest.UI.TextInputAppLive` uses it. The
  # `:disabled` prop has no default, so a plain core-style Text tree still
  # validates against `LiveViewNative.UI.Widgets.Text` in HTMLRenderer.
  use LiveViewNative.UI.WidgetDef, type: "Text"
  prop(:font_size, :integer)
  prop(:disabled, :boolean)
  event(:on_change, value: :string)
  accessibility(role: :text, name: :children, state: [disabled: {:prop, :disabled}])
end

defmodule LiveViewNativeTest.UI.TextInputAppLive do
  @moduledoc false
  # Mounted with `live_isolated/3` by the R-010 tests (not routed).
  # HTMLRenderer validates every tree against the core widgets, so a Text
  # with on_change cannot render (docs/adr/R-010.md). This fixture therefore
  # renders a plain `Text#name` in its own process, and returns `Text#name`
  # bound with `on_change: "set_name"` (and `disabled` from the session)
  # only when `widget_tree/1` runs in another process, which is the test
  # process reading the tree through `LiveViewNative.UI.Test`. It lets the
  # tests reach the `enter_text/3` checks that need a bound on_change.
  use Phoenix.LiveView

  use LiveViewNative.UI.App,
    title: "Text input",
    widgets: [LiveViewNative.UI.Widgets.Column, LiveViewNativeTest.UI.TextInputDef]

  alias LiveViewNative.UI.{Event, Widget}

  @impl Phoenix.LiveView
  def mount(_params, session, socket) do
    {:ok,
     assign(socket,
       owner: self(),
       disabled: Map.get(session, "disabled", false),
       observer: Map.get(session, "observer")
     )}
  end

  @impl LiveViewNative.UI.App
  def widget_tree(%{owner: owner} = assigns) do
    text =
      if self() == owner do
        Widget.new("Text", [id: "name"], ["Name"])
      else
        Widget.new(
          "Text",
          [id: "name", disabled: assigns.disabled, events: [on_change: "set_name"]],
          ["Name"]
        )
      end

    Widget.new("Column", [], [text])
  end

  @impl Phoenix.LiveView
  def handle_event("set_name", %Event{} = event, socket) do
    if pid = socket.assigns.observer, do: send(pid, {:lvn_event, "set_name", event})
    {:noreply, socket}
  end
end

defmodule LiveViewNativeTest.UI.ConflictKeymapAppLive do
  @moduledoc false
  # Mounted with `live_isolated/3` by the R-062 tests (not routed).
  # `Keymap.new/1` rejects two actions on one hotkey, so the keymap is a
  # hand-built struct where :save and :store both use Ctrl+S on :web. No
  # widget names an action, so HTMLRenderer still renders the tree.
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Conflict"

  alias LiveViewNative.UI.{Action, Widget}
  alias LiveViewNative.UI.Action.Keymap

  @impl Phoenix.LiveView
  def mount(_params, _session, socket), do: {:ok, socket}

  @doc false
  def conflicting_keymap do
    save = Action.new!(id: :save, label: "Save", hotkeys: %{web: "Ctrl+S"})
    store = Action.new!(id: :store, label: "Store", hotkeys: %{web: "Ctrl+S"})
    %Keymap{actions: %{save: save, store: store}, order: [:save, :store], overrides: %{}}
  end

  @impl LiveViewNative.UI.App
  def keymap(_assigns), do: conflicting_keymap()

  @impl LiveViewNative.UI.App
  def widget_tree(_assigns) do
    Widget.new("Column", [], [Widget.new("Text", [id: "title"], ["Document"])])
  end
end

defmodule LiveViewNativeTest.UI.ScreenHostLive do
  @moduledoc false
  # Routed at /ui/screens (R-014). Hosts the :home and :details screens.
  # The keymap binds :back (Alt+Shift+ArrowLeft) to Button#back on
  # :details. The handle_info clauses change the keymap and navigate the
  # way an app would, and "ping" is a raw phx event handled by the
  # LiveView itself. See docs/adr/R-014.md.
  use Phoenix.LiveView

  use LiveViewNative.UI.ScreenHost,
    screens: [LiveViewNativeTest.UI.Screens.Home, LiveViewNativeTest.UI.Screens.Details]

  alias LiveViewNative.UI.Action
  alias LiveViewNative.UI.Action.Keymap

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, assign(socket, keymap: default_keymap(), pings: 0)}
  end

  @doc false
  def default_keymap do
    {:ok, keymap} =
      Keymap.new([Action.new!(id: :back, label: "Back", hotkeys: %{web: "Alt+Shift+ArrowLeft"})])

    keymap
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap

  @impl Phoenix.LiveView
  def handle_event("ping", _params, socket) do
    {:noreply, assign(socket, :pings, socket.assigns.pings + 1)}
  end

  @impl Phoenix.LiveView
  def handle_info({:remap, id, hotkey}, socket) do
    {:ok, keymap} = Keymap.remap(socket.assigns.keymap, id, :web, hotkey)
    {:noreply, assign(socket, :keymap, keymap)}
  end

  def handle_info({:disable_hotkey, id}, socket) do
    {:ok, keymap} = Keymap.disable(socket.assigns.keymap, id, :web)
    {:noreply, assign(socket, :keymap, keymap)}
  end

  def handle_info({:push_screen, name}, socket), do: {:noreply, push_screen(socket, name)}

  def handle_info({:switch_screen, name}, socket), do: {:noreply, switch_screen(socket, name)}

  def handle_info({:pop_screen, pid}, socket) do
    popped = pop_screen(socket)
    send(pid, {:popped, popped === socket})
    {:noreply, popped}
  end
end

defmodule LiveViewNativeTest.UI.RetainHostLive do
  @moduledoc false
  # Routed at /ui/screens/retain (R-015). Hosts :form (`retain: false`,
  # shown first), :kept_form (`retain: true`), :lazy_details
  # (`lazy: true`) and :other. Binds :back (Alt+Shift+ArrowLeft) like
  # `LiveViewNativeTest.UI.ScreenHostLive`. See docs/adr/R-015.md.
  use Phoenix.LiveView

  use LiveViewNative.UI.ScreenHost,
    screens: [
      LiveViewNativeTest.UI.Screens.Form,
      LiveViewNativeTest.UI.Screens.KeptForm,
      LiveViewNativeTest.UI.Screens.LazyDetails,
      LiveViewNativeTest.UI.Screens.Other
    ]

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, assign(socket, keymap: LiveViewNativeTest.UI.ScreenHostLive.default_keymap())}
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap
end

defmodule LiveViewNativeTest.UI.TransitionHostLive do
  @moduledoc false
  # Routed at /ui/screens/transition (R-016). The screens and the :back
  # keymap of `LiveViewNativeTest.UI.ScreenHostLive`, with a slide to the
  # left of 300 ms as the default transition. The handle_info clauses call
  # the navigation helpers with options. See docs/adr/R-016.md.
  use Phoenix.LiveView

  use LiveViewNative.UI.ScreenHost,
    screens: [LiveViewNativeTest.UI.Screens.Home, LiveViewNativeTest.UI.Screens.Details],
    transition: LiveViewNative.UI.Transition.SlideTransition.new(direction: :left, duration: 300)

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, assign(socket, keymap: LiveViewNativeTest.UI.ScreenHostLive.default_keymap())}
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap

  @impl Phoenix.LiveView
  def handle_info({:push_screen, name, opts}, socket),
    do: {:noreply, push_screen(socket, name, opts)}

  def handle_info({:switch_screen, name, opts}, socket),
    do: {:noreply, switch_screen(socket, name, opts)}

  def handle_info({:pop_screen, pid, opts}, socket) do
    popped = pop_screen(socket, opts)
    send(pid, {:popped, popped === socket})
    {:noreply, popped}
  end
end

defmodule LiveViewNativeTest.UI.RoutedHostLive do
  @moduledoc false
  # Routed at /ui/routed and /ui/routed/:screen (R-017). The screens of
  # `LiveViewNativeTest.UI.ScreenHostLive` plus :other, with `path:`, so
  # each screen has a URL. It defines no handle_params/3, so it uses the
  # generated pass-through. See docs/adr/R-017.md.
  use Phoenix.LiveView

  use LiveViewNative.UI.ScreenHost,
    screens: [
      LiveViewNativeTest.UI.Screens.Home,
      LiveViewNativeTest.UI.Screens.Details,
      LiveViewNativeTest.UI.Screens.Other
    ],
    path: "/ui/routed"

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, assign(socket, keymap: LiveViewNativeTest.UI.ScreenHostLive.default_keymap())}
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap

  @impl Phoenix.LiveView
  def handle_info({:push_screen, name}, socket), do: {:noreply, push_screen(socket, name)}

  def handle_info({:switch_screen, name}, socket), do: {:noreply, switch_screen(socket, name)}

  def handle_info({:pop_screen, pid}, socket) do
    popped = pop_screen(socket)
    send(pid, {:popped, popped === socket})
    {:noreply, popped}
  end
end

defmodule LiveViewNativeTest.UI.RoutedLazyHostLive do
  @moduledoc false
  # Routed at /ui/routed-lazy and /ui/routed-lazy/:screen (R-017). A lazy
  # first screen and a slide to the left, and its own handle_params/3,
  # which counts every call. See docs/adr/R-017.md.
  use Phoenix.LiveView

  use LiveViewNative.UI.ScreenHost,
    screens: [LiveViewNativeTest.UI.Screens.LazyHome, LiveViewNativeTest.UI.Screens.Details],
    transition: LiveViewNative.UI.Transition.SlideTransition.new(direction: :left, duration: 300),
    path: "/ui/routed-lazy"

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       keymap: LiveViewNativeTest.UI.ScreenHostLive.default_keymap(),
       params_calls: 0
     )}
  end

  @impl Phoenix.LiveView
  def handle_params(_params, _uri, socket) do
    {:noreply, assign(socket, :params_calls, socket.assigns.params_calls + 1)}
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap
end

defmodule LiveViewNativeTest.UI.NestedHostLive do
  @moduledoc false
  # Routed at /ui/nested (R-018). Hosts :home and :settings, where
  # :settings holds the :tabs child manager and its :security screen the
  # :flow child manager. Binds :back (Alt+Shift+ArrowLeft) like
  # `LiveViewNativeTest.UI.ScreenHostLive`. See docs/adr/R-018.md.
  use Phoenix.LiveView

  use LiveViewNative.UI.ScreenHost,
    screens: [
      LiveViewNativeTest.UI.NestedScreens.Home,
      LiveViewNativeTest.UI.NestedScreens.Settings
    ]

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, assign(socket, keymap: LiveViewNativeTest.UI.ScreenHostLive.default_keymap())}
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap
end

defmodule LiveViewNativeTest.UI.NestedRoutedHostLive do
  @moduledoc false
  # Routed at /ui/nested-routed and /ui/nested-routed/:screen (R-018). The
  # screens of `LiveViewNativeTest.UI.NestedHostLive` with `path:` and a
  # fade, so an outer navigation renders transition classes and a nested
  # one must not. See docs/adr/R-018.md.
  use Phoenix.LiveView

  use LiveViewNative.UI.ScreenHost,
    screens: [
      LiveViewNativeTest.UI.NestedScreens.Home,
      LiveViewNativeTest.UI.NestedScreens.Settings
    ],
    transition: LiveViewNative.UI.Transition.FadeTransition.new(duration: 200),
    path: "/ui/nested-routed"

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, assign(socket, keymap: LiveViewNativeTest.UI.ScreenHostLive.default_keymap())}
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap
end

defmodule LiveViewNativeTest.UI.ShellHostLive do
  @moduledoc false
  # Routed at /ui/shell (R-030). Hosts `LiveViewNativeTest.UI.ShellScreens.Shell`,
  # whose tab "Security" carries the action :security, bound to Alt+2 on
  # the web, and whose bottom bar item "Profile" carries :home (Alt+1).
  # The handle_info clauses change the keymap the way an app would. See
  # docs/adr/R-030.md.
  use Phoenix.LiveView

  use LiveViewNative.UI.ScreenHost, screens: [LiveViewNativeTest.UI.ShellScreens.Shell]

  alias LiveViewNative.UI.Action
  alias LiveViewNative.UI.Action.Keymap

  @impl Phoenix.LiveView
  def mount(_params, _session, socket), do: {:ok, assign(socket, keymap: default_keymap())}

  @doc false
  def default_keymap do
    {:ok, keymap} =
      Keymap.new([
        Action.new!(id: :security, label: "Security", hotkeys: %{web: "Alt+2"}),
        Action.new!(id: :home, label: "Profile", hotkeys: %{web: "Alt+1"})
      ])

    keymap
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap

  @impl Phoenix.LiveView
  def handle_info({:remap, id, hotkey}, socket) do
    {:ok, keymap} = Keymap.remap(socket.assigns.keymap, id, :web, hotkey)
    {:noreply, assign(socket, :keymap, keymap)}
  end

  def handle_info({:disable_hotkey, id}, socket) do
    {:ok, keymap} = Keymap.disable(socket.assigns.keymap, id, :web)
    {:noreply, assign(socket, :keymap, keymap)}
  end

  def handle_info({:set_enabled, id, enabled}, socket) do
    {:ok, keymap} = Keymap.set_enabled(socket.assigns.keymap, id, enabled)
    {:noreply, assign(socket, :keymap, keymap)}
  end
end

defmodule LiveViewNativeTest.UI.OverlayAppLive do
  @moduledoc false
  # Routed at /ui/overlays (R-031). An App showing
  # `LiveViewNativeTest.UI.OverlayScreens.tree/1`. `send(view.pid,
  # {:observe, self()})` makes it report every event to the test process;
  # the other handle_info clauses open overlays and change the keymap the
  # way an app would. See docs/adr/R-031.md.
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Files"

  alias LiveViewNative.UI.Event
  alias LiveViewNative.UI.Action.Keymap
  alias LiveViewNativeTest.UI.OverlayScreens

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok,
     assign(
       socket,
       OverlayScreens.initial() ++ [keymap: OverlayScreens.default_keymap(), observer: nil]
     )}
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap

  @impl LiveViewNative.UI.App
  def widget_tree(assigns), do: OverlayScreens.tree(assigns)

  @impl Phoenix.LiveView
  def handle_event(name, %Event{} = event, socket) do
    if pid = socket.assigns.observer, do: send(pid, {:lvn_event, name, event})
    {:noreply, assign(socket, OverlayScreens.handle(name, event.value))}
  end

  @impl Phoenix.LiveView
  def handle_info({:observe, pid}, socket), do: {:noreply, assign(socket, :observer, pid)}
  def handle_info(:show_saved, socket), do: {:noreply, assign(socket, :snackbar, :saved)}
  def handle_info(:show_hint, socket), do: {:noreply, assign(socket, :hint_open, true)}
  def handle_info(:close_confirm, socket), do: {:noreply, assign(socket, :confirm_open, false)}
  def handle_info({:assign, attrs}, socket), do: {:noreply, assign(socket, attrs)}

  def handle_info({:remap, id, hotkey}, socket) do
    {:ok, keymap} = Keymap.remap(socket.assigns.keymap, id, :web, hotkey)
    {:noreply, assign(socket, :keymap, keymap)}
  end

  def handle_info({:disable_hotkey, id}, socket) do
    {:ok, keymap} = Keymap.disable(socket.assigns.keymap, id, :web)
    {:noreply, assign(socket, :keymap, keymap)}
  end

  def handle_info({:set_enabled, id, enabled}, socket) do
    {:ok, keymap} = Keymap.set_enabled(socket.assigns.keymap, id, enabled)
    {:noreply, assign(socket, :keymap, keymap)}
  end

  def handle_info(:disable_single_character, socket) do
    {:noreply, assign(socket, :keymap, Keymap.disable_single_character(socket.assigns.keymap))}
  end
end

defmodule LiveViewNativeTest.UI.OverlayHostLive do
  @moduledoc false
  # Routed at /ui/overlays/screen (R-031). Hosts the same overlay page as
  # the screen `LiveViewNativeTest.UI.OverlayScreens.Overlays`, with the
  # same keymap.
  use Phoenix.LiveView

  use LiveViewNative.UI.ScreenHost,
    screens: [LiveViewNativeTest.UI.OverlayScreens.Overlays]

  alias LiveViewNativeTest.UI.OverlayScreens

  @impl Phoenix.LiveView
  def mount(_params, _session, socket),
    do: {:ok, assign(socket, keymap: OverlayScreens.default_keymap())}

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap
end

defmodule LiveViewNativeTest.UI.Layouts do
  @moduledoc false
  # A root layout with a <title>, because the shared test router sets none.
  use Phoenix.Component

  def root(assigns) do
    ~H"""
    <html lang="en"><head><title>{assigns[:page_title]}</title></head><body>{@inner_content}</body></html>
    """
  end
end
