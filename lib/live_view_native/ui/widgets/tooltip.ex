defmodule LiveViewNative.UI.Widgets.Tooltip do
  @moduledoc """
  The `"Tooltip"` widget: a short description attached to one control,
  for example to explain an icon-only button.

  Props:

    * `:message` (`:string`, required) - the description. It cannot be
      blank. Use text that adds to the control's own name: a message equal
      to the name is read twice by screen readers.
    * `:open` (`:boolean` or `nil`, default `nil`) - with `nil` (automatic
      mode) the tooltip is shown while its child has hover or keyboard
      focus, or after a long press on touch, with no server round trip.
      With `true` or `false` (server mode) the server alone decides, for
      example for an onboarding hint opened from `handle_info/2`.

  Events:

    * `:on_dismiss` (no value) - only in server mode: Escape while focus or
      the pointer is on the child or the tooltip. Set `:open` to `false`.
      The HTML renderer requires it to be bound in server mode
      (`:dialog_without_on_dismiss`).

  Its only child is one control that takes keyboard focus: a widget with
  role `:button`, `:link`, `:checkbox`, `:radio`, `:switch`, `:slider`,
  `:textbox`, `:combobox` or `:tab` (`:invalid_child`). A `Tooltip` needs
  an `id`. A disabled button cannot take focus, so its tooltip is reached
  by hover only. See `docs/adr/R-031.md`.

  `LiveViewNative.UI.HTMLRenderer` renders it as:

  ```html
  <span id="del-tip" class="lvn-tooltip" data-lvn-mode="auto" phx-hook="LvnTooltip">…child with aria-describedby="del-tip-text"…<span id="del-tip-text" class="lvn-tooltip__bubble" role="tooltip" hidden>Delete the selected file</span></span>
  ```

  ## Accessibility

    * **Role, name and description (1.1.1, 4.1.2).** `role: :tooltip`,
      named by `:message`. The child keeps its own name and gets the
      message as its accessible description.
    * **Content on hover or focus (1.4.13).** The tooltip shows on focus as
      well as on hover, stays while the pointer is over it, and Escape
      hides it without moving focus.
    * **Keyboard (2.1.1).** It adds no Tab stop of its own.
  """

  use LiveViewNative.UI.WidgetDef, type: "Tooltip"

  alias LiveViewNative.UI.{Navigation, Overlay}

  prop(:message, :string, required: true)
  prop(:open, :boolean)
  event(:on_dismiss)

  accessibility(role: :tooltip, name: {:prop, :message})

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Navigation.__blank_errors__(widget, context,
      message: "the description of the control it is attached to"
    ) ++ Overlay.__tooltip_errors__(widget, context)
  end
end
