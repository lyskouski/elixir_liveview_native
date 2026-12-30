defmodule LiveViewNative.UI.Widgets.CircularProgress do
  @moduledoc """
  The `"CircularProgress"` widget: a round progress indicator.

  It takes the same props as `LiveViewNative.UI.Widgets.LinearProgress`
  (`:label`, `:value`, `:min`, `:max`, `:value_text`, `:show_label`), with
  the same rules, plus:

    * `:size` (`:small`, `:medium` or `:large`, default `:medium`).

  Events: none. A `CircularProgress` has no children.

  Value changes are not announced; see `LinearProgress`. See
  `docs/adr/R-032.md`.

  `LiveViewNative.UI.HTMLRenderer` renders it as:

  ```html
  <div class="lvn-circular-progress lvn-circular-progress--medium"><div class="lvn-circular-progress__bar" role="progressbar" aria-label="Saving" aria-valuemin="0" aria-valuemax="100" aria-valuenow="40" style="--lvn-progress:40"><svg class="lvn-circular-progress__ring" viewBox="0 0 24 24" focusable="false" aria-hidden="true">…</svg></div><span class="lvn-circular-progress__label" aria-hidden="true">Saving</span></div>
  ```

  ## Accessibility

    * **Role, name, value and state (4.1.2).** As `LinearProgress`. The
      ring is an `aria-hidden` SVG.
    * **Keyboard (2.1.1).** It adds no Tab stop.
    * **Motion (2.2.2).** An indeterminate ring pulses only when the user
      has not asked for reduced motion; otherwise a static three-quarter
      ring is shown.
    * **Contrast (1.4.11).** The ring reaches 3:1 against its track and
      the page.
  """

  use LiveViewNative.UI.WidgetDef, type: "CircularProgress"

  alias LiveViewNative.UI.{Display, Navigation}

  prop(:label, :string, required: true)
  prop(:value, :number)
  prop(:min, :number, default: 0)
  prop(:max, :number, default: 100)
  prop(:value_text, :string)
  prop(:show_label, :boolean, default: true)
  prop(:size, {:one_of, [:small, :medium, :large]}, default: :medium)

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
