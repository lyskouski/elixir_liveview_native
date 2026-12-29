defmodule LiveViewNativeTest.UI.NestedScreens do
  @moduledoc false
  # Test-only screens for nested screen managers (docs/adr/R-018.md).
  #
  # The host-level manager holds :home and :settings. :settings declares
  # `children: [:tabs]`, a child manager with :profile and :security.
  # :security declares `children: [:flow]`, a child manager with
  # :overview and :password. Every screen has a distinct title and
  # distinct widget ids. Tab and "back" buttons are core `Button`s with
  # `on_press`; the "back" buttons of :overview and :password carry the
  # `back` action, which `ScreenHostLive.default_keymap/0` binds to
  # Alt+Shift+ArrowLeft. Only one of the two is shown at a time.

  defmodule Logging do
    @moduledoc false
    # Like `LiveViewNativeTest.UI.Screens.Logging`, without `render/1`:
    # every callback sends `{:screen_callback, name, callback}` and appends
    # itself to `assigns.trail`. Inside a LiveView the message goes to the
    # test process found in `:"$callers"`, never to the LiveView itself.
    # Use after `use LiveViewNative.UI.Screen`; `mount/2` calls
    # `init/2`, which a screen may override to set more assigns.
    defmacro __using__(_opts) do
      quote do
        alias LiveViewNative.UI.Widget

        @impl LiveViewNative.UI.Screen
        def mount(params, screen) do
          log(screen, :mount)
          init(params, assign(screen, params: params, trail: []))
        end

        defp init(_params, screen), do: {:ok, screen}

        defoverridable init: 2

        @impl LiveViewNative.UI.Screen
        def on_pre_enter(screen), do: trail(screen, :on_pre_enter)

        @impl LiveViewNative.UI.Screen
        def on_enter(screen), do: trail(screen, :on_enter)

        @impl LiveViewNative.UI.Screen
        def on_pre_leave(screen), do: trail(screen, :on_pre_leave)

        @impl LiveViewNative.UI.Screen
        def on_leave(screen), do: trail(screen, :on_leave)

        defp trail(screen, callback) do
          log(screen, callback)
          {:ok, update(screen, :trail, &(&1 ++ [callback]))}
        end

        defp log(screen, callback) do
          send(hd(Process.get(:"$callers", [self()])), {:screen_callback, screen.name, callback})
        end
      end
    end

    @doc false
    # Builds a child manager from screen modules; the first one is current.
    @spec child_manager([module()], map()) :: LiveViewNative.UI.ScreenManager.t()
    def child_manager(modules, params) do
      Enum.reduce(modules, LiveViewNative.UI.ScreenManager.new(), fn module, manager ->
        {:ok, screen} = LiveViewNative.UI.Screen.new(module, params)
        LiveViewNative.UI.ScreenManager.add(manager, screen)
      end)
    end
  end

  defmodule Home do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :home, title: "Home"
    use LiveViewNativeTest.UI.NestedScreens.Logging

    @impl true
    def render(_assigns) do
      Widget.new("Column", [], [
        Widget.new("Text", [id: "home-title"], ["Home"]),
        Widget.new("Button", id: "open-settings", label: "Settings", events: [on_press: "open"])
      ])
    end

    @impl true
    def handle_event("open", _event, screen), do: {:push, :settings, screen}
  end

  defmodule SettingsBody do
    @moduledoc false
    # The body of `Settings` and `SettingsForget`: the title, two tab
    # buttons, a "back to home" button and the current screen of the
    # :tabs child manager, in that order. The current tab is shown by the
    # child screen's heading and the page title, not by styling: both tab
    # buttons use the default variant.
    defmacro __using__(_opts) do
      quote do
        alias LiveViewNative.UI.{ScreenManager, Widget}
        alias LiveViewNativeTest.UI.NestedScreens

        defp init(params, screen) do
          tabs =
            NestedScreens.Logging.child_manager(
              [NestedScreens.Profile, NestedScreens.Security],
              params
            )

          {:ok, assign(screen, :tabs, tabs)}
        end

        @impl true
        def render(assigns) do
          Widget.new("Column", [], [
            Widget.new("Text", [id: "settings-title"], ["Settings"]),
            Widget.new("Row", [], [
              Widget.new("Button", id: "tab-profile", label: "Profile", events: [on_press: "tab"]),
              Widget.new("Button",
                id: "tab-security",
                label: "Security",
                events: [on_press: "tab"]
              )
            ]),
            Widget.new("Button",
              id: "settings-back",
              label: "Back to home",
              events: [on_press: "back"]
            ),
            ScreenManager.render(assigns.tabs)
          ])
        end

        @impl true
        def handle_event("tab", event, screen) do
          target =
            case event.widget_id do
              "tab-profile" -> :profile
              "tab-security" -> :security
            end

          if ScreenManager.current(screen.assigns.tabs).name == target do
            {:noreply, screen}
          else
            {:noreply, update(screen, :tabs, &ScreenManager.switch_to(&1, target))}
          end
        end

        def handle_event("back", _event, screen), do: {:pop, screen}
      end
    end
  end

  defmodule Settings do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :settings, title: "Settings", children: [:tabs]
    use LiveViewNativeTest.UI.NestedScreens.Logging
    use LiveViewNativeTest.UI.NestedScreens.SettingsBody
  end

  defmodule SettingsForget do
    @moduledoc false
    # `Settings` with `retain: false`, for the pure tests only.
    use LiveViewNative.UI.Screen,
      name: :settings,
      title: "Settings",
      children: [:tabs],
      retain: false

    use LiveViewNativeTest.UI.NestedScreens.Logging
    use LiveViewNativeTest.UI.NestedScreens.SettingsBody
  end

  defmodule Profile do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :profile, title: "Profile"
    use LiveViewNativeTest.UI.NestedScreens.Logging

    @impl true
    def render(_assigns) do
      Widget.new("Column", [], [Widget.new("Text", [id: "profile-title"], ["Profile"])])
    end
  end

  defmodule Security do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :security, title: "Security", children: [:flow]
    use LiveViewNativeTest.UI.NestedScreens.Logging

    alias LiveViewNative.UI.ScreenManager
    alias LiveViewNativeTest.UI.NestedScreens

    defp init(params, screen) do
      flow =
        NestedScreens.Logging.child_manager(
          [NestedScreens.Overview, NestedScreens.Password],
          params
        )

      {:ok, assign(screen, :flow, flow)}
    end

    @impl true
    def render(assigns) do
      Widget.new("Column", [], [
        Widget.new("Text", [id: "security-title"], ["Security"]),
        ScreenManager.render(assigns.flow)
      ])
    end
  end

  defmodule Overview do
    @moduledoc false
    # "back" counts itself in `assigns.backs`, so a test can see that a
    # pop on the empty :flow history still stores the new assigns.
    use LiveViewNative.UI.Screen, name: :overview, title: "Overview"
    use LiveViewNativeTest.UI.NestedScreens.Logging

    defp init(_params, screen), do: {:ok, assign(screen, :backs, 0)}

    @impl true
    def render(_assigns) do
      Widget.new("Column", [], [
        Widget.new("Text", [id: "overview-title"], ["Overview"]),
        Widget.new("Button",
          id: "open-password",
          label: "Change password",
          events: [on_press: "open"]
        ),
        Widget.new("Button",
          id: "overview-back",
          label: "Back",
          action: "back",
          events: [on_press: "back"]
        )
      ])
    end

    @impl true
    def handle_event("open", _event, screen), do: {:push, :password, screen}
    def handle_event("back", _event, screen), do: {:pop, update(screen, :backs, &(&1 + 1))}
  end

  defmodule Password do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :password, title: "Password"
    use LiveViewNativeTest.UI.NestedScreens.Logging

    @impl true
    def render(_assigns) do
      Widget.new("Column", [], [
        Widget.new("Text", [id: "password-title"], ["Password"]),
        Widget.new("Button",
          id: "password-back",
          label: "Back",
          action: "back",
          events: [on_press: "back"]
        )
      ])
    end

    @impl true
    def handle_event("back", _event, screen), do: {:pop, screen}
  end

  defmodule DupA do
    @moduledoc false
    # A parent that renders the id "dup", like its child `DupB`.
    use LiveViewNative.UI.Screen, name: :dup_a, title: "Dup A", children: [:inner]
    use LiveViewNativeTest.UI.NestedScreens.Logging

    alias LiveViewNative.UI.ScreenManager
    alias LiveViewNativeTest.UI.NestedScreens

    defp init(params, screen) do
      {:ok,
       assign(screen, :inner, NestedScreens.Logging.child_manager([NestedScreens.DupB], params))}
    end

    @impl true
    def render(assigns) do
      Widget.new("Column", [], [
        Widget.new("Button", id: "dup", label: "A", events: [on_press: "noop"]),
        ScreenManager.render(assigns.inner)
      ])
    end

    @impl true
    def handle_event("noop", _event, screen), do: {:noreply, screen}
  end

  defmodule DupB do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :dup_b, title: "Dup B"
    use LiveViewNativeTest.UI.NestedScreens.Logging

    @impl true
    def render(_assigns) do
      Widget.new("Column", [], [
        Widget.new("Button", id: "dup", label: "B", events: [on_press: "noop"])
      ])
    end

    @impl true
    def handle_event("noop", _event, screen), do: {:noreply, screen}
  end

  defmodule BadChildren do
    @moduledoc false
    # Declares :tabs in `children:` but stores something else there.
    use LiveViewNative.UI.Screen, name: :bad_children, title: "Bad children", children: [:tabs]

    @impl true
    def mount(_params, screen), do: {:ok, assign(screen, :tabs, :nope)}

    @impl true
    def render(_assigns), do: LiveViewNative.UI.Widget.new("Text", [id: "bad"], ["Bad"])

    @impl true
    def handle_event(_handler, _event, screen), do: {:noreply, screen}
  end

  defmodule MissingChildren do
    @moduledoc false
    # Declares :tabs in `children:` and never assigns it.
    use LiveViewNative.UI.Screen,
      name: :missing_children,
      title: "Missing children",
      children: [:tabs]

    @impl true
    def render(_assigns), do: LiveViewNative.UI.Widget.new("Text", [id: "missing"], ["Missing"])

    @impl true
    def handle_event(_handler, _event, screen), do: {:noreply, screen}
  end

  defmodule LvnChild do
    @moduledoc false
    # A `~LVN` screen, for `ScreenManager.render/1`.
    use LiveViewNative.UI.Screen, name: :lvn_child, title: "LVN child"

    import LiveViewNative.Component, only: [sigil_LVN: 2]

    @impl true
    def render(assigns) do
      ~LVN"""
      <Column><Text id="lvn-text">{@label}</Text></Column>
      """
    end

    @impl true
    def mount(_params, screen), do: {:ok, assign(screen, :label, "Hello")}
  end

  defmodule BadLvnChild do
    @moduledoc false
    # A `~LVN` screen with a widget type that is not a core widget.
    use LiveViewNative.UI.Screen, name: :bad_lvn_child, title: "Bad LVN child"

    import LiveViewNative.Component, only: [sigil_LVN: 2]

    @impl true
    def render(assigns) do
      ~LVN"""
      <Nope id="nope" />
      """
    end
  end
end
