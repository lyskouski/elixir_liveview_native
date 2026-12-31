defmodule LiveViewNative.UI.ScreenManagerCommandsTest do
  # R-040 (docs/adr/R-040.md, D3): commands queued by nested screens are
  # taken with their screen path, and a result is routed back to that
  # screen only while it is on the active chain.
  use ExUnit.Case, async: true

  alias LiveViewNative.UI.{Command, Event, Screen, ScreenManager, Widget}

  defmodule Child do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :child, title: "Child"

    @impl true
    def mount(_params, screen), do: {:ok, assign(screen, got: [])}

    @impl true
    def render(_assigns) do
      Widget.new("Button", id: "child-queue", label: "Queue", events: [on_press: "queue"])
    end

    @impl true
    def handle_event("queue", _event, screen) do
      {:ok, notify} = Command.notify(id: "child-note", title: "Child", reply: "got")
      {:noreply, Screen.command(screen, notify)}
    end

    def handle_event("got", event, screen), do: {:noreply, update(screen, :got, &(&1 ++ [event]))}
    def handle_event("leave", _event, screen), do: {:switch_to, :other, screen}
  end

  defmodule Other do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :other, title: "Other"

    @impl true
    def render(_assigns), do: Widget.new("Text", [id: "other-text"], ["Other"])
  end

  defmodule Parent do
    @moduledoc false
    use LiveViewNative.UI.Screen, name: :parent, title: "Parent", children: [:inner]

    @impl true
    def mount(_params, screen) do
      inner =
        Enum.reduce([Child, Other], ScreenManager.new(), fn module, manager ->
          {:ok, screen} = Screen.new(module)
          ScreenManager.add(manager, screen)
        end)

      {:ok, notify} = Command.notify(id: "parent-note", title: "Parent")
      {:ok, screen |> assign(inner: inner) |> Screen.command(notify)}
    end

    @impl true
    def render(assigns) do
      Widget.new("Column", [], [
        Widget.new("Text", [id: "parent-title"], ["Parent"]),
        ScreenManager.render(assigns.inner)
      ])
    end

    @impl true
    def handle_event(_handler, _event, screen), do: {:noreply, screen}
  end

  defp manager do
    {:ok, parent} = Screen.new(Parent)
    ScreenManager.add(ScreenManager.new(), parent)
  end

  defp press(id), do: %Event{event: :on_press, widget_id: id, widget_type: "Button"}

  defp child(manager) do
    ScreenManager.current(manager).assigns.inner |> ScreenManager.current()
  end

  test "commands are taken outer first with their screen path, and the queues are cleared" do
    {:ok, manager} = ScreenManager.dispatch_event(manager(), "queue", press("child-queue"))

    assert {manager, [{[:parent], parent_cmd}, {[:parent, :child], child_cmd}]} =
             ScreenManager.__take_commands__(manager)

    assert parent_cmd.id == "parent-note"
    assert child_cmd.id == "child-note"
    assert {_manager, []} = ScreenManager.__take_commands__(manager)
    assert child(manager).commands == []
  end

  test "a result reaches the nested screen on its path, and is refused once it left" do
    {manager, _} = ScreenManager.__take_commands__(manager())

    result = %Event{
      event: :on_result,
      widget_id: "child-note",
      widget_type: "Service",
      value: :shown
    }

    assert {:ok, manager} =
             ScreenManager.__dispatch_to__(manager, [:parent, :child], "got", result)

    assert child(manager).assigns.got == [result]

    assert {:error, :not_active, ^manager} =
             ScreenManager.__dispatch_to__(manager, [:parent, :missing], "got", result)

    assert {:error, :not_active, ^manager} =
             ScreenManager.__dispatch_to__(manager, [:elsewhere], "got", result)

    {:ok, manager} = ScreenManager.__dispatch_to__(manager, [:parent, :child], "leave", result)
    assert child(manager).name == :other

    assert {:error, :not_active, _} =
             ScreenManager.__dispatch_to__(manager, [:parent, :child], "got", result)
  end
end
