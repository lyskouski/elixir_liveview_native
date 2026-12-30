defmodule LiveViewNative.UI.Widgets.Badge do
  @moduledoc """
  The `"Badge"` widget: a small count or dot attached to one widget, for
  example an unread count on an `IconButton`.

  Props:

    * `:label` (`:string`, required) - what screen readers hear with the
      child, for example `"3 unread messages"`. It becomes the child's
      accessible description, so the count is read once, with the child.
      It cannot be blank. Keep it in step with `:count`.
    * `:count` (`:integer`, optional) - the number shown. It must be `0` or
      more (`:out_of_range`). Without it the badge is a dot.
    * `:max` (`:integer`, default `99`) - a count above it is shown as
      `"<max>+"`. It must be `1` or more.
    * `:show_zero` (`:boolean`, default `false`) - with `false`, a count of
      `0` shows nothing and adds no description.

  Events: none.

  Its only child is the one widget it marks (`:invalid_child` otherwise).
  The child must be exposed to screen readers and be a control (a button,
  an input, a pressable `ListTile` or `Chip`), an image
  (`Image`, `Icon`, a named `Avatar`), or a `Tooltip` around a control.
  Static text, a static tile or chip and a `Card` are refused, because
  screen readers read no description there and the count would be lost.
  A `Badge` needs an `id`: the label's element is `<id>-label`.

  A change of the count is not announced (`docs/adr/R-032.md`). Announce
  important changes with a `LiveViewNative.UI.Widgets.Snackbar`.

  `LiveViewNative.UI.HTMLRenderer` renders it as:

  ```html
  <span id="mail-badge" class="lvn-badge">…child with aria-describedby="mail-badge-label"…<span class="lvn-badge__count" aria-hidden="true">3</span><span id="mail-badge-label" hidden>3 unread messages</span></span>
  ```

  ## Accessibility

    * **Description (1.3.1, 4.1.2).** The visible count or dot is hidden
      from screen readers; `:label` is the child's description, after the
      child's own description and before a `Tooltip` message. The badge
      itself is `:generic`.
    * **Keyboard (2.1.1).** It adds no Tab stop; the child keeps its own.
    * **Contrast (1.4.3).** The count reaches 4.5:1 on the badge color.
  """

  use LiveViewNative.UI.WidgetDef, type: "Badge"

  alias LiveViewNative.UI.{Display, Navigation}

  prop(:label, :string, required: true)
  prop(:count, :integer)
  prop(:max, :integer, default: 99)
  prop(:show_zero, :boolean, default: false)

  accessibility(role: :generic)

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Navigation.__blank_errors__(widget, context,
      label: "what screen readers hear with the marked widget"
    ) ++ Display.__badge_errors__(widget, context)
  end
end
