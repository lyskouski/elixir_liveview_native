defmodule LiveViewNative.UI.Widgets.ListView do
  @moduledoc """
  The `"ListView"` widget: a list of keyed items, given as children or
  built one by one from a LiveView stream.

  Props:

    * `:label` (`:string`, required) - the accessible name of the list,
      for example `"Notes"`. It must not be blank.
    * `:stream` (`:string`, optional) - the name of a stream in
      `assigns.streams`, as text (`"notes"` for `stream(socket, :notes,
      items)`). When set the list is in **stream mode**.
    * `:spacing` (`:number`, optional) - the gap between items in CSS
      pixels at the default text size, `0` or more.
    * `:height` (`:number`, optional) - the maximum block size in CSS
      pixels at the default text size, `0` or more. When set, the list
      scrolls as a `ScrollView` does.

  Events:

    * `:on_select` (`:string` value) - the user activated an item. The
      value is the item's `id`. Bind it with `events: [on_select:
      "handler"]` or the template attribute `on_select="handler"`. The
      value comes from the client, so treat it as untrusted input and look
      it up before acting on it.

  A `ListView` must have an `id`.

    * **Static mode** (`:stream` unset): every child is an item and must
      have an `id`.
    * **Stream mode** (`:stream` set): the list has no children. Each item
      is built by `c:LiveViewNative.UI.App.list_item/3`, and the stream's
      DOM id becomes the item's `id`. Only the changed items are sent to
      the client, and the server keeps no list of them. Widgets inside a
      stream item can't have events, because the server tree does not hold
      the item; act on an item through `:on_select`. Streams work only in
      a `LiveViewNative.UI.App` LiveView, not in the screens of a
      `LiveViewNative.UI.ScreenHost`.

  The item's `id` is carried by its list item element, not by the item's
  own root element, so the page has no duplicate `id`. Point a screen
  `focus` target at a widget inside the item, not at the item itself.

  With `:on_select` bound, each item is one button whose accessible name
  is the item's text, so items must contain text and no controls (no
  `Button`, no `ScrollView`, which is a tab stop, and no widget with
  events).

  Accessibility: `role: :list`, named by `:label`, not decorative. Screen
  readers announce the list with its name and item count. A selectable
  item is a native button: Tab reaches it, Enter and Space activate it
  (WCAG 2.1.1). No `aria-selected` is emitted, because selecting an item
  is a one-off action, not a state the list keeps. There is no `:action`
  prop: a hotkey can't name one item of a changing list. Inserts and
  deletes are not announced by the list; use a status widget for that
  (4.1.3).

  `LiveViewNative.UI.HTMLRenderer` renders it as `<ul class="lvn-list-view"
  role="list" aria-label="<label>">`, with `lvn-list-view--scroll` added
  when `:height` is set, `--lvn-spacing` and `--lvn-height` in `style`,
  and each item in `<li class="lvn-list-view__item">`. A bound
  `:on_select` wraps each item's content in `<button
  class="lvn-list-view__select" type="button">`. See `docs/adr/R-022.md`.
  """

  use LiveViewNative.UI.WidgetDef, type: "ListView"

  prop(:label, :string, required: true)
  prop(:stream, :string)
  prop(:spacing, :number)
  prop(:height, :number)
  event(:on_select, value: :string)

  accessibility(role: :list, name: {:prop, :label})
end
