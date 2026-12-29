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

  # R-015: `lazy:` and `retain:` variants of the logging screens.
  defmodule LazyA do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :lazy_a, title: "Lazy A", lazy: true
    use LiveViewNativeTest.UI.Screens.Logging
  end

  defmodule Forget do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :forget, title: "Forget", retain: false
    use LiveViewNativeTest.UI.Screens.Logging
  end

  defmodule LazyForget do
    @moduledoc false
    use LiveViewNative.UI.Screen,
      name: :lazy_forget,
      title: "Lazy forget",
      lazy: true,
      retain: false

    use LiveViewNativeTest.UI.Screens.Logging
  end

  defmodule ForgetMarker do
    @moduledoc false
    # A `retain: false` screen whose "go" handler sets `marker: 1` and
    # pushes :b. Its leave callbacks send the marker they see to the test
    # process, so a test can check that they run before the drop (R-015).
    use LiveViewNative.UI.Screen, name: :forget_marker, title: "Forget marker", retain: false

    @impl true
    def mount(_params, screen), do: {:ok, assign(screen, marker: 0)}

    @impl true
    def render(_assigns), do: LiveViewNative.UI.Widget.new("Text", [id: "t"], ["marker"])

    @impl true
    def handle_event("go", _event, screen), do: {:push, :b, assign(screen, :marker, 1)}

    @impl true
    def on_pre_leave(screen) do
      send(self(), {:marker, :on_pre_leave, screen.assigns[:marker]})
      {:ok, screen}
    end

    @impl true
    def on_leave(screen) do
      send(self(), {:marker, :on_leave, screen.assigns[:marker]})
      {:ok, screen}
    end
  end

  defmodule Tamper do
    @moduledoc false
    # A `retain: false` screen whose callbacks try to change a field that
    # only the manager may change (R-015). `mount/2` changes the field
    # named by params["mount"]; `on_pre_enter/1` the one named by
    # params["enter"]; `handle_event/3` the one named by the handler.
    use LiveViewNative.UI.Screen, name: :tamper, title: "Tamper", retain: false

    @impl true
    def mount(params, screen) do
      screen = assign(screen, enter: params["enter"])
      {:ok, tamper(screen, params["mount"])}
    end

    @impl true
    def render(_assigns), do: LiveViewNative.UI.Widget.new("Text", [id: "t"], ["tamper"])

    @impl true
    def on_pre_enter(screen), do: {:ok, tamper(screen, screen.assigns.enter)}

    @impl true
    def handle_event(field, _event, screen), do: {:noreply, tamper(screen, field)}

    defp tamper(screen, nil), do: screen
    defp tamper(screen, "retain"), do: %{screen | retain: not screen.retain}
    defp tamper(screen, "lazy"), do: %{screen | lazy: not screen.lazy}
    defp tamper(screen, "mounted"), do: %{screen | mounted: not screen.mounted}
    defp tamper(screen, "params"), do: %{screen | params: %{"other" => true}}
  end

  defmodule LazyBadMount do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :lazy_bad_mount, title: "Lazy bad mount", lazy: true

    def mount(_params, _screen), do: {:error, :nope}
    def render(_assigns), do: LiveViewNative.UI.Widget.new("Text", [], ["x"])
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

  # The screens of `LiveViewNativeTest.UI.RetainHostLive` (R-015). They run
  # inside a LiveView, so `mount/2` reports to the test process found in
  # `:"$callers"` and never to the LiveView itself (docs/adr/R-014.md,
  # assumption 6). During a disconnected mount in the test process
  # `:"$callers"` is unset, and `self()` is the test process.
  defmodule Report do
    @moduledoc false
    @spec mounted(atom()) :: :ok
    def mounted(name) do
      send(hd(Process.get(:"$callers", [self()])), {:screen_mounted, name})
      :ok
    end
  end

  defmodule FormBody do
    @moduledoc false
    # The shared body of `Form` and `KeptForm`: a value that starts as
    # "default", a button that changes it, and buttons that push other
    # screens. `prefix` keeps the ids of the two screens apart.
    defmacro __using__(prefix: prefix) do
      quote do
        alias LiveViewNative.UI.Widget

        @impl LiveViewNative.UI.Screen
        def mount(params, screen) do
          LiveViewNativeTest.UI.Screens.Report.mounted(__screen__().name)
          {:ok, assign(screen, value: "default", params: params)}
        end

        @impl LiveViewNative.UI.Screen
        def render(assigns) do
          p = unquote(prefix)

          Widget.new("Column", [], [
            Widget.new("Text", [id: "#{p}-value"], ["Value: #{assigns.value}"]),
            Widget.new("Button", id: "#{p}-edit", label: "Edit", events: [on_press: "edit"]),
            Widget.new("Button",
              id: "#{p}-open-other",
              label: "Open other",
              events: [on_press: "open_other"]
            ),
            Widget.new("Button",
              id: "#{p}-open-kept",
              label: "Open kept form",
              events: [on_press: "open_kept"]
            ),
            Widget.new("Button",
              id: "#{p}-open-lazy",
              label: "Open lazy details",
              events: [on_press: "open_lazy"]
            )
          ])
        end

        @impl LiveViewNative.UI.Screen
        def handle_event("edit", _event, screen),
          do: {:noreply, assign(screen, :value, "changed")}

        def handle_event("open_other", _event, screen), do: {:push, :other, screen}
        def handle_event("open_kept", _event, screen), do: {:push, :kept_form, screen}
        def handle_event("open_lazy", _event, screen), do: {:push, :lazy_details, screen}
      end
    end
  end

  defmodule Form do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :form, title: "Form", retain: false
    use LiveViewNativeTest.UI.Screens.FormBody, prefix: "form"
  end

  defmodule KeptForm do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :kept_form, title: "Kept form"
    use LiveViewNativeTest.UI.Screens.FormBody, prefix: "kept"
  end

  defmodule BackBody do
    @moduledoc false
    # A title text and a `Button#back` with the :back action, for the
    # screens that `RetainHostLive` pushes.
    defmacro __using__(title_id: title_id) do
      quote do
        alias LiveViewNative.UI.Widget

        @impl LiveViewNative.UI.Screen
        def mount(_params, screen) do
          LiveViewNativeTest.UI.Screens.Report.mounted(__screen__().name)
          {:ok, screen}
        end

        @impl LiveViewNative.UI.Screen
        def render(_assigns) do
          Widget.new("Column", [], [
            Widget.new("Text", [id: unquote(title_id)], [__screen__().title]),
            Widget.new("Button",
              id: "back",
              label: "Back",
              action: "back",
              events: [on_press: "back"]
            )
          ])
        end

        @impl LiveViewNative.UI.Screen
        def handle_event("back", _event, screen), do: {:pop, screen}
      end
    end
  end

  defmodule LazyDetails do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :lazy_details, title: "Lazy details", lazy: true
    use LiveViewNativeTest.UI.Screens.BackBody, title_id: "lazy-title"
  end

  defmodule Other do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :other, title: "Other"
    use LiveViewNativeTest.UI.Screens.BackBody, title_id: "other-title"
  end

  # R-019: screens for handing assigns to the target of a navigation.
  defmodule RecorderBody do
    @moduledoc false
    # Every callback sends `{:screen_callback, name, entry}` to the test
    # process. The enter callbacks send `{callback, item}` with the
    # `assigns.item` they see, so a test can tell whether the handed-over
    # assigns were merged before them. `mount/2` sets `item: :default`.
    defmacro __using__(_opts) do
      quote do
        alias LiveViewNative.UI.Widget

        @impl LiveViewNative.UI.Screen
        def mount(_params, screen) do
          log(screen, :mount)
          {:ok, assign(screen, item: :default)}
        end

        @impl LiveViewNative.UI.Screen
        def render(assigns) do
          Widget.new("Column", [], [
            Widget.new("Text", [id: "#{__screen__().name}-item"], [inspect(assigns[:item])]),
            Widget.new("Button",
              id: "#{__screen__().name}-back",
              label: "Back",
              events: [on_press: "back"]
            )
          ])
        end

        @impl LiveViewNative.UI.Screen
        def handle_event("back", _event, screen), do: {:pop, screen}

        @impl LiveViewNative.UI.Screen
        def on_pre_enter(screen), do: seen(screen, :on_pre_enter)

        @impl LiveViewNative.UI.Screen
        def on_enter(screen), do: seen(screen, :on_enter)

        @impl LiveViewNative.UI.Screen
        def on_pre_leave(screen), do: log_ok(screen, :on_pre_leave)

        @impl LiveViewNative.UI.Screen
        def on_leave(screen), do: log_ok(screen, :on_leave)

        defp seen(screen, callback), do: log_ok(screen, {callback, screen.assigns[:item]})

        defp log_ok(screen, entry) do
          log(screen, entry)
          {:ok, screen}
        end

        defp log(screen, entry) do
          send(hd(Process.get(:"$callers", [self()])), {:screen_callback, screen.name, entry})
        end
      end
    end
  end

  defmodule Recorder do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :recorder, title: "Recorder"
    use LiveViewNativeTest.UI.Screens.RecorderBody
  end

  defmodule LazyRecorder do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :lazy_recorder, title: "Lazy recorder", lazy: true
    use LiveViewNativeTest.UI.Screens.RecorderBody
  end

  defmodule ForgetRecorder do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :forget_recorder, title: "Forget recorder", retain: false
    use LiveViewNativeTest.UI.Screens.RecorderBody
  end

  defmodule Opener do
    @moduledoc false
    # Hands assigns to :recorder with the 4-element requests. "bad" and
    # "bad_key" return invalid assigns. Logs its own callbacks like the
    # recorders, so the callback order of a navigation can be checked.
    use LiveViewNative.UI.Screen, name: :opener, title: "Opener"

    alias LiveViewNative.UI.Widget

    @impl true
    def render(_assigns) do
      Widget.new("Column", [], [
        Widget.new("Text", [id: "opener-title"], ["Opener"]),
        Widget.new("Button", id: "open", label: "Open", events: [on_press: "open"])
      ])
    end

    @impl true
    def handle_event("open", event, screen), do: {:push, :recorder, screen, item: event.widget_id}
    def handle_event("switch", _event, screen), do: {:switch_to, :recorder, screen, %{item: 2}}
    def handle_event("open_lazy", _event, screen), do: {:push, :lazy_recorder, screen, item: 1}
    def handle_event("repeat", _event, screen), do: {:push, :recorder, screen, item: 1, item: 2}
    def handle_event("bad", _event, screen), do: {:push, :recorder, screen, "x"}
    def handle_event("bad_key", _event, screen), do: {:push, :recorder, screen, %{"k" => 1}}
    def handle_event("bad_switch", _event, screen), do: {:switch_to, :recorder, screen, [1]}

    @impl true
    def on_pre_leave(screen), do: log_ok(screen, :on_pre_leave)

    @impl true
    def on_leave(screen), do: log_ok(screen, :on_leave)

    defp log_ok(screen, entry) do
      send(hd(Process.get(:"$callers", [self()])), {:screen_callback, screen.name, entry})
      {:ok, screen}
    end
  end

  defmodule OpenerParent do
    @moduledoc false
    # A parent whose child manager holds :opener and :recorder (R-018), for
    # the 4-element requests inside a child manager.
    use LiveViewNative.UI.Screen, name: :opener_parent, title: "Opener parent", children: [:inner]

    alias LiveViewNative.UI.{Screen, ScreenManager, Widget}

    @impl true
    def mount(params, screen) do
      {:ok, opener} = Screen.new(LiveViewNativeTest.UI.Screens.Opener, params)
      {:ok, recorder} = Screen.new(LiveViewNativeTest.UI.Screens.Recorder, params)
      inner = ScreenManager.new() |> ScreenManager.add(opener) |> ScreenManager.add(recorder)
      {:ok, assign(screen, inner: inner)}
    end

    @impl true
    def render(assigns) do
      Widget.new("Column", [], [
        Widget.new("Text", [id: "parent-title"], ["Opener parent"]),
        ScreenManager.render(assigns.inner)
      ])
    end

    @impl true
    def handle_event(_handler, _event, screen), do: {:noreply, screen}
  end

  defmodule LazyHome do
    @moduledoc false
    # The lazy first screen of `LiveViewNativeTest.UI.RoutedLazyHostLive`
    # (R-017): a deep link to another screen must leave it unmounted.
    use LiveViewNative.UI.Screen, name: :lazy_home, title: "Lazy home", lazy: true
    use LiveViewNativeTest.UI.Screens.Trail

    alias LiveViewNative.UI.Widget

    @impl true
    def mount(_params, screen), do: {:ok, assign(screen, trail: [])}

    @impl true
    def render(_assigns) do
      Widget.new("Column", [], [
        Widget.new("Text", [id: "lazy-home-title"], ["Lazy home"]),
        Widget.new("Button", id: "open", label: "Open details", events: [on_press: "open"])
      ])
    end

    @impl true
    def handle_event("open", _event, screen), do: {:push, :details, screen}
  end
end
