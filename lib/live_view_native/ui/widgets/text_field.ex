defmodule LiveViewNative.UI.Widgets.TextField do
  @moduledoc """
  The `"TextField"` widget: a single-line text input with a visible label,
  optionally masked for passwords.

  Props:

    * `:label` (`:string`, required) - the visible label, which is also the
      accessible name (WCAG 2.5.3, 3.3.2). It cannot be blank.
    * `:value` (`:string`, default `""`) - the text in the field. The server
      owns it: store the value of each `:on_change` in your assigns and pass
      it back here.
    * `:placeholder` (`:string`, optional) - a hint shown while the field is
      empty. It never replaces `:label`.
    * `:obscure` (`:boolean`, default `false`) - when `true` the rendered
      field masks the text, for passwords. Only the rendered output is
      masked: the server and `LiveViewNative.UI.TestRenderer` still see the
      real text.
    * `:disabled` (`:boolean`, default `false`) - when `true` the field
      cannot be focused, edited or submitted.
    * `:field` (`:string`, optional) - the changeset key of this field. A
      `LiveViewNative.UI.Widgets.Form` puts that key's errors into
      `:error`. When absent, the widget's `id` is used.
    * `:error` (`:string`, optional) - an error message shown with the
      field. A non-blank error makes the field invalid and is its
      accessible description (WCAG 3.3.1). Apps can set it without a
      `Form`. See `docs/adr/R-028.md`.

  Events:

    * `:on_change` (`:string`) - the user edited the text; the value is the
      whole new text. It fires on every edit, with no debounce.
    * `:on_submit` (`:string`) - the user pressed Enter in the field; the
      value is the field's text at that moment.

  A disabled field emits no events. A `TextField` has no children.

  While a field has focus, the browser keeps what the user typed, so a
  server-side change of `:value` is shown only after focus leaves the
  field (a LiveView rule).

  `LiveViewNative.UI.HTMLRenderer` renders it as a native `<input>` inside a
  `<label class="lvn-text-field">`, after a
  `<span class="lvn-text-field__label">` with the label text:

  ```html
  <label class="lvn-text-field"><span class="lvn-text-field__label">Name</span><input id="name" class="lvn-text-field__input" type="text" value="Ann"></label>
  ```

  `:obscure` gives `type="password"`. A field that binds an event is wrapped
  in a `<form class="lvn-text-field__form">` so that Enter submits it; see
  `docs/adr/R-026.md`.

  ## Accessibility

    * **Role, name, value and state (1.3.1, 3.3.2, 4.1.2).** `role: :textbox`,
      named by `:label`, with the text as its value and a `disabled` state
      from `:disabled`. The label is a native `<label>`, so the visible text
      equals the name (2.5.3) and clicking it focuses the field.
    * **Keyboard (2.1.1, 2.4.7).** A native input: Tab reaches it, typing
      edits it, Enter submits it, and a 2px focus outline shows on
      `:focus-visible`. Nothing traps focus.
    * **Hotkeys (2.1.4).** A `TextField` has no `:action`: typing is not an
      action. With a text field in the tree, `assert_accessible/2` reports
      hotkeys that clash with text editing, such as Ctrl+A.
    * **Contrast (1.4.3, 1.4.11).** The entered text and the placeholder
      reach 4.5:1 on the field fill, and the 2px border reaches 3:1. A
      disabled field gets a dashed border, so the state is not shown by
      color alone (1.4.1).
  """

  use LiveViewNative.UI.WidgetDef, type: "TextField"
  prop(:label, :string, required: true)
  prop(:value, :string, default: "")
  prop(:placeholder, :string)
  prop(:obscure, :boolean, default: false)
  prop(:disabled, :boolean, default: false)
  prop(:field, :string)
  prop(:error, :string)
  event(:on_change, value: :string)
  event(:on_submit, value: :string)

  accessibility(
    role: :textbox,
    name: {:prop, :label},
    value: {:prop, :value},
    description: {:prop, :error},
    state: [disabled: {:prop, :disabled}, invalid: {:present, :error}]
  )
end
