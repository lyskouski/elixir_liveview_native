defmodule LiveViewNativeTest.UI.ChoiceInputsAppLive do
  @moduledoc false
  # Not routed; mounted with `live_isolated/3` (R-027). Every choice input
  # bound to a handler that stores the value, as a controlled input must,
  # and reports the `%Event{}` to an observer. `Slider#ratio` has a
  # fractional step; `Slider#fixed` binds nothing, for the helpers' failure
  # tests. The item `s` of `Dropdown#size` is disabled. The handle_info
  # clauses disable inputs the way an app would. See docs/adr/R-027.md.
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Choice inputs"

  alias LiveViewNative.UI.{Event, Widget}

  @doc false
  # `{id, label, value, disabled}` of each item of `Dropdown#size`, in tree order.
  def items,
    do: [
      {"size-s", "Small", "s", true},
      {"size-m", "Medium", "m", false},
      {"size-l", "Large", "l", false}
    ]

  @doc false
  # The ids of the controls, in tree order.
  def control_ids, do: ["volume", "ratio", "fixed", "size", "start"]

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       volume: 40,
       ratio: 0.5,
       size: nil,
       start: "2026-12-30",
       disabled: MapSet.new(),
       observer: nil
     )}
  end

  @impl LiveViewNative.UI.App
  def widget_tree(assigns) do
    off? = &MapSet.member?(assigns.disabled, &1)

    items =
      for {id, label, value, disabled} <- items() do
        Widget.new("DropdownItem", id: id, label: label, value: value, disabled: disabled)
      end

    Widget.new(
      "Column",
      [],
      [
        Widget.new("Slider",
          id: "volume",
          label: "Volume",
          value: assigns.volume,
          value_text: "#{assigns.volume} %",
          disabled: off?.("volume"),
          events: [on_change: "volume"]
        ),
        Widget.new("Slider",
          id: "ratio",
          label: "Ratio",
          value: assigns.ratio,
          min: 0,
          max: 1,
          step: 0.25,
          disabled: off?.("ratio"),
          events: [on_change: "ratio"]
        ),
        Widget.new("Slider", id: "fixed", label: "Not bound", value: 10),
        Widget.new(
          "Dropdown",
          [
            id: "size",
            label: "Size",
            value: assigns.size,
            placeholder: "Choose a size",
            disabled: off?.("size"),
            events: [on_change: "size"]
          ],
          items
        ),
        Widget.new("DatePicker",
          id: "start",
          label: "Start",
          value: assigns.start,
          min: "2026-01-01",
          max: "2027-12-31",
          disabled: off?.("start"),
          events: [on_change: "start"]
        )
      ]
    )
  end

  @impl Phoenix.LiveView
  def handle_event(handler, %Event{} = event, socket) do
    if pid = socket.assigns.observer, do: send(pid, {:lvn_event, handler, event})
    {:noreply, store(socket, handler, event.value)}
  end

  defp store(socket, "volume", value), do: assign(socket, :volume, value)
  defp store(socket, "ratio", value), do: assign(socket, :ratio, value)
  defp store(socket, "size", value), do: assign(socket, :size, value)
  defp store(socket, "start", value), do: assign(socket, :start, value)
  defp store(socket, _handler, _value), do: socket

  @impl Phoenix.LiveView
  def handle_info({:observe, pid}, socket), do: {:noreply, assign(socket, :observer, pid)}

  def handle_info({:disable, id}, socket),
    do: {:noreply, update(socket, :disabled, &MapSet.put(&1, id))}

  def handle_info({:enable, id}, socket),
    do: {:noreply, update(socket, :disabled, &MapSet.delete(&1, id))}

  def handle_info({:disable_all}, socket),
    do: {:noreply, assign(socket, :disabled, MapSet.new(control_ids()))}

  def handle_info({:enable_all}, socket), do: {:noreply, assign(socket, :disabled, MapSet.new())}

  def handle_info({:set, key, value}, socket), do: {:noreply, assign(socket, key, value)}
end
