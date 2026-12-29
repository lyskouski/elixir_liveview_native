# Fixtures for scrolling lists backed by LiveView streams (R-022). See
# `docs/adr/R-022.md`.

defmodule LiveViewNativeTest.UI.StreamListLive do
  @moduledoc false
  # Routed at /ui/list-stream. A `ScrollView` with a title and a stream-mode
  # `ListView` of notes, whose `on_select` is bound to "open". The
  # handle_info clauses change the stream the way an app would, and
  # `{:observe, pid}` makes the view report every handled event and its
  # streams after each change.
  use Phoenix.LiveView
  use LiveViewNative.UI.App, title: "Notes"

  alias LiveViewNative.UI.{Event, Widget}

  @doc false
  def note(id, title), do: %{id: id, title: title}

  @impl Phoenix.LiveView
  def mount(_params, _session, socket) do
    socket =
      socket
      |> assign(observer: nil)
      |> stream(:notes, [note(1, "Milk"), note(2, "Bread")])

    {:ok, socket}
  end

  @impl LiveViewNative.UI.App
  def widget_tree(_assigns) do
    Widget.new("ScrollView", [id: "scroll", label: "Notes", height: 240], [
      Widget.new("Text", [id: "title"], ["Notes"]),
      Widget.new("ListView",
        id: "notes",
        label: "Notes",
        stream: "notes",
        spacing: 8,
        events: [on_select: "open"]
      ),
      # A static list whose item is a Button: the `<li>` carries the id
      # "clear", so tap/2 finds the button by its phx-value-* wiring.
      Widget.new("ListView", [id: "actions", label: "Actions"], [
        Widget.new("Button", id: "clear", label: "Clear", events: [on_press: "clear"])
      ])
    ])
  end

  @impl LiveViewNative.UI.App
  def list_item("notes", note, _assigns) do
    Widget.new("Text", [id: "ignored"], [note.title])
  end

  @impl Phoenix.LiveView
  def handle_event("open", %Event{} = event, socket) do
    if pid = socket.assigns.observer, do: send(pid, {:lvn_event, "open", event})
    {:noreply, socket}
  end

  def handle_event("clear", %Event{} = event, socket) do
    if pid = socket.assigns.observer, do: send(pid, {:lvn_event, "clear", event})
    {:noreply, socket}
  end

  @impl Phoenix.LiveView
  def handle_info({:observe, pid}, socket), do: {:noreply, assign(socket, :observer, pid)}

  def handle_info({:insert, note, opts}, socket),
    do: {:noreply, stream_insert(socket, :notes, note, opts)}

  def handle_info({:delete, note}, socket), do: {:noreply, stream_delete(socket, :notes, note)}

  def handle_info({:reset, notes}, socket),
    do: {:noreply, stream(socket, :notes, notes, reset: true)}
end

defmodule LiveViewNativeTest.UI.StreamNoListItemLive do
  @moduledoc false
  # Routed at /ui/list-stream/no-item. Defines the stream but no
  # list_item/3, so rendering raises :missing_list_item.
  use Phoenix.LiveView
  use LiveViewNative.UI.App

  alias LiveViewNative.UI.Widget

  @impl Phoenix.LiveView
  def mount(_params, _session, socket),
    do: {:ok, stream(socket, :notes, [%{id: 1, title: "Milk"}])}

  @impl LiveViewNative.UI.App
  def widget_tree(_assigns) do
    Widget.new("ListView", id: "notes", label: "Notes", stream: "notes")
  end
end

defmodule LiveViewNativeTest.UI.StreamMissingLive do
  @moduledoc false
  # Routed at /ui/list-stream/missing. Its ListView reads the stream
  # "notes", which mount/3 never defines, so rendering raises
  # :unknown_stream.
  use Phoenix.LiveView
  use LiveViewNative.UI.App

  alias LiveViewNative.UI.Widget

  @impl Phoenix.LiveView
  def mount(_params, _session, socket), do: {:ok, stream(socket, :other, [])}

  @impl LiveViewNative.UI.App
  def widget_tree(_assigns) do
    Widget.new("ListView", id: "notes", label: "Notes", stream: "notes")
  end

  @impl LiveViewNative.UI.App
  def list_item(_stream, note, _assigns), do: Widget.new("Text", [], [note.title])
end

defmodule LiveViewNativeTest.UI.StreamBadItemLive do
  @moduledoc false
  # Routed at /ui/list-stream/bad-item. list_item/3 returns a tuple for
  # the item with id 1 and a Button with on_press for the item with id 2,
  # chosen with the `kind` param.
  use Phoenix.LiveView
  use LiveViewNative.UI.App

  alias LiveViewNative.UI.Widget

  @impl Phoenix.LiveView
  def mount(params, _session, socket) do
    id = if params["kind"] == "button", do: 2, else: 1
    {:ok, stream(socket, :notes, [%{id: id, title: "Milk"}])}
  end

  @impl LiveViewNative.UI.App
  def widget_tree(_assigns) do
    Widget.new("ListView", id: "notes", label: "Notes", stream: "notes")
  end

  @impl LiveViewNative.UI.App
  def list_item("notes", %{id: 1}, _assigns), do: {:not, :a_widget}

  def list_item("notes", %{id: 2, title: title}, _assigns),
    do: Widget.new("Button", id: "x", label: title, events: [on_press: "delete"])
end

defmodule LiveViewNativeTest.UI.Screens.StreamList do
  @moduledoc false
  # A screen whose ListView reads a stream, which screens don't support yet.
  use LiveViewNative.UI.Screen, name: :stream_list, title: "Stream list"

  alias LiveViewNative.UI.Widget

  @impl true
  def render(_assigns) do
    Widget.new("ListView", id: "notes", label: "Notes", stream: "notes")
  end
end

defmodule LiveViewNativeTest.UI.StreamScreenHostLive do
  @moduledoc false
  # Routed at /ui/list-stream/screen. Rendering raises :stream_in_screen.
  use Phoenix.LiveView
  use LiveViewNative.UI.ScreenHost, screens: [LiveViewNativeTest.UI.Screens.StreamList]

  alias LiveViewNative.UI.Widget

  @impl Phoenix.LiveView
  def mount(_params, _session, socket), do: {:ok, stream(socket, :notes, [%{id: 1, title: "A"}])}

  @impl LiveViewNative.UI.App
  def list_item(_stream, note, _assigns), do: Widget.new("Text", [], [note.title])
end
