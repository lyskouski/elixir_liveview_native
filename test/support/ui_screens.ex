defmodule LiveViewNativeTest.UI.Screens do
  @moduledoc false
  # Test-only screens for `LiveViewNative.UI.Screen` (docs/adr/R-012.md).
  # Every callback runs in the caller's process, so the logging screens send
  # `{:screen_callback, name, callback}` to the test process.

  defmodule Logging do
    @moduledoc false
    # Defines every callback so that it logs itself and appends the
    # callback to `assigns.trail`. Use after `use LiveViewNative.UI.Screen`.
    defmacro __using__(_opts) do
      quote do
        alias LiveViewNative.UI.Widget

        @impl LiveViewNative.UI.Screen
        def mount(params, screen) do
          log(screen, :mount)
          {:ok, assign(screen, params: params, trail: [])}
        end

        @impl LiveViewNative.UI.Screen
        def render(_assigns), do: Widget.new("Text", [id: "t"], [to_string(__screen__().name)])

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

        defp log(screen, callback), do: send(self(), {:screen_callback, screen.name, callback})
      end
    end
  end

  defmodule A do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :a, title: "Screen A"
    use LiveViewNativeTest.UI.Screens.Logging
  end

  defmodule B do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :b, title: "Screen B"
    use LiveViewNativeTest.UI.Screens.Logging
  end

  defmodule C do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :c, title: "Screen C"
    use LiveViewNativeTest.UI.Screens.Logging
  end

  # Another module with the same name as `A`, for the duplicate-name
  # check in `LiveViewNative.UI.ScreenManager.add/2`.
  defmodule OtherA do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :a, title: "Other A"

    def render(_assigns), do: LiveViewNative.UI.Widget.new("Text", [], ["Other A"])
  end

  defmodule Login do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :login, title: "Log in"

    alias LiveViewNative.UI.Widget

    @impl true
    def mount(%{"id" => id}, screen), do: {:ok, assign(screen, id: id, count: 0)}
    def mount(_params, screen), do: {:ok, assign(screen, id: nil, count: 0)}

    @impl true
    def render(assigns) do
      Widget.new("Column", [], [
        Widget.new("Text", [id: "count"], [to_string(assigns.count)]),
        Widget.new("Button", id: "inc", label: "Add one", events: [on_press: "inc"])
      ])
    end

    @impl true
    def handle_event("inc", _event, screen), do: {:noreply, update(screen, :count, &(&1 + 1))}
    def handle_event("bad", _event, screen), do: {:ok, screen}
    def handle_event("rename", _event, screen), do: {:noreply, %{screen | name: :other}}
  end

  # Defines no optional callback at all.
  defmodule Plain do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :plain, title: "Plain"

    def render(_assigns), do: LiveViewNative.UI.Widget.new("Text", [], ["Plain"])
  end

  defmodule Sample do
    @moduledoc false
    # A `Text` and a `Button` with a bound `on_press` and an `action` prop,
    # for the accessibility tests.
    use LiveViewNative.UI.Screen, name: :sample, title: "Sample"

    alias LiveViewNative.UI.Widget

    @impl true
    def render(assigns) do
      Widget.new("Column", [], [
        Widget.new("Text", [id: "greeting"], [assigns.greeting]),
        Widget.new("Button", id: "go", label: "Go", action: "go", events: [on_press: "go"])
      ])
    end

    @impl true
    def mount(_params, screen), do: {:ok, assign(screen, :greeting, "Hello")}
  end

  defmodule Template do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :template, title: "Template"

    import LiveViewNative.Component, only: [sigil_LVN: 2]

    @impl true
    def mount(_params, screen), do: {:ok, assign(screen, items: ["a", "b"])}

    @impl true
    def render(assigns) do
      ~LVN"""
      <Column><Text :for={item <- @items} id={"item-" <> item}>{item}</Text></Column>
      """
    end
  end

  defmodule Unknown do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :unknown, title: "Unknown"

    def render(_assigns), do: LiveViewNative.UI.Widget.new("Nope")
  end

  defmodule Oops do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :oops, title: "Oops"

    def render(_assigns), do: :oops
  end

  defmodule BadMount do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :bad_mount, title: "Bad mount"

    def mount(_params, _screen), do: {:error, :nope}
    def render(_assigns), do: LiveViewNative.UI.Widget.new("Text", [], ["x"])
  end

  defmodule BadEnter do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :bad_enter, title: "Bad enter"

    def on_enter(_screen), do: :ok
    def render(_assigns), do: LiveViewNative.UI.Widget.new("Text", [], ["x"])
  end

  defmodule BadLeave do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :bad_leave, title: "Bad leave"

    def on_pre_leave(screen), do: {:noreply, screen}
    def on_leave(_screen), do: nil
    def render(_assigns), do: LiveViewNative.UI.Widget.new("Text", [], ["x"])
  end

  defmodule BadPreEnter do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :bad_pre_enter, title: "Bad pre enter"

    def on_pre_enter(_screen), do: {:ok, :not_a_screen}
    def render(_assigns), do: LiveViewNative.UI.Widget.new("Text", [], ["x"])
  end

  defmodule Renaming do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :renaming, title: "Renaming"

    def on_pre_enter(screen), do: {:ok, %{screen | name: :other}}
    def render(_assigns), do: LiveViewNative.UI.Widget.new("Text", [], ["x"])
  end

  defmodule Trail do
    @moduledoc false
    # Appends every lifecycle callback to `assigns.trail`, without sending
    # messages: these screens run inside a LiveView, where a message to
    # `self()` would reach the LiveView's `handle_info/2`
    # (docs/adr/R-014.md, assumption 6). Use after
    # `use LiveViewNative.UI.Screen`.
    defmacro __using__(_opts) do
      quote do
        @impl LiveViewNative.UI.Screen
        def on_pre_enter(screen), do: {:ok, trail(screen, :on_pre_enter)}

        @impl LiveViewNative.UI.Screen
        def on_enter(screen), do: {:ok, trail(screen, :on_enter)}

        @impl LiveViewNative.UI.Screen
        def on_pre_leave(screen), do: {:ok, trail(screen, :on_pre_leave)}

        @impl LiveViewNative.UI.Screen
        def on_leave(screen), do: {:ok, trail(screen, :on_leave)}

        defp trail(screen, entry), do: update(screen, :trail, &(&1 ++ [entry]))
      end
    end
  end

  defmodule Home do
    @moduledoc false
    # The first screen of `LiveViewNativeTest.UI.ScreenHostLive` (R-014).
    # "open" records itself in the trail before it asks for :details, so a
    # test can see that the screen is stored before the switch.
    use LiveViewNative.UI.Screen, name: :home, title: "Home"
    use LiveViewNativeTest.UI.Screens.Trail

    alias LiveViewNative.UI.Widget

    @impl true
    def mount(params, screen), do: {:ok, assign(screen, params: params, trail: [])}

    @impl true
    def render(_assigns) do
      Widget.new("Column", [], [
        Widget.new("Text", [id: "home-title"], ["Home"]),
        Widget.new("Button", id: "open", label: "Open details", events: [on_press: "open"])
      ])
    end

    @impl true
    def handle_event("open", _event, screen), do: {:push, :details, trail(screen, :open)}
    def handle_event("noop", _event, screen), do: {:noreply, trail(screen, :noop)}
    def handle_event("back", _event, screen), do: {:pop, trail(screen, :back)}
  end

  defmodule Details do
    @moduledoc false
    # The second screen of `LiveViewNativeTest.UI.ScreenHostLive` (R-014).
    # Handlers without a widget ("home", "bad_nav", "oops", "rename_nav")
    # are for unit tests of `Screen` and `ScreenManager`.
    use LiveViewNative.UI.Screen, name: :details, title: "Details"
    use LiveViewNativeTest.UI.Screens.Trail

    alias LiveViewNative.UI.Widget

    @impl true
    def mount(_params, screen), do: {:ok, assign(screen, trail: [], count: 0)}

    @impl true
    def render(assigns) do
      Widget.new("Column", [], [
        Widget.new("Text", [id: "details-title"], ["Details"]),
        Widget.new("Text", [id: "details-count"], ["Count: #{assigns.count}"]),
        Widget.new("Button", id: "details-inc", label: "Add one", events: [on_press: "inc"]),
        Widget.new("Button",
          id: "back",
          label: "Back",
          action: "back",
          events: [on_press: "back"]
        )
      ])
    end

    @impl true
    def handle_event("inc", _event, screen), do: {:noreply, update(screen, :count, &(&1 + 1))}
    def handle_event("back", _event, screen), do: {:pop, trail(screen, :back)}
    def handle_event("home", _event, screen), do: {:switch_to, :home, trail(screen, :home)}
    def handle_event("bad_nav", _event, screen), do: {:push, "home", screen}
    def handle_event("oops", _event, _screen), do: :oops
    def handle_event("rename_nav", _event, screen), do: {:pop, %{screen | name: :other}}
  end
end
