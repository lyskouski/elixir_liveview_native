defmodule LiveViewNative.UI.WidgetDef do
  @moduledoc """
  Declares which props a widget kind accepts, and validates them.

  `LiveViewNative.UI.Widget` is one generic tree node whose `validate/1`
  checks only structure (see `docs/adr/R-002.md`). A module that uses
  `LiveViewNative.UI.WidgetDef` says, for one widget `type`, which props it
  accepts, their types and defaults, and which are required (see
  `docs/adr/R-003.md`).

      defmodule MyApp.Widgets.Button do
        use LiveViewNative.UI.WidgetDef, type: "Button"

        prop :label, :string, required: true
        prop :disabled, :boolean, default: false
        prop :variant, {:one_of, [:filled, :outlined, :text]}, default: :filled
        prop :width, :number

        accessibility role: :button,
                      name: {:prop, :label},
                      state: [disabled: {:prop, :disabled}]
      end

  ## Declaring

  `use LiveViewNative.UI.WidgetDef, type: type` takes the option `:type`, a
  non-empty string. It is the `Widget.type` this definition validates and
  matches the tag name returned by `LiveViewNative.Template.Parser`. The
  optional `composite: true` (default `false`) declares a widget built
  from other widgets; see "Composite widgets" below.

  `prop name, type, opts \\\\ []` declares one prop. `name` is an atom other
  than the reserved `:id`, `:events` and `:children`. Options:

    * `:required` - a boolean, default `false`.
    * `:default` - any term that matches `type`. Cannot be combined with
      `required: true`.
    * `:doc` - a string describing the prop.

  `event name, opts \\\\ []` declares one event the widget can emit, for
  example `event :on_press` or `event :on_change, value: :string`. `name` is
  an atom that matches `~r/^on_[a-z0-9_]+$/` and is not also a prop name.
  The option `:value` is the type of the payload value delivered in
  `%LiveViewNative.UI.Event{value: ...}`. It defaults to `nil`, meaning the
  event carries no value. Allowed value types are `:string`, `:integer`,
  `:float`, `:number`, `:boolean` and `{:one_of, values}`, the types a
  string sent by a client can be converted to (see
  `LiveViewNative.UI.Template`). A widget binds a declared event by putting
  a handler name in `Widget.events`, for example `events: [on_press: "inc"]`.

  The option `:part` (`docs/adr/R-032.md`, D2.5) says that the event is
  sent by a separate native button inside the widget, with its own name,
  hotkey and disabled state, for example the remove button of a `Chip`:

      event :on_delete,
        part: [
          role: :button,
          name: {:prop, :delete_label},
          action: :delete_action,
          disabled: {:prop, :delete_disabled}
        ]

  `:role` must be `:button`. `:name` is required and names a `:string`
  prop. `:action` is optional and names a `:string` prop that holds a
  keymap action id. `:disabled` is optional and names a `:boolean` prop.
  The button exists only while the event is bound. The event spec in
  `__widget_def__/0` has a `:part` key only when it is declared.

  ## Types

  | Type | Accepts |
  |---|---|
  | `:any` | any term |
  | `:string` | any binary, including `""` |
  | `:integer` | an integer |
  | `:float` | a float (integers are rejected) |
  | `:number` | an integer or a float |
  | `:boolean` | `true` or `false` |
  | `:atom` | any atom, including `true`, `false` and `nil` |
  | `:map` | any map, structs included |
  | `:list` | a proper list |
  | `{:list, type}` | a proper list whose every element matches `type` |
  | `{:one_of, values}` | a value `===` to one item of the non-empty list `values` |
  | `{:or, types}` | a value that matches any item of `types`, a list of at least two other types (neither `:any` nor `{:or, _}`) |

  Values are never converted: the string `"3"` is not an `:integer`.

  A mistake in a declaration (missing or empty `:type`, a reserved or
  duplicate prop name, an unknown type or option, `required: true` together
  with `:default`, or a default that does not match the type) raises
  `ArgumentError` while the module compiles. The message names the module
  and the prop.

  A mistake in an event declaration (a name that is not an atom or does not
  match `~r/^on_[a-z0-9_]+$/`, a duplicate event, an event with the same
  name as a prop, an unknown option or a value type that is not allowed)
  raises `ArgumentError` with a message that names the module and the event.

  ## Generated functions

  The module that calls `use` gets:

    * `__widget_def__/0` - returns `t:definition/0`: the type, the
      `t:prop_spec/0` maps in declaration order, and the
      `t:accessibility/0` map under the `:accessibility` key (see
      "Accessibility" below), and the declared events under the `:events`
      key, a map from event name to `t:event_spec/0`. Both maps are open: later roadmap items may add
      keys to them, so do not match on the full key set.
    * `validate_props(props)` - checks a map of props with atom keys. Returns
      `{:ok, props_with_defaults}` or `{:error, errors}`. Never raises.
    * `validate(widget)` - checks one `%Widget{}` node (not its children):
      its `type` must equal the declared type, its props go through
      `validate_props/1`, and every key of its `events` must be a declared
      event. Returns `{:ok, widget_with_defaults}` or
      `{:error, errors}`. Never raises.

  Use `validate_tree/2` to check a whole tree, both its structure and the
  props of every node.

  ## Rules

  A prop whose value is `nil` counts as absent: its default is used if it has
  one, a required prop is reported as missing, and an optional prop without a
  default is left out of the result. Defaults are filled in only by
  validation, never by `LiveViewNative.UI.Widget.new/3`.

  ## Errors

  Errors have the shape of `t:LiveViewNative.UI.Widget.error/0` plus a
  `:prop` key: `%{path: path, field: field, reason: reason, prop: prop,
  message: message}`. `:unknown_event` errors also carry an `:event` key
  with the event name, and have `prop: nil`. The `message` is for people and says what to do next;
  code should match on `path`, `field`, `reason` and `prop`.

  | reason | when | `field` |
  |---|---|---|
  | `:unknown_prop` | a key in props is not declared | `:props` |
  | `:invalid_prop_value` | a value does not match the declared type | `:props` |
  | `:missing_required_prop` | a required prop is absent or `nil` | `:props` |
  | `:invalid_props` | props is not a map, or is a struct | `:props` |
  | `:type_mismatch` | `validate/1` gets a node of another type | `:type` |
  | `:not_a_widget` | `validate/1` gets a value that is not a `%Widget{}` | `:type` |
  | `:unknown_widget_type` | `validate_tree/2` finds a type no definition covers | `:type` |
  | `:unknown_event` | a key in `events` is not a declared event | `:events` |

  Errors for one node come in this order: unknown props in sorted key order,
  then invalid values in declaration order, then missing required props in
  declaration order, then unknown events in sorted key order.

  ## Structure rules

  A definition module may also implement the optional callback
  `c:structure_errors/2` for rules that one node's props cannot express:
  where the node may sit, which children it takes, and which other nodes
  it names by id. `validate_tree/2` runs it as a second pass, only when
  every node passed the prop and event checks, so the node it gets has its
  defaults filled. The errors have the shape below and may carry a
  `:first_path` (the earlier node of a duplicate). The app structure
  widgets of `docs/adr/R-030.md` use it; definitions without it are not
  affected.

  ## Composite widgets

  An app builds its own widget from existing ones with `composite: true`
  and a `build/1` function (`docs/adr/R-036.md`, how-to in
  `docs/implementation-flow/R-036.md`). Its props and events are declared
  and validated like any other widget's, and `~LVN` templates accept its
  tag when its module is in the app's `:widgets`. This `SettingRow` is a
  setting with a title, an optional description and an on/off switch:

      defmodule MyApp.Widgets.SettingRow do
        use LiveViewNative.UI.WidgetDef, type: "SettingRow", composite: true

        alias LiveViewNative.UI.Widget

        prop(:title, :string, required: true)
        prop(:description, :string)
        prop(:checked, :boolean, default: false)
        prop(:disabled, :boolean, default: false)
        prop(:action, :string)
        event(:on_change, value: :boolean)

        @impl true
        def build(%Widget{id: id, props: props, events: events}) do
          switch =
            Widget.new("Switch",
              id: "\#{id}-switch",
              label: props.title,
              checked: props.checked,
              disabled: props.disabled,
              action: props[:action],
              events: Map.take(events, [:on_change])
            )

          Widget.new("Column", [], [switch | description(id, props[:description])])
        end

        defp description(id, text) when is_binary(text) do
          if String.trim(text) == "",
            do: [],
            else: [Widget.new("Text", [id: "\#{id}-description", style: :caption], [text])]
        end

        defp description(_id, _none), do: []
      end

  An app writes `<SettingRow id="wifi" title="Wi-Fi" on_change="wifi" />`.
  No renderer ever receives a `SettingRow`: `LiveViewNative.UI.Composite`
  replaces it with the `Column`, `Switch` and `Text` that `build/1`
  returns before rendering, on every platform. The rules:

    * `build/1` gets the composite node after validation: its props with
      defaults filled, its `id`, its `events` and its `children`. It
      returns one `%LiveViewNative.UI.Widget{}`. It gets no platform,
      environment or theme, so it builds the same tree everywhere; use an
      `Adaptive` widget inside the tree for screen sizes.
    * **Ids.** Every widget `build/1` creates must have no id, the
      composite's `id`, or an id that starts with `"<composite id>-"`, so
      the same composite can appear twice on one screen. A composite whose
      widgets have ids or events needs an `id` itself. Widgets passed in
      through `children` and returned unchanged keep their own ids.
    * **Events.** The app binds a declared event on the composite
      (`on_change="wifi"`), and `build/1` forwards it to an inner widget
      (`events: Map.take(events, [:on_change])`). `handle_event/3` then
      gets the handler name with the inner widget's
      `%LiveViewNative.UI.Event{}`, for example
      `widget_id: "wifi-switch"`, `widget_type: "Switch"`. An event that
      `build/1` does not forward is never sent.
    * **Accessibility.** A composite has no semantics of its own and must
      not call `accessibility/1`: screen readers get exactly the role,
      name, value, state, keyboard use and hotkeys of the widgets it
      builds. Give those widgets meaningful names; for a group name, build
      a `Card` with `label`. A blank name inside a composite is reported at
      the composite.
    * `__widget_def__/0` has `composite: true` and `accessibility: nil`.
      Every other definition has `composite: false`.

  Raises `ArgumentError` while the module compiles, naming the module,
  when `composite: true` is given without a `build/1` definition, together
  with `accessibility/1`, or together with an event that declares
  `part:`, and when `:composite` is not `true` or `false`.

  ## Accessibility

  Every widget module that is not a composite must call `accessibility/1`
  exactly once, before or after its `prop` lines. It tells every renderer
  (Web, desktop and mobile) what a screen reader must announce for this
  widget kind: its role, its
  name, its value and its state (WCAG 2.1 success criteria 1.1.1, 1.3.1 and
  4.1.2). A widget module without it does not compile.

  An exposed widget declares a role and where the rest comes from:

      defmodule MyApp.Widgets.Checkbox do
        use LiveViewNative.UI.WidgetDef, type: "Checkbox"

        prop :label, :string, required: true
        prop :checked, {:one_of, [true, false, :mixed]}, default: false
        prop :disabled, :boolean, default: false

        accessibility role: :checkbox,
                      name: {:prop, :label},
                      state: [checked: {:prop, :checked}, disabled: {:prop, :disabled}]
      end

  A decorative widget is hidden from assistive technology together with all
  its children:

      defmodule MyApp.Widgets.Ornament do
        use LiveViewNative.UI.WidgetDef, type: "Ornament"
        accessibility :decorative
      end

  **Layout containers such as `Column` and `Row` must use `role: :generic`,
  not `:decorative`.** `:generic` means the node itself has no meaning, but
  its children stay exposed. `:decorative` hides the whole subtree, so a
  decorative container would hide its content from screen readers.

  ### Options

    * `:role` (required) - one of `:button`, `:link`, `:checkbox`, `:radio`,
      `:switch`, `:slider`, `:textbox`, `:combobox`, `:option`, `:tab`,
      `:tablist`, `:tabpanel`, `:menu`, `:menuitem`, `:list`, `:listitem`,
      `:image`, `:heading`, `:text`, `:progressbar`, `:status`, `:alert`,
      `:dialog`, `:form`, `:toolbar`, `:navigation`, `:group`, `:generic`,
      `:banner`, `:main`, `:tooltip`, `:separator`. The names follow
      WAI-ARIA 1.2; `:image` stands for ARIA `img`, and `:text` for static
      text. `:banner` and `:main` are the page landmarks of an app shell
      (`docs/adr/R-030.md`). `:tooltip` is a short description of one
      control, shown on hover or focus (`docs/adr/R-031.md`). `:separator`
      is a line between sections (`docs/adr/R-032.md`).
    * `:name` - where the accessible name comes from.
    * `:value` - where the current value comes from.
    * `:state` - a keyword list from a state key to its source. State keys
      are `:disabled`, `:checked`, `:selected`, `:expanded`, `:pressed`,
      `:busy`, `:invalid`, `:required`, `:readonly` and `:current`, each at
      most once. `:current` marks the item for the screen being shown, for
      example in a navigation bar; the HTML renderer writes it as
      `aria-current="page"` (`docs/adr/R-030.md`).
    * `:hidden` - `{:prop, name}` naming a `:boolean` prop, or a non-empty
      list of sources, each `{:prop, name}` naming a `:boolean` prop or
      `{:equals, name, value}` naming a declared prop and a value of its
      type. When a source holds on a node, the node and its subtree are
      hidden, as if the kind were decorative (see "Per-instance hidden"
      below).
    * `:description` - `{:prop, name}` naming a `:string` prop. Its value is
      the accessible description, read after the name and role, for example
      a field's validation error (WCAG 3.3.1). A blank value means no
      description. The key is in the accessibility map only when declared.
    * `:role_if` and `:else_role` - always given together. `:role_if` is
      `{:bound, event}` (the instance binds that declared event) or
      `{:present, name}` (a declared `:string` prop is not blank after
      `String.trim/1`). `:else_role` is `:text`, `:generic` or `:group`
      (`docs/adr/R-034.md`, D2). When the
      condition is false, the instance has `:else_role`, the same name and
      description sources, and no state. See "Conditional role" below.
    * `:orientation` - `{:prop, name}` naming a
      `{:one_of, [:horizontal, :vertical]}` prop. Allowed only for
      `role: :separator`. The key is in the accessibility map only when
      declared.

  ### Sources

  | Option | Allowed source | Prop type |
  |---|---|---|
  | `:name` | `{:prop, name}`, `:children` or `:text_content` | `:string` |
  | `:value` | `{:prop, name}` | `:string`, `:integer`, `:float` or `:number` |
  | `state: [key: ...]` | `{:prop, name}` | `:boolean` |
  | `state: [key: ...]`, any key but `:checked` | `{:present, name}`, true when the value is a string that is not blank after `String.trim/1` | `:string` |
  | `state: [key: ...]`, any key but `:checked` | `{:absent, name}`, true when the value is `nil` and the prop has no default (`docs/adr/R-032.md`) | any |
  | `state: [checked: ...]` | `{:prop, name}` | `:boolean`, or for `role: :checkbox` only `{:one_of, values}` where `values` holds exactly `true`, `false` and `:mixed` |
  | `:hidden` | `{:prop, name}` | `:boolean` |
  | `:hidden`, in the list form | `{:prop, name}`, or `{:equals, name, value}`, true when the value (or its default) `==` `value` (`docs/adr/R-033.md`) | `:boolean` for `{:prop, _}`; any type that `value` fits for `{:equals, _, _}` |
  | `:description` | `{:prop, name}` | `:string` |

  `{:prop, name}`, `{:present, name}` and `{:absent, name}` must name a
  prop declared in the same module.
  `:children` means the text of the widget's text children, as for `Text`.
  `:text_content` means all text in the widget's subtree, in tree order,
  joined with no separator, as HTML reads a paragraph (used by `RichText`).
  A fixed string such as `name: "Close"` is not allowed, because it could
  not be translated.

  ### Per-instance hidden

  The role of a widget kind is fixed, but whether one instance carries
  information is the author's choice. An image may be content in one place
  and decoration in another (WCAG 1.1.1). `hidden: {:prop, name}` names a
  `:boolean` prop that marks one instance as decorative:

      defmodule MyApp.Widgets.Image do
        use LiveViewNative.UI.WidgetDef, type: "Image"

        prop :alt, :string
        prop :decorative, :boolean, default: false

        accessibility role: :image,
                      name: {:prop, :alt},
                      hidden: {:prop, :decorative}
      end

  When the prop is `true` (given, or as its default when absent or `nil`),
  the node and all its children are hidden from assistive technology, it
  cannot take focus, and `LiveViewNative.UI.Test.assert_accessible/1` does
  not ask for its name. `hidden?/2` decides this for one node. The
  `:hidden` key is in the accessibility map only when it is declared. It
  cannot be combined with `:decorative`.

  `:hidden` may also be a non-empty list of sources; the instance is
  hidden when **any** of them holds. Besides `{:prop, name}`, a list may
  hold `{:equals, name, value}`, which holds when the prop's value (or its
  default) `==` `value`, so `0.0` matches `0`. An `AnimatedOpacity` is
  hidden when it is decorative or fully transparent (`docs/adr/R-033.md`):

      accessibility role: :generic,
                    hidden: [{:prop, :decorative}, {:equals, :opacity, 0}]

  ### Conditional role

  Some kinds are a control only in some instances: a `ListTile` is a
  button only when it binds `on_press`, and a `Card` is a named group only
  when it has a `label` (`docs/adr/R-032.md`, D2.2). `role_if:` and
  `else_role:` put that rule in the declaration, so every renderer reads
  the same rule:

      accessibility role: :button,
                    name: {:prop, :title},
                    state: [disabled: {:prop, :disabled}],
                    role_if: {:bound, :on_press},
                    else_role: :text

  `role/2` returns the role of one instance. Every reader of the role must
  call it instead of reading `definition.accessibility.role`. The per-role
  compile rules apply to `:role`. `:else_role` may only be a role that
  needs no name, value or `checked` state.

  ### Rules per role

  | Rule | Roles |
  |---|---|
  | `:name` is required | `:button`, `:link`, `:checkbox`, `:radio`, `:switch`, `:slider`, `:textbox`, `:combobox`, `:option`, `:tab`, `:menuitem`, `:image`, `:heading`, `:dialog`, `:form`, `:tabpanel`, `:progressbar` |
  | `:value` is required | `:slider`, `:textbox`, `:combobox` |
  | `:value` is allowed | `:progressbar` (no value means indeterminate) and the three roles above |
  | `state: [checked: ...]` is required | `:checkbox`, `:radio`, `:switch` |

  Any other role may set `:name` and `:state`, but not `:value`.

  ### Compile errors

  The module raises `ArgumentError` while it compiles, with a message that
  names the module and says what to write instead, when:

    * `accessibility/1` is never called, or is called more than once;
    * the argument is neither `:decorative` nor a keyword list, `:decorative`
      is combined with other options, or an option is unknown or repeated;
    * `:role` is missing or not in the list above;
    * a `:name`, `:value` or `checked` state the role requires is missing,
      or `:value` is given for a role that does not allow it;
    * `:name` or `:value` is not one of the allowed sources;
    * a state key is unknown or repeated, or its source is not
      `{:prop, name}` or (for any key but `:checked`) `{:present, name}`;
    * `{:prop, name}` names a prop that is not declared, or whose type does
      not fit the option;
    * `:hidden` is neither `{:prop, name}` nor a non-empty list of
      `{:prop, name}` and `{:equals, name, value}` sources, a
      `{:prop, name}` names a prop that is not declared or is not
      `:boolean`, or an `{:equals, name, value}` names a prop that is not
      declared or gives a value that does not fit its type;
    * `:description` is not `{:prop, name}`, or names a prop that is not
      declared or is not `:string`;
    * only one of `:role_if` and `:else_role` is given, `:role_if` is not
      `{:bound, event}` naming a declared event or `{:present, name}`
      naming a declared `:string` prop, or `:else_role` is not `:text`,
      `:generic` or `:group`;
    * `:orientation` is given for a role other than `:separator`, is not
      `{:prop, name}`, or names a prop that is not declared or is not
      `{:one_of, [:horizontal, :vertical]}`;
    * an event's `:part` is not a keyword list, has an unknown key, has a
      `:role` other than `:button`, has no `:name`, or names a prop that is
      not declared or has the wrong type.

  Whether a name prop has a non-empty value on a real widget is checked at
  run time, not here.
  """

  alias LiveViewNative.UI.Widget

  @simple_types [:any, :string, :integer, :float, :number, :boolean, :atom, :map, :list]
  @reserved_prop_names [:id, :events, :children]
  @prop_options [:required, :default, :doc]
  @event_options [:value, :part]
  @part_options [:role, :name, :action, :disabled]
  @event_value_types [:string, :integer, :float, :number, :boolean]
  @use_options [:type, :composite]

  @roles [
    :button,
    :link,
    :checkbox,
    :radio,
    :switch,
    :slider,
    :textbox,
    :combobox,
    :option,
    :tab,
    :tablist,
    :tabpanel,
    :menu,
    :menuitem,
    :list,
    :listitem,
    :image,
    :heading,
    :text,
    :progressbar,
    :status,
    :alert,
    :dialog,
    :form,
    :toolbar,
    :navigation,
    :group,
    :generic,
    :banner,
    :main,
    :tooltip,
    :separator
  ]
  @name_required_roles [
    :button,
    :link,
    :checkbox,
    :radio,
    :switch,
    :slider,
    :textbox,
    :combobox,
    :option,
    :tab,
    :menuitem,
    :image,
    :heading,
    :dialog,
    :form,
    :tabpanel,
    :progressbar
  ]
  # The roles of controls (`interactive_roles/0`).
  @interactive_roles [
    :button,
    :link,
    :checkbox,
    :radio,
    :switch,
    :slider,
    :textbox,
    :combobox,
    :tab,
    :menuitem
  ]
  @value_required_roles [:slider, :textbox, :combobox]
  @value_allowed_roles @value_required_roles ++ [:progressbar]
  @checked_required_roles [:checkbox, :radio, :switch]
  @tri_state_checked_roles [:checkbox]
  @state_keys [
    :disabled,
    :checked,
    :selected,
    :expanded,
    :pressed,
    :busy,
    :invalid,
    :required,
    :readonly,
    :current
  ]
  @accessibility_options [
    :role,
    :name,
    :value,
    :state,
    :hidden,
    :description,
    :role_if,
    :else_role,
    :orientation
  ]
  @else_roles [:text, :generic, :group]
  @orientation_values Enum.sort([:horizontal, :vertical])
  @name_prop_types [:string]
  @value_prop_types [:string, :integer, :float, :number]
  @state_prop_types [:boolean]
  @present_prop_types [:string]
  @description_prop_types [:string]
  @tri_state_values Enum.sort([true, false, :mixed])

  @typedoc "The type of a prop. See the module documentation for what each accepts."
  @type prop_type ::
          :any
          | :string
          | :integer
          | :float
          | :number
          | :boolean
          | :atom
          | :map
          | :list
          | {:list, prop_type()}
          | {:one_of, [term(), ...]}
          | {:or, [prop_type(), ...]}

  @typedoc """
  One declared prop. `default` is `nil` when `has_default` is `false`.
  More keys may be added by later roadmap items.
  """
  @type prop_spec :: %{
          required(:name) => atom(),
          required(:type) => prop_type(),
          required(:required) => boolean(),
          required(:default) => term(),
          required(:has_default) => boolean(),
          required(:doc) => String.t() | nil,
          optional(atom()) => term()
        }

  @typedoc """
  The declaration of one widget kind, returned by `__widget_def__/0`.
  More keys may be added by later roadmap items.
  """
  @type definition :: %{
          required(:type) => String.t(),
          required(:props) => [prop_spec()],
          required(:accessibility) => accessibility() | nil,
          required(:events) => %{optional(atom()) => event_spec()},
          required(:composite) => boolean(),
          optional(atom()) => term()
        }

  @typedoc """
  One declared event. `value` is the type of the payload value, or `nil`
  when the event carries no value.
  """
  @type event_spec :: %{
          required(:name) => atom(),
          required(:value) => prop_type() | nil,
          optional(:part) => part()
        }

  @typedoc """
  The separate button that sends one event (`docs/adr/R-032.md`, D2.5):
  its role, the prop that names it, and the optional props that hold its
  keymap action and its disabled state.
  """
  @type part :: %{
          required(:role) => :button,
          required(:name) => prop_source(),
          required(:action) => atom() | nil,
          required(:disabled) => prop_source() | nil
        }

  @typedoc "A role a widget can declare. The names follow WAI-ARIA 1.2."
  @type accessibility_role ::
          :button
          | :link
          | :checkbox
          | :radio
          | :switch
          | :slider
          | :textbox
          | :combobox
          | :option
          | :tab
          | :tablist
          | :tabpanel
          | :menu
          | :menuitem
          | :list
          | :listitem
          | :image
          | :heading
          | :text
          | :progressbar
          | :status
          | :alert
          | :dialog
          | :form
          | :toolbar
          | :navigation
          | :group
          | :generic
          | :banner
          | :main
          | :tooltip
          | :separator

  @typedoc "A state a widget can expose to assistive technology."
  @type state_key ::
          :disabled
          | :checked
          | :selected
          | :expanded
          | :pressed
          | :busy
          | :invalid
          | :required
          | :readonly
          | :current

  @typedoc "A declared prop that holds the name, the value, a state or the description."
  @type prop_source :: {:prop, atom()}

  @typedoc """
  The source of one state. `{:prop, name}` reads a `:boolean` prop.
  `{:present, name}` is true when a `:string` prop is not blank.
  `{:absent, name}` is true when a prop is `nil` and has no default.
  """
  @type state_source :: prop_source() | {:present, atom()} | {:absent, atom()}

  @typedoc """
  One source in the list form of `:hidden`: `{:prop, name}` holds when a
  `:boolean` prop is `true`, and `{:equals, name, value}` holds when the
  prop's value `==` `value` (`docs/adr/R-033.md`).
  """
  @type hidden_source :: prop_source() | {:equals, atom(), term()}

  @typedoc """
  The condition of a conditional role: the instance binds an event, or a
  `:string` prop is not blank.
  """
  @type role_condition :: {:bound, atom()} | {:present, atom()}

  @typedoc """
  The accessibility declaration of one widget kind, under the
  `:accessibility` key of `t:definition/0`. These five keys are always
  present: `:decorative`, `:role`, `:name`, `:value` and `:state`.
  `:hidden`, `:description`, `:role_if`, `:else_role` and `:orientation`
  are present only when declared. A decorative widget has `decorative: true`,
  `role: nil`, `name: nil`, `value: nil` and `state: %{}`.
  """
  @type accessibility :: %{
          required(:decorative) => boolean(),
          required(:role) => accessibility_role() | nil,
          required(:name) => prop_source() | :children | :text_content | nil,
          required(:value) => prop_source() | nil,
          required(:state) => %{optional(state_key()) => state_source()},
          optional(:hidden) => prop_source() | [hidden_source(), ...],
          optional(:description) => prop_source(),
          optional(:role_if) => role_condition(),
          optional(:else_role) => :text | :generic | :group,
          optional(:orientation) => prop_source()
        }

  @typedoc "The machine-readable cause of a prop or type error."
  @type reason ::
          :unknown_prop
          | :invalid_prop_value
          | :missing_required_prop
          | :type_mismatch
          | :unknown_widget_type
          | :invalid_props
          | :not_a_widget
          | :unknown_event
          | LiveViewNative.UI.Navigation.structure_reason()
          | LiveViewNative.UI.Display.structure_reason()
          | LiveViewNative.UI.Animation.structure_reason()
          | LiveViewNative.UI.Composite.reason()

  @typedoc """
  A validation error. `message` is for people; code should match on
  `path`, `field`, `reason` and `prop`. `:unknown_event` errors also have
  an `:event` key. An error inside the tree a composite built carries the
  composite's `path` and a `:build_path` inside the built tree
  (`LiveViewNative.UI.Composite`).
  """
  @type error :: %{
          required(:path) => Widget.path(),
          required(:field) => :props | :type | :events | :id,
          required(:reason) => reason(),
          required(:prop) => atom() | nil,
          required(:message) => String.t(),
          optional(:event) => atom(),
          optional(:first_path) => Widget.path(),
          optional(:build_path) => Widget.path(),
          optional(:first_build_path) => Widget.path()
        }

  @typedoc """
  What `c:structure_errors/2` gets besides the node: its path, its parent
  (`nil` for the root), the types of its ancestors from the root down to
  the parent, the whole default-filled root, and the definitions passed to
  `validate_tree/2`, by type.
  """
  @type structure_context :: %{
          path: Widget.path(),
          parent: Widget.t() | nil,
          ancestors: [String.t()],
          root: Widget.t(),
          definitions: %{optional(String.t()) => definition()}
        }

  @doc """
  Returns the structural errors of one default-filled node: rules that look
  at its parent, its children or other nodes of the tree, such as "a `Tab`
  only inside a `TabBar`". Optional. `validate_tree/2` calls it once per
  node whose definition module exports it, in pre-order, after every prop
  check passed. See "Structure rules" in the module documentation.
  """
  @callback structure_errors(widget :: Widget.t(), context :: structure_context()) :: [error()]

  @doc """
  Returns the tree a composite widget is made of (`docs/adr/R-036.md`).

  Required when the module uses `composite: true`, and not called
  otherwise. It gets the composite node after validation: its props with
  defaults filled, its `id`, its `events` and its `children`. It returns
  one `%LiveViewNative.UI.Widget{}`. It gets no platform, environment or
  theme, so the same tree is built for every platform. See "Composite
  widgets" in the module documentation.
  """
  @callback build(widget :: Widget.t()) :: Widget.t()

  @optional_callbacks structure_errors: 2, build: 1

  @doc """
  Returns whether a widget definition module, or a definition map from
  `__widget_def__/0`, declares a composite widget (`composite: true`).

      iex> LiveViewNative.UI.WidgetDef.composite?(LiveViewNative.UI.Widgets.Button)
      false
  """
  @spec composite?(module() | definition()) :: boolean()
  def composite?(%{composite: true}), do: true
  def composite?(%{}), do: false

  def composite?(module) when is_atom(module) do
    Code.ensure_loaded?(module) and function_exported?(module, :__widget_def__, 0) and
      composite?(module.__widget_def__())
  end

  @doc """
  Returns the roles whose declaration must set `:name`.

  This is the "`:name` is required" row of "Rules per role". The
  compile-time check in `accessibility/1` and the run-time check in
  `LiveViewNative.UI.Test.assert_accessible/1` both use this list.

      iex> :button in LiveViewNative.UI.WidgetDef.name_required_roles()
      true
      iex> :text in LiveViewNative.UI.WidgetDef.name_required_roles()
      false
  """
  @spec name_required_roles() :: [accessibility_role()]
  def name_required_roles, do: @name_required_roles

  @doc """
  Returns the roles of controls: the roles a user operates with a pointer
  or the keyboard, so an element with one of them takes keyboard focus.

  `LiveViewNative.UI.Test.assert_accessible/1` and the `GestureDetector`
  child rule (`docs/adr/R-034.md`, D3) both use this list.

      iex> :button in LiveViewNative.UI.WidgetDef.interactive_roles()
      true
      iex> :group in LiveViewNative.UI.WidgetDef.interactive_roles()
      false
  """
  @spec interactive_roles() :: [accessibility_role()]
  def interactive_roles, do: @interactive_roles

  @doc """
  Returns whether `widget` is hidden from assistive technology by its own
  definition.

  That is `true` when the definition is decorative, or when it declares
  `hidden: {:prop, name}` and the widget's value for that prop is `true`.
  With the list form of `:hidden`, it is `true` when any source holds:
  `{:prop, name}` as above, or `{:equals, name, value}` when the widget's
  value for that prop `==` `value`. An absent or `nil` value uses the
  prop's default. Ancestors are not looked at; callers that walk a tree
  combine the results, or use `hidden_in_tree?/3`.

      iex> alias LiveViewNative.UI.{Widget, WidgetDef}
      iex> alias LiveViewNative.UI.Widgets.Image
      iex> WidgetDef.hidden?(Image.__widget_def__(), Widget.new("Image", decorative: true))
      true
      iex> WidgetDef.hidden?(Image.__widget_def__(), Widget.new("Image", alt: "Logo"))
      false
  """
  @spec hidden?(definition(), Widget.t()) :: boolean()
  def hidden?(%{accessibility: %{decorative: true}}, _widget), do: true

  def hidden?(%{accessibility: %{hidden: sources}} = definition, %Widget{} = widget)
      when is_list(sources),
      do: Enum.any?(sources, &hidden_source_holds?(&1, definition, widget))

  def hidden?(%{accessibility: %{hidden: {:prop, _prop} = source}} = definition, widget),
    do: hidden_source_holds?(source, definition, widget)

  def hidden?(_definition, _widget), do: false

  defp hidden_source_holds?({:prop, prop}, definition, widget),
    do: instance_value(definition, widget, prop) == true

  defp hidden_source_holds?({:equals, prop, expected}, definition, widget),
    do: instance_value(definition, widget, prop) == expected

  defp instance_value(definition, %Widget{props: props}, prop) do
    case props do
      %{^prop => value} when not is_nil(value) -> value
      _ -> prop_default(definition, prop)
    end
  end

  @doc """
  Returns whether the widget with `widget_id` in `tree` is hidden from
  assistive technology, by its own definition or by an ancestor's
  (`hidden?/2` on each node from the root down to it).

  `defs` are the definition modules to look types up in; a type without a
  definition is not hidden. An unknown `widget_id` returns `false`. Apps
  and test helpers use it to refuse events from controls inside hidden
  content, such as an `AnimatedOpacity` with `opacity: 0`
  (`docs/adr/R-033.md`, D7).

      iex> alias LiveViewNative.UI.{Widget, WidgetDef, Widgets}
      iex> tree = Widget.new("AnimatedOpacity", [opacity: 0], [
      ...>   Widget.new("Button", id: "save", label: "Save")
      ...> ])
      iex> WidgetDef.hidden_in_tree?(tree, "save", Widgets.core())
      true
      iex> WidgetDef.hidden_in_tree?(%{tree | props: %{opacity: 1}}, "save", Widgets.core())
      false
  """
  @spec hidden_in_tree?(Widget.t(), String.t(), [module()]) :: boolean()
  def hidden_in_tree?(%Widget{} = tree, widget_id, defs) when is_binary(widget_id) do
    case hidden_chain(tree, widget_id) do
      nil ->
        false

      chain ->
        index = Map.new(defs, &{&1.__widget_def__().type, &1.__widget_def__()})

        Enum.any?(chain, fn %Widget{type: type} = node ->
          case Map.fetch(index, type) do
            {:ok, definition} -> hidden?(definition, node)
            :error -> false
          end
        end)
    end
  end

  def hidden_in_tree?(_tree, _widget_id, _defs), do: false

  # The nodes from `widget` down to the node with `id`, or `nil`.
  defp hidden_chain(%Widget{id: id} = widget, id), do: [widget]

  defp hidden_chain(%Widget{children: children} = widget, id) when is_list(children) do
    Enum.find_value(children, fn child ->
      case hidden_chain(child, id) do
        nil -> nil
        chain -> [widget | chain]
      end
    end)
  end

  defp hidden_chain(_text, _id), do: nil

  @doc """
  Returns the role of one instance of a widget kind.

  That is `nil` for a decorative kind, the declared `:role` when the kind
  declares no `:role_if` or its condition holds for `widget`, and
  `:else_role` otherwise (`docs/adr/R-032.md`, D2.2). `hidden` is not
  looked at; use `hidden?/2` for that.

      iex> alias LiveViewNative.UI.{Widget, WidgetDef}
      iex> alias LiveViewNative.UI.Widgets.Button
      iex> WidgetDef.role(Button.__widget_def__(), Widget.new("Button", label: "Go"))
      :button
  """
  @spec role(definition(), Widget.t()) :: accessibility_role() | nil
  def role(%{accessibility: nil}, _widget), do: nil
  def role(%{accessibility: %{decorative: true}}, _widget), do: nil

  def role(%{accessibility: %{role_if: condition, else_role: else_role, role: role}}, widget) do
    if condition_holds?(condition, widget), do: role, else: else_role
  end

  def role(%{accessibility: %{role: role}}, _widget), do: role

  defp condition_holds?({:bound, event}, %Widget{events: events}) when is_map(events),
    do: is_map_key(events, event)

  defp condition_holds?({:present, prop}, %Widget{props: props}) when is_map(props) do
    case Map.get(props, prop) do
      text when is_binary(text) -> String.trim(text) != ""
      _other -> false
    end
  end

  defp condition_holds?(_condition, _widget), do: false

  defp prop_default(%{props: specs}, prop) do
    case Enum.find(specs, &(&1.name == prop)) do
      %{has_default: true, default: default} -> default
      _ -> nil
    end
  end

  @doc """
  Makes the calling module a widget definition for one widget type.

  The options are `:type`, a non-empty string, and `:composite`, a
  boolean (default `false`, see "Composite widgets"). Imports `prop/2`,
  `prop/3`, `event/1`, `event/2` and `accessibility/1`, and generates `__widget_def__/0`,
  `validate_props/1` and `validate/1` when the module finishes compiling.
  Raises `ArgumentError` while the module compiles if `:type` is missing or
  invalid, if another option is given, if a widget that is not a composite
  never calls `accessibility/1`, or if a composite breaks the composite
  rules.
  """
  @spec __using__(keyword()) :: Macro.t()
  defmacro __using__(opts) do
    quote do
      LiveViewNative.UI.WidgetDef.__init__(__MODULE__, unquote(opts))

      @behaviour LiveViewNative.UI.WidgetDef

      import LiveViewNative.UI.WidgetDef,
        only: [prop: 2, prop: 3, event: 1, event: 2, accessibility: 1]

      @before_compile LiveViewNative.UI.WidgetDef
    end
  end

  @doc """
  Declares what assistive technology is told about this widget kind.

  Call it exactly once per widget module, in one of two forms:

    * `accessibility :decorative` - the widget and all its children are
      hidden from assistive technology.
    * `accessibility role: role, name: source, value: source, state: [...]` -
      the widget is exposed with `role`. `:role` is required; whether
      `:name`, `:value` and `state: [checked: ...]` are required or allowed
      depends on the role.

  It may come before or after the `prop` lines it refers to. Raises
  `ArgumentError` while the module compiles if the declaration is invalid.
  See "Accessibility" in the module documentation for the roles, sources,
  state keys and rules.
  """
  @spec accessibility(:decorative | keyword()) :: Macro.t()
  defmacro accessibility(declaration) do
    quote do
      LiveViewNative.UI.WidgetDef.__accessibility__(__MODULE__, unquote(declaration))
    end
  end

  @doc """
  Declares a prop named `name` of type `type`.

  Options are `:required` (boolean, default `false`), `:default` (a term
  that matches `type`) and `:doc` (a string). Raises `ArgumentError` while
  the module compiles if the name is not an atom, is reserved (`:id`,
  `:events`, `:children`) or already declared, if the type or an option is
  unknown, if `required: true` and `:default` are both given, or if the
  default does not match the type.
  """
  @spec prop(atom(), prop_type()) :: Macro.t()
  @spec prop(atom(), prop_type(), keyword()) :: Macro.t()
  defmacro prop(name, type, opts \\ []) do
    quote do
      LiveViewNative.UI.WidgetDef.__prop__(
        __MODULE__,
        unquote(name),
        unquote(type),
        unquote(opts)
      )
    end
  end

  @doc """
  Declares an event named `name` that this widget kind can emit.

  `name` is an atom that matches `~r/^on_[a-z0-9_]+$/`, for example
  `:on_press`. The only option is `:value`, the type of the payload value:
  one of `:string`, `:integer`, `:float`, `:number`, `:boolean` or
  `{:one_of, values}`. The default `nil` means the event has no value.

  Raises `ArgumentError` while the module compiles if the name is invalid
  or already declared as an event or a prop, if an option is unknown, or if
  the value type is not allowed. The message names the module and the event.
  """
  @spec event(atom()) :: Macro.t()
  @spec event(atom(), keyword()) :: Macro.t()
  defmacro event(name, opts \\ []) do
    quote do
      LiveViewNative.UI.WidgetDef.__event__(__MODULE__, unquote(name), unquote(opts))
    end
  end

  @doc false
  @spec __init__(module(), term()) :: :ok
  def __init__(module, opts) do
    unless is_list(opts) and Keyword.keyword?(opts) do
      compile_error!(module, "expected use options to be a keyword list, got: #{inspect(opts)}")
    end

    case Keyword.keys(opts) -- @use_options do
      [] ->
        :ok

      unknown ->
        compile_error!(
          module,
          "unknown use option(s) #{inspect(unknown)}, allowed options are #{inspect(@use_options)}"
        )
    end

    composite =
      case Keyword.get(opts, :composite, false) do
        value when is_boolean(value) ->
          value

        other ->
          compile_error!(module, ":composite must be true or false, got: #{inspect(other)}")
      end

    case Keyword.fetch(opts, :type) do
      {:ok, type} when is_binary(type) and type != "" ->
        Module.register_attribute(module, :__widget_def_props__, accumulate: true)
        Module.register_attribute(module, :__widget_def_events__, accumulate: true)
        Module.put_attribute(module, :__widget_def_type__, type)
        Module.put_attribute(module, :__widget_def_accessibility__, nil)
        Module.put_attribute(module, :__widget_def_composite__, composite)
        :ok

      {:ok, type} ->
        compile_error!(module, ":type must be a non-empty string, got: #{inspect(type)}")

      :error ->
        compile_error!(
          module,
          ~s(the :type option is required, for example: use LiveViewNative.UI.WidgetDef, type: "Button")
        )
    end
  end

  @doc false
  @spec __prop__(module(), term(), term(), term()) :: :ok
  def __prop__(module, name, type, opts) do
    unless is_atom(name) do
      compile_error!(module, "prop name must be an atom, got: #{inspect(name)}")
    end

    if name in @reserved_prop_names do
      prop_error!(
        module,
        name,
        "the name is reserved, prop names must not be one of #{inspect(@reserved_prop_names)}"
      )
    end

    declared = Module.get_attribute(module, :__widget_def_props__) || []

    if Enum.any?(declared, &(&1.name == name)) do
      prop_error!(module, name, "declared more than once, remove the extra declaration")
    end

    events = Module.get_attribute(module, :__widget_def_events__) || []

    if Enum.any?(events, &(&1.name == name)) do
      prop_error!(
        module,
        name,
        "an event with the same name is declared, rename the prop or the event"
      )
    end

    unless valid_type?(type) do
      prop_error!(
        module,
        name,
        "unknown type #{inspect(type)}, supported types are " <>
          "#{inspect(@simple_types)}, {:list, type}, {:one_of, values} " <>
          "with a non-empty list of values and {:or, types} with at least two " <>
          "types other than :any and {:or, _}"
      )
    end

    unless escapable?(type) do
      prop_error!(module, name, "type #{inspect(type)} contains a value that cannot be compiled")
    end

    unless is_list(opts) and Keyword.keyword?(opts) do
      prop_error!(module, name, "expected options to be a keyword list, got: #{inspect(opts)}")
    end

    case Keyword.keys(opts) -- @prop_options do
      [] ->
        :ok

      [unknown | _] ->
        prop_error!(
          module,
          name,
          "unknown option #{inspect(unknown)}, allowed options are #{inspect(@prop_options)}"
        )
    end

    required = Keyword.get(opts, :required, false)
    doc = Keyword.get(opts, :doc)
    has_default = Keyword.has_key?(opts, :default)
    default = Keyword.get(opts, :default)

    unless is_boolean(required) do
      prop_error!(module, name, ":required must be a boolean, got: #{inspect(required)}")
    end

    unless is_nil(doc) or is_binary(doc) do
      prop_error!(module, name, ":doc must be a string, got: #{inspect(doc)}")
    end

    if required and has_default do
      prop_error!(
        module,
        name,
        "required: true cannot be combined with :default, remove one of them"
      )
    end

    if has_default and not matches?(default, type) do
      prop_error!(
        module,
        name,
        ":default must #{describe_type(type)}, got: #{inspect(default)}"
      )
    end

    if has_default and not escapable?(default) do
      prop_error!(
        module,
        name,
        ":default #{inspect(default)} cannot be compiled into the module, " <>
          "use a value without functions, PIDs, ports or references"
      )
    end

    Module.put_attribute(module, :__widget_def_props__, %{
      name: name,
      type: type,
      required: required,
      default: default,
      has_default: has_default,
      doc: doc
    })

    :ok
  end

  @doc false
  @spec __event__(module(), term(), term()) :: :ok
  def __event__(module, name, opts) do
    unless is_atom(name) and Regex.match?(~r/^on_[a-z0-9_]+$/, Atom.to_string(name)) do
      event_error!(
        module,
        name,
        "event names must be atoms that start with on_ followed by lowercase " <>
          "letters, digits or underscores, for example :on_press"
      )
    end

    events = Module.get_attribute(module, :__widget_def_events__) || []

    if Enum.any?(events, &(&1.name == name)) do
      event_error!(module, name, "declared more than once, remove the extra declaration")
    end

    props = Module.get_attribute(module, :__widget_def_props__) || []

    if Enum.any?(props, &(&1.name == name)) do
      event_error!(
        module,
        name,
        "a prop with the same name is declared, rename the prop or the event"
      )
    end

    unless is_list(opts) and Keyword.keyword?(opts) do
      event_error!(module, name, "expected options to be a keyword list, got: #{inspect(opts)}")
    end

    case Keyword.keys(opts) -- @event_options do
      [] ->
        :ok

      [unknown | _] ->
        event_error!(
          module,
          name,
          "unknown option #{inspect(unknown)}, allowed options are #{inspect(@event_options)}"
        )
    end

    value = Keyword.get(opts, :value)
    part = if Keyword.has_key?(opts, :part), do: normalize_part!(module, name, opts[:part])

    unless is_nil(value) or event_value_type?(value) do
      event_error!(
        module,
        name,
        "value type #{inspect(value)} is not allowed, use one of " <>
          "#{inspect(@event_value_types)} or {:one_of, values}, the types a " <>
          "string sent by a client can be converted to, or leave :value out " <>
          "for an event without a value"
      )
    end

    spec = %{name: name, value: value}
    spec = if part, do: Map.put(spec, :part, part), else: spec
    Module.put_attribute(module, :__widget_def_events__, spec)
    :ok
  end

  defp normalize_part!(module, name, part) do
    unless is_list(part) and Keyword.keyword?(part) do
      event_error!(
        module,
        name,
        ":part must be a keyword list such as `[role: :button, name: {:prop, :delete_label}]`, " <>
          "got: #{inspect(part)}"
      )
    end

    case Keyword.keys(part) -- @part_options do
      [] ->
        :ok

      [unknown | _] ->
        event_error!(
          module,
          name,
          ":part has unknown option #{inspect(unknown)}, allowed options are " <>
            inspect(@part_options)
        )
    end

    unless Keyword.get(part, :role) == :button do
      event_error!(module, name, ":part needs `role: :button`, got: #{inspect(part[:role])}")
    end

    unless prop_source?(Keyword.get(part, :name)) do
      event_error!(
        module,
        name,
        ":part needs `name: {:prop, prop_name}` naming a :string prop, the accessible name " <>
          "of the button, got: #{inspect(part[:name])}"
      )
    end

    action = Keyword.get(part, :action)

    unless is_nil(action) or (is_atom(action) and not is_boolean(action)) do
      event_error!(
        module,
        name,
        ":part :action must be the name of a :string prop, got: #{inspect(action)}"
      )
    end

    disabled = Keyword.get(part, :disabled)

    unless is_nil(disabled) or prop_source?(disabled) do
      event_error!(
        module,
        name,
        ":part :disabled must be {:prop, prop_name} naming a :boolean prop, got: " <>
          inspect(disabled)
      )
    end

    %{role: :button, name: part[:name], action: action, disabled: disabled}
  end

  # The props an event's `part:` names must be declared with the right
  # type. Props may be declared after the event, so this runs when the
  # module finishes compiling.
  defp check_parts!(module, props) do
    events =
      module
      |> Module.get_attribute(:__widget_def_events__)
      |> List.wrap()

    for %{name: name, part: part} <- events do
      {:prop, name_prop} = part.name
      check_part_prop!(module, props, name, ":name", name_prop, :string)
      if part.action, do: check_part_prop!(module, props, name, ":action", part.action, :string)

      case part.disabled do
        {:prop, prop} -> check_part_prop!(module, props, name, ":disabled", prop, :boolean)
        nil -> :ok
      end
    end

    :ok
  end

  defp check_part_prop!(module, props, event, label, prop, expected) do
    case Map.fetch(props, prop) do
      {:ok, ^expected} ->
        :ok

      {:ok, type} ->
        event_error!(
          module,
          event,
          ":part #{label} uses prop #{inspect(prop)} of type #{inspect(type)}, which does " <>
            "not fit; it needs a #{inspect(expected)} prop"
        )

      :error ->
        event_error!(
          module,
          event,
          ":part #{label} uses prop #{inspect(prop)}, which is not declared; declare it as " <>
            "a #{inspect(expected)} prop"
        )
    end
  end

  defp event_value_type?(type) when type in @event_value_types, do: true

  defp event_value_type?({:one_of, _values} = type),
    do: valid_type?(type) and escapable?(type)

  defp event_value_type?(_type), do: false

  defp event_error!(module, name, text) do
    compile_error!(module, "event #{inspect(name)}: #{text}")
  end

  @doc false
  @spec __accessibility__(module(), term()) :: :ok
  def __accessibility__(module, declaration) do
    unless is_nil(Module.get_attribute(module, :__widget_def_accessibility__)) do
      compile_error!(
        module,
        "accessibility declared more than once, remove the extra declaration"
      )
    end

    accessibility = normalize_accessibility!(module, declaration)
    Module.put_attribute(module, :__widget_def_accessibility__, accessibility)
    :ok
  end

  @doc false
  @spec __check_accessibility__(module()) :: accessibility() | nil
  def __check_accessibility__(module) do
    if Module.get_attribute(module, :__widget_def_composite__) do
      check_composite!(module)
    else
      check_exposed_accessibility!(module)
    end
  end

  # A composite (docs/adr/R-036.md, D1) is never rendered itself, so it has
  # no accessibility of its own: its semantics are those of the widgets
  # `build/1` returns. Returns `nil`, the `:accessibility` of a composite.
  defp check_composite!(module) do
    unless Module.defines?(module, {:build, 1}, :def) do
      compile_error!(
        module,
        "a composite widget must define build/1, which returns the " <>
          "%LiveViewNative.UI.Widget{} tree it is made of, for example " <>
          "`def build(%Widget{} = w), do: Widget.new(\"Column\", [], w.children)`"
      )
    end

    unless is_nil(Module.get_attribute(module, :__widget_def_accessibility__)) do
      compile_error!(
        module,
        "a composite widget must not call accessibility/1; its semantics come from " <>
          "the widgets build/1 returns, so give those widgets their names (for a group " <>
          "name, build a Card with label)"
      )
    end

    events =
      module
      |> Module.get_attribute(:__widget_def_events__)
      |> List.wrap()
      |> Enum.reverse()

    for %{name: name, part: _part} <- events do
      event_error!(
        module,
        name,
        "declares part:, which a composite cannot have; put the part on an inner " <>
          "widget that build/1 returns"
      )
    end

    nil
  end

  defp check_exposed_accessibility!(module) do
    check_parts!(
      module,
      module
      |> Module.get_attribute(:__widget_def_props__)
      |> List.wrap()
      |> Map.new(&{&1.name, &1.type})
    )

    case Module.get_attribute(module, :__widget_def_accessibility__) do
      nil ->
        compile_error!(
          module,
          "every widget must declare accessibility, add " <>
            "`accessibility role: ..., name: ...` (for example " <>
            "`accessibility role: :button, name: {:prop, :label}`) or " <>
            "`accessibility :decorative` to hide it and its children " <>
            "from assistive technology"
        )

      %{decorative: true} = accessibility ->
        accessibility

      accessibility ->
        props =
          module
          |> Module.get_attribute(:__widget_def_props__)
          |> List.wrap()
          |> Map.new(&{&1.name, &1.type})

        check_prop_source!(module, props, ":name", accessibility.name, &(&1 in @name_prop_types))

        check_prop_source!(
          module,
          props,
          ":value",
          accessibility.value,
          &(&1 in @value_prop_types)
        )

        check_hidden!(module, props, Map.get(accessibility, :hidden))

        check_prop_source!(
          module,
          props,
          ":description",
          Map.get(accessibility, :description),
          &(&1 in @description_prop_types)
        )

        check_role_if!(module, props, Map.get(accessibility, :role_if))

        check_prop_source!(
          module,
          props,
          ":orientation",
          Map.get(accessibility, :orientation),
          &orientation_type?/1
        )

        tri_state? = accessibility.role in @tri_state_checked_roles

        for {key, source} <- Enum.sort(accessibility.state) do
          case source do
            {:absent, prop} ->
              check_prop_source!(
                module,
                props,
                "state #{inspect(key)} {:absent, _}",
                {:prop, prop},
                fn _type -> true end
              )

            {:present, prop} ->
              check_prop_source!(
                module,
                props,
                "state #{inspect(key)} {:present, _}",
                {:prop, prop},
                &(&1 in @present_prop_types)
              )

            _ ->
              check_prop_source!(module, props, "state #{inspect(key)}", source, fn type ->
                type in @state_prop_types or (key == :checked and tri_state? and tri_state?(type))
              end)
          end
        end

        accessibility
    end
  end

  defp check_hidden!(module, props, sources) when is_list(sources) do
    for source <- sources do
      case source do
        {:equals, prop, value} ->
          check_prop_source!(module, props, ":hidden {:equals, _, _}", {:prop, prop}, fn type ->
            matches?(value, type)
          end)

        source ->
          check_prop_source!(module, props, ":hidden", source, &(&1 in @state_prop_types))
      end
    end

    :ok
  end

  defp check_hidden!(module, props, source),
    do: check_prop_source!(module, props, ":hidden", source, &(&1 in @state_prop_types))

  defp check_role_if!(_module, _props, nil), do: :ok

  defp check_role_if!(module, props, {:present, prop}) do
    check_prop_source!(module, props, ":role_if {:present, _}", {:prop, prop}, &(&1 == :string))
  end

  defp check_role_if!(module, _props, {:bound, event}) do
    declared =
      module
      |> Module.get_attribute(:__widget_def_events__)
      |> List.wrap()
      |> Enum.any?(&(&1.name == event))

    unless declared do
      accessibility_error!(
        module,
        ":role_if {:bound, #{inspect(event)}} names an event that is not declared; " <>
          "declare it with `event #{inspect(event)}`"
      )
    end

    :ok
  end

  defp orientation_type?({:one_of, values}) when is_list(values),
    do: Enum.sort(values) == @orientation_values

  defp orientation_type?(_type), do: false

  defp normalize_accessibility!(_module, :decorative) do
    %{decorative: true, role: nil, name: nil, value: nil, state: %{}}
  end

  defp normalize_accessibility!(module, opts) do
    unless is_list(opts) and Keyword.keyword?(opts) do
      accessibility_error!(
        module,
        "expected `:decorative` or a keyword list such as " <>
          "`role: :button, name: {:prop, :label}`, got: #{inspect(opts)}. " <>
          "`:decorative` cannot be combined with other options"
      )
    end

    keys = Keyword.keys(opts)

    case keys -- @accessibility_options do
      [] ->
        :ok

      [unknown | _] ->
        accessibility_error!(
          module,
          "unknown option #{inspect(unknown)}, allowed options are " <>
            "#{inspect(@accessibility_options)}#{hint(unknown, @accessibility_options)}"
        )
    end

    case keys -- Enum.uniq(keys) do
      [] -> :ok
      [repeated | _] -> accessibility_error!(module, "option #{inspect(repeated)} given twice")
    end

    role = check_role!(module, opts)
    name = Keyword.get(opts, :name)
    value = Keyword.get(opts, :value)
    state = check_state!(module, Keyword.get(opts, :state, []))

    unless is_nil(name) or name in [:children, :text_content] or prop_source?(name) do
      accessibility_error!(
        module,
        ":name must be {:prop, prop_name} naming a :string prop, :children " <>
          "for the text of the widget's text children, or :text_content for " <>
          "all text in the widget's subtree, got: #{inspect(name)}"
      )
    end

    hidden = Keyword.get(opts, :hidden)

    if Keyword.has_key?(opts, :hidden) and not hidden_declaration?(hidden) do
      accessibility_error!(
        module,
        ":hidden must be {:prop, prop_name} naming a :boolean prop that marks " <>
          "one instance as decorative, or a non-empty list of such sources and " <>
          "{:equals, prop_name, value} sources, got: #{inspect(hidden)}"
      )
    end

    description = Keyword.get(opts, :description)

    if Keyword.has_key?(opts, :description) and not prop_source?(description) do
      accessibility_error!(
        module,
        ":description must be {:prop, prop_name} naming a :string prop that " <>
          "holds the accessible description, got: #{inspect(description)}"
      )
    end

    unless is_nil(value) or prop_source?(value) do
      accessibility_error!(
        module,
        ":value must be {:prop, prop_name} naming a prop of type " <>
          "#{inspect(@value_prop_types)}, got: #{inspect(value)}"
      )
    end

    if Keyword.has_key?(opts, :name) and is_nil(name) do
      accessibility_error!(module, ":name must not be nil, remove it or give a source")
    end

    if Keyword.has_key?(opts, :value) and is_nil(value) do
      accessibility_error!(module, ":value must not be nil, remove it or give a source")
    end

    if role in @name_required_roles and is_nil(name) do
      accessibility_error!(
        module,
        "role #{inspect(role)} requires :name, add `name: {:prop, prop_name}` " <>
          "naming a :string prop, or `name: :children`"
      )
    end

    if role in @value_required_roles and is_nil(value) do
      accessibility_error!(
        module,
        "role #{inspect(role)} requires :value, add `value: {:prop, prop_name}` " <>
          "naming a prop of type #{inspect(@value_prop_types)}"
      )
    end

    if role not in @value_allowed_roles and not is_nil(value) do
      accessibility_error!(
        module,
        "role #{inspect(role)} does not allow :value, remove it. Only " <>
          "#{inspect(@value_allowed_roles)} have a value"
      )
    end

    if role in @checked_required_roles and not Map.has_key?(state, :checked) do
      accessibility_error!(
        module,
        "role #{inspect(role)} requires the :checked state, add " <>
          "`state: [checked: {:prop, prop_name}]` naming a :boolean prop"
      )
    end

    check_conditional_role!(module, opts)
    orientation = Keyword.get(opts, :orientation)

    if Keyword.has_key?(opts, :orientation) do
      unless role == :separator do
        accessibility_error!(
          module,
          ":orientation is allowed only for role :separator, remove it for role " <>
            inspect(role)
        )
      end

      unless prop_source?(orientation) do
        accessibility_error!(
          module,
          ":orientation must be {:prop, prop_name} naming a " <>
            "{:one_of, [:horizontal, :vertical]} prop, got: #{inspect(orientation)}"
        )
      end
    end

    accessibility = %{decorative: false, role: role, name: name, value: value, state: state}

    [
      hidden: hidden,
      description: description,
      role_if: Keyword.get(opts, :role_if),
      else_role: Keyword.get(opts, :else_role),
      orientation: orientation
    ]
    |> Enum.filter(fn {key, _value} -> Keyword.has_key?(opts, key) end)
    |> Enum.into(accessibility)
  end

  defp check_conditional_role!(module, opts) do
    case {Keyword.fetch(opts, :role_if), Keyword.fetch(opts, :else_role)} do
      {:error, :error} ->
        :ok

      {{:ok, _condition}, :error} ->
        accessibility_error!(
          module,
          ":role_if needs :else_role, the role an instance has when the condition is " <>
            "false, for example `else_role: :text`"
        )

      {:error, {:ok, _role}} ->
        accessibility_error!(
          module,
          ":else_role needs :role_if, the condition under which the instance has :role"
        )

      {{:ok, condition}, {:ok, else_role}} ->
        unless match?({kind, name} when kind in [:bound, :present] and is_atom(name), condition) do
          accessibility_error!(
            module,
            ":role_if must be {:bound, event} or {:present, prop_name}, got: " <>
              inspect(condition)
          )
        end

        unless else_role in @else_roles do
          accessibility_error!(
            module,
            ":else_role must be one of #{inspect(@else_roles)}, roles that need no name, " <>
              "value or checked state, got: #{inspect(else_role)}"
          )
        end
    end
  end

  defp check_role!(module, opts) do
    case Keyword.fetch(opts, :role) do
      {:ok, role} when role in @roles ->
        role

      {:ok, role} ->
        accessibility_error!(
          module,
          "unknown role #{inspect(role)}#{hint(role, @roles)}, allowed roles are " <>
            inspect(@roles)
        )

      :error ->
        accessibility_error!(
          module,
          ":role is required, add `role: role` with one of #{inspect(@roles)}, " <>
            "or use `accessibility :decorative`"
        )
    end
  end

  defp check_state!(module, state) do
    unless is_list(state) and Keyword.keyword?(state) do
      accessibility_error!(
        module,
        ":state must be a keyword list such as `[disabled: {:prop, :disabled}]`, " <>
          "got: #{inspect(state)}"
      )
    end

    Enum.reduce(state, %{}, fn {key, source}, acc ->
      unless key in @state_keys do
        accessibility_error!(
          module,
          "unknown state #{inspect(key)}#{hint(key, @state_keys)}, allowed states are " <>
            inspect(@state_keys)
        )
      end

      if Map.has_key?(acc, key) do
        accessibility_error!(module, "state #{inspect(key)} given more than once")
      end

      cond do
        prop_source?(source) ->
          :ok

        key != :checked and present_source?(source) ->
          :ok

        key != :checked and absent_source?(source) ->
          :ok

        key == :checked ->
          accessibility_error!(
            module,
            "state :checked must be {:prop, prop_name} naming a :boolean prop, " <>
              "got: #{inspect(source)}"
          )

        true ->
          accessibility_error!(
            module,
            "state #{inspect(key)} must be {:prop, prop_name} naming a :boolean prop, " <>
              "{:present, prop_name} naming a :string prop, or {:absent, prop_name}, " <>
              "got: #{inspect(source)}"
          )
      end

      Map.put(acc, key, source)
    end)
  end

  defp check_prop_source!(module, props, label, {:prop, prop}, allowed?) do
    case Map.fetch(props, prop) do
      {:ok, type} ->
        unless allowed?.(type) do
          accessibility_error!(
            module,
            "#{label} uses prop #{inspect(prop)} of type #{inspect(type)}, " <>
              "which does not fit. #{expected_types(label)}"
          )
        end

      :error ->
        accessibility_error!(
          module,
          "#{label} uses prop #{inspect(prop)}, which is not declared. " <>
            "Declare it with `prop #{inspect(prop)}, type` or name a declared prop. " <>
            expected_types(label)
        )
    end
  end

  defp check_prop_source!(_module, _props, _label, _source, _allowed?), do: :ok

  defp expected_types(":name"), do: ":name needs a prop of type :string"

  defp expected_types(":value"),
    do: ":value needs a prop of type #{inspect(@value_prop_types)}"

  defp expected_types("state :checked"),
    do:
      "state :checked needs a :boolean prop, or for role :checkbox a " <>
        "{:one_of, [true, false, :mixed]} prop"

  defp expected_types(":hidden"), do: ":hidden needs a :boolean prop"

  defp expected_types(":hidden {:equals, _, _}"),
    do: ":hidden {:equals, prop_name, value} needs a declared prop whose type fits value"

  defp expected_types(":description"), do: ":description needs a prop of type :string"

  defp expected_types(":orientation"),
    do: ":orientation needs a {:one_of, [:horizontal, :vertical]} prop"

  defp expected_types(label) do
    cond do
      String.ends_with?(label, "{:present, _}") -> "#{label} needs a :string prop"
      String.ends_with?(label, "{:absent, _}") -> "#{label} needs a declared prop"
      true -> "#{label} needs a :boolean prop"
    end
  end

  defp tri_state?({:one_of, values}), do: Enum.sort(values) == @tri_state_values
  defp tri_state?(_type), do: false

  defp prop_source?({:prop, name}) when is_atom(name), do: true
  defp prop_source?(_source), do: false

  defp hidden_declaration?([_ | _] = sources),
    do: proper_list?(sources) and Enum.all?(sources, &hidden_source?/1)

  defp hidden_declaration?(source), do: prop_source?(source)

  defp hidden_source?({:equals, name, _value}) when is_atom(name), do: true
  defp hidden_source?(source), do: prop_source?(source)

  defp present_source?({:present, name}) when is_atom(name), do: true
  defp present_source?(_source), do: false

  defp absent_source?({:absent, name}) when is_atom(name), do: true
  defp absent_source?(_source), do: false

  defp hint(key, names) do
    case suggest(key, names) do
      nil -> ""
      name -> " (did you mean #{inspect(name)}?)"
    end
  end

  defp accessibility_error!(module, text) do
    compile_error!(module, "accessibility: #{text}")
  end

  @doc false
  @spec __before_compile__(Macro.Env.t()) :: Macro.t()
  defmacro __before_compile__(env) do
    module = env.module
    type = Module.get_attribute(module, :__widget_def_type__)

    props =
      module
      |> Module.get_attribute(:__widget_def_props__)
      |> List.wrap()
      |> Enum.reverse()

    events =
      module
      |> Module.get_attribute(:__widget_def_events__)
      |> List.wrap()
      |> Map.new(&{&1.name, &1})

    composite = Module.get_attribute(module, :__widget_def_composite__) == true
    definition = %{type: type, props: props, events: events, composite: composite}

    quote do
      # Runs as module-body code, so a missing or invalid accessibility
      # declaration raises a plain ArgumentError, like `prop/3` errors.
      @__widget_def_definition__ Map.put(
                                   unquote(Macro.escape(definition)),
                                   :accessibility,
                                   LiveViewNative.UI.WidgetDef.__check_accessibility__(__MODULE__)
                                 )

      @doc """
      Returns the declaration of the `#{unquote(type)}` widget: its type, its
      props in declaration order, its events, whether it is a composite and
      its accessibility declaration (`nil` for a composite). See
      `LiveViewNative.UI.WidgetDef`.
      """
      @spec __widget_def__() :: LiveViewNative.UI.WidgetDef.definition()
      def __widget_def__, do: @__widget_def_definition__

      @doc """
      Checks a map of props for the `#{unquote(type)}` widget.

      Returns `{:ok, props}` with defaults filled in, or `{:error, errors}`
      with every problem. Never raises. See `LiveViewNative.UI.WidgetDef`.
      """
      @spec validate_props(term()) ::
              {:ok, map()} | {:error, [LiveViewNative.UI.WidgetDef.error(), ...]}
      def validate_props(props) do
        LiveViewNative.UI.WidgetDef.__validate_props__(__widget_def__(), props, [])
      end

      @doc """
      Checks one `%LiveViewNative.UI.Widget{}` node of type
      `#{inspect(unquote(type))}`, not its children.

      Returns `{:ok, widget}` with defaults filled in, or `{:error, errors}`.
      Never raises. Use `LiveViewNative.UI.WidgetDef.validate_tree/2` for a
      whole tree.
      """
      @spec validate(term()) ::
              {:ok, LiveViewNative.UI.Widget.t()}
              | {:error, [LiveViewNative.UI.WidgetDef.error(), ...]}
      def validate(widget) do
        LiveViewNative.UI.WidgetDef.__validate_node__(__widget_def__(), widget, [])
      end
    end
  end

  @doc """
  Checks a whole widget tree: its structure and the props of every node.

  `defs` is a list of modules that use `LiveViewNative.UI.WidgetDef`. First
  runs `LiveViewNative.UI.Widget.validate/1`; if that returns errors, they
  are returned unchanged and nothing else is checked. Otherwise every widget
  node is checked against the definition for its type, and a node whose type
  no definition covers is reported as `:unknown_widget_type`. Text children
  are left unchanged.

  Returns `{:ok, tree}` with defaults filled in on every node, or
  `{:error, errors}` with every error in depth-first pre-order.

  When every node passes, a second pass calls `c:structure_errors/2` of
  each definition module that exports it, in pre-order, with the filled
  tree; its errors are returned in that order (see "Structure rules").

  Raises `ArgumentError` if `defs` is not a list of widget definition
  modules, or if two of them declare the same type.

  ## Examples

      iex> alias LiveViewNative.UI.{Widget, WidgetDef}
      iex> {:error, [error]} = WidgetDef.validate_tree(Widget.new("Text"), [])
      iex> {error.path, error.field, error.reason}
      {[], :type, :unknown_widget_type}

  """
  @spec validate_tree(Widget.t() | term(), [module()]) ::
          {:ok, Widget.t()} | {:error, [error() | Widget.error(), ...]}
  def validate_tree(widget, defs) do
    index = index_definitions!(defs)

    case Widget.validate(widget) do
      {:error, _errors} = error ->
        error

      {:ok, widget} ->
        case walk_tree(widget, [], index, []) do
          {tree, []} -> structure_pass(tree, index)
          {_tree, acc} -> {:error, Enum.reverse(acc)}
        end
    end
  end

  # The second pass (docs/adr/R-030.md, D2): `structure_errors/2` of every
  # node whose definition module exports it, in pre-order.
  defp structure_pass(tree, index) do
    checkers =
      for {type, {module, _definition}} <- index,
          function_exported?(module, :structure_errors, 2),
          into: %{},
          do: {type, module}

    if map_size(checkers) == 0 do
      {:ok, tree}
    else
      definitions = Map.new(index, fn {type, {_module, definition}} -> {type, definition} end)
      base = %{root: tree, definitions: definitions}

      case tree |> structure_walk([], nil, [], {base, checkers}, []) |> Enum.reverse() do
        [] -> {:ok, tree}
        errors -> {:error, errors}
      end
    end
  end

  defp structure_walk(%Widget{} = widget, path, parent, ancestors, {base, checkers} = env, acc) do
    acc =
      case Map.fetch(checkers, widget.type) do
        {:ok, module} ->
          context = Map.merge(base, %{path: path, parent: parent, ancestors: ancestors})
          Enum.reverse(module.structure_errors(widget, context), acc)

        :error ->
          acc
      end

    child_ancestors = ancestors ++ [widget.type]

    widget.children
    |> Enum.with_index()
    |> Enum.reduce(acc, fn {child, i}, acc ->
      structure_walk(child, path ++ [i], widget, child_ancestors, env, acc)
    end)
  end

  defp structure_walk(_text, _path, _parent, _ancestors, _env, acc), do: acc

  @doc false
  @spec __validate_props__(definition(), term(), Widget.path()) ::
          {:ok, map()} | {:error, [error(), ...]}
  def __validate_props__(_definition, props, path) when is_struct(props) do
    {:error,
     [
       error(
         path,
         :props,
         :invalid_props,
         nil,
         "props must be a plain map with atom keys, not a struct, got: #{inspect(props)}"
       )
     ]}
  end

  def __validate_props__(%{props: specs} = definition, props, path) when is_map(props) do
    present =
      props
      |> Map.to_list()
      |> Enum.reject(fn {_key, value} -> is_nil(value) end)
      |> Map.new()

    declared = MapSet.new(specs, & &1.name)

    unknown =
      present
      |> Map.keys()
      |> Enum.reject(&(is_atom(&1) and MapSet.member?(declared, &1)))
      |> Enum.sort()
      |> Enum.map(&unknown_prop_error(definition, &1, path))

    # A `for` filter would drop `false` values, so match explicitly.
    invalid =
      Enum.flat_map(specs, fn spec ->
        case Map.fetch(present, spec.name) do
          {:ok, value} ->
            if matches?(value, spec.type) do
              []
            else
              [
                error(
                  path,
                  :props,
                  :invalid_prop_value,
                  spec.name,
                  "prop #{inspect(spec.name)} must #{describe_type(spec.type)}, " <>
                    "got: #{inspect(value)}"
                )
              ]
            end

          :error ->
            []
        end
      end)

    missing =
      for spec <- specs, spec.required, not Map.has_key?(present, spec.name) do
        error(
          path,
          :props,
          :missing_required_prop,
          spec.name,
          "required prop #{inspect(spec.name)} is missing or nil, " <>
            "give it a value of type #{inspect(spec.type)}"
        )
      end

    case unknown ++ invalid ++ missing do
      [] -> {:ok, fill_defaults(specs, present)}
      errors -> {:error, errors}
    end
  end

  def __validate_props__(_definition, props, path) do
    {:error,
     [error(path, :props, :invalid_props, nil, "props must be a map, got: #{inspect(props)}")]}
  end

  @doc false
  @spec __validate_node__(definition(), term(), Widget.path()) ::
          {:ok, Widget.t()} | {:error, [error(), ...]}
  def __validate_node__(
        definition,
        %Widget{type: type, id: _, props: props, children: _, events: events} = widget,
        path
      ) do
    if type === definition.type do
      event_errors = event_errors(definition, events, path)

      case {__validate_props__(definition, props, path), event_errors} do
        {{:ok, props}, []} -> {:ok, %Widget{widget | props: props}}
        {{:ok, _props}, errors} -> {:error, errors}
        {{:error, errors}, more} -> {:error, errors ++ more}
      end
    else
      {:error,
       [
         error(
           path,
           :type,
           :type_mismatch,
           nil,
           "type must be #{inspect(definition.type)} for this definition, got: #{inspect(type)}"
         )
       ]}
    end
  end

  def __validate_node__(_definition, other, path) do
    {:error,
     [
       error(
         path,
         :type,
         :not_a_widget,
         nil,
         "type of value must be a %#{inspect(Widget)}{} struct, got: #{inspect(other)}"
       )
     ]}
  end

  # Tree walk: returns {rebuilt_node, acc}. Errors are prepended to `acc`
  # and reversed once in `validate_tree/2`, as in `Widget.validate/1`.
  defp walk_tree(%Widget{} = widget, path, index, acc) do
    {widget, acc} =
      case Map.fetch(index, widget.type) do
        {:ok, {_module, definition}} ->
          event_errors = event_errors(definition, widget.events, path)

          case __validate_props__(definition, widget.props, path) do
            {:ok, props} ->
              {%Widget{widget | props: props}, Enum.reverse(event_errors, acc)}

            {:error, errors} ->
              {widget, Enum.reverse(errors ++ event_errors, acc)}
          end

        :error ->
          {widget, [unknown_widget_type_error(widget.type, index, path) | acc]}
      end

    {children, acc} =
      widget.children
      |> Enum.with_index()
      |> Enum.map_reduce(acc, fn
        {%Widget{} = child, i}, acc -> walk_tree(child, path ++ [i], index, acc)
        {text, _i}, acc -> {text, acc}
      end)

    {%Widget{widget | children: children}, acc}
  end

  defp index_definitions!(defs) do
    unless is_list(defs) and proper_list?(defs) do
      raise ArgumentError,
            "#{inspect(__MODULE__)}.validate_tree/2 expects a list of widget definition " <>
              "modules, got: #{inspect(defs)}"
    end

    Enum.reduce(defs, %{}, fn module, index ->
      unless is_atom(module) and Code.ensure_loaded?(module) and
               function_exported?(module, :__widget_def__, 0) do
        raise ArgumentError,
              "#{inspect(__MODULE__)}.validate_tree/2: #{inspect(module)} is not a widget " <>
                "definition, add `use #{inspect(__MODULE__)}, type: ...` to it"
      end

      definition = module.__widget_def__()

      case Map.fetch(index, definition.type) do
        {:ok, {other, _definition}} ->
          raise ArgumentError,
                "#{inspect(__MODULE__)}.validate_tree/2: #{inspect(other)} and " <>
                  "#{inspect(module)} both define type #{inspect(definition.type)}, " <>
                  "pass only one of them"

        :error ->
          Map.put(index, definition.type, {module, definition})
      end
    end)
  end

  defp fill_defaults(specs, present) do
    Enum.reduce(specs, %{}, fn spec, acc ->
      cond do
        Map.has_key?(present, spec.name) -> Map.put(acc, spec.name, present[spec.name])
        spec.has_default -> Map.put(acc, spec.name, spec.default)
        true -> acc
      end
    end)
  end

  defp unknown_prop_error(%{type: type, props: specs}, key, path) do
    names = Enum.map(specs, & &1.name)

    hint =
      case suggest(key, names) do
        nil -> ""
        name -> "; did you mean #{inspect(name)}?"
      end

    error(
      path,
      :props,
      :unknown_prop,
      if(is_atom(key), do: key, else: nil),
      "prop #{inspect(key)} is not declared for #{inspect(type)}, " <>
        "declared props are #{inspect(names)}#{hint}"
    )
  end

  # Every key of `events` that the definition does not declare, in sorted
  # key order. `Widget.validate/1` checks that `events` is a map; anything
  # else gives no event errors here.
  defp event_errors(definition, events, path) when is_map(events) do
    declared = Map.get(definition, :events, %{})
    names = declared |> Map.keys() |> Enum.sort()

    events
    |> Map.keys()
    |> Enum.reject(&Map.has_key?(declared, &1))
    |> Enum.sort()
    |> Enum.map(fn name ->
      path
      |> error(
        :events,
        :unknown_event,
        nil,
        "event #{inspect(name)} is not declared for #{inspect(definition.type)}, " <>
          "declared events are #{inspect(names)}"
      )
      |> Map.put(:event, name)
    end)
  end

  defp event_errors(_definition, _events, _path), do: []

  defp unknown_widget_type_error(type, index, path) do
    known = index |> Map.keys() |> Enum.sort()

    error(
      path,
      :type,
      :unknown_widget_type,
      nil,
      "no widget definition for type #{inspect(type)}, known types are #{inspect(known)}"
    )
  end

  # The closest declared name with a Jaro distance of at least 0.8. Ties go
  # to the name declared first.
  defp suggest(key, names) when is_atom(key) or is_binary(key) do
    key = to_string(key)

    {best, _score} =
      Enum.reduce(names, {nil, 0.8}, fn name, {best, score} ->
        distance = String.jaro_distance(key, Atom.to_string(name))

        if (best == nil and distance >= score) or distance > score,
          do: {name, distance},
          else: {best, score}
      end)

    best
  end

  defp suggest(_key, _names), do: nil

  defp valid_type?(type) when type in @simple_types, do: true
  defp valid_type?({:list, type}), do: valid_type?(type)

  defp valid_type?({:one_of, values}) when is_list(values) and values != [],
    do: proper_list?(values)

  defp valid_type?({:or, [_, _ | _] = types}) do
    proper_list?(types) and
      Enum.all?(types, fn
        :any -> false
        {:or, _} -> false
        type -> valid_type?(type)
      end)
  end

  defp valid_type?(_type), do: false

  defp matches?(_value, :any), do: true
  defp matches?(value, :string), do: is_binary(value)
  defp matches?(value, :integer), do: is_integer(value)
  defp matches?(value, :float), do: is_float(value)
  defp matches?(value, :number), do: is_number(value)
  defp matches?(value, :boolean), do: is_boolean(value)
  defp matches?(value, :atom), do: is_atom(value)
  defp matches?(value, :map), do: is_map(value)
  defp matches?(value, :list), do: proper_list?(value)

  defp matches?(value, {:list, type}),
    do: proper_list?(value) and Enum.all?(value, &matches?(&1, type))

  defp matches?(value, {:one_of, values}), do: Enum.any?(values, &(&1 === value))
  defp matches?(value, {:or, types}), do: Enum.any?(types, &matches?(value, &1))

  defp describe_type({:one_of, values}), do: "be one of #{inspect(values)}"
  defp describe_type({:or, types}), do: Enum.map_join(types, " or ", &describe_type/1)
  defp describe_type(type), do: "be of type #{inspect(type)}"

  defp proper_list?([]), do: true
  defp proper_list?([_ | rest]), do: proper_list?(rest)
  defp proper_list?(_other), do: false

  # Whether a term can be embedded in compiled code by `Macro.escape/1`.
  defp escapable?(term)
       when is_number(term) or is_atom(term) or is_bitstring(term),
       do: true

  defp escapable?([]), do: true
  defp escapable?([head | tail]), do: escapable?(head) and escapable?(tail)
  defp escapable?(term) when is_tuple(term), do: term |> Tuple.to_list() |> escapable?()

  defp escapable?(term) when is_map(term),
    do: term |> Map.to_list() |> Enum.all?(fn {k, v} -> escapable?(k) and escapable?(v) end)

  defp escapable?(_term), do: false

  defp compile_error!(module, text) do
    raise ArgumentError, "#{inspect(module)}: #{text}"
  end

  defp prop_error!(module, name, text) do
    compile_error!(module, "prop #{inspect(name)}: #{text}")
  end

  defp error(path, field, reason, prop, text) do
    %{
      path: path,
      field: field,
      reason: reason,
      prop: prop,
      message: "widget at path #{inspect(path)}: #{text}"
    }
  end
end
