defmodule LiveViewNative.UI.Widgets.GestureDetector do
  @moduledoc """
  The `"GestureDetector"` widget: makes its one child react to tap, double
  tap, long press and swipes, with a visible button for every gesture
  other than tap.

  Props:

    * `:label` (`:string`, required) - the accessible name of the surface
      the gestures act on. It cannot be blank. Write the whole name, for
      example `"Message from Ada"`.
    * `:disabled` (`:boolean`, default `false`) - when `true` no gesture is
      recognized and every gesture button is disabled.
    * `:action` (`:string`, optional) - the id of a
      `LiveViewNative.UI.Action` in the app's keymap; its effective hotkey
      sends `:on_tap`. It needs a bound `:on_tap` (`:action_without_event`).
    * For each gesture `g` in `double_tap`, `long_press`, `swipe_left`,
      `swipe_right`, `swipe_up` and `swipe_down`:
      * `:<g>_label` (`:string`) - the name of the gesture's button. Write
        what it does, for example `"Archive message"`, not `"Swipe left"`.
        It is required when `:on_<g>` is bound (`:missing_required_prop`)
        and cannot be blank.
      * `:<g>_action` (`:string`) - the keymap action of the gesture's
        button. It needs a bound `:on_<g>` (`:action_without_event`).
      * `:<g>_disabled` (`:boolean`, default `false`) - when `true` only
        this gesture is off. Only a bound gesture may be disabled
        (`:state_without_event`). `LiveViewNative.UI.App` sets it when the
        keymap disables `:<g>_action`.

  Events, none with a value:

    * `:on_tap` - a short press of the surface, or Enter or Space on it.
      Binding it makes the surface a button.
    * `:on_double_tap`, `:on_long_press`, `:on_swipe_left`,
      `:on_swipe_right`, `:on_swipe_up` and `:on_swipe_down` - the gesture
      on the surface, or a press of its button. Each bound one adds a
      separate native button with its own name, hotkey and disabled state
      (the `part:` option of `LiveViewNative.UI.WidgetDef`), so every
      gesture works with one click, the keyboard and a screen reader.

  A detector that binds an event needs an `id`. It has exactly one widget
  child, the visible surface, and neither the child nor anything below it
  may be a control (`:invalid_child`). See `docs/adr/R-034.md`.

  `LiveViewNative.UI.HTMLRenderer` renders it as:

  ```html
  <div id="row" class="lvn-gesture-detector" phx-hook="LvnGesture" data-lvn-gestures="on_tap on_swipe_left" data-lvn-on-tap="open" data-lvn-on-swipe-left="archive"><div class="lvn-gesture-detector__surface lvn-gesture-detector__surface--pan-y" role="button" tabindex="0" aria-label="Message from Ada" phx-click="open" phx-value-lvn_widget="row" phx-value-lvn_event="on_tap">…child…</div><div class="lvn-gesture-detector__actions"><button class="lvn-gesture-detector__action" type="button" data-lvn-gesture="on_swipe_left" aria-label="Archive message" phx-click="archive" phx-value-lvn_widget="row" phx-value-lvn_event="on_swipe_left">Archive message</button></div></div>
  ```

  The `LvnGesture` hook recognizes the gestures on the surface with Pointer
  Events, so mouse, pen and touch share one path.

  ## Accessibility

    * **Role, name and state (1.3.1, 4.1.2).** With `:on_tap` the surface
      is a `:button` named by `:label` with the `disabled` state; without
      it, a `:group` with the same name. Each gesture button is a `:button`
      named by its `:<g>_label` with its own `disabled` state.
    * **Keyboard (2.1.1, 2.1.2, 2.4.3, 2.4.7).** The tap surface is a Tab
      stop and sends `:on_tap` on Enter and Space. The gesture buttons
      follow it in Tab order. Nothing traps focus. Every Tab stop shows the
      shared focus outline. A disabled detector has no Tab stops.
    * **Pointer (2.5.1, 2.5.2).** Every path-based or timed gesture has a
      visible button that sends the same event with one click. Nothing is
      sent on pointer down.
    * **Hotkeys (2.1.4).** Through `:action` and each `:<g>_action`.
    * **Visual (1.4.1, 1.4.3, 1.4.11).** The button text reaches 4.5:1 and
      its outline 3:1. A disabled button also has a dashed outline.
  """

  use LiveViewNative.UI.WidgetDef, type: "GestureDetector"

  alias LiveViewNative.UI.{Display, Navigation}

  prop(:label, :string, required: true)
  prop(:disabled, :boolean, default: false)
  prop(:action, :string)
  prop(:double_tap_label, :string)
  prop(:double_tap_action, :string)
  prop(:double_tap_disabled, :boolean, default: false)
  prop(:long_press_label, :string)
  prop(:long_press_action, :string)
  prop(:long_press_disabled, :boolean, default: false)
  prop(:swipe_left_label, :string)
  prop(:swipe_left_action, :string)
  prop(:swipe_left_disabled, :boolean, default: false)
  prop(:swipe_right_label, :string)
  prop(:swipe_right_action, :string)
  prop(:swipe_right_disabled, :boolean, default: false)
  prop(:swipe_up_label, :string)
  prop(:swipe_up_action, :string)
  prop(:swipe_up_disabled, :boolean, default: false)
  prop(:swipe_down_label, :string)
  prop(:swipe_down_action, :string)
  prop(:swipe_down_disabled, :boolean, default: false)

  event(:on_tap)

  event(:on_double_tap,
    part: [
      role: :button,
      name: {:prop, :double_tap_label},
      action: :double_tap_action,
      disabled: {:prop, :double_tap_disabled}
    ]
  )

  event(:on_long_press,
    part: [
      role: :button,
      name: {:prop, :long_press_label},
      action: :long_press_action,
      disabled: {:prop, :long_press_disabled}
    ]
  )

  event(:on_swipe_left,
    part: [
      role: :button,
      name: {:prop, :swipe_left_label},
      action: :swipe_left_action,
      disabled: {:prop, :swipe_left_disabled}
    ]
  )

  event(:on_swipe_right,
    part: [
      role: :button,
      name: {:prop, :swipe_right_label},
      action: :swipe_right_action,
      disabled: {:prop, :swipe_right_disabled}
    ]
  )

  event(:on_swipe_up,
    part: [
      role: :button,
      name: {:prop, :swipe_up_label},
      action: :swipe_up_action,
      disabled: {:prop, :swipe_up_disabled}
    ]
  )

  event(:on_swipe_down,
    part: [
      role: :button,
      name: {:prop, :swipe_down_label},
      action: :swipe_down_action,
      disabled: {:prop, :swipe_down_disabled}
    ]
  )

  accessibility(
    role: :button,
    name: {:prop, :label},
    state: [disabled: {:prop, :disabled}],
    role_if: {:bound, :on_tap},
    else_role: :group
  )

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Navigation.__blank_errors__(widget, context,
      label: "the accessible name of the gesture surface",
      double_tap_label: "the accessible name of the double tap button",
      long_press_label: "the accessible name of the long press button",
      swipe_left_label: "the accessible name of the swipe left button",
      swipe_right_label: "the accessible name of the swipe right button",
      swipe_up_label: "the accessible name of the swipe up button",
      swipe_down_label: "the accessible name of the swipe down button"
    ) ++ Display.__gesture_detector_errors__(widget, context)
  end
end
