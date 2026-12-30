defmodule LiveViewNative.UI.Widgets.Snackbar do
  @moduledoc """
  The `"Snackbar"` widget: a short status message, for example "Saved",
  announced without taking focus, with an optional action such as "Undo".

  Props:

    * `:message` (`:string`, required) - the text shown and announced. It
      cannot be blank.
    * `:open` (`:boolean`, default `false`) - whether the message is shown.
      The server owns it: set it to `true` from any `handle_event/3` or
      `handle_info/2`, and to `false` from `:on_dismiss` and `:on_action`.
    * `:action_label` (`:string`, optional) - the text of an action button.
      When set, the message stays until it is dismissed or acted on.
    * `:action` (`:string`, optional) - the id of a
      `LiveViewNative.UI.Action` in the app's keymap; its effective hotkey
      presses the action button.
    * `:action_disabled` (`:boolean`, default `false`) - when `true` the
      action button cannot be pressed. `LiveViewNative.UI.App` sets it when
      the keymap disables `:action`.
    * `:duration` (`:integer` in milliseconds or `:infinity`, default
      `6000`) - how long the message is shown before it is dismissed. It
      must be at least `4000` (`:duration_too_short`). `:infinity` keeps
      it until it is dismissed. It is ignored when `:action_label` is set.
      The timer pauses while the pointer or the keyboard focus is inside.
    * `:close_label` (`:string`, default `"Dismiss"`) - the visible text and
      accessible name of the close button. It cannot be blank.

  Events:

    * `:on_action` (no value) - the action button was pressed. The HTML
      renderer requires it to be bound when `:action_label` is set
      (`:action_without_on_action`).
    * `:on_dismiss` (no value) - the close button, Escape while focus is
      inside, or the end of `:duration`. Set `:open` to `false`. The HTML
      renderer requires it to be bound (`:dialog_without_on_dismiss`).

  A `Snackbar` needs an `id` and has no children. Unlike the other
  overlays, a closed snackbar still renders an empty live region, so the
  message is announced when it is filled. Show one snackbar at a time. See
  `docs/adr/R-031.md`.

  `LiveViewNative.UI.HTMLRenderer` renders it as:

  ```html
  <div id="saved" class="lvn-snackbar lvn-snackbar--open" role="status" data-lvn-duration="6000" phx-hook="LvnSnackbar"><span class="lvn-snackbar__message">Saved</span><button class="lvn-snackbar__close" type="button" phx-click="hide" phx-value-lvn_widget="saved" phx-value-lvn_event="on_dismiss">Dismiss</button></div>
  ```

  ## Accessibility

    * **Status messages (4.1.3).** `role: :status`, named by `:message`.
      The message is written into a live region that is already in the
      page, so screen readers announce it politely without moving focus.
    * **Keyboard (2.1.1).** It never takes focus. Its buttons are in the
      Tab order, and Escape inside it dismisses it.
    * **Timing (2.2.1).** At least 4 s, paused on hover and focus,
      restarted from the full duration when both leave, and no timer at all
      when there is an action or `duration: :infinity`.
    * **Hotkeys (2.1.4).** Through `:action`.
  """

  use LiveViewNative.UI.WidgetDef, type: "Snackbar"

  alias LiveViewNative.UI.{Navigation, Overlay}

  prop(:message, :string, required: true)
  prop(:open, :boolean, default: false)
  prop(:action_label, :string)
  prop(:action, :string)
  prop(:action_disabled, :boolean, default: false)
  prop(:duration, {:or, [:integer, {:one_of, [:infinity]}]}, default: 6000)
  prop(:close_label, :string, default: "Dismiss")
  event(:on_action)
  event(:on_dismiss)

  accessibility(role: :status, name: {:prop, :message})

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Navigation.__blank_errors__(widget, context,
      message: "the status message that is shown and announced",
      action_label: "the visible text and accessible name of the action button",
      close_label: "the visible text and accessible name of the close button"
    ) ++ Overlay.__snackbar_errors__(widget, context)
  end
end
