defmodule LiveViewNativeTest.UI.ShellScreens do
  @moduledoc false
  # Test-only screens for the app structure widgets (docs/adr/R-030.md).
  #
  # `Shell` (:settings, "Settings") is a Scaffold with an AppBar holding the
  # menu button, a Drawer, a TabBar, the panel `section` that shows the
  # current screen of the :sections child manager, and a
  # BottomNavigationBar. All three bars send "pick", which selects the
  # child screen by the item's value and closes the drawer. The tab
  # "Notifications" is disabled. The tab "Security" carries the action
  # `security`, and the bottom bar item "Profile" the action `home`, which
  # `ShellHostLive.default_keymap/0` binds.
  #
  # `FlatA`/`FlatB` return `{:select, value, screen}` from a flat manager;
  # `ChildSelector` holds a child manager of `InnerA`/`InnerB` that do the
  # same, for the nested case.

  alias LiveViewNative.UI.{Screen, ScreenManager}

  @doc false
  # Builds a started manager from screen modules; the first one is current.
  @spec manager([module()], map()) :: ScreenManager.t()
  def manager(modules, params \\ %{}) do
    Enum.reduce(modules, ScreenManager.new(), fn module, manager ->
      {:ok, screen} = Screen.new(module, params)
      ScreenManager.add(manager, screen)
    end)
  end

  defmodule Logging do
    @moduledoc false
    # Every lifecycle callback sends `{:screen_callback, name, callback}` to
    # the test process (found through `:"$callers"` inside a LiveView).
    defmacro __using__(_opts) do
      quote do
        @impl LiveViewNative.UI.Screen
        def on_pre_enter(screen), do: log(screen, :on_pre_enter)

        @impl LiveViewNative.UI.Screen
        def on_enter(screen), do: log(screen, :on_enter)

        @impl LiveViewNative.UI.Screen
        def on_pre_leave(screen), do: log(screen, :on_pre_leave)

        @impl LiveViewNative.UI.Screen
        def on_leave(screen), do: log(screen, :on_leave)

        defp log(screen, callback) do
          send(hd(Process.get(:"$callers", [self()])), {:screen_callback, screen.name, callback})
          {:ok, screen}
        end
      end
    end
  end

  defmodule Shell do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :settings, title: "Settings", children: [:sections]

    alias LiveViewNative.UI.{ScreenManager, Widget}
    alias LiveViewNativeTest.UI.ShellScreens

    @impl true
    def mount(params, screen) do
      sections =
        ShellScreens.manager(
          [ShellScreens.Profile, ShellScreens.Security, ShellScreens.Notifications],
          params
        )

      {:ok, assign(screen, sections: sections, drawer_open: false)}
    end

    @impl true
    def render(assigns) do
      selected = Atom.to_string(ScreenManager.current(assigns.sections).name)

      Widget.new("Scaffold", [], [
        Widget.new("AppBar", [id: "bar", title: "Settings"], [
          Widget.new("IconButton",
            id: "menu",
            icon: "menu",
            label: "Menu",
            events: [on_press: "toggle_drawer"]
          )
        ]),
        Widget.new(
          "Drawer",
          [
            id: "drawer",
            label: "Menu",
            selected: selected,
            open: assigns.drawer_open,
            opener: "menu",
            events: [on_select: "pick", on_close: "close_drawer"]
          ],
          [
            Widget.new("NavigationItem", id: "nav-profile", label: "Profile", value: "profile"),
            Widget.new("NavigationItem", id: "nav-security", label: "Security", value: "security")
          ]
        ),
        Widget.new(
          "TabBar",
          [
            id: "tabs",
            label: "Sections",
            selected: selected,
            panel: "section",
            events: [on_select: "pick"]
          ],
          [
            Widget.new("Tab",
              id: "tab-profile",
              label: "Profile",
              value: "profile",
              icon: "person"
            ),
            Widget.new("Tab",
              id: "tab-security",
              label: "Security",
              value: "security",
              icon: "lock",
              action: "security"
            ),
            Widget.new("Tab",
              id: "tab-notifications",
              label: "Notifications",
              value: "notifications",
              disabled: true
            )
          ]
        ),
        Widget.new("Column", [id: "section"], [ScreenManager.render(assigns.sections)]),
        Widget.new(
          "BottomNavigationBar",
          [id: "bottom", label: "Main", selected: selected, events: [on_select: "pick"]],
          [
            Widget.new("NavigationItem",
              id: "bn-profile",
              label: "Profile",
              value: "profile",
              icon: "person",
              action: "home"
            ),
            Widget.new("NavigationItem",
              id: "bn-security",
              label: "Security",
              value: "security",
              icon: "lock"
            )
          ]
        )
      ])
    end

    @impl true
    def handle_event("pick", event, screen) do
      {:noreply,
       screen
       |> update(:sections, &ScreenManager.select(&1, event.value))
       |> assign(:drawer_open, false)}
    end

    def handle_event("toggle_drawer", _event, screen),
      do: {:noreply, assign(screen, :drawer_open, not screen.assigns.drawer_open)}

    def handle_event("close_drawer", _event, screen),
      do: {:noreply, assign(screen, :drawer_open, false)}
  end

  defmodule Profile do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :profile, title: "Profile"
    use LiveViewNativeTest.UI.ShellScreens.Logging

    alias LiveViewNative.UI.Widget

    @impl true
    def render(_assigns),
      do: Widget.new("Column", [], [Widget.new("Text", [id: "profile-title"], ["Profile"])])
  end

  defmodule Security do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :security, title: "Security"
    use LiveViewNativeTest.UI.ShellScreens.Logging

    alias LiveViewNative.UI.Widget

    @impl true
    def render(_assigns),
      do: Widget.new("Column", [], [Widget.new("Text", [id: "security-title"], ["Security"])])
  end

  defmodule Notifications do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :notifications, title: "Notifications"
    use LiveViewNativeTest.UI.ShellScreens.Logging

    alias LiveViewNative.UI.Widget

    @impl true
    def render(_assigns) do
      Widget.new("Column", [], [
        Widget.new("Text", [id: "notifications-title"], ["Notifications"])
      ])
    end
  end

  defmodule Selecting do
    @moduledoc false
    # A screen with a Button "go-<name>" whose handlers return
    # `{:select, value, screen}`: "string" selects the other screen by its
    # name as a string, "atom" by its atom, "self" this screen by its
    # string, and "unknown" a name no screen has.
    defmacro __using__(opts) do
      quote do
        use LiveViewNativeTest.UI.ShellScreens.Logging

        alias LiveViewNative.UI.Widget

        @impl true
        def render(_assigns) do
          Widget.new("Column", [], [
            Widget.new("Button",
              id: "go-#{unquote(opts[:name])}",
              label: "Go",
              events: [on_press: "string"]
            )
          ])
        end

        @impl true
        def handle_event("string", _event, screen),
          do: {:select, Atom.to_string(unquote(opts[:other])), screen}

        def handle_event("atom", _event, screen), do: {:select, unquote(opts[:other]), screen}
        def handle_event("self", _event, screen), do: {:select, unquote(opts[:name]), screen}
        def handle_event("unknown", _event, screen), do: {:select, "no_such_screen", screen}
      end
    end
  end

  defmodule FlatA do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :flat_a, title: "Flat A"
    use LiveViewNativeTest.UI.ShellScreens.Selecting, name: "flat_a", other: :flat_b
  end

  defmodule FlatB do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :flat_b, title: "Flat B"
    use LiveViewNativeTest.UI.ShellScreens.Selecting, name: "flat_b", other: :flat_a
  end

  defmodule InnerA do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :inner_a, title: "Inner A"
    use LiveViewNativeTest.UI.ShellScreens.Selecting, name: "inner_a", other: :inner_b
  end

  defmodule InnerB do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :inner_b, title: "Inner B"
    use LiveViewNativeTest.UI.ShellScreens.Selecting, name: "inner_b", other: :inner_a
  end

  defmodule ChildSelector do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :parent, title: "Parent", children: [:inner]

    alias LiveViewNative.UI.Widget
    alias LiveViewNativeTest.UI.ShellScreens

    @impl true
    def mount(params, screen) do
      {:ok,
       assign(
         screen,
         :inner,
         ShellScreens.manager([ShellScreens.InnerA, ShellScreens.InnerB], params)
       )}
    end

    @impl true
    def render(assigns) do
      Widget.new("Column", [], [
        Widget.new("Text", [id: "parent-title"], ["Parent"]),
        LiveViewNative.UI.ScreenManager.render(assigns.inner)
      ])
    end
  end
end
