defmodule LiveViewNative.UI.Test do
  @moduledoc """
  Widget-level test helpers for UI Apps (`use LiveViewNative.UI.App`).

  A test names widgets by `id` and checks them by type, text, props and
  accessibility semantics. It does not use CSS selectors or `phx-*`
  attributes. So the test stays valid for every renderer, not only for the
  HTML that `LiveViewNative.UI.HTMLRenderer` produces today. See
  `docs/adr/R-010.md`.

  ## Setup

  Add `use LiveViewNative.UI.Test` to the test module. Do not use
  `import LiveViewNative.UI.Test`: `Kernel.tap/2` is imported by default,
  so a plain import makes every `tap/2` call an ambiguous-call compile
  error. `use` imports this module and excludes `Kernel.tap/2`. Call
  `Kernel.tap/2` qualified if you still need it.

  ## Example

      defmodule MyAppWeb.CounterTest do
        use ExUnit.Case
        use LiveViewNative.UI.Test

        import Phoenix.ConnTest
        import Phoenix.LiveViewTest

        @endpoint MyAppWeb.Endpoint

        test "tapping + increments the count" do
          {:ok, view, _html} = live(build_conn(), "/ui/counter")

          assert_widget(view, id: "count", role: :text, name: "0")
          assert_widget(view, id: "inc", role: :button, name: "+", state: [disabled: false])

          view
          |> tap("inc")
          |> assert_widget(id: "count", text: "1")
        end
      end

  ## Targets

  Every helper takes a target as its first argument:

    * a `%Phoenix.LiveViewTest.View{}` of a LiveView that uses
      `LiveViewNative.UI.App`. The helpers see the same tree the app renders
      and decodes events against: validated, with prop defaults filled in,
      with disabled actions applied and with only the chosen layout of each
      `Adaptive` (change the screen size with `set_environment/2`). Every
      helper works on it.
      `assert_accessible/2` and `accessibility_problems/2` also use the
      app's `:widgets` and the keymap from its
      `c:LiveViewNative.UI.App.keymap/1`, and take no options.
    * a `%LiveViewNative.UI.TestRenderer{}` state. `find/2`,
      `assert_widget/2`, `assert_accessible/2` and `accessibility_problems/2`
      work on it, and they see `LiveViewNative.UI.TestRenderer.tree/1`: the
      tree as given to `LiveViewNative.UI.TestRenderer.render/2`, without
      defaults, with only the chosen layout of each `Adaptive`. The
      accessibility checks need the state's `:defs`. A renderer state has
      no app, so the hotkey checks run only with the `keymap:` option (a
      `%LiveViewNative.UI.Action.Keymap{}` or `nil`, the default). A
      renderer state has no app to receive events, so `tap/2`,
      `enter_text/3`, `toggle/2`, `set_value/3`, `submit_text/2`,
      `submit_form/2`, `dismiss/2` and `respond/2,3` raise `ArgumentError`.

  Any other value raises `ArgumentError`.

  ## Accessibility

    * `tap/2` clicks the rendered element through its `phx-click`. On the
      native `<button>` that `HTMLRenderer` renders, a pointer click, Enter
      and Space fire the same event, so one helper stands for all three
      (WCAG 2.1.1).
    * `select_item/3` clicks the native `<button>` of one `ListView` item
      the same way, and sends the item's `id` as the value.
    * `dismiss/2` clicks the close button of an open `Dialog`,
      `BottomSheet` or `Snackbar`, as Escape or the scrim would, and sends
      the Escape message of a server-mode `Tooltip`. `respond/3` presses a
      `DialogAction` and `respond/2` a `Snackbar`'s action. They refuse a
      closed overlay, one behind an open modal and a disabled action, as the
      server does (`docs/adr/R-031.md`).
    * `toggle/2` clicks a native checkbox, switch or radio, for which a
      browser fires the same `click` on Space and on arrow-key selection.
      `enter_text/3` types into a core `TextField` through its rendered
      `phx-change`, and `submit_text/2` submits its rendered form, as Enter
      does (`docs/adr/R-026.md`). `set_value/3` changes a core `Slider` or
      `Dropdown` through its rendered `phx-change`, as the arrow keys,
      type-ahead or the pointer do, and accepts only values a user could
      choose; `enter_text/3` also types a date into a core `DatePicker`
      (`docs/adr/R-027.md`).
    * `tap/2`, `enter_text/3`, `toggle/2`, `set_value/3` and
      `submit_text/2` refuse a
      widget whose declared `disabled`
      state is `true` and fail with a message that says "disabled". A
      screen reader announces such a control as unavailable, and the server
      ignores events from it (WCAG 4.1.2).
    * `assert_widget/2` checks the `:role`, `:name`, `:value` and `:state`
      that assistive technology is given, from the widget's
      `LiveViewNative.UI.WidgetDef` accessibility declaration through
      `LiveViewNative.UI.TestRenderer.accessibility/1` (WCAG 1.3.1, 4.1.2).
    * `assert_accessible/2` checks a whole tree in one call and raises one
      `ExUnit.AssertionError` that lists every problem.
      `accessibility_problems/2` returns the same problems as maps, so a
      test can match on `:reason`. See "Accessibility checks" below.

  ## Accessibility checks

  `assert_accessible/1` checks only what the tree and keymap encode. It
  does not check contrast, text size, reflow, focus visibility or
  announcements. `docs/accessibility.md` says which WCAG 2.1 AA criteria
  the framework meets, which ones the app must meet, and which tests
  cover the rest (`docs/adr/R-035.md`).

  Words used below:

    * a **control** is a widget node that binds at least one event, or
      whose role is interactive: `:button`, `:link`, `:checkbox`, `:radio`,
      `:switch`, `:slider`, `:textbox`, `:combobox`, `:tab` or `:menuitem`
      (an `:option` is not a control: its `:combobox` is, but its name is
      still checked);
    * a node is **hidden** when its definition is decorative, its
      `hidden:` prop is `true` (for example an `Image` with
      `decorative: true`, see `LiveViewNative.UI.WidgetDef.hidden?/2`), or
      an ancestor is hidden;
    * role, name and state come from
      `LiveViewNative.UI.TestRenderer.accessibility/1`, with prop defaults
      applied, so they match `assert_widget/2`.

  The tree is walked in pre-order. For each node the checks run in this
  order, and one node can get several problems:

  | reason | WCAG | reported when |
  |---|---|---|
  | `:missing_role` | 1.3.1, 4.1.2 | no definition covers the node's type, or the node binds an event that the keyboard-operable table does not list for its role, and its role is not interactive (for example `:text` or `:generic`) |
  | `:missing_name` | 4.1.2 | the node is not hidden, its role is in `LiveViewNative.UI.WidgetDef.name_required_roles/0`, or is `:list`, `:group`, `:tablist`, `:navigation` or `:banner` and its definition declares a name source, and its name is `nil` or blank after `String.trim/1` |
  | `:adjacent_text` | 1.3.1, 2.5.3 | the node is not hidden, takes its name from `:children` or `:text_content`, and has two text children next to each other |
  | `:unreachable` | 2.1.1, 2.4.3 | the node is a control, is hidden (so `LiveViewNative.UI.TestRenderer.focus/2` returns `{:error, :not_focusable}`) and is not disabled; not reported when the only reason is an ancestor hidden per instance (its `hidden:` holds, for example an `AnimatedOpacity` at `opacity: 0`), because that subtree is inert for every input, not only the keyboard (`docs/adr/R-033.md`) |
  | `:pointer_only` | 2.1.1, 2.5.1 | one problem per bound event that no keyboard can trigger for the node's role (table below) |
  | `:hotkey_conflict` | 2.1.4, 2.1.1 | see "Hotkeys" below; checked only when there is a keymap |
  | `:system_shortcut` | 2.1.4 | a declared or remapped hotkey that the OS or a screen reader owns on a platform (`LiveViewNative.UI.Action.Keymap.system_conflicts/1`); checked only when there is a keymap |

  A node without a definition gets only `:missing_role` and, for each
  bound event, `:pointer_only`. Disabled controls are never reported as
  `:unreachable`.

  **Adjacent text is rejected.** `LiveViewNative.UI.HTMLRenderer` reads
  `["Hello", "world"]` as `Helloworld`, while
  `LiveViewNative.UI.TestRenderer.accessibility/1` reports `"Hello world"`.
  Join such texts into one string.

  ### Keyboard-operable events

  A bound event passes `:pointer_only` only for these roles, because each
  platform's native control fires it from a keyboard (Enter or Space for a
  press, arrow keys or typing for a change, Enter in a field for a submit):

  | event | roles |
  |---|---|
  | `:on_press` | `:button`, `:link`, `:menuitem`, `:tab`, `:checkbox`, `:radio`, `:switch` |
  | `:on_change` | `:checkbox`, `:radio`, `:switch`, `:slider`, `:textbox`, `:combobox` |
  | `:on_submit` | `:textbox`, `:combobox`, `:form` |
  | `:on_select` | `:list`, `:tablist`, `:navigation` |
  | `:on_close` | `:navigation` |
  | `:on_result` | `:dialog` |
  | `:on_dismiss` | `:dialog`, `:status`, `:tooltip` |
  | `:on_action` | `:status` |

  `:on_result` on a `:dialog` passes because each `DialogAction` is a
  native button; `:on_dismiss` on a `:dialog` or `:status` because the
  close button is one and Escape sends it, and on a `:tooltip` because
  Escape sends it; `:on_action` on a `:status` because the snackbar's
  action is a native button (`docs/adr/R-031.md`). A closed `Dialog` or
  `BottomSheet` renders nothing, so it and its subtree are not checked,
  and neither is a server-mode `Tooltip` with `open: false` (its child is).

  `:on_select` on a `:tablist` or a `:navigation` passes because each
  `Tab` and `NavigationItem` is a native button, and `:on_close` on a
  `:navigation` (a `Drawer`) because its close button is one and Escape
  sends it (`docs/adr/R-030.md`).

  Any other pair is reported, for example `:on_long_press` on a `:button`.
  `:on_select` on a `:list` passes because each item of a `ListView` is a
  native button on the Web and an activatable row on mobile, so the items
  are the controls and the list needs no interactive role of its own
  (`docs/adr/R-022.md`). `select_item/3` presses such an item.

  ### Hotkeys

  With a keymap, the effective hotkey of every action
  (`LiveViewNative.UI.Action.Keymap.hotkey/3`) is checked on every platform
  of `LiveViewNative.UI.Action.platforms/0`. Disabled actions count, because
  their hotkey stays assigned. `:hotkey_conflict` is reported for:

    * every group of `LiveViewNative.UI.Action.Keymap.conflicts/1`: two
      actions share a hotkey on one platform;
    * an action string that two or more widgets name in their `action`
      prop, so one hotkey would trigger two controls;
    * a hotkey that takes over a key a focused control needs, on any
      platform (the **control keys**): `ArrowUp`, `ArrowDown`, `ArrowLeft`,
      `ArrowRight`, `Home`, `End`, `PageUp`, `PageDown`, `Escape`,
      `Backspace` and `Delete` with no modifier, and `Shift+Space`;
    * only when the tree has a node with role `:textbox` or `:combobox`, a
      hotkey equal to a **text-editing key**:
      * on `:web`, `:windows`, `:linux` and `:android`: `Ctrl+A`, `Ctrl+C`,
        `Ctrl+V`, `Ctrl+X`, `Ctrl+Y`, `Ctrl+Z` and `Ctrl+Shift+Z`;
      * on `:macos` and `:ios`: `Cmd+A`, `Cmd+C`, `Cmd+V`, `Cmd+X`,
        `Cmd+Y`, `Cmd+Z` and `Cmd+Shift+Z`;
      * on every platform: `Shift+ArrowUp`, `Shift+ArrowDown`,
        `Shift+ArrowLeft`, `Shift+ArrowRight`, `Shift+Home` and `Shift+End`.

  Hotkey problems come after all node problems and have `path`, `id` and
  `type` set to `nil`. Shared action strings come first, sorted by the
  string. The others are sorted by platform order, then by
  `LiveViewNative.UI.Action.Hotkey.to_aria/1`.

  `:system_shortcut` (WCAG 2.1.4) comes last: one problem per entry of
  `LiveViewNative.UI.Action.Keymap.system_conflicts/1`, a hotkey such as
  `Alt+F4`, NVDA's `Insert+…` or VoiceOver's `Ctrl+Option+…` that the
  keymap turns off on that platform because the OS or a screen reader owns
  it (`LiveViewNative.UI.Action.SystemShortcuts`). They are sorted by
  platform order, then by declaration order. Remap the hotkey, for example
  to `Mod+Shift+A`, to fix it (`docs/adr/R-064.md`).

  See `docs/adr/R-062.md`.
  """

  alias LiveViewNative.UI.{
    Action,
    App,
    Display,
    HTMLRenderer,
    Navigation,
    Overlay,
    TestRenderer,
    Widget,
    WidgetDef
  }

  alias LiveViewNative.UI.Action.{Hotkey, Keymap, SystemShortcuts}

  @typedoc "What a helper acts on. See \"Targets\" in the module documentation."
  @type target :: %Phoenix.LiveViewTest.View{} | TestRenderer.t()

  @typedoc "Returned unchanged from `tap/2` and `enter_text/3` when the handler redirects."
  @type redirect :: {:error, {:redirect | :live_redirect, map()}}

  @typedoc """
  One problem found by `accessibility_problems/2`. `message` is the line
  `assert_accessible/2` prints; code should match on the other keys.
  Hotkey problems have `path`, `id` and `type` set to `nil`.
  """
  @type problem :: %{
          reason:
            :missing_role
            | :missing_name
            | :adjacent_text
            | :unreachable
            | :pointer_only
            | :hotkey_conflict
            | :system_shortcut,
          path: Widget.path() | nil,
          id: String.t() | nil,
          type: String.t() | nil,
          wcag: [String.t(), ...],
          message: String.t()
        }

  @expectation_keys [:id, :type, :text, :props, :role, :name, :value, :state, :description]
  @accessibility_keys [:role, :name, :value, :state, :description]

  # The checks of `assert_accessible/2` (docs/adr/R-062.md). This is policy
  # kept by hand: a new role or event must be added here. The control roles
  # are shared with the `GestureDetector` child rule (docs/adr/R-034.md, D3).
  @interactive_roles WidgetDef.interactive_roles()

  # The (event, role) pairs a keyboard can trigger on every platform: Enter
  # or Space for a press, arrow keys or typing for a change, Enter in a
  # field for a submit. Any other bound pair is `:pointer_only`.
  # `on_select` on a `:list` (docs/adr/R-022.md, D9): each item is a native
  # button on the Web and an activatable row on mobile, so the list's items
  # are the controls. `on_submit` on a `:form` (docs/adr/R-028.md, D9): a
  # form is submitted by Enter in a field, its native submit button and
  # its hotkey.
  @keyboard_operable %{
    on_press: [:button, :link, :menuitem, :tab, :checkbox, :radio, :switch],
    on_change: [:checkbox, :radio, :switch, :slider, :textbox, :combobox],
    on_submit: [:textbox, :combobox, :form],
    on_select: [:list, :tablist, :navigation],
    on_close: [:navigation],
    # Overlays (docs/adr/R-031.md): every result, action and close control
    # is a native button, and Escape sends `on_dismiss`.
    on_result: [:dialog],
    on_dismiss: [:dialog, :status, :tooltip],
    on_action: [:status],
    # A `GestureDetector`'s tap surface is a button: Enter and Space send
    # `on_tap` (docs/adr/R-034.md). Its other gestures are part events,
    # each pressed through its own native part button.
    on_tap: [:button]
  }

  # Roles whose accessible name is checked when the definition declares a
  # name source, in addition to `WidgetDef.name_required_roles/0`
  # (docs/adr/R-022.md, D9).
  # `:tablist`, `:navigation` and `:banner` name the app structure bars
  # and landmarks (docs/adr/R-030.md).
  @declared_name_roles [:list, :group, :tablist, :navigation, :banner]

  @text_input_roles [:textbox, :combobox]

  # Keys a focused control needs on every platform.
  @control_keys Enum.map(
                  ~w(ArrowUp ArrowDown ArrowLeft ArrowRight Home End PageUp PageDown
                     Escape Backspace Delete Shift+Space),
                  &Hotkey.parse!/1
                )

  # Keys a focused text field needs, per platform: editing shortcuts with
  # Ctrl (Cmd on Apple platforms) and Shift selection keys.
  @text_editing_keys (
                       selection =
                         ~w(Shift+ArrowUp Shift+ArrowDown Shift+ArrowLeft Shift+ArrowRight
                            Shift+Home Shift+End)

                       Map.new(Action.platforms(), fn platform ->
                         modifier = if platform in [:macos, :ios], do: "Cmd", else: "Ctrl"
                         editing = Enum.map(~w(A C V X Y Z Shift+Z), &"#{modifier}+#{&1}")
                         {platform, Enum.map(editing ++ selection, &Hotkey.parse!/1)}
                       end)
                     )

  @reason_wcag %{
    missing_role: ["1.3.1", "4.1.2"],
    missing_name: ["4.1.2"],
    adjacent_text: ["1.3.1", "2.5.3"],
    unreachable: ["2.1.1", "2.4.3"],
    pointer_only: ["2.1.1", "2.5.1"],
    hotkey_conflict: ["2.1.4", "2.1.1"],
    system_shortcut: ["2.1.4"]
  }

  @doc """
  Imports this module without `Kernel.tap/2`.

  Expands to `import Kernel, except: [tap: 2]` and
  `import LiveViewNative.UI.Test`.
  """
  defmacro __using__(_opts) do
    quote do
      import Kernel, except: [tap: 2]
      import LiveViewNative.UI.Test
    end
  end

  @doc """
  Returns the widget whose `id` is `id`, or `nil`.

  Searches the tree in pre-order. A non-binary `id` returns `nil`. Raises
  `ArgumentError` when `target` is not a target (see the module
  documentation).

      assert %LiveViewNative.UI.Widget{children: ["0"]} = find(view, "count")
      refute find(view, "missing")
  """
  @spec find(target(), term()) :: Widget.t() | nil
  def find(target, id) do
    case resolve!(target, "find/2") do
      {:view, _view, _module, tree} ->
        find_in(tree, id)

      {:renderer, state} ->
        case TestRenderer.find(state, id) do
          {:ok, widget} -> widget
          :error -> nil
        end
    end
  end

  @doc """
  Presses the widget with `id`, the way a pointer, Enter or Space would.

  Raises `ExUnit.AssertionError`, without sending anything, when no widget
  has `id`, when the widget's definition does not declare `:on_press` or
  the tree does not bind it, when the widget's declared `disabled` state
  is `true`, or when the widget is inside content hidden from assistive
  technology (`LiveViewNative.UI.WidgetDef.hidden_in_tree?/3`, for example
  an `AnimatedOpacity` with `opacity: 0`), which the app would reject as
  `:inert` (`docs/adr/R-033.md`).

  A widget whose definition declares `:on_tap` and not `:on_press`, such as
  a `LiveViewNative.UI.Widgets.GestureDetector`, is pressed through
  `:on_tap` instead, with the same checks (`docs/adr/R-034.md`, D6).

  Otherwise it clicks the rendered element that carries the widget's
  `on_press` wiring (`[phx-value-lvn_widget="<id>"][phx-value-lvn_event="on_press"]`)
  with `Phoenix.LiveViewTest.render_click/1`, so the rendered wiring is
  exercised and `handle_event/3` receives the same
  `%LiveViewNative.UI.Event{}` as a real click. This is the element with
  the widget's `id`, except for a `Button` that is itself an item of a
  `ListView`, whose `id` is on the list item (`docs/adr/R-022.md`).
  Returns `view`, or the `{:error, {kind, opts}}` tuple of
  `render_click/1` when the handler redirects.

  Raises `ArgumentError` for a `LiveViewNative.UI.TestRenderer` state or
  any other value that is not a UI App view.
  """
  @spec tap(%Phoenix.LiveViewTest.View{}, String.t()) ::
          %Phoenix.LiveViewTest.View{} | redirect()
  def tap(view, id) do
    {view, module, tree} = view_target!(view, "tap/2")
    widget = fetch_widget!(tree, id, "tap/2")
    definition = definition(module, widget.type)
    event = tap_event(definition)

    unless bound?(widget, definition, event) do
      fail!("tap/2: widget #{inspect(id)} (#{widget.type}) has no bound #{event}")
    end

    if disabled?(widget, definition) do
      fail!("tap/2: widget #{inspect(id)} is disabled")
    end

    if WidgetDef.hidden_in_tree?(tree, id, module.__lvn_ui_app__().widgets) do
      fail!(
        "tap/2: widget #{inspect(id)} is inside content hidden from assistive technology " <>
          "(for example an AnimatedOpacity with opacity: 0), so it cannot be pressed"
      )
    end

    view
    |> Phoenix.LiveViewTest.element(
      ~s([phx-value-lvn_widget="#{escape(id)}"][phx-value-lvn_event="#{event}"])
    )
    |> Phoenix.LiveViewTest.render_click()
    |> result(view)
  end

  # The event `tap/2` sends: `:on_tap` for a widget that declares it and
  # not `:on_press`, such as a `GestureDetector` (docs/adr/R-034.md, D6),
  # else `:on_press`.
  defp tap_event(%{events: events})
       when is_map_key(events, :on_tap) and not is_map_key(events, :on_press),
       do: :on_tap

  defp tap_event(_definition), do: :on_press

  @doc """
  Selects the item `item_id` of the `ListView` `list_id`, the way a
  pointer, Enter or Space on the item would.

  `list_id` may also name a `TabBar`, a `BottomNavigationBar` or a
  `Drawer` (`docs/adr/R-030.md`); then `item_id` is the `:value` of one of
  its `Tab`s or `NavigationItem`s, and the bar's `on_select` receives it.
  The item is looked up in the tree first: an unknown value or a disabled
  item fails without sending anything.

  Raises `ExUnit.AssertionError`, without sending anything, when no widget
  has `list_id`, when it is not one of these types, when it does not bind
  `:on_select`, or when the rendered list has no item `item_id`. A stream
  item exists only in the rendered page, so the item is looked up there.

  Otherwise it clicks the item's select button with
  `Phoenix.LiveViewTest.render_click/1`, which sends the button's `value`,
  so `handle_event/3` receives `%LiveViewNative.UI.Event{event:
  :on_select, widget_id: list_id, value: item_id}`, as for a real click.
  Returns `view`, or the redirect tuple as `tap/2` does.

  Raises `ArgumentError` for a `LiveViewNative.UI.TestRenderer` state or
  any other value that is not a UI App view, and when `item_id` is not a
  string.

      view
      |> select_item("notes", "notes-1")
      |> assert_widget(id: "title", text: "Milk")
  """
  @spec select_item(%Phoenix.LiveViewTest.View{}, String.t(), String.t()) ::
          %Phoenix.LiveViewTest.View{} | redirect()
  def select_item(view, list_id, item_id) do
    {view, module, tree} = view_target!(view, "select_item/3")

    unless is_binary(item_id) do
      raise ArgumentError,
            "select_item/3 expects item_id to be a string, got: #{inspect(item_id)}"
    end

    widget = fetch_widget!(tree, list_id, "select_item/3")
    bar? = widget.type in Navigation.bar_types()

    unless widget.type == "ListView" or bar? do
      fail!(
        "select_item/3: widget #{inspect(list_id)} is a #{widget.type}, not a ListView, " <>
          "TabBar, BottomNavigationBar or Drawer"
      )
    end

    unless bound?(widget, definition(module, widget.type), :on_select) do
      fail!("select_item/3: #{widget.type} #{inspect(list_id)} has no bound on_select")
    end

    # A bar's items are in the tree, so they are checked there before
    # anything is sent (docs/adr/R-030.md, D9).
    if bar? do
      case Navigation.check_selection(widget, item_id) do
        :ok ->
          :ok

        {:error, :disabled} ->
          fail!(
            "select_item/3: item #{inspect(item_id)} of #{widget.type} #{inspect(list_id)} " <>
              "is disabled"
          )

        {:error, :invalid_value} ->
          fail!(
            "select_item/3: #{widget.type} #{inspect(list_id)} has no item #{inspect(item_id)}"
          )
      end
    end

    selector =
      ~s([id="#{escape(list_id)}"] button[phx-value-lvn_widget="#{escape(list_id)}"]) <>
        ~s([value="#{escape(item_id)}"])

    unless Phoenix.LiveViewTest.has_element?(view, selector) do
      fail!("select_item/3: #{widget.type} #{inspect(list_id)} has no item #{inspect(item_id)}")
    end

    view
    |> Phoenix.LiveViewTest.element(selector)
    |> Phoenix.LiveViewTest.render_click()
    |> result(view)
  end

  @doc """
  Replaces the text of the widget with `id` with `text`.

  Raises `ArgumentError` when `text` is not a binary, or when `view` is not
  a UI App view. Raises `ExUnit.AssertionError`, without sending anything,
  when no widget has `id`, when the widget does not declare and bind
  `:on_change` with `value: :string`, or when it is disabled.

  Otherwise, for a widget the app defines with a core module (one of
  `LiveViewNative.UI.Widgets.core/0`, such as
  `LiveViewNative.UI.Widgets.TextField`), it types `text` into the
  rendered input with `Phoenix.LiveViewTest.render_change/2`, so the
  rendered `phx-change` wiring is exercised (`docs/adr/R-026.md`). For any
  other widget it sends the widget event wire format (`"lvn_widget"`,
  `"lvn_event" => "on_change"`, `"value" => text`) to the bound handler
  with `Phoenix.LiveViewTest.render_hook/3`. Either way `handle_event/3`
  receives `%LiveViewNative.UI.Event{event: :on_change, value: text}`.
  Returns `view`, or the redirect tuple as `tap/2` does.

  A `LiveViewNative.UI.Widgets.DatePicker` is a text box too: for a date
  field, pass an ISO 8601 date such as `"2027-01-15"`, or `""` to clear
  it (`docs/adr/R-027.md`).
  """
  @spec enter_text(%Phoenix.LiveViewTest.View{}, String.t(), String.t()) ::
          %Phoenix.LiveViewTest.View{} | redirect()
  def enter_text(view, id, text) do
    {view, module, tree} = view_target!(view, "enter_text/3")

    unless is_binary(text) do
      raise ArgumentError, "enter_text/3 expects text to be a string, got: #{inspect(text)}"
    end

    widget = fetch_widget!(tree, id, "enter_text/3")
    definition = definition(module, widget.type)

    unless bound?(widget, definition, :on_change) and
             definition.events.on_change.value == :string do
      fail!(
        "enter_text/3: widget #{inspect(id)} (#{widget.type}) has no bound on_change " <>
          "with a string value"
      )
    end

    if disabled?(widget, definition) do
      fail!("enter_text/3: widget #{inspect(id)} is disabled")
    end

    if core_definition?(module, widget.type) do
      view
      |> Phoenix.LiveViewTest.element(~s([id="#{escape(id)}"]))
      |> Phoenix.LiveViewTest.render_change(%{"value" => text})
      |> result(view)
    else
      view
      |> Phoenix.LiveViewTest.render_hook(widget.events.on_change, __change_params__(id, text))
      |> result(view)
    end
  end

  @doc """
  Toggles the checkbox or switch with `id`, or chooses the radio with
  `id`, the way a click, Space or an arrow key in a radio group would.

  Raises `ExUnit.AssertionError`, without sending anything, when no widget
  has `id`, when the widget's declared role is not `:checkbox`, `:switch`
  or `:radio`, when the definition does not declare `:on_change` or the
  tree does not bind it, or when the widget is disabled.

  Otherwise it clicks the rendered element with the widget's `id` with
  `Phoenix.LiveViewTest.render_click/1`, which runs the rendered wiring, so
  `handle_event/3` receives the same `%LiveViewNative.UI.Event{}` as a real
  click: `value: true` or `false` (the new state) for a checkbox or switch,
  the radio's own `value` for a radio. See `docs/adr/R-026.md`. Returns
  `view`, or the redirect tuple as `tap/2` does.

  Raises `ArgumentError` for a target that is not a UI App view.

      view
      |> toggle("terms")
      |> assert_widget(id: "terms", state: [checked: true])
  """
  @spec toggle(%Phoenix.LiveViewTest.View{}, String.t()) ::
          %Phoenix.LiveViewTest.View{} | redirect()
  def toggle(view, id) do
    {view, module, tree} = view_target!(view, "toggle/2")
    widget = fetch_widget!(tree, id, "toggle/2")
    definition = definition(module, widget.type)

    unless role(definition, widget) in [:checkbox, :switch, :radio] do
      fail!("toggle/2: widget #{inspect(id)} (#{widget.type}) is not a checkbox, switch or radio")
    end

    unless bound?(widget, definition, :on_change) do
      fail!("toggle/2: widget #{inspect(id)} (#{widget.type}) has no bound on_change")
    end

    if disabled?(widget, definition) do
      fail!("toggle/2: widget #{inspect(id)} is disabled")
    end

    view
    |> Phoenix.LiveViewTest.element(~s([id="#{escape(id)}"]))
    |> Phoenix.LiveViewTest.render_click()
    |> result(view)
  end

  @doc """
  Moves the slider with `id` to `value`, or chooses the item whose `value`
  is `value` in the dropdown with `id`, the way a user does with the
  pointer or the keyboard.

  Raises `ExUnit.AssertionError`, without sending anything, in this order:
  when no widget has `id`; when the widget's declared role is not
  `:slider` or `:combobox`; when the definition does not declare
  `:on_change` or the tree does not bind it; when the widget is disabled;
  for a slider, when `value` is not a number or is outside the slider's
  `min..max` (its props, or the definition's defaults); for a dropdown,
  when `value` is not a string or is not the `value` of a `DropdownItem`
  child that is not disabled. So a test can only do what a user can.

  Otherwise, for a widget the app defines with a core module
  (`LiveViewNative.UI.Widgets.Slider` or
  `LiveViewNative.UI.Widgets.Dropdown`), it changes the rendered control
  with `Phoenix.LiveViewTest.render_change/2`, so the rendered
  `phx-change` wiring is exercised (`docs/adr/R-027.md`), and
  `handle_event/3` receives `%LiveViewNative.UI.Event{event: :on_change}`
  with the number or the item value. For any other widget with one of
  these roles, only the type of `value` is checked, and the widget event
  wire format is sent to the bound handler with
  `Phoenix.LiveViewTest.render_hook/3`, as `enter_text/3` does. Returns
  `view`, or the redirect tuple as `tap/2` does.

  Raises `ArgumentError` for a target that is not a UI App view. For a
  `DatePicker`, use `enter_text/3` with an ISO 8601 date.

      view
      |> set_value("volume", 70)
      |> assert_widget(id: "volume", value: 70)
  """
  @spec set_value(%Phoenix.LiveViewTest.View{}, String.t(), number() | String.t()) ::
          %Phoenix.LiveViewTest.View{} | redirect()
  def set_value(view, id, value) do
    {view, module, tree} = view_target!(view, "set_value/3")
    widget = fetch_widget!(tree, id, "set_value/3")
    definition = definition(module, widget.type)
    role = role(definition, widget)

    unless role in [:slider, :combobox] do
      fail!("set_value/3: widget #{inspect(id)} (#{widget.type}) is not a slider or dropdown")
    end

    unless bound?(widget, definition, :on_change) do
      fail!("set_value/3: widget #{inspect(id)} (#{widget.type}) has no bound on_change")
    end

    if disabled?(widget, definition) do
      fail!("set_value/3: widget #{inspect(id)} is disabled")
    end

    core? = core_definition?(module, widget.type)
    check_value!(role, widget, definition, value, core?)

    if core? do
      view
      |> Phoenix.LiveViewTest.element(~s([id="#{escape(id)}"]))
      |> Phoenix.LiveViewTest.render_change(%{"value" => to_string(value)})
      |> result(view)
    else
      view
      |> Phoenix.LiveViewTest.render_hook(
        widget.events.on_change,
        __change_params__(id, to_string(value))
      )
      |> result(view)
    end
  end

  # The value checks of `set_value/3` (docs/adr/R-027.md, D6). The range
  # and item checks read the core prop and child names, so they run only
  # for a core definition.
  defp check_value!(:slider, widget, definition, value, core?) do
    unless is_number(value) do
      fail!("set_value/3: slider #{inspect(widget.id)} takes a number, got: #{inspect(value)}")
    end

    if core? do
      min = prop_or_default(widget, definition, :min)
      max = prop_or_default(widget, definition, :max)

      unless value >= min and value <= max do
        fail!(
          "set_value/3: slider #{inspect(widget.id)} value #{inspect(value)} is outside " <>
            "#{min}..#{max}"
        )
      end
    end

    :ok
  end

  defp check_value!(:combobox, widget, _definition, value, core?) do
    unless is_binary(value) do
      fail!(
        "set_value/3: dropdown #{inspect(widget.id)} takes an item value string, got: " <>
          inspect(value)
      )
    end

    enabled? =
      Enum.any?(widget.children, fn
        %Widget{type: "DropdownItem", props: props} ->
          Map.get(props, :value) == value and Map.get(props, :disabled) != true

        _other ->
          false
      end)

    if core? and not enabled? do
      fail!(
        "set_value/3: dropdown #{inspect(widget.id)} value #{inspect(value)} is not an " <>
          "enabled item of the dropdown"
      )
    end

    :ok
  end

  defp prop_or_default(%Widget{props: props}, definition, name) do
    case Map.get(props, name) do
      nil ->
        case Enum.find(definition.props, &(&1.name == name)) do
          %{has_default: true, default: default} -> default
          _none -> nil
        end

      value ->
        value
    end
  end

  @doc """
  Presses Enter in the text field with `id`, the way a user submits it.

  Raises `ExUnit.AssertionError`, without sending anything, when no widget
  has `id`, when the widget's declared role is not `:textbox`, when the
  definition does not declare `:on_submit` or the tree does not bind it, or
  when the widget is disabled.

  Otherwise it submits the rendered form that holds the field with
  `Phoenix.LiveViewTest.render_submit/1`, so the rendered `phx-submit`
  wiring is exercised and `handle_event/3` receives
  `%LiveViewNative.UI.Event{event: :on_submit, value: text}`, where `text`
  is the field's current `value`. See `docs/adr/R-026.md`. Returns `view`,
  or the redirect tuple as `tap/2` does.

  Raises `ArgumentError` for a target that is not a UI App view.

      view
      |> enter_text("name", "Ann")
      |> submit_text("name")
  """
  @spec submit_text(%Phoenix.LiveViewTest.View{}, String.t()) ::
          %Phoenix.LiveViewTest.View{} | redirect()
  def submit_text(view, id) do
    {view, module, tree} = view_target!(view, "submit_text/2")
    widget = fetch_widget!(tree, id, "submit_text/2")
    definition = definition(module, widget.type)

    unless role(definition, widget) == :textbox do
      fail!("submit_text/2: widget #{inspect(id)} (#{widget.type}) is not a text field")
    end

    unless bound?(widget, definition, :on_submit) do
      fail!("submit_text/2: widget #{inspect(id)} (#{widget.type}) has no bound on_submit")
    end

    if disabled?(widget, definition) do
      fail!("submit_text/2: widget #{inspect(id)} is disabled")
    end

    view
    |> Phoenix.LiveViewTest.element(~s{form:has([id="#{escape(id)}"])})
    |> Phoenix.LiveViewTest.render_submit()
    |> result(view)
  end

  @doc """
  Submits the form with `id`, the way a user presses its submit button or
  Enter in one of its fields.

  Raises `ExUnit.AssertionError`, without sending anything, when no widget
  has `id`, when the widget's declared role is not `:form`, or when the
  definition does not declare `:on_submit` or the tree does not bind it.

  Otherwise it submits the rendered `<form>` with
  `Phoenix.LiveViewTest.render_submit/1`, so the rendered `phx-submit`
  wiring is exercised. While the form's changeset is valid,
  `handle_event/3` receives `%LiveViewNative.UI.Event{event: :on_submit}`.
  While it is invalid, the app blocks the submit and shows the errors;
  that is not a failure here, so assert on the errors afterwards. See
  `docs/adr/R-028.md`. Returns `view`, or the redirect tuple as `tap/2`
  does.

  Raises `ArgumentError` for a target that is not a UI App view.

  `Phoenix.LiveViewTest` has its own `submit_form/2` (for
  `phx-trigger-action`), so a test module that imports both and calls
  `submit_form/2` must exclude one, for example
  `import Phoenix.LiveViewTest, except: [submit_form: 2]`.

      view
      |> submit_form("signup")
      |> assert_widget(id: "email", state: [invalid: true])
  """
  @spec submit_form(%Phoenix.LiveViewTest.View{}, String.t()) ::
          %Phoenix.LiveViewTest.View{} | redirect()
  def submit_form(view, id) do
    {view, module, tree} = view_target!(view, "submit_form/2")
    widget = fetch_widget!(tree, id, "submit_form/2")
    definition = definition(module, widget.type)

    unless role(definition, widget) == :form do
      fail!("submit_form/2: widget #{inspect(id)} (#{widget.type}) is not a form")
    end

    unless bound?(widget, definition, :on_submit) do
      fail!("submit_form/2: widget #{inspect(id)} (#{widget.type}) has no bound on_submit")
    end

    view
    |> Phoenix.LiveViewTest.element(~s{form[id="#{escape(id)}"]})
    |> Phoenix.LiveViewTest.render_submit()
    |> result(view)
  end

  @doc """
  Dismisses the open overlay with `id`, the way its close button does
  (`docs/adr/R-031.md`).

  `id` names a `LiveViewNative.UI.Widgets.Dialog`, `BottomSheet`,
  `Snackbar` or server-mode `Tooltip`. Raises `ExUnit.AssertionError`,
  without sending anything, when no widget has `id`, when it is not one of
  these, when it is closed (or is a `Tooltip` in automatic mode), when it
  sits behind an open modal, when it does not bind `:on_dismiss`, or when
  it is a `Dialog` with `dismissible: false`.

  Otherwise it clicks the rendered close button with
  `Phoenix.LiveViewTest.render_click/1`, so `handle_event/3` receives
  `%LiveViewNative.UI.Event{event: :on_dismiss, widget_id: id}`. A
  `Tooltip` has no close button: Escape dismisses it, so the hook's
  message is sent with `Phoenix.LiveViewTest.render_hook/3`. Returns
  `view`, or the redirect tuple as `tap/2` does.

  Raises `ArgumentError` for a target that is not a UI App view.

      view
      |> dismiss("confirm")
      |> assert_widget(id: "delete", state: [expanded: false])
  """
  @spec dismiss(%Phoenix.LiveViewTest.View{}, String.t()) ::
          %Phoenix.LiveViewTest.View{} | redirect()
  def dismiss(view, id) do
    {view, module, tree} = view_target!(view, "dismiss/2")
    widget = fetch_widget!(tree, id, "dismiss/2")
    open_overlay!(tree, widget, Overlay.overlay_types(), "dismiss/2")

    unless bound?(widget, definition(module, widget.type), :on_dismiss) do
      fail!("dismiss/2: #{widget.type} #{inspect(id)} has no bound on_dismiss")
    end

    if widget.type == "Dialog" and Map.get(widget.props, :dismissible) == false do
      fail!("dismiss/2: Dialog #{inspect(id)} has dismissible: false, so it can't be dismissed")
    end

    case widget.type do
      "Tooltip" ->
        params = %{"lvn_widget" => id, "lvn_event" => "on_dismiss"}

        view
        |> Phoenix.LiveViewTest.render_hook(widget.events.on_dismiss, params)
        |> result(view)

      type ->
        class = if type == "Snackbar", do: "lvn-snackbar__close", else: "lvn-dialog__close"

        view
        |> Phoenix.LiveViewTest.element(
          ~s([id="#{escape(id)}"] button.#{class}[phx-value-lvn_event="on_dismiss"])
        )
        |> Phoenix.LiveViewTest.render_click()
        |> result(view)
    end
  end

  @doc """
  Presses the action button of the open `LiveViewNative.UI.Widgets.Snackbar`
  with `id`, the way a pointer, Enter or Space would
  (`docs/adr/R-031.md`).

  Raises `ExUnit.AssertionError`, without sending anything, when no widget
  has `id`, when it is not a `Snackbar`, when it is closed or behind an
  open modal, when it has no `:action_label`, when it does not bind
  `:on_action`, or when `:action_disabled` is `true`.

  Otherwise it clicks the rendered action button, so `handle_event/3`
  receives `%LiveViewNative.UI.Event{event: :on_action, widget_id: id}`.
  Returns `view`, or the redirect tuple as `tap/2` does. Raises
  `ArgumentError` for a target that is not a UI App view.

      view
      |> respond("saved")
      |> assert_widget(id: "saved", props: [open: false])
  """
  @spec respond(%Phoenix.LiveViewTest.View{}, String.t()) ::
          %Phoenix.LiveViewTest.View{} | redirect()
  def respond(view, id) do
    {view, module, tree} = view_target!(view, "respond/2")
    widget = fetch_widget!(tree, id, "respond/2")
    open_overlay!(tree, widget, ["Snackbar"], "respond/2")

    unless is_binary(widget.props[:action_label]) do
      fail!("respond/2: Snackbar #{inspect(id)} has no :action_label, so it has no action")
    end

    unless bound?(widget, definition(module, "Snackbar"), :on_action) do
      fail!("respond/2: Snackbar #{inspect(id)} has no bound on_action")
    end

    if widget.props[:action_disabled] == true do
      fail!("respond/2: the action of Snackbar #{inspect(id)} is disabled")
    end

    view
    |> Phoenix.LiveViewTest.element(
      ~s([id="#{escape(id)}"] button[phx-value-lvn_event="on_action"])
    )
    |> Phoenix.LiveViewTest.render_click()
    |> result(view)
  end

  @doc """
  Presses the remove button of the widget with `id`, for example a
  `LiveViewNative.UI.Widgets.Chip`, the way a pointer, Enter or Space would
  (`docs/adr/R-032.md`, D6).

  Raises `ExUnit.AssertionError`, without sending anything, when no widget
  has `id`, when its definition declares no `:on_delete` event with a
  `part:` button, when the tree does not bind `:on_delete`, when the
  widget or its remove button is disabled, or when the widget is behind an
  open modal or inside content hidden from assistive technology, which
  the app would reject as `:inert` (`docs/adr/R-034.md`, D6).

  Otherwise it clicks the rendered remove button with
  `Phoenix.LiveViewTest.render_click/1`, so `handle_event/3` receives
  `%LiveViewNative.UI.Event{event: :on_delete, widget_id: id}`. Returns
  `view`, or the redirect tuple as `tap/2` does. Raises `ArgumentError` for
  a target that is not a UI App view.

      view
      |> remove("tag-elixir")
      |> assert_accessible()
  """
  @spec remove(%Phoenix.LiveViewTest.View{}, String.t()) ::
          %Phoenix.LiveViewTest.View{} | redirect()
  def remove(view, id), do: press_part(view, id, :on_delete, "remove/2", "remove button")

  @doc """
  Double taps the `LiveViewNative.UI.Widgets.GestureDetector` with `id` by
  pressing its double tap button, the single-pointer and keyboard
  alternative of the gesture (`docs/adr/R-034.md`, D6).

  `handle_event/3` receives `%LiveViewNative.UI.Event{event:
  :on_double_tap, widget_id: id, value: nil}`, as for a double tap on the
  surface. The checks, the failures and the result are those of
  `remove/2`, for the `:on_double_tap` part.

      view
      |> double_tap("message-7")
      |> assert_accessible()
  """
  @spec double_tap(%Phoenix.LiveViewTest.View{}, String.t()) ::
          %Phoenix.LiveViewTest.View{} | redirect()
  def double_tap(view, id),
    do: press_part(view, id, :on_double_tap, "double_tap/2", "double tap button")

  @doc """
  Long presses the `LiveViewNative.UI.Widgets.GestureDetector` with `id`
  by pressing its long press button (`docs/adr/R-034.md`, D6).

  `handle_event/3` receives `%LiveViewNative.UI.Event{event:
  :on_long_press, widget_id: id, value: nil}`. The checks, the failures and
  the result are those of `remove/2`, for the `:on_long_press` part.
  """
  @spec long_press(%Phoenix.LiveViewTest.View{}, String.t()) ::
          %Phoenix.LiveViewTest.View{} | redirect()
  def long_press(view, id),
    do: press_part(view, id, :on_long_press, "long_press/2", "long press button")

  @doc """
  Swipes the `LiveViewNative.UI.Widgets.GestureDetector` with `id` in
  `direction` (`:left`, `:right`, `:up` or `:down`) by pressing that
  swipe's button (`docs/adr/R-034.md`, D6).

  `handle_event/3` receives `%LiveViewNative.UI.Event{event:
  :on_swipe_<direction>, widget_id: id, value: nil}`. The checks, the
  failures and the result are those of `remove/2`, for that part. Raises
  `ArgumentError` for any other `direction`, before anything else.

      view
      |> swipe("message-7", :left)
      |> assert_accessible()
  """
  @spec swipe(%Phoenix.LiveViewTest.View{}, String.t(), :left | :right | :up | :down) ::
          %Phoenix.LiveViewTest.View{} | redirect()
  def swipe(view, id, direction) do
    event =
      case direction do
        :left ->
          :on_swipe_left

        :right ->
          :on_swipe_right

        :up ->
          :on_swipe_up

        :down ->
          :on_swipe_down

        other ->
          raise ArgumentError,
                "swipe/3: direction must be :left, :right, :up or :down, got: #{inspect(other)}"
      end

    press_part(view, id, event, "swipe/3", "swipe #{direction} button")
  end

  # Clicks the part button that sends `event` for the widget with `id`
  # (docs/adr/R-032.md, D6, and docs/adr/R-034.md, D6), after the checks
  # every part helper shares. Fails without sending anything when the
  # definition declares no part for `event`, the event is unbound, the
  # widget or the part is disabled, the widget is behind an open modal, or
  # it is inside content hidden from assistive technology.
  defp press_part(view, id, event, fun, what) do
    {view, module, tree} = view_target!(view, fun)
    widget = fetch_widget!(tree, id, fun)
    definition = definition(module, widget.type)

    spec =
      case definition do
        %{events: %{^event => %{part: %{}} = spec}} -> spec
        _other -> fail!("#{fun}: #{widget.type} #{inspect(id)} has no #{what}")
      end

    unless bound?(widget, definition, event) do
      fail!("#{fun}: #{widget.type} #{inspect(id)} has no bound #{event}")
    end

    if disabled?(widget, definition) or Display.part_disabled?(widget, spec) do
      fail!("#{fun}: the #{what} of #{widget.type} #{inspect(id)} is disabled")
    end

    if Overlay.check_event(tree, id) == {:error, :inert} do
      fail!("#{fun}: #{widget.type} #{inspect(id)} is behind an open Dialog or BottomSheet")
    end

    if WidgetDef.hidden_in_tree?(tree, id, module.__lvn_ui_app__().widgets) do
      fail!(
        "#{fun}: #{widget.type} #{inspect(id)} is inside content hidden from assistive " <>
          "technology (for example an AnimatedOpacity with opacity: 0), so it cannot be pressed"
      )
    end

    view
    |> Phoenix.LiveViewTest.element(
      ~s(button[phx-value-lvn_widget="#{escape(id)}"][phx-value-lvn_event="#{event}"])
    )
    |> Phoenix.LiveViewTest.render_click()
    |> result(view)
  end

  @doc """
  Presses the `LiveViewNative.UI.Widgets.DialogAction` with `value` in the
  open `LiveViewNative.UI.Widgets.Dialog` with `id`, the way a pointer,
  Enter or Space would (`docs/adr/R-031.md`).

  Raises `ExUnit.AssertionError`, without sending anything, when no widget
  has `id`, when it is not a `Dialog`, when it is closed or behind another
  open modal, when it does not bind `:on_result`, when no action has
  `value`, or when that action is disabled.

  Otherwise it clicks the action's rendered button, which sends its
  `value`, so `handle_event/3` receives `%LiveViewNative.UI.Event{event:
  :on_result, widget_id: id, value: value}`. Returns `view`, or the
  redirect tuple as `tap/2` does. Raises `ArgumentError` when `value` is
  not a string, and for a target that is not a UI App view.

      view
      |> respond("confirm", "delete")
      |> assert_widget(id: "last-result", text: "delete")
  """
  @spec respond(%Phoenix.LiveViewTest.View{}, String.t(), String.t()) ::
          %Phoenix.LiveViewTest.View{} | redirect()
  def respond(view, id, value) do
    {view, module, tree} = view_target!(view, "respond/3")

    unless is_binary(value) do
      raise ArgumentError, "respond/3 expects value to be a string, got: #{inspect(value)}"
    end

    widget = fetch_widget!(tree, id, "respond/3")
    open_overlay!(tree, widget, ["Dialog"], "respond/3")

    unless bound?(widget, definition(module, "Dialog"), :on_result) do
      fail!("respond/3: Dialog #{inspect(id)} has no bound on_result")
    end

    case Overlay.check_result(widget, value) do
      :ok ->
        :ok

      {:error, :disabled} ->
        fail!("respond/3: the action #{inspect(value)} of Dialog #{inspect(id)} is disabled")

      {:error, :invalid_value} ->
        fail!("respond/3: Dialog #{inspect(id)} has no action with value #{inspect(value)}")
    end

    view
    |> Phoenix.LiveViewTest.element(
      ~s([id="#{escape(id)}"] button[phx-value-lvn_event="on_result"][value="#{escape(value)}"])
    )
    |> Phoenix.LiveViewTest.render_click()
    |> result(view)
  end

  # The overlay checks shared by `dismiss/2` and `respond/2,3`: the widget
  # is one of `types`, open, and not behind an open modal.
  defp open_overlay!(tree, %Widget{id: id, type: type} = widget, types, fun) do
    unless type in types do
      fail!("#{fun}: widget #{inspect(id)} is a #{type}, not a #{Enum.join(types, " or ")}")
    end

    cond do
      type == "Tooltip" and not is_boolean(widget.props[:open]) ->
        fail!(
          "#{fun}: Tooltip #{inspect(id)} is in automatic mode (open: nil); only a tooltip " <>
            "whose :open the server sets can be dismissed"
        )

      not Overlay.open?(widget) ->
        fail!("#{fun}: #{type} #{inspect(id)} is closed")

      Overlay.check_event(tree, id) == {:error, :inert} ->
        fail!("#{fun}: #{type} #{inspect(id)} is behind an open Dialog or BottomSheet")

      Overlay.check_event(tree, id) == {:error, :closed} ->
        fail!("#{fun}: #{type} #{inspect(id)} is inside a closed overlay")

      true ->
        :ok
    end
  end

  @doc """
  Reports a new screen size and input type to a running UI App, the way
  the `LvnEnvironment` hook of a browser does.

  `opts` must be exactly `width:` (a non-negative number of logical
  pixels) and `input:` (`:touch` or `:pointer`), in any order. It sends
  `"lvn:environment"` with `%{"width" => width, "input" => "touch" |
  "pointer"}` through `Phoenix.LiveViewTest.render_hook/3`, so the app
  re-renders with the layouts chosen for that size, and the other helpers
  then see that layout. Returns `view`.

  Insets are not accepted, because a browser never sends them; use
  `LiveViewNative.UI.TestRenderer.render/2` with an `:environment` built by
  `LiveViewNative.UI.Environment.new/1` to test them. See
  `docs/adr/R-093.md`.

  Raises `ArgumentError` for any other `opts`, and for a target that is not
  a UI App view.

      view
      |> set_environment(width: 1280, input: :pointer)
      |> assert_widget(id: "detail", role: :text)
  """
  @spec set_environment(%Phoenix.LiveViewTest.View{}, keyword()) ::
          %Phoenix.LiveViewTest.View{}
  def set_environment(view, opts) do
    {view, _module, _tree} = view_target!(view, "set_environment/2")

    {width, input} =
      with true <- is_list(opts) and Keyword.keyword?(opts),
           [:input, :width] <- opts |> Keyword.keys() |> Enum.sort(),
           width when is_number(width) and width >= 0 <- Keyword.fetch!(opts, :width),
           input when input in [:touch, :pointer] <- Keyword.fetch!(opts, :input) do
        {width, input}
      else
        _invalid ->
          raise ArgumentError,
                "set_environment/2 expects exactly width: (a non-negative number) and " <>
                  "input: (:touch or :pointer), got: #{inspect(opts)}"
      end

    Phoenix.LiveViewTest.render_hook(view, "lvn:environment", %{
      "width" => width,
      "input" => Atom.to_string(input)
    })

    view
  end

  @doc false
  # The params `enter_text/3` sends. Public so the tests decode exactly
  # these params (docs/adr/R-010.md, section 5).
  @spec __change_params__(String.t(), String.t()) :: %{String.t() => String.t()}
  def __change_params__(id, text) do
    %{"lvn_widget" => id, "lvn_event" => "on_change", "value" => text}
  end

  @doc """
  Asserts that the widget with the given `:id` matches `expectations`.

  `expectations` is a keyword list. `:id` is required. The optional keys
  are:

    * `:type` - the widget type, for example `"Button"`;
    * `:text` - every text node under the widget in pre-order, joined with
      `" "`;
    * `:props` - a keyword list; every listed prop must be equal, unlisted
      props are ignored;
    * `:role`, `:name`, `:value` - what assistive technology is told, from
      `LiveViewNative.UI.TestRenderer.accessibility/1`;
    * `:state` - a keyword list of accessibility states, compared like
      `:props`;
    * `:description` - the accessible description, for example a field's
      error message, or `nil` for none (`docs/adr/R-028.md`).

  All values are compared with `==`. Returns the widget on success. On
  failure it raises one `ExUnit.AssertionError` that lists every
  mismatched key with its expected and actual value, or says that no
  widget has the id.

  Asking for an accessibility key of a widget that is in the tree but
  renders nothing, such as a closed `Dialog`, `BottomSheet` or server-mode
  `Tooltip`, fails with a message that says it is not exposed to assistive
  technology.

  Raises `ArgumentError` for a missing `:id`, an unknown key, a `:props` or
  `:state` that is not a keyword list, or a target that is not a target.
  Asking for an accessibility key on a `LiveViewNative.UI.TestRenderer`
  state rendered without `:defs` raises `ArgumentError`, as
  `accessibility/1` does.

      assert_widget(view, id: "inc", role: :button, name: "+", state: [disabled: false])
      assert_widget(view, id: "count", text: "1")
  """
  @spec assert_widget(target(), keyword()) :: Widget.t()
  def assert_widget(target, expectations) do
    resolved = resolve!(target, "assert_widget/2")
    id = validate_expectations!(expectations)

    widget =
      case resolved do
        {:view, _view, _module, tree} -> find_in(tree, id)
        {:renderer, state} -> find(state, id)
      end

    unless widget do
      fail!("assert_widget/2: no widget has id #{inspect(id)}")
    end

    accessibility? = Enum.any?(expectations, fn {key, _} -> key in @accessibility_keys end)
    info = if accessibility?, do: node_info!(resolved, id)

    # A closed `Dialog` or `BottomSheet` and a closed server-mode `Tooltip`
    # render nothing, so they have no node in
    # `TestRenderer.accessibility/1` (docs/adr/R-035.md, Audit R-035).
    if accessibility? and info == nil do
      fail!(
        "assert_widget/2: widget #{inspect(id)} is in the tree but not exposed to " <>
          "assistive technology (a closed Dialog, BottomSheet or server-mode Tooltip " <>
          "renders nothing), so it has no role, name, value, state or description"
      )
    end

    mismatches =
      expectations
      |> Enum.reject(fn {key, _} -> key == :id end)
      |> Enum.flat_map(&mismatches(&1, widget, info))

    if mismatches != [] do
      fail!(
        "assert_widget/2: widget #{inspect(id)} does not match:\n" <>
          Enum.join(mismatches, "\n")
      )
    end

    widget
  end

  @doc """
  Asserts that `target` has no accessibility problem the tree and keymap
  can show: a missing role or name, adjacent text, an unreachable control,
  a pointer-only event or a hotkey conflict.

  Returns `target` unchanged, so it fits in a pipe after `tap/2`. When it
  finds problems it raises one `ExUnit.AssertionError` whose message starts
  with `assert_accessible/1 found <n> problem(s):` and has one line per
  problem, in the order of `accessibility_problems/2`. Each line gives the
  reason, the widget id (or its path when the id is `nil`), the widget
  type, what to change and the WCAG criterion numbers.

  See "Targets" and "Accessibility checks" in the module documentation for
  what is checked and for the only option, `keymap:`, which is allowed for
  a `LiveViewNative.UI.TestRenderer` state only. Raises `ArgumentError` for
  any other target, for a renderer state rendered without `:defs`, for an
  unknown option, for a `keymap:` that is not a keymap or `nil`, and for
  `keymap:` given with a view.

      view
      |> tap("inc")
      |> assert_accessible()

      {:ok, state} = TestRenderer.render(tree, defs: Widgets.core())
      assert_accessible(state, keymap: keymap)
  """
  @spec assert_accessible(target(), keyword()) :: target()
  def assert_accessible(target, opts \\ []) do
    case problems(target, opts, "assert_accessible/1") do
      [] ->
        target

      problems ->
        fail!(
          "assert_accessible/1 found #{length(problems)} problem(s):\n" <>
            Enum.map_join(problems, "\n", &("  " <> &1.message))
        )
    end
  end

  @doc """
  Returns the problems `assert_accessible/2` would report, as a list of
  `t:problem/0` maps, or `[]`.

  Node problems come in pre-order of the tree, and within one node in the
  order `:missing_role`, `:missing_name`, `:adjacent_text`, `:unreachable`,
  `:pointer_only`. Hotkey problems come last (see "Hotkeys" in the module
  documentation). Takes the same targets and options, and raises
  `ArgumentError` in the same cases, as `assert_accessible/2`.

      assert [%{reason: :missing_name, id: "b", wcag: ["4.1.2"]}] =
               accessibility_problems(state)
  """
  @spec accessibility_problems(target(), keyword()) :: [problem()]
  def accessibility_problems(target, opts \\ []) do
    problems(target, opts, "accessibility_problems/1")
  end

  # Targets

  defp resolve!(%Phoenix.LiveViewTest.View{module: module, pid: pid} = view, fun) do
    ui_app_view!(view, fun)
    {:view, view, module, App.__tree__(module, live_assigns!(pid))}
  end

  defp resolve!(%TestRenderer{} = state, _fun), do: {:renderer, state}

  defp resolve!(other, fun) do
    raise ArgumentError,
          "#{fun} expects a %Phoenix.LiveViewTest.View{} of a LiveViewNative.UI.App " <>
            "or a %LiveViewNative.UI.TestRenderer{} state, got: #{inspect(other)}"
  end

  defp ui_app_view!(%Phoenix.LiveViewTest.View{module: module}, fun) do
    unless is_atom(module) and Code.ensure_loaded?(module) and
             function_exported?(module, :__lvn_ui_app__, 0) do
      raise ArgumentError,
            "#{fun} expects a view of a LiveView that uses LiveViewNative.UI.App, " <>
              "got a view of #{inspect(module)}"
    end

    :ok
  end

  defp view_target!(target, fun) do
    case resolve!(target, fun) do
      {:view, view, module, tree} ->
        {view, module, tree}

      {:renderer, _state} ->
        raise ArgumentError,
              "#{fun}: a TestRenderer state has no app to receive events; " <>
                "pass a LiveView of a LiveViewNative.UI.App"
    end
  end

  # Depends on Phoenix LiveView's internal channel state: the channel
  # process's state is a map whose :socket holds the LiveView socket. This
  # is the only place that reads it. `:sys.get_state/1` is a call to the
  # LiveView process, so every message sent to it before is handled first.
  defp live_assigns!(pid), do: :sys.get_state(pid).socket.assigns

  # Tree access

  defp find_in(tree, id) when is_binary(id), do: do_find(tree, id)
  defp find_in(_tree, _id), do: nil

  defp do_find(%Widget{id: id} = widget, id), do: widget

  defp do_find(%Widget{children: children}, id) do
    Enum.find_value(children, &do_find(&1, id))
  end

  defp do_find(_text, _id), do: nil

  defp fetch_widget!(tree, id, fun) do
    find_in(tree, id) || fail!("#{fun}: no widget has id #{inspect(id)}")
  end

  defp definition(module, type) do
    %{widgets: widgets} = module.__lvn_ui_app__()

    Enum.find_value(widgets, fn widget_module ->
      definition = widget_module.__widget_def__()
      if definition.type == type, do: definition
    end)
  end

  defp bound?(%Widget{events: events}, %{events: declared}, event) do
    is_map_key(declared, event) and is_map_key(events, event)
  end

  defp bound?(_widget, _definition, _event), do: false

  # The role of the instance (docs/adr/R-032.md, D2.2).
  defp role(%{accessibility: _} = definition, widget), do: WidgetDef.role(definition, widget)
  defp role(_definition, _widget), do: nil

  # Whether the app defines `type` with a core module, whose HTML output
  # (and so its rendered wiring) is known (docs/adr/R-026.md, D8). An app
  # may define its own module for a core type name.
  defp core_definition?(module, type) do
    %{widgets: widgets} = module.__lvn_ui_app__()

    case Enum.find(widgets, &(&1.__widget_def__().type == type)) do
      nil -> false
      widget_module -> widget_module in LiveViewNative.UI.Widgets.core()
    end
  end

  # The same rule as `LiveViewNative.UI.Event.decode/3`: the prop named by
  # the declared `disabled` accessibility state, or its default, is `true`.
  defp disabled?(
         %Widget{props: props},
         %{accessibility: %{state: %{disabled: {:prop, prop}}}} = d
       ) do
    case Map.get(props, prop) do
      nil ->
        match?(%{has_default: true, default: true}, Enum.find(d.props, &(&1.name == prop)))

      value ->
        value === true
    end
  end

  defp disabled?(_widget, _definition), do: false

  # `"` and `\` are escaped so the id stays inside the quoted attribute value.
  defp escape(id) do
    id
    |> String.replace("\\", "\\\\")
    |> String.replace("\"", "\\\"")
  end

  defp result(html, view) when is_binary(html), do: view

  defp result({:error, {kind, _opts}} = redirect, _view) when kind in [:redirect, :live_redirect],
    do: redirect

  # assert_widget/2

  defp validate_expectations!(expectations) do
    unless is_list(expectations) and Keyword.keyword?(expectations) do
      raise ArgumentError,
            "assert_widget/2 expects a keyword list of expectations, got: " <>
              inspect(expectations)
    end

    case Keyword.keys(expectations) -- @expectation_keys do
      [] ->
        :ok

      [key | _] ->
        raise ArgumentError,
              "unknown key #{inspect(key)} for assert_widget/2, allowed keys: " <>
                inspect(@expectation_keys)
    end

    for key <- [:props, :state], Keyword.has_key?(expectations, key) do
      value = Keyword.fetch!(expectations, key)

      unless is_list(value) and Keyword.keyword?(value) do
        raise ArgumentError,
              "assert_widget/2 expects #{inspect(key)} to be a keyword list, got: " <>
                inspect(value)
      end
    end

    case Keyword.fetch(expectations, :id) do
      {:ok, id} -> id
      :error -> raise ArgumentError, "assert_widget/2 requires an :id expectation"
    end
  end

  defp node_info!({:view, _view, module, tree}, id) do
    %{widgets: widgets} = module.__lvn_ui_app__()

    case TestRenderer.render(tree, defs: widgets) do
      {:ok, state} -> node_info!({:renderer, state}, id)
      {:error, errors} -> raise App.RenderError, module: module, errors: errors
    end
  end

  defp node_info!({:renderer, state}, id) do
    state
    |> TestRenderer.accessibility()
    |> Enum.find(&(&1.id == id and not Map.has_key?(&1, :part)))
  end

  defp mismatches({:type, expected}, widget, _info), do: compare(:type, expected, widget.type)
  defp mismatches({:text, expected}, widget, _info), do: compare(:text, expected, text_of(widget))
  defp mismatches({:role, expected}, _widget, info), do: compare(:role, expected, info.role)
  defp mismatches({:name, expected}, _widget, info), do: compare(:name, expected, info.name)
  defp mismatches({:value, expected}, _widget, info), do: compare(:value, expected, info.value)

  defp mismatches({:description, expected}, _widget, info),
    do: compare(:description, expected, info.description)

  defp mismatches({:props, expected}, widget, _info) do
    Enum.flat_map(expected, fn {key, value} ->
      compare("props #{inspect(key)}", value, Map.get(widget.props, key))
    end)
  end

  defp mismatches({:state, expected}, _widget, info) do
    Enum.flat_map(expected, fn {key, value} ->
      compare("state #{inspect(key)}", value, Map.get(info.state, key))
    end)
  end

  defp compare(_label, expected, actual) when expected == actual, do: []

  defp compare(label, expected, actual) when is_atom(label),
    do: compare(inspect(label), expected, actual)

  defp compare(label, expected, actual) do
    ["  #{label} expected #{inspect(expected)}, got #{inspect(actual)}"]
  end

  # The same rule as `LiveViewNative.UI.TestRenderer.text/1`, for one widget.
  defp text_of(widget) do
    widget
    |> collect_text([])
    |> Enum.reverse()
    |> Enum.join(" ")
  end

  defp collect_text(text, acc) when is_binary(text), do: [text | acc]

  defp collect_text(%Widget{children: children}, acc) do
    Enum.reduce(children, acc, &collect_text/2)
  end

  # assert_accessible/2 and accessibility_problems/2 (docs/adr/R-062.md)

  defp problems(target, opts, fun) do
    {tree, defs, keymap} = checked_target!(target, opts, fun)
    index = index_defs(defs)

    node_problems =
      tree
      |> walk([], false, index, defs, [])
      |> Enum.reverse()

    node_problems ++ hotkey_problems(tree, index, keymap)
  end

  defp checked_target!(%Phoenix.LiveViewTest.View{module: module, pid: pid} = view, opts, fun) do
    ui_app_view!(view, fun)
    check_opts!(opts, fun, :view)
    {tree, keymap} = App.__tree_and_keymap__(module, live_assigns!(pid))
    {tree, module.__lvn_ui_app__().widgets, keymap}
  end

  defp checked_target!(%TestRenderer{tree: tree, defs: defs}, opts, fun) do
    keymap = check_opts!(opts, fun, :renderer)

    if defs == [] do
      raise ArgumentError,
            "#{fun}: accessibility/1 needs widget definitions: " <>
              "pass defs: [MyWidget, ...] to render/2"
    end

    {tree, defs, keymap}
  end

  defp checked_target!(other, _opts, fun), do: resolve!(other, fun)

  # Returns the keymap for a renderer state; a view takes no options.
  defp check_opts!(opts, fun, kind) do
    unless is_list(opts) and Keyword.keyword?(opts) do
      raise ArgumentError, "#{fun} expects opts to be a keyword list, got: #{inspect(opts)}"
    end

    case {kind, Keyword.keys(opts) -- [:keymap]} do
      {_kind, [key | _]} ->
        raise ArgumentError,
              "unknown option #{inspect(key)} for #{fun}, the only allowed option is :keymap " <>
                "and only for a TestRenderer state"

      {:view, []} when opts != [] ->
        raise ArgumentError,
              "#{fun}: the keymap: option is not allowed with a view; " <>
                "the app's own keymap from keymap/1 is used"

      {:view, []} ->
        nil

      {:renderer, []} ->
        case Keyword.get(opts, :keymap) do
          keymap when is_nil(keymap) or is_struct(keymap, Keymap) ->
            keymap

          other ->
            raise ArgumentError,
                  "#{fun} expects keymap: to be a %LiveViewNative.UI.Action.Keymap{} or nil, " <>
                    "got: #{inspect(other)}"
        end
    end
  end

  defp index_defs(defs) do
    Map.new(defs, fn module ->
      definition = module.__widget_def__()
      {definition.type, definition}
    end)
  end

  defp decorative?(%{accessibility: %{decorative: true}}), do: true
  defp decorative?(_definition), do: false

  # Pre-order walk; problems are accumulated in reverse. A closed `Dialog`
  # or `BottomSheet` is not rendered, and a closed server-mode `Tooltip`
  # only renders its child (docs/adr/R-031.md).
  defp walk(%Widget{type: type} = node, path, hidden?, index, defs, acc)
       when type in ["Dialog", "BottomSheet", "Tooltip"] do
    cond do
      type != "Tooltip" and not Overlay.open?(node) ->
        acc

      type == "Tooltip" and Map.get(node.props, :open) == false ->
        walk_children(node, path, hidden?, index, defs, acc)

      true ->
        walk_node(node, path, hidden?, index, defs, acc)
    end
  end

  defp walk(%Widget{} = node, path, hidden?, index, defs, acc),
    do: walk_node(node, path, hidden?, index, defs, acc)

  defp walk(_text, _path, _hidden?, _index, _defs, acc), do: acc

  defp walk_children(node, path, hidden?, index, defs, acc) do
    node.children
    |> Enum.with_index()
    |> Enum.reduce(acc, fn {child, i}, acc ->
      walk(child, path ++ [i], hidden?, index, defs, acc)
    end)
  end

  # `hidden` is `false`, `true`, or `:inert` when the only reason is an
  # ancestor hidden per instance (its `hidden:` holds, for example an
  # `AnimatedOpacity` at opacity 0). Such a subtree is inert on every
  # platform: no Tab stop, no pointer, and its events and hotkeys are
  # rejected (`WidgetDef.hidden_in_tree?/3`). Nobody can operate a control
  # in it, so it is not a keyboard-only barrier and gets no `:unreachable`
  # (docs/adr/R-033.md, D7). Inside a decorative kind it still does.
  defp walk_node(%Widget{} = node, path, hidden, index, defs, acc) do
    definition = Map.get(index, node.type)
    own? = definition != nil and WidgetDef.hidden?(definition, node)
    hidden? = hidden != false or own?

    problems =
      node
      |> node_problems(path, definition, hidden?, defs)
      |> Enum.reject(&(hidden == :inert and not own? and &1.reason == :unreachable))

    children_hidden =
      cond do
        hidden == true or (own? and decorative?(definition)) -> true
        hidden == :inert or own? -> :inert
        true -> false
      end

    acc = Enum.reverse(problems, acc)
    walk_children(node, path, children_hidden, index, defs, acc)
  end

  defp node_problems(node, path, nil = _definition, _hidden?, _defs) do
    missing_role =
      problem(
        :missing_role,
        node,
        path,
        "no widget definition covers type #{inspect(node.type)}; " <>
          "add one to defs (or to the app's :widgets)"
      )

    [missing_role | pointer_only(node, path, nil, bound_events(node))]
  end

  defp node_problems(node, path, definition, hidden?, defs) do
    events = bound_events(node)
    info = node_info(node, defs)
    role = info.role
    control? = events != [] or role in @interactive_roles

    # An event that declares a `part:` is sent by its own native button
    # (docs/adr/R-032.md, D6), so it is keyboard-operable for any role of
    # the widget itself.
    {part_events, events} = Enum.split_with(events, &part_event?(definition, &1))

    # An event a keyboard can trigger for the node's role (only `on_select`
    # on a `:list` today) needs no interactive role: the list's items are
    # the controls.
    missing_role =
      if role not in @interactive_roles and
           Enum.any?(events, &(role not in Map.get(@keyboard_operable, &1, []))),
         do: [problem(:missing_role, node, path, role_text(events, role))],
         else: []

    missing_name =
      if not hidden? and name_checked?(definition, role) and blank?(info.name),
        do: [problem(:missing_name, node, path, name_text(definition, role))],
        else: []

    missing_name =
      missing_name ++ part_name_problems(node, path, definition, part_events, hidden?)

    adjacent_text =
      with false <- hidden?,
           true <- accessible_name(definition) in [:children, :text_content],
           [first, second] <- adjacent_texts(node.children) do
        [
          problem(
            :adjacent_text,
            node,
            path,
            "has adjacent text children #{inspect(first)} and #{inspect(second)}; " <>
              "join them into one string, because HTML reads them as " <>
              inspect(first <> second)
          )
        ]
      else
        _other -> []
      end

    unreachable =
      if control? and hidden? and Map.get(info.state, :disabled) != true,
        do: [problem(:unreachable, node, path, unreachable_text(definition))],
        else: []

    missing_role ++
      missing_name ++ adjacent_text ++ unreachable ++ pointer_only(node, path, role, events)
  end

  # Role, name and state of one node from `TestRenderer.accessibility/1`,
  # on a state that holds only this node and its text children. Unlike the
  # full snapshot it gives the declared role and state of a node inside a
  # decorative widget. A `:text_content` name is read from the node's whole
  # subtree, which this copy does not hold, so it is computed here the same
  # way: every descendant text in pre-order, joined with no separator.
  defp node_info(node, defs) do
    texts = Enum.filter(node.children, &is_binary/1)

    # The widget's own node comes first; part nodes follow it
    # (docs/adr/R-032.md, D7).
    [info | _parts] =
      TestRenderer.accessibility(%TestRenderer{tree: %{node | children: texts}, defs: defs})

    case {info, definition_name(node, defs)} do
      {%{hidden: false}, :text_content} -> %{info | name: text_content(node)}
      _other -> info
    end
  end

  defp definition_name(%Widget{type: type}, defs) do
    Enum.find_value(defs, fn module ->
      definition = module.__widget_def__()
      if definition.type == type, do: accessible_name(definition)
    end)
  end

  # The declared name source, or `nil` for a composite definition, which
  # has no accessibility of its own (docs/adr/R-036.md, D1).
  defp accessible_name(%{accessibility: %{name: name}}), do: name
  defp accessible_name(_definition), do: nil

  defp text_content(node) do
    case node |> collect_texts([]) |> Enum.reverse() do
      [] -> nil
      texts -> Enum.join(texts)
    end
  end

  defp collect_texts(text, acc) when is_binary(text), do: [text | acc]

  defp collect_texts(%Widget{children: children}, acc),
    do: Enum.reduce(children, acc, &collect_texts/2)

  defp part_event?(%{events: events}, event) do
    match?(%{^event => %{part: %{}}}, events)
  end

  defp part_event?(_definition, _event), do: false

  # `:missing_name` for each bound part button whose name prop is blank.
  defp part_name_problems(_node, _path, _definition, _events, true = _hidden?), do: []

  defp part_name_problems(node, path, definition, events, false = _hidden?) do
    for event <- events,
        %{part: %{name: {:prop, prop}}} = Map.fetch!(definition.events, event),
        blank?(Map.get(node.props, prop)) do
      problem(
        :missing_name,
        node,
        path,
        "the #{event} button needs a name; set #{inspect(prop)} to non-blank text"
      )
    end
  end

  defp name_checked?(definition, role) do
    role in WidgetDef.name_required_roles() or
      (role in @declared_name_roles and accessible_name(definition) != nil)
  end

  defp bound_events(%Widget{events: events}) when is_map(events),
    do: events |> Map.keys() |> Enum.sort()

  defp bound_events(_node), do: []

  defp blank?(nil), do: true
  defp blank?(name) when is_binary(name), do: String.trim(name) == ""
  defp blank?(_name), do: false

  defp adjacent_texts(children) do
    children
    |> Enum.chunk_every(2, 1, :discard)
    |> Enum.find(fn [a, b] -> is_binary(a) and is_binary(b) end)
  end

  defp pointer_only(node, path, role, events) do
    for event <- events, role not in Map.get(@keyboard_operable, event, []) do
      problem(
        :pointer_only,
        node,
        path,
        "#{event} cannot be triggered from a keyboard for #{role_label(role)}; " <>
          "use an event and role from the keyboard-operable table or add a keyboard alternative"
      )
    end
  end

  defp role_text(events, nil) do
    "binds #{Enum.join(events, ", ")} but it is decorative and has no role; " <>
      "give the widget an interactive role"
  end

  defp role_text(events, role) do
    "binds #{Enum.join(events, ", ")} but its role #{inspect(role)} is not interactive; " <>
      "give the widget an interactive role"
  end

  defp role_label(nil), do: "a widget without a role"
  defp role_label(role), do: "role #{inspect(role)}"

  defp name_text(%{accessibility: %{name: {:prop, prop}}}, _role),
    do: "set #{inspect(prop)} to non-blank text; it is the accessible name"

  defp name_text(%{accessibility: %{name: :children}}, _role),
    do: "add text children; they are the accessible name"

  defp name_text(%{accessibility: %{name: :text_content}}, _role),
    do: "add text; it is the accessible name"

  defp name_text(_definition, role),
    do: "declare an accessible name; role #{inspect(role)} requires one"

  defp unreachable_text(definition) do
    if decorative?(definition) do
      "is an enabled control but its definition is decorative, so it cannot be focused; " <>
        "give it an interactive role"
    else
      "is an enabled control inside a decorative widget, so it cannot be focused; " <>
        "move it out or make the parent :generic"
    end
  end

  defp problem(reason, %Widget{id: id, type: type}, path, text) do
    wcag = Map.fetch!(@reason_wcag, reason)

    %{
      reason: reason,
      path: path,
      id: id,
      type: type,
      wcag: wcag,
      message:
        "#{inspect(reason)} #{location(id, path)} (#{type}): #{text} (WCAG #{Enum.join(wcag, ", ")})"
    }
  end

  defp hotkey_problem(text) do
    wcag = Map.fetch!(@reason_wcag, :hotkey_conflict)

    %{
      reason: :hotkey_conflict,
      path: nil,
      id: nil,
      type: nil,
      wcag: wcag,
      message: ":hotkey_conflict keymap: #{text} (WCAG #{Enum.join(wcag, ", ")})"
    }
  end

  defp location(nil, path), do: "path " <> inspect(path)
  defp location(id, _path), do: inspect(id)

  # Hotkeys

  defp hotkey_problems(_tree, _index, nil), do: []

  defp hotkey_problems(tree, index, %Keymap{} = keymap) do
    shared_action_problems(tree, index, keymap) ++
      platform_problems(tree, index, keymap) ++ system_shortcut_problems(keymap)
  end

  # Declared or remapped hotkeys that the OS or a screen reader owns on a
  # platform (docs/adr/R-064.md, D9). The keymap already treats them as off
  # there, so they are reported, not counted as conflicts.
  defp system_shortcut_problems(keymap) do
    wcag = Map.fetch!(@reason_wcag, :system_shortcut)

    for %{action: id, platform: platform, owner: owner, hotkey: hotkey} <-
          Keymap.system_conflicts(keymap) do
      %{
        reason: :system_shortcut,
        path: nil,
        id: nil,
        type: nil,
        wcag: wcag,
        message:
          ":system_shortcut keymap: #{inspect(platform)} hotkey #{Hotkey.to_aria(hotkey)} of " <>
            "#{inspect(id)} belongs to #{SystemShortcuts.owner_text(owner)}, so it is turned off " <>
            "there; remap it with Keymap.remap/4 (WCAG #{Enum.join(wcag, ", ")})"
      }
    end
  end

  # Two or more widgets that name the same keymap action.
  defp shared_action_problems(tree, index, keymap) do
    tree
    |> action_users(index, [], [])
    |> Enum.reverse()
    |> Enum.group_by(&elem(&1, 0), &elem(&1, 1))
    |> Enum.filter(fn {action, users} ->
      length(users) > 1 and match?({:ok, _id}, HTMLRenderer.__resolve_action__(keymap, action))
    end)
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.map(fn {action, users} ->
      hotkey_problem(
        "action #{inspect(action)} is named by #{length(users)} widgets " <>
          "(#{join_words(users)}), so one hotkey would trigger all of them; " <>
          "keep the action prop on one widget only"
      )
    end)
  end

  # The `action` of a widget and every part action its definition declares,
  # for example the `delete_action` of a `Chip` (docs/adr/R-032.md, D5) or
  # the `<g>_action` of a `GestureDetector` (docs/adr/R-034.md, D6).
  # `delete_action` is always read, as before, for a type without a
  # definition.
  defp action_users(
         %Widget{id: id, type: type, props: props, children: children},
         index,
         path,
         acc
       ) do
    parts =
      case Map.get(index, type) do
        %{events: events} ->
          for {_event, action, _disabled} <- Display.part_specs(events), action != nil, do: action

        _none ->
          []
      end

    acc =
      Enum.reduce(Enum.uniq([:action, :delete_action | parts]), acc, fn key, acc ->
        case is_map(props) && Map.get(props, key) do
          action when is_binary(action) -> [{action, location(id, path)} | acc]
          _other -> acc
        end
      end)

    children
    |> Enum.with_index()
    |> Enum.reduce(acc, fn {child, i}, acc -> action_users(child, index, path ++ [i], acc) end)
  end

  defp action_users(_text, _index, _path, acc), do: acc

  defp platform_problems(tree, index, keymap) do
    text_input? = has_role?(tree, index, @text_input_roles)
    ids = keymap |> Keymap.actions() |> Enum.map(& &1.id)

    shared =
      for %{platform: platform, hotkey: hotkey, actions: actions} <- Keymap.conflicts(keymap) do
        {sort_key(platform, hotkey, 1, hd(actions)),
         hotkey_problem(
           "#{inspect(platform)} hotkey #{Hotkey.to_aria(hotkey)} is used by " <>
             "#{join_words(Enum.map(actions, &inspect/1))}; remap or turn off all but one of them"
         )}
      end

    clashes =
      for id <- ids,
          platform <- Action.platforms(),
          hotkey <- List.wrap(Keymap.hotkey(keymap, id, platform)),
          {kind, text} <- key_clashes(hotkey, platform, text_input?) do
        {sort_key(platform, hotkey, kind, id),
         hotkey_problem(
           "#{inspect(platform)} hotkey #{Hotkey.to_aria(hotkey)} of #{inspect(id)} #{text}"
         )}
      end

    (shared ++ clashes)
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.map(&elem(&1, 1))
  end

  defp key_clashes(hotkey, platform, text_input?) do
    control =
      if hotkey in @control_keys,
        do: [
          {3,
           "takes over a key that focused controls need; " <>
             "add a modifier such as Control or remap it"}
        ],
        else: []

    editing =
      if text_input? and hotkey in Map.fetch!(@text_editing_keys, platform),
        do: [{4, "takes over a text-editing key while a text field is on screen; remap it"}],
        else: []

    control ++ editing
  end

  defp sort_key(platform, hotkey, kind, id) do
    {Enum.find_index(Action.platforms(), &(&1 == platform)), Hotkey.to_aria(hotkey), kind,
     Atom.to_string(id)}
  end

  defp has_role?(%Widget{type: type, children: children} = widget, index, roles) do
    case Map.get(index, type) do
      %{accessibility: _} = definition ->
        WidgetDef.role(definition, widget) in roles or
          Enum.any?(children, &has_role?(&1, index, roles))

      _other ->
        Enum.any?(children, &has_role?(&1, index, roles))
    end
  end

  defp has_role?(_text, _index, _roles), do: false

  defp join_words([one]), do: one

  defp join_words(words) do
    {init, [last]} = Enum.split(words, -1)
    Enum.join(init, ", ") <> " and " <> last
  end

  defp fail!(message), do: raise(ExUnit.AssertionError, message: message)
end
