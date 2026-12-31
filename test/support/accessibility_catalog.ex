defmodule LiveViewNative.UI.AccessibilityCatalog.Entry do
  @moduledoc false
  # One audited state of one core widget (docs/adr/R-035.md, D1).
  #
  #   * `module` - a module of `LiveViewNative.UI.Widgets.core/0`;
  #   * `state` - the state name, unique per module;
  #   * `tree` - the widget inside the smallest valid parent it needs;
  #   * `target` - the id of the audited widget in `tree`;
  #   * `expect` - keyword for `LiveViewNative.UI.Test.assert_widget/2`
  #     (`role`, `name`, `value`, `state`), checked on the TestRenderer;
  #   * `decorative` - the target must be hidden in
  #     `LiveViewNative.UI.TestRenderer.accessibility/1` (1.1.1);
  #   * `exposed` - `false` for a widget that renders nothing in this state
  #     (a closed `Dialog`, `BottomSheet` or server-mode `Tooltip`), so it
  #     has no node in `accessibility/1` and `expect` must be `[]`;
  #   * `color_only` - the state this one differs from only in color, so
  #     the HTML of both must differ in a non-color way (1.4.1);
  #   * `live` - steps `{helper, args, expect_after}` run in
  #     `LiveViewNativeTest.UI.AuditAppLive`, `expect_after` a keyword for
  #     `assert_widget/2` on `target` (may be `[]`).
  @enforce_keys [:module, :state, :tree, :target]
  defstruct [
    :module,
    :state,
    :tree,
    :target,
    expect: [],
    decorative: false,
    exposed: true,
    color_only: nil,
    live: nil
  ]

  @type t :: %__MODULE__{
          module: module(),
          state: atom(),
          tree: LiveViewNative.UI.Widget.t(),
          target: String.t(),
          expect: keyword(),
          decorative: boolean(),
          exposed: boolean(),
          color_only: atom() | nil,
          live: [{atom(), list(), keyword()}] | nil
        }
end

