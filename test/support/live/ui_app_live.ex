# Fixtures for `LiveViewNative.UI.App` (R-008). See `docs/adr/R-008.md`.

defmodule LiveViewNativeTest.UI.CounterAppLive do
  @moduledoc false
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Counter"

  alias LiveViewNative.UI.Widget

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    {:ok, assign(socket, count: 0, disabled: MapSet.new())}
  end

  @impl LiveViewNative.UI.App
  def widget_tree(assigns) do
    Widget.new("Column", [], [
      Widget.new("Text", [id: "count"], [to_string(assigns.count)]),
      button("dec", "-", assigns.disabled),
      button("inc", "+", assigns.disabled)
    ])
  end

  defp button(id, label, disabled) do
    Widget.new("Button", id: id, label: label, disabled: MapSet.member?(disabled, id))
  end

  @impl Phoenix.LiveView
  def handle_info({:set, n}, socket), do: {:noreply, assign(socket, :count, n)}

  def handle_info({:disable, id}, socket),
    do: {:noreply, update(socket, :disabled, &MapSet.put(&1, id))}

  def handle_info({:enable, id}, socket),
    do: {:noreply, update(socket, :disabled, &MapSet.delete(&1, id))}
end

defmodule LiveViewNativeTest.UI.LvnAppLive do
  @moduledoc false
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Counter"

  import LiveViewNative.Component, only: [sigil_LVN: 2]

  def mount(_params, _session, socket) do
    {:ok,
     assign(socket,
       count: 0,
       disabled: MapSet.new(),
       buttons: [{"dec", "-"}, {"inc", "+"}],
       page_title: "Counter (LVN)"
     )}
  end

  def widget_tree(assigns) do
    ~LVN"""
    <Column><Text id="count">{@count}</Text><Button :for={{id, label} <- @buttons} id={id} label={label} disabled={MapSet.member?(@disabled, id)} /></Column>
    """
  end

  def handle_info({:set, n}, socket), do: {:noreply, assign(socket, :count, n)}

  def handle_info({:disable, id}, socket),
    do: {:noreply, update(socket, :disabled, &MapSet.put(&1, id))}

  def handle_info({:enable, id}, socket),
    do: {:noreply, update(socket, :disabled, &MapSet.delete(&1, id))}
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
