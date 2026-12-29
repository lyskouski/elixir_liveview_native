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