defmodule LiveViewNative.UI.AccessibilityCatalog do
  @moduledoc false
  # Test-only state catalog of every core widget (docs/adr/R-035.md, D1).
  # One function clause per module of `Widgets.core/0`; each returns the
  # named states of that widget, with "every state" as listed in the
  # ticket's Scope item 1: one entry per value of every prop that changes
  # role, name, value, state, visibility or bound events. Layout-only props
  # get one entry per widget. Trees follow the snapshot fixtures under
  # `test/fixtures/html_renderer/**` and the `test/support/ui_*_screens.ex`
  # trees; they are copied, not called, so this module depends on no test
  # module.

  alias LiveViewNative.UI.{Action, Widget, Widgets}
  alias LiveViewNative.UI.Action.Keymap
  alias LiveViewNative.UI.AccessibilityCatalog.Entry

  @doc "Every entry, in `Widgets.core/0` order."
  @spec entries() :: [Entry.t()]
  def entries, do: Enum.flat_map(Widgets.core(), &entries/1)

  @doc "The entries of one module."
  @spec entries(module()) :: [Entry.t()]
  def entries(module) do
    module
    |> build()
    |> Enum.map(fn {state, target, tree, opts} ->
      struct!(Entry, [module: module, state: state, target: target, tree: tree] ++ opts)
    end)
  end

  @doc "The entry of `module` named `state`; raises when there is none."
  @spec entry!(module(), atom()) :: Entry.t()
  def entry!(module, state) do
    Enum.find(entries(module), &(&1.state == state)) ||
      raise ArgumentError, "no catalog entry #{inspect(module)} #{inspect(state)}"
  end

  @doc "The ticket's shape: `{state_name, tree}` for one module."
  @spec states(module()) :: [{atom(), Widget.t()}]
  def states(module), do: Enum.map(entries(module), &{&1.state, &1.tree})

  @doc "The set of modules the entries cover."
  @spec modules([Entry.t()]) :: MapSet.t(module())
  def modules(entries), do: MapSet.new(entries, & &1.module)

  @doc """
  One message per core module with no entry and per entry module that is
  not in `core`. `[]` when the catalog covers exactly `core`.
  """
  @spec coverage_errors([Entry.t()], [module()]) :: [String.t()]
  def coverage_errors(entries, core) do
    covered = modules(entries)
    core_set = MapSet.new(core)

    missing =
      for module <- core, not MapSet.member?(covered, module) do
        "#{inspect(module)} has no catalog entry"
      end

    extra =
      for %Entry{module: module, state: state} <- entries,
          not MapSet.member?(core_set, module),
          uniq: true do
        "catalog state #{inspect(state)} names #{inspect(module)}, which is not in Widgets.core/0"
      end

    missing ++ extra
  end

  @doc """
  Every action string `tree` names: the `action` prop and every prop whose
  name ends in `_action` (`delete_action`, the gesture part actions).
  """
  @spec actions(Widget.t()) :: [String.t()]
  def actions(tree), do: tree |> collect_actions([]) |> Enum.uniq() |> Enum.sort()

  defp collect_actions(%Widget{props: props, children: children}, acc) do
    acc =
      Enum.reduce(props, acc, fn {key, value}, acc ->
        name = Atom.to_string(key)

        if is_binary(value) and (name == "action" or String.ends_with?(name, "_action")),
          do: [value | acc],
          else: acc
      end)

    Enum.reduce(children, acc, &collect_actions/2)
  end

  defp collect_actions(_text, acc), do: acc

  @doc """
  A keymap that gives every action the entry's tree names a distinct
  hotkey, `Alt+1`, `Alt+2`, ... in sorted order; `nil` when the tree names
  none. These keys are neither control keys nor text-editing keys, so they
  cannot cause a false `:hotkey_conflict`.
  """
  @spec keymap(Entry.t() | Widget.t()) :: Keymap.t() | nil
  def keymap(%Entry{tree: tree}), do: keymap(tree)

  def keymap(%Widget{} = tree) do
    case actions(tree) do
      [] ->
        nil

      actions ->
        {:ok, keymap} =
          actions
          |> Enum.with_index(1)
          |> Enum.map(fn {action, i} ->
            Action.new!(
              id: String.to_atom(action),
              label: action,
              hotkeys: %{default: "Alt+#{i}"}
            )
          end)
          |> Keymap.new()

        keymap
    end
  end

  @doc "The `aria-keyshortcuts` value `keymap/1` gives the n-th action (1-based)."
  @spec aria(pos_integer()) :: String.t()
  def aria(n), do: "Alt+#{n}"

  # Builders

  defp w(type, attrs, children \\ []), do: Widget.new(type, attrs, children)
  defp text(id, t), do: w("Text", [id: id], [t])
  defp col(children), do: w("Column", [id: "page"], children)
  defp row(children), do: w("Row", [id: "row"], children)
  defp body, do: text("body", "Body")

  defp button(id, label, extra \\ []),
    do: w("Button", [id: id, label: label, events: [on_press: id]] ++ extra)

  defp entry(state, target, tree, opts), do: {state, target, tree, opts}

  # A pressable control: enabled (with a hotkey and a tap step), disabled
  # and enabled without an action.
  defp pressable(type, base, role, name) do
    id = base[:id]
    events = [events: [on_press: "press"]]

    [
      entry(:enabled, id, col([w(type, base ++ events)]),
        expect: [role: role, name: name, state: [disabled: false]],
        live: [{:tap, [id], [state: [disabled: false]]}]
      ),
      entry(:hotkey, id, col([w(type, base ++ [action: "#{id}_act"] ++ events)]),
        expect: [role: role, name: name, state: [disabled: false]],
        live: [{:tap, [id], []}]
      ),
      entry(:disabled, id, col([w(type, base ++ [disabled: true] ++ events)]),
        expect: [role: role, name: name, state: [disabled: true]]
      )
    ]
  end

  # A labelled input with `field`, `error` and `disabled`.
  defp input_states(type, base, role, extra_live) do
    id = base[:id]
    change = [events: [on_change: "change"]]

    [
      entry(:enabled, id, col([w(type, base ++ change)]),
        expect: [role: role, name: base[:label], state: [disabled: false, invalid: false]],
        live: extra_live
      ),
      entry(:disabled, id, col([w(type, base ++ [disabled: true] ++ change)]),
        expect: [role: role, state: [disabled: true]]
      ),
      entry(:invalid, id, col([w(type, base ++ [error: "Fix this field"] ++ change)]),
        expect: [
          role: role,
          state: [disabled: false, invalid: true],
          description: "Fix this field"
        ],
        color_only: :enabled
      )
    ]
  end

  defp item(value, opts \\ []),
    do:
      w(
        "NavigationItem",
        [id: "nav-#{value}", label: String.capitalize(value), value: value] ++ opts
      )

  defp tab(value, opts \\ []),
    do: w("Tab", [id: "tab-#{value}", label: String.capitalize(value), value: value] ++ opts)

  defp tab_bar(props, tabs \\ [tab("profile"), tab("security")]) do
    col([
      w(
        "TabBar",
        [id: "tabs", label: "Sections", panel: "panel", events: [on_select: "pick"]] ++ props,
        tabs
      ),
      w("Column", [id: "panel"], [body()])
    ])
  end

  defp bottom(props, items \\ [item("home"), item("files")]),
    do:
      w(
        "BottomNavigationBar",
        [id: "bottom", label: "Main", events: [on_select: "pick"]] ++ props,
        items
      )

  defp menu,
    do: w("IconButton", id: "menu", icon: "menu", label: "Menu", events: [on_press: "open_menu"])

  defp drawer(props, items \\ [item("home"), item("files")]) do
    col([
      menu(),
      w(
        "Drawer",
        [
          id: "drawer",
          label: "Menu",
          opener: "menu",
          events: [on_select: "pick", on_close: "close"]
        ] ++
          props,
        items
      )
    ])
  end

  defp dialog(open, actions) do
    col([
      button("delete", "Delete"),
      w(
        "Dialog",
        [
          id: "confirm",
          title: "Delete file?",
          open: open,
          opener: "delete",
          events: [on_result: "answer", on_dismiss: "close"]
        ],
        [text("confirm-body", "The file is removed for good.") | actions]
      )
    ])
  end

  defp dialog_actions(extra),
    do: [
      w("DialogAction", id: "cancel", label: "Cancel", value: "cancel"),
      w("DialogAction", [id: "ok", label: "Delete", value: "delete"] ++ extra)
    ]

  defp sheet(open) do
    col([
      button("more", "More"),
      w(
        "BottomSheet",
        [
          id: "options",
          title: "Options",
          open: open,
          opener: "more",
          events: [on_dismiss: "close"]
        ],
        [button("rename", "Rename")]
      )
    ])
  end

  defp snackbar(extra) do
    col([
      w(
        "Snackbar",
        [id: "saved", message: "Saved", events: [on_action: "undo", on_dismiss: "close"]] ++ extra
      )
    ])
  end

  defp gesture(props, child \\ text("msg", "Ada: see you at 5")),
    do: col([w("GestureDetector", [id: "gd", label: "Message from Ada"] ++ props, [child])])

  @gesture_events [
    on_tap: "open",
    on_double_tap: "like",
    on_long_press: "menu",
    on_swipe_left: "archive",
    on_swipe_right: "pin",
    on_swipe_up: "refresh",
    on_swipe_down: "hide"
  ]

  @gesture_labels [
    double_tap_label: "Like",
    long_press_label: "More actions",
    swipe_left_label: "Archive",
    swipe_right_label: "Pin",
    swipe_up_label: "Refresh",
    swipe_down_label: "Hide"
  ]

  defp progress(type, id, label, extra),
    do: col([w(type, [id: id, label: label] ++ extra)])

  defp form(changeset, extra \\ []) do
    col([
      w(
        "Form",
        [
          id: "signup",
          label: "Sign up",
          submit_label: "Send",
          changeset: changeset,
          events: [on_submit: "save"]
        ] ++ extra,
        [w("TextField", id: "email", label: "Email", events: [on_change: "email"])]
      )
    ])
  end

  # Layout-only widgets: one state each, the role they expose.
  defp generic(id, tree), do: [entry(:default, id, tree, expect: [role: :generic])]

  # Clauses, in `Widgets.core/0` order.

  defp build(Widgets.Column), do: generic("page", col([body()]))
  defp build(Widgets.Row), do: generic("row", col([row([body()])]))

  defp build(Widgets.Text) do
    [entry(:default, "t", col([text("t", "Hello")]), expect: [role: :text, name: "Hello"])]
  end

  defp build(Widgets.Button) do
    pressable("Button", [id: "save", label: "Save"], :button, "Save") ++
      [
        entry(:outlined, "save", col([button("save", "Save", variant: :outlined)]),
          expect: [role: :button, name: "Save", state: [disabled: false]]
        )
      ]
  end

  defp build(Widgets.Container),
    do: generic("box", col([w("Container", [id: "box", padding: 8], [body()])]))

  defp build(Widgets.Padding),
    do: generic("pad", col([w("Padding", [id: "pad", padding: :m], [body()])]))

  defp build(Widgets.Center), do: generic("center", col([w("Center", [id: "center"], [body()])]))
  defp build(Widgets.Align), do: generic("align", col([w("Align", [id: "align"], [body()])]))

  defp build(Widgets.SizedBox),
    do: generic("sized", col([w("SizedBox", [id: "sized", width: 100], [body()])]))

  defp build(Widgets.Spacer) do
    [
      entry(:default, "gap", col([row([body(), w("Spacer", id: "gap"), text("end", "End")])]),
        decorative: true
      )
    ]
  end

  defp build(Widgets.Expanded),
    do: generic("grow", col([row([w("Expanded", [id: "grow"], [body()])])]))

  defp build(Widgets.Flexible),
    do: generic("flex", col([row([w("Flexible", [id: "flex"], [body()])])]))

  defp build(Widgets.Stack) do
    generic("stack", col([w("Stack", [id: "stack"], [body()])]))
  end

  defp build(Widgets.Positioned) do
    generic(
      "pos",
      col([
        w("Stack", [id: "stack"], [
          body(),
          w("Positioned", [id: "pos", top: 0], [text("badge", "New")])
        ])
      ])
    )
  end

  defp build(Widgets.Wrap), do: generic("wrap", col([w("Wrap", [id: "wrap"], [body()])]))

  defp build(Widgets.ScrollView) do
    [
      entry(
        :default,
        "scroll",
        col([w("ScrollView", [id: "scroll", label: "Notes", height: 240], [body()])]),
        expect: [role: :group, name: "Notes"]
      )
    ]
  end

  defp build(Widgets.ListView) do
    [
      entry(
        :static,
        "list",
        col([
          w("ListView", [id: "list", label: "Notes"], [text("n1", "Milk"), text("n2", "Bread")])
        ]),
        expect: [role: :list, name: "Notes"]
      ),
      entry(
        :selectable,
        "list",
        col([
          w("ListView", [id: "list", label: "Notes", events: [on_select: "open"]], [
            text("n1", "Milk"),
            text("n2", "Bread")
          ])
        ]),
        expect: [role: :list, name: "Notes"],
        live: [{:select_item, ["list", "n1"], [role: :list]}]
      ),
      entry(
        :stream,
        "list",
        col([
          w("ListView", id: "list", label: "Notes", stream: "notes", events: [on_select: "open"])
        ]),
        expect: [role: :list, name: "Notes"]
      )
    ]
  end

  defp build(Widgets.GridView) do
    tiles = [text("g1", "Red"), text("g2", "Blue")]

    [
      entry(
        :fixed_columns,
        "grid",
        col([w("GridView", [id: "grid", label: "Colors", columns: 2], tiles)]),
        expect: [role: :list, name: "Colors"]
      ),
      entry(
        :auto_columns,
        "grid",
        col([w("GridView", [id: "grid", label: "Colors", max_item_extent: 160], tiles)]),
        expect: [role: :list, name: "Colors"]
      )
    ]
  end

  defp build(Widgets.Adaptive) do
    generic("adaptive", adaptive_tree())
  end

  defp build(Widgets.AdaptiveLayout) do
    generic("compact", adaptive_tree())
  end

  defp build(Widgets.SafeArea), do: generic("safe", col([w("SafeArea", [id: "safe"], [body()])]))

  defp build(Widgets.RichText) do
    [
      entry(
        :default,
        "rich",
        col([
          w("RichText", [id: "rich"], [
            "Read the ",
            w("Span", [id: "b", weight: :bold], ["terms"])
          ])
        ]),
        expect: [role: :text, name: "Read the terms"]
      )
    ]
  end

  defp build(Widgets.Span) do
    [
      entry(
        :default,
        "b",
        col([
          w("RichText", [id: "rich"], ["Read the ", w("Span", [id: "b", italic: true], ["terms"])])
        ]),
        expect: [role: :generic]
      )
    ]
  end

  defp build(Widgets.Image) do
    [
      entry(
        :labelled,
        "logo",
        col([w("Image", id: "logo", asset: "images/logo.png", alt: "Logo")]),
        expect: [role: :image, name: "Logo"]
      ),
      entry(
        :decorative,
        "logo",
        col([w("Image", id: "logo", asset: "images/logo.png", decorative: true)]),
        decorative: true
      )
    ]
  end

  defp build(Widgets.Icon) do
    [
      entry(:labelled, "ico", col([w("Icon", id: "ico", name: "home", label: "Home")]),
        expect: [role: :image, name: "Home"]
      ),
      entry(:decorative, "ico", col([w("Icon", id: "ico", name: "home", decorative: true)]),
        decorative: true
      )
    ]
  end

  defp build(Widgets.ElevatedButton),
    do: pressable("ElevatedButton", [id: "go", label: "Go"], :button, "Go")

  defp build(Widgets.TextButton),
    do: pressable("TextButton", [id: "more", label: "More"], :button, "More")

  defp build(Widgets.OutlinedButton),
    do: pressable("OutlinedButton", [id: "skip", label: "Skip"], :button, "Skip")

  defp build(Widgets.IconButton),
    do: pressable("IconButton", [id: "del", icon: "delete", label: "Delete"], :button, "Delete")

  defp build(Widgets.FloatingActionButton) do
    pressable("FloatingActionButton", [id: "fab", icon: "add", label: "New"], :button, "New") ++
      [
        entry(
          :extended,
          "fab",
          col([
            w("FloatingActionButton",
              id: "fab",
              icon: "add",
              label: "New",
              extended: true,
              events: [on_press: "new"]
            )
          ]),
          expect: [role: :button, name: "New", state: [disabled: false]],
          live: [{:tap, ["fab"], []}]
        )
      ]
  end

  defp build(Widgets.TextField) do
    base = [id: "email", label: "Email"]
    events = [events: [on_change: "change", on_submit: "submit"]]

    input_states("TextField", base, :textbox, [
      {:enter_text, ["email", "ada@example.com"], [value: "ada@example.com"]}
    ]) ++
      [
        entry(
          :masked,
          "pin",
          col([w("TextField", [id: "pin", label: "PIN", obscure: true] ++ events)]),
          expect: [role: :textbox, name: "PIN", value: ""],
          live: [
            {:enter_text, ["pin", "1234"], [value: "1234"]},
            {:submit_text, ["pin"], [value: "1234"]}
          ]
        ),
        entry(
          :filled,
          "email",
          col([w("TextField", base ++ [value: "ada@example.com"] ++ events)]),
          expect: [role: :textbox, value: "ada@example.com"]
        )
      ]
  end

  defp build(Widgets.Checkbox) do
    base = [id: "terms", label: "Accept terms"]

    input_states("Checkbox", base, :checkbox, [{:toggle, ["terms"], [state: [checked: true]]}]) ++
      [
        entry(
          :checked,
          "terms",
          col([w("Checkbox", base ++ [checked: true, events: [on_change: "change"]])]),
          expect: [role: :checkbox, state: [checked: true]],
          live: [{:toggle, ["terms"], [state: [checked: false]]}]
        ),
        entry(
          :hotkey,
          "terms",
          col([w("Checkbox", base ++ [action: "terms_act", events: [on_change: "change"]])]),
          expect: [role: :checkbox, state: [checked: false]]
        )
      ]
  end

  defp build(Widgets.Switch) do
    base = [id: "wifi", label: "Wi-Fi"]

    input_states("Switch", base, :switch, [{:toggle, ["wifi"], [state: [checked: true]]}]) ++
      [
        entry(
          :on,
          "wifi",
          col([w("Switch", base ++ [checked: true, events: [on_change: "change"]])]),
          expect: [role: :switch, state: [checked: true]],
          color_only: :enabled,
          live: [{:toggle, ["wifi"], [state: [checked: false]]}]
        ),
        entry(
          :hotkey,
          "wifi",
          col([w("Switch", base ++ [action: "wifi_act", events: [on_change: "change"]])]),
          expect: [role: :switch, state: [checked: false]]
        )
      ]
  end

  defp build(Widgets.Radio) do
    other =
      w("Radio",
        id: "size-l",
        label: "Large",
        group: "size",
        value: "l",
        events: [on_change: "change"]
      )

    radio = fn extra ->
      col([w("Radio", [id: "size-s", label: "Small", group: "size", value: "s"] ++ extra), other])
    end

    change = [events: [on_change: "change"]]

    [
      entry(:enabled, "size-s", radio.(change),
        expect: [
          role: :radio,
          name: "Small",
          state: [checked: false, disabled: false, invalid: false]
        ],
        live: [{:toggle, ["size-s"], [state: [checked: true]]}]
      ),
      entry(:checked, "size-s", radio.([checked: true] ++ change),
        expect: [role: :radio, state: [checked: true]]
      ),
      entry(:disabled, "size-s", radio.([disabled: true] ++ change),
        expect: [role: :radio, state: [disabled: true]]
      ),
      entry(:invalid, "size-s", radio.([error: "Pick a size"] ++ change),
        expect: [role: :radio, state: [invalid: true]],
        color_only: :enabled
      ),
      entry(:hotkey, "size-s", radio.([action: "small_act"] ++ change),
        expect: [role: :radio, state: [checked: false]]
      )
    ]
  end

  defp build(Widgets.Slider) do
    base = [id: "vol", label: "Volume"]
    change = [events: [on_change: "change"]]

    input_states("Slider", base ++ [value: 40], :slider, [{:set_value, ["vol", 60], [value: 60]}]) ++
      [
        entry(:value_min, "vol", col([w("Slider", base ++ [value: 0] ++ change)]),
          expect: [role: :slider, value: 0]
        ),
        entry(
          :value_mid,
          "vol",
          col([w("Slider", base ++ [value: 50, value_text: "50 %"] ++ change)]),
          expect: [role: :slider, value: 50]
        ),
        entry(:value_max, "vol", col([w("Slider", base ++ [value: 100] ++ change)]),
          expect: [role: :slider, value: 100],
          live: [{:set_value, ["vol", 0], [value: 0]}]
        )
      ]
  end

  defp build(Widgets.Dropdown) do
    options = [
      w("DropdownItem", id: "opt-a", label: "Apple", value: "a"),
      w("DropdownItem", id: "opt-b", label: "Banana", value: "b")
    ]

    base = [id: "fruit", label: "Fruit", placeholder: "Choose"]
    change = [events: [on_change: "change"]]
    dd = fn extra -> col([w("Dropdown", base ++ extra ++ change, options)]) end

    [
      entry(:enabled, "fruit", dd.([]),
        expect: [role: :combobox, name: "Fruit", state: [disabled: false, invalid: false]],
        live: [{:set_value, ["fruit", "b"], [value: "b"]}]
      ),
      entry(:value, "fruit", dd.(value: "a"), expect: [role: :combobox, value: "a"]),
      entry(:disabled, "fruit", dd.(disabled: true),
        expect: [role: :combobox, state: [disabled: true]]
      ),
      entry(:invalid, "fruit", dd.(error: "Pick a fruit"),
        expect: [role: :combobox, state: [invalid: true]],
        color_only: :enabled
      )
    ]
  end

  defp build(Widgets.DropdownItem) do
    dd = fn extra ->
      col([
        w("Dropdown", [id: "fruit", label: "Fruit", events: [on_change: "change"]], [
          w("DropdownItem", [id: "opt-a", label: "Apple", value: "a"] ++ extra),
          w("DropdownItem", id: "opt-b", label: "Banana", value: "b")
        ])
      ])
    end

    [
      entry(:enabled, "opt-a", dd.([]),
        expect: [role: :option, name: "Apple", state: [disabled: false]]
      ),
      entry(:disabled, "opt-a", dd.(disabled: true),
        expect: [role: :option, state: [disabled: true]]
      )
    ]
  end

  defp build(Widgets.DatePicker) do
    base = [id: "start", label: "Start date"]

    input_states("DatePicker", base, :textbox, [
      {:enter_text, ["start", "2026-12-31"], [value: "2026-12-31"]}
    ]) ++
      [
        entry(
          :filled,
          "start",
          col([w("DatePicker", base ++ [value: "2026-01-02", events: [on_change: "change"]])]),
          expect: [role: :textbox, value: "2026-01-02"]
        )
      ]
  end

  defp build(Widgets.Form) do
    [
      entry(:valid, "signup", form(%{valid?: true, errors: [], action: nil}),
        expect: [role: :form, name: "Sign up"],
        live: [{:submit_form, ["signup"], [role: :form]}]
      ),
      entry(
        :invalid,
        "signup",
        form(%{valid?: false, errors: [email: "can't be blank"], action: :validate}),
        expect: [role: :form, name: "Sign up"]
      ),
      entry(:hotkey, "signup", form(%{valid?: true, errors: [], action: nil}, action: "send_act"),
        expect: [role: :form, name: "Sign up"]
      )
    ]
  end

  defp build(Widgets.Theme) do
    for brightness <- [:light, :dark, :inherit] do
      entry(brightness, "th", col([w("Theme", [id: "th", brightness: brightness], [body()])]),
        expect: [role: :generic]
      )
    end
  end

  defp build(Widgets.Scaffold) do
    generic(
      "scaffold",
      w("Scaffold", [id: "scaffold"], [
        w("AppBar", [id: "bar", title: "Settings"], []),
        w("Column", [id: "main"], [body()])
      ])
    )
  end

  defp build(Widgets.AppBar) do
    [
      entry(
        :default,
        "bar",
        w("Scaffold", [id: "scaffold"], [
          w("AppBar", [id: "bar", title: "Settings"], [menu()]),
          w("Column", [id: "main"], [body()])
        ]),
        expect: [role: :banner, name: "Settings"]
      )
    ]
  end

  defp build(Widgets.TabBar) do
    [
      entry(:selected, "tabs", tab_bar(selected: "profile"),
        expect: [role: :tablist, name: "Sections"],
        live: [{:select_item, ["tabs", "security"], [role: :tablist]}]
      ),
      entry(:none_selected, "tabs", tab_bar([]), expect: [role: :tablist, name: "Sections"])
    ]
  end

  defp build(Widgets.Tab) do
    [
      entry(:selected, "tab-profile", tab_bar(selected: "profile"),
        expect: [role: :tab, name: "Profile", state: [selected: true, disabled: false]]
      ),
      entry(:not_selected, "tab-profile", tab_bar(selected: "security"),
        expect: [role: :tab, name: "Profile", state: [selected: false, disabled: false]],
        color_only: :selected,
        live: [{:select_item, ["tabs", "profile"], [state: [selected: true]]}]
      ),
      entry(
        :disabled,
        "tab-profile",
        tab_bar([selected: "security"], [tab("profile", disabled: true), tab("security")]),
        expect: [role: :tab, state: [disabled: true]]
      ),
      entry(
        :hotkey,
        "tab-profile",
        tab_bar([selected: "security"], [tab("profile", action: "profile_act"), tab("security")]),
        expect: [role: :tab, state: [selected: false]]
      )
    ]
  end

  defp build(Widgets.BottomNavigationBar) do
    [
      entry(:selected, "bottom", col([bottom(selected: "home")]),
        expect: [role: :navigation, name: "Main"],
        live: [{:select_item, ["bottom", "files"], [role: :navigation]}]
      ),
      entry(:none_selected, "bottom", col([bottom([])]),
        expect: [role: :navigation, name: "Main"]
      )
    ]
  end

  defp build(Widgets.Drawer) do
    [
      entry(:open, "drawer", drawer(open: true, selected: "home"),
        expect: [role: :navigation, name: "Menu"],
        live: [{:select_item, ["drawer", "files"], [role: :navigation]}]
      ),
      entry(:closed, "drawer", drawer(open: false),
        expect: [role: :navigation, name: "Menu"],
        live: [{:tap, ["menu"], [props: [open: true]]}]
      )
    ]
  end

  defp build(Widgets.NavigationItem) do
    [
      entry(:current_bottom, "nav-home", col([bottom(selected: "home")]),
        expect: [role: :button, name: "Home", state: [current: true, disabled: false]]
      ),
      entry(:not_current_bottom, "nav-home", col([bottom(selected: "files")]),
        expect: [role: :button, name: "Home", state: [current: false, disabled: false]],
        color_only: :current_bottom,
        live: [{:select_item, ["bottom", "home"], [state: [current: true]]}]
      ),
      entry(
        :disabled_bottom,
        "nav-home",
        col([bottom([selected: "files"], [item("home", disabled: true), item("files")])]),
        expect: [role: :button, state: [disabled: true]]
      ),
      entry(
        :hotkey_bottom,
        "nav-home",
        col([bottom([selected: "files"], [item("home", action: "home_act"), item("files")])]),
        expect: [role: :button, state: [current: false]]
      ),
      entry(:current_drawer, "nav-home", drawer(open: true, selected: "home"),
        expect: [role: :button, name: "Home", state: [current: true]]
      ),
      entry(:not_current_drawer, "nav-home", drawer(open: true, selected: "files"),
        expect: [role: :button, name: "Home", state: [current: false]],
        color_only: :current_drawer
      ),
      entry(
        :disabled_drawer,
        "nav-home",
        drawer([open: true], [item("home", disabled: true), item("files")]),
        expect: [role: :button, state: [disabled: true]]
      )
    ]
  end

  defp build(Widgets.Dialog) do
    [
      entry(:open, "confirm", dialog(true, dialog_actions([])),
        expect: [role: :dialog, name: "Delete file?"],
        live: [{:respond, ["confirm", "delete"], [props: [open: false]]}]
      ),
      entry(:open_dismiss, "confirm", dialog(true, dialog_actions([])),
        expect: [role: :dialog, name: "Delete file?"],
        live: [{:dismiss, ["confirm"], [props: [open: false]]}]
      ),
      entry(:closed, "confirm", dialog(false, dialog_actions([])),
        exposed: false,
        live: [
          {:tap, ["delete"], [props: [open: true]]},
          {:dismiss, ["confirm"], [props: [open: false]]}
        ]
      )
    ]
  end

  defp build(Widgets.DialogAction) do
    [
      entry(:enabled, "ok", dialog(true, dialog_actions([])),
        expect: [role: :button, name: "Delete", state: [disabled: false]],
        live: [{:respond, ["confirm", "delete"], []}]
      ),
      entry(:hotkey, "ok", dialog(true, dialog_actions(action: "confirm_delete")),
        expect: [role: :button, name: "Delete", state: [disabled: false]]
      ),
      entry(:disabled, "ok", dialog(true, dialog_actions(disabled: true)),
        expect: [role: :button, state: [disabled: true]]
      )
    ]
  end

  defp build(Widgets.BottomSheet) do
    [
      entry(:open, "options", sheet(true),
        expect: [role: :dialog, name: "Options"],
        live: [{:dismiss, ["options"], [props: [open: false]]}]
      ),
      entry(:closed, "options", sheet(false),
        exposed: false,
        live: [
          {:tap, ["more"], [props: [open: true]]},
          {:dismiss, ["options"], [props: [open: false]]}
        ]
      )
    ]
  end

  defp build(Widgets.Snackbar) do
    [
      entry(:open, "saved", snackbar(open: true),
        expect: [role: :status, name: "Saved"],
        live: [{:dismiss, ["saved"], [props: [open: false]]}]
      ),
      entry(:open_action, "saved", snackbar(open: true, action_label: "Undo", action: "undo_act"),
        expect: [role: :status, name: "Saved"],
        live: [{:respond, ["saved"], [props: [open: false]]}]
      ),
      entry(:closed, "saved", snackbar(open: false), expect: [role: :status])
    ]
  end

  defp build(Widgets.Tooltip) do
    tip = fn extra ->
      col([
        w("Tooltip", [id: "tip", message: "Removes the file for good"] ++ extra, [
          button("remove", "Remove")
        ])
      ])
    end

    server = [events: [on_dismiss: "hide"]]

    [
      entry(:auto, "tip", tip.([]), expect: [role: :tooltip, name: "Removes the file for good"]),
      entry(:server_open, "tip", tip.([open: true] ++ server),
        expect: [role: :tooltip, name: "Removes the file for good"],
        live: [{:dismiss, ["tip"], [props: [open: false]]}]
      ),
      entry(:server_closed, "tip", tip.([open: false] ++ server), exposed: false)
    ]
  end

  defp build(Widgets.Card) do
    [
      entry(:plain, "card", col([w("Card", [id: "card"], [body()])]), expect: [role: :generic]),
      entry(:labelled, "card", col([w("Card", [id: "card", label: "Profile"], [body()])]),
        expect: [role: :group, name: "Profile"]
      )
    ]
  end

  defp build(Widgets.ListTile) do
    base = [id: "bt", title: "Bluetooth", subtitle: "On"]
    press = [events: [on_press: "toggle_bt"]]
    tile = fn extra -> col([w("ListTile", base ++ extra)]) end

    [
      entry(:static, "bt", tile.([]), expect: [role: :text, name: "Bluetooth"]),
      entry(:pressable, "bt", tile.(press),
        expect: [role: :button, name: "Bluetooth", state: [disabled: false, pressed: false]],
        live: [{:tap, ["bt"], []}]
      ),
      entry(:selected, "bt", tile.([selected: true] ++ press),
        expect: [role: :button, state: [pressed: true]],
        color_only: :pressable
      ),
      entry(:disabled, "bt", tile.([disabled: true] ++ press),
        expect: [role: :button, state: [disabled: true]]
      ),
      entry(:hotkey, "bt", tile.([action: "bt_act"] ++ press),
        expect: [role: :button, name: "Bluetooth", state: [disabled: false]]
      )
    ]
  end

  defp build(Widgets.Divider) do
    [
      entry(:horizontal, "div", col([body(), w("Divider", id: "div"), text("end", "End")]),
        expect: [role: :separator]
      ),
      entry(
        :vertical,
        "div",
        col([row([body(), w("Divider", id: "div", axis: :vertical), text("end", "End")])]),
        expect: [role: :separator]
      ),
      entry(:decorative, "div", col([body(), w("Divider", id: "div", decorative: true)]),
        decorative: true
      )
    ]
  end

  defp build(Widgets.Chip) do
    chip = fn extra -> col([w("Chip", [id: "py", label: "Python"] ++ extra)]) end
    press = [events: [on_press: "tag"]]

    [
      entry(:static, "py", chip.([]), expect: [role: :text, name: "Python"]),
      entry(:pressable, "py", chip.(press),
        expect: [role: :button, name: "Python", state: [disabled: false]],
        live: [{:tap, ["py"], []}]
      ),
      entry(:toggle_off, "py", chip.([selected: false] ++ press),
        expect: [role: :button, state: [pressed: false]],
        live: [{:tap, ["py"], [state: [pressed: true]]}]
      ),
      entry(:toggle_on, "py", chip.([selected: true] ++ press),
        expect: [role: :button, state: [pressed: true]],
        color_only: :toggle_off
      ),
      entry(
        :deletable,
        "py",
        chip.(delete_label: "Remove Python", events: [on_press: "tag", on_delete: "drop"]),
        expect: [role: :button, name: "Python"],
        live: [{:remove, ["py"], []}]
      ),
      entry(
        :hotkey,
        "py",
        chip.(
          action: "tag_act",
          delete_label: "Remove Python",
          delete_action: "drop_act",
          events: [on_press: "tag", on_delete: "drop"]
        ),
        expect: [role: :button, name: "Python"]
      ),
      entry(:disabled, "py", chip.([disabled: true] ++ press),
        expect: [role: :button, state: [disabled: true]]
      )
    ]
  end

  defp build(Widgets.Badge) do
    mail = w("IconButton", id: "mail", icon: "mail", label: "Mail", events: [on_press: "mail"])

    badge = fn extra ->
      col([w("Badge", [id: "mail-badge", label: "New messages"] ++ extra, [mail])])
    end

    [
      entry(:count, "mail-badge", badge.(count: 3), expect: [role: :generic]),
      entry(:over_max, "mail-badge", badge.(count: 150), expect: [role: :generic]),
      entry(:dot, "mail-badge", badge.([]), expect: [role: :generic]),
      entry(:zero, "mail-badge", badge.(count: 0), expect: [role: :generic])
    ]
  end

  defp build(Widgets.Avatar) do
    [
      entry(
        :picture,
        "ava",
        col([w("Avatar", id: "ava", asset: "images/ada.png", label: "Ada Lovelace")]),
        expect: [role: :image, name: "Ada Lovelace"]
      ),
      entry(
        :initials,
        "ava",
        col([w("Avatar", id: "ava", initials: "GH", label: "Grace Hopper")]),
        expect: [role: :image, name: "Grace Hopper"]
      ),
      entry(:decorative, "ava", col([w("Avatar", id: "ava", initials: "GH", decorative: true)]),
        decorative: true
      )
    ]
  end

  defp build(Widgets.LinearProgress), do: progress_states("LinearProgress", "upload", "Upload")
  defp build(Widgets.CircularProgress), do: progress_states("CircularProgress", "spin", "Saving")

  defp build(Widgets.AnimatedContainer) do
    generic("anim", col([w("AnimatedContainer", [id: "anim", padding: 8], [body()])]))
  end

  defp build(Widgets.AnimatedOpacity) do
    fade = fn opacity ->
      col([w("AnimatedOpacity", [id: "fade", opacity: opacity], [button("go", "Go")])])
    end

    [
      entry(:visible, "fade", fade.(1), expect: [role: :generic], live: [{:tap, ["go"], []}]),
      entry(:transparent, "fade", fade.(0), decorative: true)
    ]
  end

  defp build(Widgets.AnimatedSwitcher) do
    switcher = fn child -> col([w("AnimatedSwitcher", [id: "switch"], [child])]) end

    [
      entry(:before, "switch", switcher.(text("step-1", "Step 1")), expect: [role: :generic]),
      entry(:after, "switch", switcher.(text("step-2", "Step 2")), expect: [role: :generic])
    ]
  end

  defp build(Widgets.GestureDetector) do
    all = @gesture_labels ++ [events: @gesture_events]

    [
      entry(:tap_only, "gd", gesture(events: [on_tap: "open"]),
        expect: [role: :button, name: "Message from Ada", state: [disabled: false]],
        live: [{:tap, ["gd"], []}]
      ),
      entry(:all_gestures, "gd", gesture(all),
        expect: [role: :button, name: "Message from Ada", state: [disabled: false]],
        live: [
          {:tap, ["gd"], []},
          {:double_tap, ["gd"], []},
          {:long_press, ["gd"], []},
          {:swipe, ["gd", :left], []}
        ]
      ),
      entry(
        :hotkeys,
        "gd",
        gesture(
          [action: "open_act", double_tap_action: "like_act", swipe_left_action: "archive_act"] ++
            all
        ),
        expect: [role: :button, name: "Message from Ada"]
      ),
      entry(:disabled, "gd", gesture([disabled: true] ++ all),
        expect: [role: :button, state: [disabled: true]]
      ),
      entry(
        :part_disabled,
        "gd",
        gesture([double_tap_disabled: true, long_press_disabled: true] ++ all),
        expect: [role: :button, state: [disabled: false]],
        live: [{:swipe, ["gd", :right], []}]
      ),
      entry(
        :group,
        "gd",
        gesture(long_press_label: "More actions", events: [on_long_press: "menu"]),
        expect: [role: :group, name: "Message from Ada"],
        live: [{:long_press, ["gd"], []}]
      )
    ]
  end

  defp adaptive_tree do
    col([
      w("Adaptive", [id: "adaptive"], [
        w("AdaptiveLayout", [id: "compact"], [text("narrow", "Narrow")]),
        w("AdaptiveLayout", [id: "wide", min_width: :medium], [text("wide-text", "Wide")])
      ])
    ])
  end

  defp progress_states(type, id, label) do
    expect = fn value, busy ->
      [role: :progressbar, name: label, value: value, state: [busy: busy]]
    end

    [
      entry(:value_min, id, progress(type, id, label, value: 0), expect: expect.(0, false)),
      entry(:value_mid, id, progress(type, id, label, value: 40, value_text: "40 %"),
        expect: expect.(40, false)
      ),
      entry(:value_max, id, progress(type, id, label, value: 100), expect: expect.(100, false)),
      entry(:indeterminate, id, progress(type, id, label, []), expect: expect.(nil, true))
    ]
  end
end
