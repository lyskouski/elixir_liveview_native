defmodule LiveViewNative.UI.Widgets.DatePicker do
  @moduledoc """
  The `"DatePicker"` widget: a labelled field that picks a calendar date.

  Props:

    * `:label` (`:string`, required) - the visible label, which is also the
      accessible name (WCAG 2.5.3, 3.3.2). It cannot be blank.
    * `:value` (`:string`, default `""`) - the chosen date as an ISO 8601
      `YYYY-MM-DD` string, or `""` for no date. The server owns it: store
      the value of each `:on_change` in your assigns and pass it back here.
    * `:min` (`:string`, optional) - the earliest date, `YYYY-MM-DD`.
    * `:max` (`:string`, optional) - the latest date, `YYYY-MM-DD`. It must
      not be before `:min`, and `:value` must lie between the two.
    * `:disabled` (`:boolean`, default `false`) - when `true` the field
      cannot be focused or changed.
    * `:field` (`:string`, optional) - the changeset key of this field. A
      `LiveViewNative.UI.Widgets.Form` puts that key's errors into
      `:error`. When absent, the widget's `id` is used.
    * `:error` (`:string`, optional) - an error message shown with the
      field. A non-blank error makes the field invalid and is its
      accessible description (WCAG 3.3.1). See `docs/adr/R-028.md`.

  Events:

    * `:on_change` (`:string`) - the user chose or typed a date; the value is
      `YYYY-MM-DD`, or `""` when the user cleared the field. Parse it with
      `Date.from_iso8601/1`. A disabled field emits nothing.

  A `DatePicker` has no children.

  `LiveViewNative.UI.HTMLRenderer` renders it as a native
  `<input type="date">` inside a `<label class="lvn-date-picker">`; the
  browser supplies the calendar:

  ```html
  <label class="lvn-date-picker"><span class="lvn-date-picker__label">Start</span><input id="start" class="lvn-date-picker__input" type="date" min="2026-01-01" max="2027-12-31" value="2026-12-30"></label>
  ```

  A field that binds an event is wrapped in a
  `<form class="lvn-date-picker__form">`; see `docs/adr/R-027.md`. In
  tests, drive it with `LiveViewNative.UI.Test.enter_text/3`.

  ## Accessibility

    * **Role, name, value and state (1.3.1, 3.3.2, 4.1.2).** `role: :textbox`,
      named by `:label`, with the ISO date as its value and a `disabled`
      state. The native date input exposes its parts (day, month, year) and
      its calendar button to screen readers.
    * **Keyboard (2.1.1, 2.4.7).** A native date input: Tab reaches it,
      typed digits fill each part, the arrow keys change the focused part,
      and a 2px focus outline shows on `:focus-visible`.
    * **Hotkeys (2.1.4).** A `DatePicker` has no `:action`: choosing a date
      is not one fixed action. While it has focus, single-character app
      hotkeys are ignored, and `assert_accessible/2` reports hotkeys that
      clash with text editing, such as Ctrl+A.
    * **Contrast (1.4.1, 1.4.3, 1.4.11).** The label and the date reach
      4.5:1, the 2px border 3:1. A disabled field gets a dashed border, so
      the state is not shown by color alone.
  """

  use LiveViewNative.UI.WidgetDef, type: "DatePicker"
  prop(:label, :string, required: true)
  prop(:value, :string, default: "")
  prop(:min, :string)
  prop(:max, :string)
  prop(:disabled, :boolean, default: false)
  prop(:field, :string)
  prop(:error, :string)
  event(:on_change, value: :string)

  accessibility(
    role: :textbox,
    name: {:prop, :label},
    value: {:prop, :value},
    description: {:prop, :error},
    state: [disabled: {:prop, :disabled}, invalid: {:present, :error}]
  )
end
