defmodule LiveViewNative.UI.Widgets.ListTile do
  @moduledoc """
  The `"ListTile"` widget: one row of a list, with a title, an optional
  second line, and optional content at its start and end, for example a
  row of a settings or contacts list.

  Props:

    * `:title` (`:string`, required) - the first line. It is the accessible
      name of a pressable tile. It cannot be blank.
    * `:subtitle` (`:string`, optional) - the second line. It is the
      accessible description of the tile.
    * `:leading_icon` (an icon name of `LiveViewNative.UI.Icons`, optional)
      - a decorative glyph at the start. A tile shows one thing at its
      start: an icon or one `Avatar` child, not both (`:duplicate_slot`).
    * `:trailing_icon` (an icon name, optional) - a decorative glyph at the
      end, for example a chevron.
    * `:trailing_text` (`:string`, optional) - short text at the end, for
      example `"2 networks"`. It is read after the subtitle.
    * `:selected` (`:boolean`, default `false`) - whether the row is
      selected. Only a pressable tile may be selected
      (`:state_without_event`). A selected tile is a pressed toggle button
      for screen readers, and shows a side bar and a bolder title, so the
      state is not shown by color alone.
    * `:disabled` (`:boolean`, default `false`) - when `true` the tile
      cannot be pressed. Only a pressable tile may be disabled
      (`:state_without_event`).
    * `:action` (`:string`, optional) - the id of a
      `LiveViewNative.UI.Action` in the app's keymap; its effective hotkey
      presses the tile. It needs a bound `:on_press`.

  Events:

    * `:on_press` (no value) - the tile was pressed by a pointer, Enter,
      Space or its hotkey. Binding it makes the tile a button. A tile that
      binds it needs an `id`.

  Its only allowed child is one `LiveViewNative.UI.Widgets.Avatar` with
  `decorative: true`, shown at the start (`:invalid_child`). The avatar is
  decorative because the title already names the person.

  Every pressable tile is announced as a toggle button ("not pressed"),
  because `:selected` defaults to `false`. Use a
  `LiveViewNative.UI.Widgets.NavigationItem` for a row that moves to
  another screen. See `docs/adr/R-032.md`.

  `LiveViewNative.UI.HTMLRenderer` renders a pressable tile as:

  ```html
  <button id="wifi" class="lvn-list-tile lvn-list-tile--pressable" type="button" aria-labelledby="wifi-title" aria-describedby="wifi-subtitle" aria-pressed="false" phx-click="wifi" phx-value-lvn_widget="wifi" phx-value-lvn_event="on_press"><span class="lvn-list-tile__text"><span id="wifi-title" class="lvn-list-tile__title">Wi-Fi</span><span id="wifi-subtitle" class="lvn-list-tile__subtitle">Connected</span></span></button>
  ```

  and a tile without `:on_press` as a `<div class="lvn-list-tile">` with
  the same text spans and no ids on them.

  ## Accessibility

    * **Role, name, description and state (1.3.1, 4.1.2).** With
      `:on_press`, `role: :button` named by `:title`, described by
      `:subtitle` and `:trailing_text`, with `disabled` and `pressed` (from
      `:selected`) states. Without, `role: :text`: the title, subtitle and
      trailing text are read in that order, and there is no button.
    * **Text alternatives (1.1.1).** Icons and the avatar are hidden from
      screen readers.
    * **Keyboard (2.1.1, 2.4.3, 2.4.7).** A pressable tile is a native
      `<button>` in Tab order, activated by Enter and Space, with the
      shared focus outline. A disabled or static tile is not a Tab stop.
    * **Hotkeys (2.1.4).** Through `:action`, shown in an `aria-hidden`
      `<kbd>` and exposed as `aria-keyshortcuts`.
    * **Visual (1.4.1, 1.4.3, 1.4.4, 1.4.10).** Text reaches 4.5:1, wraps
      instead of being clipped, and the selected and disabled states have
      non-color cues.
  """

  use LiveViewNative.UI.WidgetDef, type: "ListTile"

  alias LiveViewNative.UI.{Display, Icons, Navigation}

  prop(:title, :string, required: true)
  prop(:subtitle, :string)
  prop(:leading_icon, {:one_of, Icons.names()})
  prop(:trailing_icon, {:one_of, Icons.names()})
  prop(:trailing_text, :string)
  prop(:selected, :boolean, default: false)
  prop(:disabled, :boolean, default: false)
  prop(:action, :string)
  event(:on_press)

  accessibility(
    role: :button,
    name: {:prop, :title},
    description: {:prop, :subtitle},
    state: [disabled: {:prop, :disabled}, pressed: {:prop, :selected}],
    role_if: {:bound, :on_press},
    else_role: :text
  )

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Navigation.__blank_errors__(widget, context, title: "the first line and accessible name") ++
      Display.__list_tile_errors__(widget, context)
  end
end
