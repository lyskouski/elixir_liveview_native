defmodule LiveViewNative.UI.Widgets.Slider do
  @moduledoc """
  The `"Slider"` widget: a labelled control that picks a number in a range.

  Props:

    * `:label` (`:string`, required) - the visible label, which is also the
      accessible name (WCAG 2.5.3, 3.3.2). It cannot be blank.
    * `:value` (`:number`, default `0`) - the chosen number. The server owns
      it: store the value of each `:on_change` in your assigns and pass it
      back here. It must lie within `:min..:max`.
    * `:min` (`:number`, default `0`) - the smallest value. It must be less
      than `:max`.
    * `:max` (`:number`, default `100`) - the largest value.
    * `:step` (`:number`, default `1`) - the distance between two values the
      user can choose. It must be greater than zero. A `:value` that is not
      `min + n * step` is not an error, but the browser snaps the thumb to
      the nearest step.
    * `:value_text` (`:string`, optional) - the value as people read it, for
      example `"40 %"`. It is shown next to the slider and read by screen
      readers instead of the bare number.
    * `:disabled` (`:boolean`, default `false`) - when `true` the slider
      cannot be focused or moved.
    * `:field` (`:string`, optional) - the changeset key of this field. A
      `LiveViewNative.UI.Widgets.Form` puts that key's errors into
      `:error`. When absent, the widget's `id` is used.
    * `:error` (`:string`, optional) - an error message shown with the
      field. A non-blank error makes the field invalid and is its
      accessible description (WCAG 3.3.1). See `docs/adr/R-028.md`.

  Events:

    * `:on_change` (`:number`) - the user moved the slider; the value is the
      new number. A whole number arrives as an integer even with a
      fractional `:step` (`"3"` gives `3`, `"2.5"` gives `2.5`). It fires on
      every `input` event while dragging, with no debounce. A disabled
      slider emits nothing.

  A `Slider` has no children.

  `LiveViewNative.UI.HTMLRenderer` renders it as a native
  `<input type="range">` inside a `<label class="lvn-slider">`, followed by
  the visible value:

  ```html
  <label class="lvn-slider"><span class="lvn-slider__label">Volume</span><input id="vol" class="lvn-slider__input" type="range" min="0" max="100" step="1" value="40" aria-valuetext="40 %"><span class="lvn-slider__value" aria-hidden="true">40 %</span></label>
  ```

  A slider that binds an event is wrapped in a
  `<form class="lvn-slider__form">`; see `docs/adr/R-027.md`.

  ## Accessibility

    * **Role, name, value and state (1.3.1, 3.3.2, 4.1.2).** `role: :slider`,
      named by `:label`, with the number as its value and a `disabled`
      state. The native range input exposes the value, minimum and maximum;
      `:value_text` becomes `aria-valuetext`. The visible value repeats it
      for sighted users and is `aria-hidden`, so it is read once.
    * **Keyboard (2.1.1, 2.4.7).** A native range input: Tab reaches it, the
      arrow keys move it by `:step`, Home and End go to `:min` and `:max`,
      Page Up and Page Down move it further, and a 2px focus outline shows
      on `:focus-visible`. Nothing traps focus.
    * **Hotkeys (2.1.4).** A `Slider` has no `:action`: setting a value is
      not one fixed action. While it has focus, the arrow, Home, End and
      Page keys stay with it and never trigger app hotkeys.
    * **Contrast (1.4.1, 1.4.3, 1.4.11).** The label and the visible value
      reach 4.5:1, the accent of the thumb and the filled track 3:1. A
      disabled slider gets a dashed outline, so the state is not shown by
      color alone.
  """

  use LiveViewNative.UI.WidgetDef, type: "Slider"
  prop(:label, :string, required: true)
  prop(:value, :number, default: 0)
  prop(:min, :number, default: 0)
  prop(:max, :number, default: 100)
  prop(:step, :number, default: 1)
  prop(:value_text, :string)
  prop(:disabled, :boolean, default: false)
  prop(:field, :string)
  prop(:error, :string)
  event(:on_change, value: :number)

  accessibility(
    role: :slider,
    name: {:prop, :label},
    value: {:prop, :value},
    description: {:prop, :error},
    state: [disabled: {:prop, :disabled}, invalid: {:present, :error}]
  )
end
