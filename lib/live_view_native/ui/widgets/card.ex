defmodule LiveViewNative.UI.Widgets.Card do
  @moduledoc """
  The `"Card"` widget: a bordered surface that groups related content, for
  example the settings of one account.

  Props:

    * `:label` (`:string`, optional) - when set, the card is a group named
      by it, and screen readers announce the name when focus enters the
      card. It cannot be blank. Leave it out when the card has a visible
      heading that already says what it holds, or when it only decorates.
    * `:elevation` (`0`, `1`, `2` or `3`, default `1`) - how far the card
      stands out from the page, drawn as a shadow. Every step also keeps
      the border, so the card's edge never depends on the shadow alone.
    * `:padding` (`:none`, `:small`, `:medium` or `:large`, default
      `:medium`) - the space inside the border.

  Events: none. A card is not pressable (`docs/adr/R-032.md`): put a
  `Button` or a pressable `ListTile` inside it.

  A `Card` takes any children.

  `LiveViewNative.UI.HTMLRenderer` renders it as:

  ```html
  <div class="lvn-card lvn-card--elevation-1 lvn-card--padding-medium" role="group" aria-label="Billing">…children…</div>
  ```

  Without `:label` there is no `role` and no `aria-label`.

  ## Accessibility

    * **Role and name (1.3.1, 4.1.2).** With `:label`, `role: :group`
      named by it. Without, the card has no role of its own (`:generic`)
      and its children are exposed as they are.
    * **Keyboard (2.1.1).** It adds no Tab stop.
    * **Contrast (1.4.11).** The border reaches 3:1 against the page in
      both default themes.
  """

  use LiveViewNative.UI.WidgetDef, type: "Card"

  alias LiveViewNative.UI.Navigation

  prop(:label, :string)
  prop(:elevation, {:one_of, [0, 1, 2, 3]}, default: 1)
  prop(:padding, {:one_of, [:none, :small, :medium, :large]}, default: :medium)

  accessibility(
    role: :group,
    name: {:prop, :label},
    role_if: {:present, :label},
    else_role: :generic
  )

  @impl LiveViewNative.UI.WidgetDef
  def structure_errors(widget, context) do
    Navigation.__blank_errors__(widget, context, label: "the accessible name of the group")
  end
end
