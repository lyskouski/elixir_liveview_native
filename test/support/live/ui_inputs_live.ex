defmodule LiveViewNativeTest.UI.InputsAppLive do
  @moduledoc false
  # Not routed; mounted with `live_isolated/3` (R-026). Every input widget
  # bound to a handler that stores the value, as a controlled input must,
  # and reports the `%Event{}` to an observer. `Checkbox#plain` binds
  # nothing, and `TextField#secret` binds only on_change, for the helpers'
  # failure tests. The handle_info clauses disable inputs and change the
  # keymap the way an app would. See docs/adr/R-026.md.
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Inputs"

  alias LiveViewNative.UI.{Action, Event, Widget}
  alias LiveViewNative.UI.Action.Keymap

  @doc false
  # `{id, label, value}` of each radio of the "size" group, in tree order.
  def radios, do: [{"size-s", "Small", "s"}, {"size-m", "Medium", "m"}, {"size-l", "Large", "l"}]

  @doc false
  def default_keymap do
    {:ok, keymap} =
      Keymap.new([
        Action.new!(id: :terms, label: "Accept terms", hotkeys: %{web: "Ctrl+Shift+T"})
      ])

    keymap
  end

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       keymap: default_keymap(),
       name: "",
       secret: "",
       terms: false,
       notify: false,
       size: nil,
       disabled: MapSet.new(),
       observer: nil
     )}
  end

  @impl LiveViewNative.UI.App
  def keymap(assigns), do: assigns.keymap

  @impl LiveViewNative.UI.App
  def widget_tree(assigns) do
    off? = &MapSet.member?(assigns.disabled, &1)

    radios =
      for {id, label, value} <- radios() do
        Widget.new("Radio",
          id: id,
          label: label,
          group: "size",
          value: value,
          checked: assigns.size == value,
          disabled: off?.(id),
          events: [on_change: "size"]
        )
      end

    Widget.new(
      "Column",
      [],
      [
        Widget.new("TextField",
          id: "name",
          label: "Name",
          value: assigns.name,
          placeholder: "Your name",
          disabled: off?.("name"),
          events: [on_change: "set_name", on_submit: "save_name"]
        ),
        Widget.new("TextField",
          id: "secret",
          label: "Password",
          value: assigns.secret,
          obscure: true,
          disabled: off?.("secret"),
          events: [on_change: "set_secret"]
        ),
        Widget.new("Checkbox",
          id: "terms",
          label: "Accept terms",
          checked: assigns.terms,
          disabled: off?.("terms"),
          action: "terms",
          events: [on_change: "terms"]
        ),
        Widget.new("Switch",
          id: "notify",
          label: "Notifications",
          checked: assigns.notify,
          disabled: off?.("notify"),
          events: [on_change: "notify"]
        ),
        Widget.new("Checkbox", id: "plain", label: "Not bound"),
        Widget.new("Text", [id: "size-label"], ["Size"])
      ] ++ radios
    )
  end

  @impl Phoenix.LiveView
  def handle_event(handler, %Event{} = event, socket) do
    if pid = socket.assigns.observer, do: send(pid, {:lvn_event, handler, event})
    {:noreply, store(socket, handler, event.value)}
  end

  defp store(socket, "set_name", value), do: assign(socket, :name, value)
  defp store(socket, "set_secret", value), do: assign(socket, :secret, value)
  defp store(socket, "terms", value), do: assign(socket, :terms, value)
  defp store(socket, "notify", value), do: assign(socket, :notify, value)
  defp store(socket, "size", value), do: assign(socket, :size, value)
  defp store(socket, _handler, _value), do: socket

  @impl Phoenix.LiveView
  def handle_info({:observe, pid}, socket), do: {:noreply, assign(socket, :observer, pid)}

  def handle_info({:disable, id}, socket),
    do: {:noreply, update(socket, :disabled, &MapSet.put(&1, id))}

  def handle_info({:enable, id}, socket),
    do: {:noreply, update(socket, :disabled, &MapSet.delete(&1, id))}

  def handle_info({:set, key, value}, socket), do: {:noreply, assign(socket, key, value)}

  def handle_info({:set_enabled, id, enabled}, socket) do
    {:ok, keymap} = Keymap.set_enabled(socket.assigns.keymap, id, enabled)
    {:noreply, assign(socket, :keymap, keymap)}
  end
end
