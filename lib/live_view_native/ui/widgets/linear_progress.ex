defmodule LiveViewNative.UI.Widgets.LinearProgress do
  @moduledoc """
  The `"LinearProgress"` widget: a horizontal progress bar.

  Props:

    * `:label` (`:string`, required) - what is in progress, for example
      `"Uploading"`. It is the accessible name and is shown above the bar.
      It cannot be blank.
    * `:value` (`:number`, optional) - how far the work is, within
      `:min..:max` (`:out_of_range`). Without it the bar is indeterminate:
      work is going on, but how much is left is unknown.
    * `:min` (`:number`, default `0`) and `:max` (`:number`, default `100`)
      - the range of `:value`. `:min` must be less than `:max`
      (`:invalid_range`).
    * `:value_text` (`:string`, optional) - the value as people read it,
      for example `"40 %"` or `"3 of 8 files"`. Screen readers read it
      instead of the bare number.
    * `:show_label` (`:boolean`, default `true`) - with `false` the label
      is not drawn, but it stays the accessible name.

  Events: none. A `LinearProgress` has no children.

  The library does not announce value changes, because that would flood
  the user (`docs/adr/R-032.md`). Screen readers read the value when the
  user reaches the bar. Announce the start, end or failure of the work
  with a `LiveViewNative.UI.Widgets.Snackbar`.

  `LiveViewNative.UI.HTMLRenderer` renders it as:

  ```html
  <div class="lvn-linear-progress"><span class="lvn-linear-progress__label" aria-hidden="true">Uploading</span><div class="lvn-linear-progress__bar" role="progressbar" aria-label="Uploading" aria-valuemin="0" aria-valuemax="100" aria-valuenow="40" aria-valuetext="40 %"><span class="lvn-linear-progress__track" aria-hidden="true"><span class="lvn-linear-progress__fill" style="--lvn-progress:40"></span></span></div></div>
  ```

  An indeterminate bar has no `aria-valuenow` and no `aria-valuetext`, but
  `aria-busy="true"` and the class `lvn-linear-progress--indeterminate`.

  ## Accessibility

    * **Role, name, value and state (4.1.2).** `role: :progressbar` named
      by `:label`, with `:value` as its value. An indeterminate bar has no
      value and the `busy` state. The drawing is hidden from screen
      readers, and the visible label is hidden too, so it is read once.
    * **Keyboard (2.1.1).** It adds no Tab stop.
    * **Motion (2.2.2).** The stripes of an indeterminate bar drift only
      when the user has not asked for reduced motion; otherwise the striped
      fill stands still.
    * **Contrast (1.4.11).** The fill reaches 3:1 against its track and
      the page, and the track has an outline that reaches 3:1.
  """

  use LiveViewNative.UI.WidgetDef, type: "LinearProgress"

  alias LiveViewNative.UI.{Display, Navigation}

  prop(:label, :string, required: true)
  prop(:value, :number)
  prop(:min, :number, default: 0)
  prop(:max, :number, default: 100)
  prop(:value_text, :string)
  prop(:show_label, :boolean, default: true)

  accessibility(
    role: :progressbar,
    name: {:prop, :label},
    value: {:prop, :value},
    state: [busy: {:absent, :value}]
  )

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Navigation.__blank_errors__(widget, context, label: "the accessible name of the progress") ++
      Display.__progress_errors__(widget, context) ++
      Display.__children_errors__(widget, context)
  end
end
