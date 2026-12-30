defmodule LiveViewNative.UI.Widgets.Form do
  @moduledoc """
  The `"Form"` widget: a named group of input widgets with one submit
  button, which shows the field errors of a changeset and blocks the submit
  while the data is invalid.

  Props:

    * `:label` (`:string`, required) - the accessible name of the form. It
      cannot be blank.
    * `:submit_label` (`:string`, required) - the visible text of the submit
      button the form renders after its children. It is also the button's
      accessible name. It cannot be blank.
    * `:changeset` (`:map`, default `%{}`) - the validation state, see
      "The changeset" below. A `:map` prop cannot be set from a `~LVN`
      template attribute, so build the form with
      `LiveViewNative.UI.Widget.new/3`.
    * `:action` (`:string`, optional) - the id of a
      `LiveViewNative.UI.Action` in the app's keymap, as text. The action's
      effective hotkey submits the form exactly as the submit button does,
      so `:on_submit` must be bound. See `docs/adr/R-061.md`.

  Events:

    * `:on_submit` (no value) - the user submitted a valid form, with the
      submit button, Enter in a single-line field, or the hotkey. It is
      delivered once per submit. While the form is invalid it is never
      delivered, also when forged.

  A `Form` must have an `id`, and its children are any widgets. A `Form`
  inside a `Form` is a render error.

  ## The changeset

  `:changeset` is any map or struct, `%Ecto.Changeset{}` included. Only
  three keys are read (no Ecto dependency):

    * `:valid?` - a boolean. When absent or `nil`, the form is valid when
      `:errors` is empty.
    * `:errors` - a list of `{field, {message, opts}}` (the Ecto shape) or
      `{field, message}`. `%{key}` in a message is replaced with
      `opts[key]`.
    * `:action` - any term. Errors are shown when it is not `nil`, or after
      a blocked submit of this form.

  Any other shape is a render error, `:invalid_changeset`. The messages of
  a field are copied into the `:error` prop of each input inside the form
  whose `:field` (else `:group` for a `Radio`, else `id`) equals the
  field, by `LiveViewNative.UI.FormErrors.resolve/1`. A changeset error
  replaces an `:error` the app set. Errors whose field matches no input
  appear in the summary only.

  ## Blocked submit

  While invalid, a submit does not reach the app's `:on_submit` handler.
  `LiveViewNative.UI.App` rejects it on the server and remembers the
  attempt, so the errors are shown from then on, until a submit of the form
  is delivered. Focus moves to the first invalid field.

  `LiveViewNative.UI.HTMLRenderer` renders a native `<form>` holding the
  children, then an error summary while errors are shown, then a native
  submit button:

  ```html
  <form id="signup" class="lvn-form" aria-label="Sign up" phx-submit="...">...<button class="lvn-button lvn-button--filled lvn-form__submit" type="submit">Sign up</button></form>
  ```

  See `docs/adr/R-028.md`.

  ## Accessibility

    * **Role and name (1.3.1, 4.1.2).** `role: :form`, named by `:label`.
      The rendered `<form>` has `aria-label`, so it is a form landmark.
    * **Errors (3.3.1, 3.3.2, 3.3.3, 4.1.3).** An invalid field has
      `aria-invalid="true"` and is described by its message, which follows
      the control as visible text. Its label stays its name. A summary with
      `role="alert"` lists each message with its field's label and links to
      the field, so its appearance is announced without moving focus.
    * **Keyboard and focus (2.1.1, 2.1.2, 2.4.3, 2.4.7).** Every control is
      native. Enter in a single-line field submits the form. The submit
      button stays focusable while the form is invalid, with
      `aria-disabled="true"` instead of `disabled`, so keyboard and screen
      reader users can reach it. After a blocked submit, focus moves to the
      first invalid field. Nothing traps focus.
    * **Hotkeys (2.1.4).** Through `:action` and the app's keymap, where a
      user can turn the hotkey off or remap it. The submit button shows the
      hotkey in `aria-keyshortcuts` and a visible hint.
    * **Contrast and color (1.4.1, 1.4.3, 1.4.11).** Error text uses
      `--lvn-color-error`, at least 4.5:1 on the background and surface.
      An invalid text-like field gets a thicker double border, so the state
      is not shown by color alone.
  """

  use LiveViewNative.UI.WidgetDef, type: "Form"
  prop(:label, :string, required: true)
  prop(:submit_label, :string, required: true)
  prop(:changeset, :map, default: %{})
  prop(:action, :string)
  event(:on_submit)

  accessibility(role: :form, name: {:prop, :label})
end
