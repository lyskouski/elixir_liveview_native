defmodule LiveViewNative.UI.HTMLRenderer do
  @moduledoc """
  A `LiveViewNative.UI.Renderer` that turns a widget tree of the core
  widgets into HTML.

  ADR 0001 fixes one pipeline: `~LVN` template, then a
  `LiveViewNative.UI.Widget` tree, then `LiveViewNative.UI.Diff` ops, then
  one renderer per platform. This is the renderer for the Web, and for the
  desktop, which shows the same HTML in a `:wx` WebView. It is pure: the
  state holds the tree and the HTML built from it, and every call returns a
  new state. `LiveViewNative.UI.App` delivers this HTML through a Phoenix
  LiveView, whose DOM patching updates the page in the browser. See
  `docs/adr/R-007.md` and `docs/adr/R-008.md`.

  It accepts only the widgets in `LiveViewNative.UI.Widgets.core/0`. Any
  other widget type is reported as `:unknown_widget_type`.

  ## Mapping

  The element names, class names and the `--lvn-*` custom properties below
  are a stable public contract. Renaming any of them is a breaking change.

  | Widget | Output | Prop → attribute |
  |---|---|---|
  | `Column` | `<div class="lvn-column">…children…</div>` | `spacing: n` → `style="--lvn-spacing:<n/16>rem"` |
  | `Row` | `<div class="lvn-row">…children…</div>` | `spacing: n` → `style="--lvn-spacing:<n/16>rem"` |
  | `Text` | `<span class="lvn-text">…children…</span>` | `font_size: n` → `style="font-size:<n/16>rem"` |
  | `Button` | `<button class="lvn-button lvn-button--<variant>" type="button">label</button>` | `disabled: true` → `disabled`; `width: n` → `style="width:<n/16>rem"`; `action: "id"` with an effective `:web` hotkey → `aria-keyshortcuts="<aria>"` and `label<kbd class="lvn-hotkey" aria-hidden="true"><hint></kbd>` |

  | `Container` | `<div class="lvn-container">…child…</div>` | `color: c` → class `lvn-container--<c>`; `padding`, `padding_x`, `padding_y`, `margin`, `margin_x`, `margin_y`, `width`, `height`, `border`, `radius` → `style="--lvn-<prop with _ as ->:<n/16>rem;…"`, in this order, only when set |
  | `Padding` | `<div class="lvn-padding">…child…</div>` | `padding`, `padding_x`, `padding_y` → `--lvn-padding`, `--lvn-padding-x`, `--lvn-padding-y` in `style` |
  | `Center` | `<div class="lvn-align lvn-align--center">…child…</div>` | none |
  | `Align` | `<div class="lvn-align lvn-align--<alignment>">…child…</div>` | `alignment` with `_` replaced by `-` (`bottom_end` → `lvn-align--bottom-end`) |
  | `SizedBox` | `<div class="lvn-sized-box">…child…</div>` | `width`, `height` → `--lvn-width`, `--lvn-height` in `style` |
  | `Spacer` | `<div class="lvn-spacer" aria-hidden="true" style="--lvn-flex:<flex>"></div>` | `flex: n` → `--lvn-flex:<n>` |
  | `Expanded` | `<div class="lvn-expanded" style="--lvn-flex:<flex>">…child…</div>` | `flex: n` → `--lvn-flex:<n>` |
  | `Flexible` | `<div class="lvn-flexible lvn-flexible--<fit>" style="--lvn-flex:<flex>">…child…</div>` | `flex: n` → `--lvn-flex:<n>` |
  | `Stack` | `<div class="lvn-stack lvn-stack--<alignment>">…children…</div>` | `alignment` with `_` replaced by `-` (`bottom_end` → `lvn-stack--bottom-end`) |
  | `Positioned` | `<div class="lvn-positioned">…child…</div>` | `top`, `bottom`, `start`, `end`, `width`, `height` → `--lvn-top`, `--lvn-bottom`, `--lvn-start`, `--lvn-end`, `--lvn-width`, `--lvn-height` in `style`, in this order, only when set |
  | `Wrap` | `<div class="lvn-wrap lvn-wrap--<direction> lvn-wrap--align-<alignment> lvn-wrap--cross-<cross_alignment>">…children…</div>` | `spacing`, `run_spacing` → `--lvn-spacing`, `--lvn-run-spacing` in `style`; `alignment` with `_` replaced by `-` |

  Class names: `lvn-column`, `lvn-row`, `lvn-text`, `lvn-button`,
  `lvn-button--filled`, `lvn-button--outlined`, `lvn-hotkey`,
  `lvn-container`, `lvn-container--background`, `lvn-container--surface`,
  `lvn-container--primary`, `lvn-padding`, `lvn-align`, `lvn-align--top-start`,
  `lvn-align--top-center`, `lvn-align--top-end`, `lvn-align--center-start`,
  `lvn-align--center`, `lvn-align--center-end`, `lvn-align--bottom-start`,
  `lvn-align--bottom-center`, `lvn-align--bottom-end`, `lvn-sized-box`,
  `lvn-spacer`, `lvn-expanded`, `lvn-flexible`, `lvn-flexible--loose`,
  `lvn-flexible--tight`, `lvn-stack`, `lvn-stack--top-start`,
  `lvn-stack--top-center`, `lvn-stack--top-end`, `lvn-stack--center-start`,
  `lvn-stack--center`, `lvn-stack--center-end`, `lvn-stack--bottom-start`,
  `lvn-stack--bottom-center`, `lvn-stack--bottom-end`, `lvn-positioned`,
  `lvn-wrap`, `lvn-wrap--horizontal`, `lvn-wrap--vertical`,
  `lvn-wrap--align-start`, `lvn-wrap--align-center`, `lvn-wrap--align-end`,
  `lvn-wrap--align-space-between`, `lvn-wrap--align-space-around`,
  `lvn-wrap--align-space-evenly`, `lvn-wrap--cross-start`,
  `lvn-wrap--cross-center` and `lvn-wrap--cross-end`.

  Custom properties: `--lvn-spacing`, `--lvn-padding`, `--lvn-padding-x`,
  `--lvn-padding-y`, `--lvn-margin`, `--lvn-margin-x`, `--lvn-margin-y`,
  `--lvn-width`, `--lvn-height`, `--lvn-border`, `--lvn-radius`,
  `--lvn-flex`, `--lvn-top`, `--lvn-bottom`, `--lvn-start`, `--lvn-end` and
  `--lvn-run-spacing`, plus the color token `--lvn-color-surface`. The
  stylesheet's `--lvn-base-text` and `--lvn-base-focus` are internal. See
  `docs/adr/R-020.md` and `docs/adr/R-021.md`.

  ### Screen transitions

  `LiveViewNative.UI.ScreenHost` adds the classes of
  `transition_classes/1` and the style of `transition_style/1` to its
  screen container, `<div class="lvn-screen" id="lvn-screen" …>`, after
  each navigation (see `docs/adr/R-016.md`):

  | Transition | Classes | Style |
  |---|---|---|
  | `NoTransition` | none | none |
  | `FadeTransition` | `lvn-transition lvn-transition--fade` | `--lvn-transition-duration:<n>ms` |
  | `SlideTransition` | `lvn-transition lvn-transition--slide-<left\\|right\\|up\\|down>` | `--lvn-transition-duration:<n>ms` |
  | `SwapTransition` | `lvn-transition lvn-transition--swap` | `--lvn-transition-duration:<n>ms` |

  A transition with `duration: 0` gets neither classes nor style, like
  `NoTransition`. The class names `lvn-transition`,
  `lvn-transition--fade`, `lvn-transition--slide-left`,
  `lvn-transition--slide-right`, `lvn-transition--slide-up`,
  `lvn-transition--slide-down`, `lvn-transition--swap` and the custom
  property `--lvn-transition-duration` are part of the stable contract.
  The stylesheet animates only `opacity` and `transform`, ends every
  animation at `opacity: 1; transform: none`, styles every transition
  rule under `.lvn-app`, and so turns all of them off with
  `prefers-reduced-motion: reduce`.

    * **Attributes** come in a fixed order, `id`, `class`, `type`,
      `disabled`, `aria-hidden`, `style`, `aria-keyshortcuts`, `phx-click`,
      `phx-value-lvn_widget`, `phx-value-lvn_event`, each only when
      present. Values are
      double-quoted. `disabled` is written as the bare word.
    * **`id`:** a widget's non-nil `id` becomes the `id` attribute, without a
      prefix. Unkeyed widgets get no `id`.
    * **Text nodes** are emitted exactly as given, untrimmed. No whitespace
      is added between tags.
    * **Escaping:** every text node and attribute value goes through
      `Phoenix.HTML.Engine.html_escape/1`.
    * **Sizes:** integer props are CSS pixels at the default text size and
      are written as `n / 16` `rem`, with at most 4 decimals and no trailing
      zeros (`16` → `1rem`, `20` → `1.25rem`, `8` → `0.5rem`), so they follow
      the user's text size.
    * **Defaults** are applied before rendering, so a `Button` without
      `:variant` gets `lvn-button--filled`.
    * **Events.** An enabled `Button` with a bound `on_press` handler gets
      `phx-click="<handler>" phx-value-lvn_widget="<id>"
      phx-value-lvn_event="on_press"`, which is the wire format of
      `LiveViewNative.UI.Event`. A disabled `Button` gets no `phx-*`
      attribute. Only `phx-click` is emitted: it fires on pointer up and on
      Enter and Space of the native `<button>`. No key, mouse-down, pointer
      or touch binding and no `tabindex` is ever added. See
      `docs/adr/R-009.md`.
    * **A widget with events must have an `id`,** because events find their
      widget by id. A widget with a non-empty `events` map and `id: nil` is
      rejected with `:missing_id`.
    * **A `Button` must have no children.** Its visible text is its `label`,
      which is also its accessible name. A `Button` with any child is
      rejected with `:children_not_allowed`.
    * **A `Button` must have a non-blank `label`.** An empty or
      whitespace-only `label` would give a button with no accessible name
      (WCAG 4.1.2), so it is rejected with `:blank_label`.
    * **Hotkeys.** `render/2` takes the option `keymap:`, a
      `LiveViewNative.UI.Action.Keymap` or `nil`. A `Button` whose `action`
      names an action in it, and whose effective `:web` hotkey is on, gets
      `aria-keyshortcuts` and, right after the label with no space between
      them, `<kbd class="lvn-hotkey" aria-hidden="true">hint</kbd>`. Both
      values come only from `LiveViewNative.UI.Action.Keymap.describe/3`
      with `:web` (`aria_keyshortcuts` and `hotkey_text`), so they never
      disagree. When the hotkey is turned off neither is emitted, and the
      button is the same as one without `action`. A disabled button keeps
      both and still gets no `phx-*` attribute. HTML always uses the `:web`
      hotkey: there is no OS detection, so a Mac browser shows and uses
      `Ctrl+S`, not `⌘S`. A `Button` with `action` is rejected with
      `:unknown_action` when the keymap is `nil` or has no such action,
      with `:action_without_on_press` when `on_press` is not bound, and
      with `:duplicate_action` when an earlier widget in pre-order names
      the same action. See `docs/adr/R-061.md`.
    * **Layout rules** (`docs/adr/R-020.md`). `Container`, `Padding`,
      `Center`, `Align`, `SizedBox`, `Expanded` and `Flexible` hold at most
      one child (`:too_many_children`); a `Spacer` holds none
      (`:children_not_allowed`). `Spacer`, `Expanded` and `Flexible` must
      be a direct child of a `Column` or a `Row` (`:not_in_flex_parent`).
      Sizes, padding, margins, borders and radii must be `0` or more and
      `flex` `1` or more (`:out_of_range`, with the `prop`).
      `docs/adr/R-021.md` adds: a `Positioned` holds at most one child
      (`:too_many_children`) and must be a direct child of a `Stack`
      (`:not_in_stack`, with `field: :type`); `Positioned` offsets and
      sizes and `Wrap` `spacing` and `run_spacing` must be `0` or more
      (`:out_of_range`). `Spacer`, `Expanded` and `Flexible` inside a
      `Stack` or a `Wrap` are `:not_in_flex_parent`. Per node the order is
      `:out_of_range`, the child count, `:not_in_flex_parent`, then
      `:not_in_stack`.

  The styles for these classes are in
  `priv/static/live_view_native_ui.css`; `stylesheet_path/0` returns its
  path. `LiveViewNative.UI.App` documents how to serve it with `Plug.Static`,
  and `LiveViewNative.UI.App.stylesheet/1` links it.

  ## How it keeps the renderer contract

    * **(a) Round trip.** `apply_ops/2` applies the ops with
      `LiveViewNative.UI.Diff.patch/2` and renders the whole new tree, so
      `html/1` after `apply_ops(render(old), Diff.diff(old, new))` equals
      `html/1` after `render(new)`.
    * **(b) Identity.** A keyed widget keeps the same `id` attribute after an
      `:update` or `:move`, and its element sits at the node's new position.
      `LiveViewNative.UI.App` delivers the HTML through LiveView, whose DOM
      patching matches elements by `id`, so the same DOM element, and so
      keyboard focus, is kept when it is updated. Focus after a screen
      switch is handled by `LiveViewNative.UI.ScreenHost`. Focus after a
      move or a removal inside one screen is not covered by a roadmap item
      yet.
    * **(c) Accessibility.** Each widget maps to the native HTML element for
      its declared role (`docs/adr/R-059.md`, "Web"), so the browser exposes
      role, name and state with no ARIA. See "Accessibility" below.
    * **(d) Errors.** The state is a plain struct. On `{:error, _}` the
      caller keeps its old state, whose `html/1` is unchanged.

  ## Examples

      iex> alias LiveViewNative.UI.{HTMLRenderer, Widget}
      iex> HTMLRenderer.render_to_string(Widget.new("Button", label: "Save"))
      {:ok, ~s(<button class="lvn-button lvn-button--filled" type="button">Save</button>)}

  ## Accessibility

  Covered by this module (WCAG 2.1 AA):

    * **Role, name and state (1.3.1, 4.1.2).** `Button` is a native
      `<button>`, named by its text content (the `label`), with the native
      `disabled` attribute. `Text` is a `<span>` whose text is read in
      place. `Column`, `Row` and the box layout widgets `Container`,
      `Padding`, `Center`, `Align`, `SizedBox`, `Expanded` and `Flexible`,
      and the stack layout widgets `Stack`, `Positioned` and `Wrap`, are
      `<div>` with no role of their own, so their children are read as
      without them. No `role` and no `aria-label` attribute is emitted.
    * **Decorative widgets (1.1.1, 1.3.1).** `Spacer` is the only
      decorative widget and gets `aria-hidden="true"`. It can have no
      children, so `aria-hidden` never hides content.
    * **Box colors (1.4.3, 1.4.11, 1.4.1).** A `Container`'s `color` is one
      of three tokens. Each sets the background and redefines
      `--lvn-color-text` and `--lvn-color-focus` for everything inside, so
      text keeps at least 4.5:1 and the focus ring at least 3:1 against
      the box. `color` never carries meaning by itself.
    * **Label in name (2.5.3).** A `Button`'s visible text is exactly its
      `label`, which is its accessible name. A blank `label` is rejected,
      so no button is rendered without a name (4.1.2).
    * **Keyboard (2.1.1, 2.1.2).** Every enabled `Button` is a native
      `<button type="button">`: it is in the tab order and activates with
      Enter and Space without script. No `tabindex` and no key handlers are
      emitted, so nothing can trap focus. A bound `on_press` uses only
      `phx-click`, which the browser fires for Enter and Space too, and which
      fires on pointer up, so a press can be cancelled (2.5.2). Binding adds
      no `role` or `aria-*` attribute and does not change the button's text.
      A disabled button emits no `phx-*` attribute, and its events are also
      rejected on the server (`LiveViewNative.UI.Event`).
    * **Meaningful order (1.3.2, 2.4.3).** Document order, and so tab order,
      is the widget tree's pre-order. `Align` and `Center` move their one
      child visually only; the stylesheet uses no `order` and no reversed
      flex direction. In a `Stack` the paint order is the tree order too:
      a later child is drawn on top and is read and focused later. There
      is no `z-index` prop. The only exception is
      `.lvn-stack > :focus-within`, which raises the child that holds focus
      above its later siblings so they never cover its focus indicator
      (2.4.7). `Wrap` alignment only distributes space. See
      `docs/adr/R-021.md`.
    * **Hotkeys (2.1.4, 4.1.2).** With a keymap, a `Button` bound to an
      action exposes its effective `:web` hotkey as `aria-keyshortcuts` and
      shows it in a `<kbd class="lvn-hotkey" aria-hidden="true">` hint. The
      hint is hidden from screen readers, so the accessible name is still
      exactly the `label` (2.5.3), and the shortcut is announced once,
      from `aria-keyshortcuts`. Remapping and turning a hotkey off
      (`LiveViewNative.UI.Action.Keymap.remap/4`, `disable/3`) change or
      remove both on the next render. No `accesskey`, no `tabindex` and no
      key handler attribute is emitted. The key press itself is handled by
      the `LvnHotkeys` hook in `priv/static/live_view_native_ui.js`, see
      `LiveViewNative.UI.App`.
    * **Screen transitions (2.2.2, 2.3.1, 2.3.3, 1.4.10).** The transition
      classes animate only `opacity` and `transform`, once per navigation,
      for at most 5000 ms, and end at full opacity with no transform, so
      contrast, focus outlines and layout after the animation are those of
      the screen without a transition. They add no ARIA attribute, so
      nothing is hidden from screen readers. With
      `prefers-reduced-motion: reduce` the stylesheet turns them off.
    * **Focus visible, contrast, not color alone, resize and reflow (2.4.7,
      1.4.3, 1.4.11, 1.4.1, 1.4.4, 1.4.10).** The stylesheet gives buttons a
      2px focus outline, colors with at least 4.5:1 for text and 3:1 for
      boundaries and the focus ring, a dashed border for disabled buttons,
      sizes in `rem`, no fixed button height and wrapping rows. Box layout
      sizes are `rem`, a box `height` is a `min-height`, boxes have
      `max-width: 100%`, and no box rule sets `overflow` or `outline`, so
      focus outlines inside a box are never clipped. The stack layout rules
      follow the same rules: `Positioned` offsets and sizes are `rem`, its
      `height` is a `min-height`, `.lvn-stack` and `.lvn-positioned` have
      `max-width: 100%`, `Positioned` uses only logical `inset-block-*`
      and `inset-inline-*` properties so it mirrors in right-to-left text,
      `.lvn-wrap` always wraps, and none of them sets a color, so contrast
      is that of the content. The contrast of text drawn over an image or
      another child in a `Stack` is the app's responsibility. The hotkey
      hint inherits the label's color and size, has no opacity and sizes
      only in `em`, so its contrast and reflow are the label's.

  Not applicable here, or left to later items:

    * Hotkeys on platforms other than `:web`, and avoiding OS and screen
      reader shortcuts: R-064 and R-065. Conflict checks:
      `LiveViewNative.UI.Test.assert_accessible/1`.
    * **Status messages (4.1.3)** are not applicable: this module emits no
      live region. `LiveViewNative.UI.ScreenHost` adds one that announces
      screen switches.
    * Keeping focus on a moved element in the live DOM, and moving focus
      after the focused element is removed: no roadmap item covers this
      yet. Screen switches are handled by `LiveViewNative.UI.ScreenHost`.
      `LiveViewNative.UI.App`
      delivers the HTML through LiveView's DOM patching, which matches
      elements by `id`.
    * **Hotkeys for layout (2.1.4)** are not applicable: the box and stack
      layout widgets have no events and no actions. A `Button` inside them
      keeps its `aria-keyshortcuts`.
    * A reusable check: `LiveViewNative.UI.Test.assert_accessible/1`. Dark
      mode and themes: R-029.
  """

  @behaviour LiveViewNative.UI.Renderer

  alias LiveViewNative.UI.{Diff, Transition, Widget, WidgetDef, Widgets}
  alias LiveViewNative.UI.Action.Keymap
  alias LiveViewNative.UI.Transition.{FadeTransition, SlideTransition, SwapTransition}

  defstruct tree: nil, html: "", keymap: nil

  @typedoc """
  The renderer state: the tree as given or patched, its HTML, and the keymap
  it was rendered with, which `apply_ops/2` reuses.
  """
  @type t :: %__MODULE__{tree: Widget.t(), html: String.t(), keymap: Keymap.t() | nil}

  @typedoc """
  Returned for a `Button` whose `action` cannot be used: `:unknown_action`
  (no keymap, or no such action), `:action_without_on_press` (`on_press` is
  not bound) or `:duplicate_action` (an earlier widget names the same
  action; `first_path` is that widget's path).
  """
  @type action_error :: %{
          required(:path) => Widget.path(),
          required(:field) => :props,
          required(:reason) => :unknown_action | :action_without_on_press | :duplicate_action,
          required(:prop) => :action,
          required(:message) => String.t(),
          optional(:first_path) => Widget.path()
        }

  @typedoc "Returned for a `Button` or a `Spacer` that has children."
  @type children_error :: %{
          path: Widget.path(),
          field: :children,
          reason: :children_not_allowed,
          message: String.t()
        }

  @typedoc "Returned for a `Button` whose `label` is empty or only whitespace."
  @type blank_label_error :: %{
          path: Widget.path(),
          field: :props,
          reason: :blank_label,
          prop: :label,
          message: String.t()
        }

  @typedoc """
  Returned for a negative size, padding, margin, border or radius, or a
  `flex` below `1`, of a box layout widget, and for a negative `Positioned`
  offset or size or `Wrap` spacing.
  """
  @type range_error :: %{
          path: Widget.path(),
          field: :props,
          reason: :out_of_range,
          prop: atom(),
          message: String.t()
        }

  @typedoc """
  Returned for a `Container`, `Padding`, `Center`, `Align`, `SizedBox`,
  `Expanded`, `Flexible` or `Positioned` with more than one child.
  """
  @type too_many_children_error :: %{
          path: Widget.path(),
          field: :children,
          reason: :too_many_children,
          message: String.t()
        }

  @typedoc """
  Returned for a `Spacer`, `Expanded` or `Flexible` that is the root or
  whose parent is not a `Column` or a `Row`.
  """
  @type not_in_flex_parent_error :: %{
          path: Widget.path(),
          field: :type,
          reason: :not_in_flex_parent,
          message: String.t()
        }

  @typedoc """
  Returned for a `Positioned` that is the root or whose parent is not a
  `Stack`.
  """
  @type not_in_stack_error :: %{
          path: Widget.path(),
          field: :type,
          reason: :not_in_stack,
          message: String.t()
        }

  @typedoc "Returned for a widget that has events but no `id`."
  @type missing_id_error :: %{
          path: Widget.path(),
          field: :events,
          reason: :missing_id,
          message: String.t()
        }

  @typedoc "A `render/2` error."
  @type render_error ::
          Widget.error()
          | WidgetDef.error()
          | blank_label_error()
          | children_error()
          | action_error()
          | missing_id_error()
          | range_error()
          | too_many_children_error()
          | not_in_flex_parent_error()
          | not_in_stack_error()

  @typedoc "Returned by `apply_ops/2` when the ops apply but leave an invalid tree."
  @type invalid_tree_error :: %{
          op: nil,
          index: nil,
          reason: :invalid_tree,
          errors: [render_error(), ...],
          message: String.t()
        }

  @typedoc "An `apply_ops/2` error."
  @type error :: Diff.error() | invalid_tree_error()

  @stylesheet "priv/static/live_view_native_ui.css"

  # The Web binding for each declared event of a core widget.
  @dom_bindings %{{"Button", :on_press} => :"phx-click"}

  # Box layout rules (docs/adr/R-020.md). The size props of a `Container`,
  # in declaration order, which is also the order of `style` and of
  # `:out_of_range` errors.
  @size_props [
    :padding,
    :padding_x,
    :padding_y,
    :margin,
    :margin_x,
    :margin_y,
    :width,
    :height,
    :border,
    :radius
  ]

  # Range-checked props per type, in declaration order, with their minimum.
  @range_props %{
    "Container" => Enum.map(@size_props, &{&1, 0}),
    "Padding" => [padding: 0, padding_x: 0, padding_y: 0],
    "SizedBox" => [width: 0, height: 0],
    "Spacer" => [flex: 1],
    "Expanded" => [flex: 1],
    "Flexible" => [flex: 1],
    "Positioned" => [top: 0, bottom: 0, start: 0, end: 0, width: 0, height: 0],
    "Wrap" => [spacing: 0, run_spacing: 0]
  }

  @single_child_types ~w(Container Padding Center Align SizedBox Expanded Flexible Positioned)
  @flex_child_types ~w(Spacer Expanded Flexible)
  @flex_parent_types ~w(Column Row)

  @doc """
  Renders `tree` from scratch and returns a new state.

  `opts` is `[]` or `[keymap: keymap]`, where `keymap` is a
  `LiveViewNative.UI.Action.Keymap` or `nil`. `[]` and `[keymap: nil]` give
  the same output. The keymap supplies the effective `:web` hotkey of every
  `Button` that sets `action` (see "Hotkeys" in the module documentation).

  The tree is checked with `LiveViewNative.UI.WidgetDef.validate_tree/2`
  against `LiveViewNative.UI.Widgets.core/0`, then every `Button` is checked
  for a blank `label`, for children and for its `action`, every widget
  with events for an `id`, and every box layout widget for the layout rules
  (see "Layout rules" in the module documentation).

  Returns `{:ok, state}`, whose tree is `tree` as given, or
  `{:error, errors}`: the `validate_tree/2` errors unchanged, or these
  errors in pre-order, per node in this order: `%{path: path, field:
  :props, reason: :blank_label, prop: :label, message: message}` for a
  `Button` `label` that is empty or only whitespace, `%{path: path, field:
  :children, reason: :children_not_allowed, message: message}` for a
  `Button` with children, `%{path: path, field: :props, reason:
  :unknown_action, prop: :action, message: message}` for an `action` that
  the keymap does not have (or when there is no keymap), `%{..., reason:
  :action_without_on_press}` for an `action` without a bound `on_press`,
  `%{..., reason: :duplicate_action, first_path: first_path}` for an
  `action` an earlier widget already names, and `%{path: path, field:
  :events, reason: :missing_id, message: message}` for a widget with events
  and no `id`. Then the box layout errors: `%{path: path, field: :props,
  reason: :out_of_range, prop: prop, message: message}` per negative size
  or `flex` below `1`, in prop declaration order; `%{path: path, field:
  :children, reason: :too_many_children, message: message}` for a
  single-child widget with two or more children, or `:children_not_allowed`
  for a `Spacer` with any child; and `%{path: path, field: :type, reason:
  :not_in_flex_parent, message: message}` for a `Spacer`, `Expanded` or
  `Flexible` that is not a direct child of a `Column` or `Row`; and
  `%{path: path, field: :type, reason: :not_in_stack, message: message}`
  for a `Positioned` that is not a direct child of a `Stack`.

  Raises `ArgumentError` for any other `opts`: another key, a repeated key,
  a value that is not a keyword list, or a `keymap` that is neither `nil`
  nor a `%LiveViewNative.UI.Action.Keymap{}`.
  """
  @impl LiveViewNative.UI.Renderer
  @spec render(Widget.t(), keyword()) :: {:ok, t()} | {:error, [render_error(), ...]}
  def render(tree, opts) do
    keymap = check_opts!(opts)

    case validate(tree, keymap) do
      {:ok, filled} ->
        {:ok, %__MODULE__{tree: tree, html: to_html(filled, keymap), keymap: keymap}}

      {:error, _errors} = error ->
        error
    end
  end

  @doc """
  Applies `ops` in list order and returns the new state.

  Uses `LiveViewNative.UI.Diff.patch/2`, then checks the final tree the same
  way `render/2` does, and renders it with the keymap the state was
  rendered with.

  Returns the `patch/2` error unchanged when an op cannot be applied, and
  `{:error, %{op: nil, index: nil, reason: :invalid_tree, errors: errors,
  message: message}}` when the final tree is invalid. The given state is
  never changed. Never raises for any `ops` value.
  """
  @impl LiveViewNative.UI.Renderer
  @spec apply_ops(t(), [Diff.op()]) :: {:ok, t()} | {:error, error()}
  def apply_ops(%__MODULE__{tree: tree, keymap: keymap}, ops) do
    with {:ok, new_tree} <- Diff.patch(tree, ops) do
      case validate(new_tree, keymap) do
        {:ok, filled} ->
          {:ok, %__MODULE__{tree: new_tree, html: to_html(filled, keymap), keymap: keymap}}

        {:error, errors} ->
          {:error, invalid_tree(errors)}
      end
    end
  end

  @doc """
  Returns the HTML of the state's tree as a binary, with prop defaults
  applied.
  """
  @spec html(t()) :: String.t()
  def html(%__MODULE__{html: html}), do: html

  @doc """
  Renders `tree` and returns its HTML.

  Returns `{:ok, html}` or the `render/2` error.
  """
  @spec render_to_string(Widget.t()) :: {:ok, String.t()} | {:error, [render_error(), ...]}
  def render_to_string(tree) do
    case render(tree, []) do
      {:ok, state} -> {:ok, html(state)}
      {:error, _errors} = error -> error
    end
  end

  @doc """
  Returns the absolute path of the stylesheet that styles the HTML this
  renderer emits, `priv/static/live_view_native_ui.css` in the
  `:live_view_native` application.
  """
  @spec stylesheet_path() :: String.t()
  def stylesheet_path, do: Application.app_dir(:live_view_native, @stylesheet)

  @doc """
  Returns the CSS class names for a screen transition, in order.

      iex> alias LiveViewNative.UI.HTMLRenderer
      iex> alias LiveViewNative.UI.Transition.{NoTransition, SlideTransition}
      iex> HTMLRenderer.transition_classes(SlideTransition.new(direction: :up))
      ["lvn-transition", "lvn-transition--slide-up"]
      iex> HTMLRenderer.transition_classes(NoTransition.new())
      []

  A transition with `duration: 0` returns `[]`, because it must not
  animate. See "Screen transitions" in the module documentation.

  Raises `ArgumentError` when `transition` is not a valid
  `LiveViewNative.UI.Transition` struct.
  """
  @spec transition_classes(Transition.t()) :: [String.t()]
  def transition_classes(transition) do
    case check_transition!("transition_classes/1", transition) do
      %{duration: 0} -> []
      %FadeTransition{} -> ["lvn-transition", "lvn-transition--fade"]
      %SlideTransition{direction: d} -> ["lvn-transition", "lvn-transition--slide-#{d}"]
      %SwapTransition{} -> ["lvn-transition", "lvn-transition--swap"]
    end
  end

  @doc """
  Returns the inline style that sets a screen transition's duration, or
  `nil` when it needs none.

      iex> alias LiveViewNative.UI.HTMLRenderer
      iex> alias LiveViewNative.UI.Transition.FadeTransition
      iex> HTMLRenderer.transition_style(FadeTransition.new(duration: 250))
      "--lvn-transition-duration:250ms"
      iex> HTMLRenderer.transition_style(FadeTransition.new(duration: 0))
      nil

  Returns `nil` for `NoTransition` and for a `duration` of `0`. Raises
  `ArgumentError` when `transition` is not a valid
  `LiveViewNative.UI.Transition` struct.
  """
  @spec transition_style(Transition.t()) :: String.t() | nil
  def transition_style(transition) do
    case check_transition!("transition_style/1", transition) do
      %{duration: 0} -> nil
      %{duration: duration} -> "--lvn-transition-duration:#{duration}ms"
    end
  end

  defp check_transition!(fun_arity, transition) do
    if Transition.transition?(transition) do
      transition
    else
      raise ArgumentError,
            "#{inspect(__MODULE__)}.#{fun_arity} expects a LiveViewNative.UI.Transition " <>
              "struct with valid fields, got: #{inspect(transition)}"
    end
  end

  # Options and validation

  # Returns the keymap (or nil). `[]` and `[keymap: nil]` are the same.
  defp check_opts!([]), do: nil
  defp check_opts!(keymap: nil), do: nil
  defp check_opts!(keymap: %Keymap{} = keymap), do: keymap

  defp check_opts!(opts) do
    raise ArgumentError,
          "#{inspect(__MODULE__)}.render/2 takes no options other than :keymap, expected [] " <>
            "or [keymap: %LiveViewNative.UI.Action.Keymap{} | nil], got: #{inspect(opts)}"
  end

  defp validate(tree, keymap) do
    with {:ok, filled} <- WidgetDef.validate_tree(tree, Widgets.core()) do
      {errors, _seen} = node_errors(filled, [], {[], %{}}, keymap, nil)

      case Enum.reverse(errors) do
        [] -> {:ok, filled}
        errors -> {:error, errors}
      end
    end
  end

  # Collects the errors of every node in pre-order, prepended to `acc`. `seen`
  # maps each `action` string already named to the path of the first widget
  # that named it. `parent` is the parent's type, or `nil` for the root. Per
  # node: the `Button` checks, then the `action` checks, then `:missing_id`,
  # then the box layout checks, then the children.
  defp node_errors(%Widget{} = widget, path, {acc, seen}, keymap, parent) do
    acc = button_errors(widget, path, acc)
    {acc, seen} = action_errors(widget, path, {acc, seen}, keymap)

    acc =
      if map_size(widget.events) > 0 and is_nil(widget.id) do
        error = %{
          path: path,
          field: :events,
          reason: :missing_id,
          message:
            "a widget with events must have an id, because events find their widget by " <>
              "id; set :id"
        }

        [error | acc]
      else
        acc
      end

    acc = box_errors(widget, path, parent, acc)

    widget.children
    |> Enum.with_index()
    |> Enum.reduce({acc, seen}, fn {child, i}, state ->
      node_errors(child, path ++ [i], state, keymap, widget.type)
    end)
  end

  defp node_errors(_text, _path, state, _keymap, _parent), do: state

  # The layout errors of one node (R-020, R-021), prepended to `acc`, in
  # this order: `:out_of_range` per prop in declaration order, then
  # `:too_many_children` or `:children_not_allowed`, then
  # `:not_in_flex_parent`, then `:not_in_stack`.
  defp box_errors(%Widget{type: type, props: props, children: children}, path, parent, acc) do
    acc =
      @range_props
      |> Map.get(type, [])
      |> Enum.reduce(acc, fn {prop, min}, acc ->
        case props do
          %{^prop => value} when is_number(value) and value < min ->
            [range_error(path, prop, min, value) | acc]

          _in_range_or_unset ->
            acc
        end
      end)

    acc = child_count_errors(type, children, path, acc)

    acc =
      if type in @flex_child_types and parent not in @flex_parent_types do
        error = %{
          path: path,
          field: :type,
          reason: :not_in_flex_parent,
          message:
            "a #{type} takes a share of the free space of its Column or Row, but it is " <>
              "#{where(parent)}; place it directly in a Column or a Row"
        }

        [error | acc]
      else
        acc
      end

    if type == "Positioned" and parent != "Stack" do
      error = %{
        path: path,
        field: :type,
        reason: :not_in_stack,
        message:
          "a Positioned is placed by offsets from the edges of its Stack, but it is " <>
            "#{where(parent)}; place it directly in a Stack"
      }

      [error | acc]
    else
      acc
    end
  end

  defp where(nil), do: "the root"
  defp where(parent), do: "inside a #{parent}"

  defp child_count_errors(type, [_, _ | _] = children, path, acc)
       when type in @single_child_types do
    error = %{
      path: path,
      field: :children,
      reason: :too_many_children,
      message:
        "a #{type} holds at most one child, got: #{length(children)}; wrap the children " <>
          "in a Column or a Row"
    }

    [error | acc]
  end

  defp child_count_errors("Spacer", [_ | _], path, acc) do
    error = %{
      path: path,
      field: :children,
      reason: :children_not_allowed,
      message:
        "a Spacer is empty space and is hidden from screen readers, so it cannot hold " <>
          "content; move the children out of the Spacer"
    }

    [error | acc]
  end

  defp child_count_errors(_type, _children, _path, acc), do: acc

  defp range_error(path, prop, min, value) do
    %{
      path: path,
      field: :props,
      reason: :out_of_range,
      prop: prop,
      message: "#{inspect(prop)} must be #{min} or more, got: #{inspect(value)}"
    }
  end

  # The errors of one `Button`, prepended to `acc`: a blank label (no
  # accessible name, WCAG 4.1.2) and then children (WCAG 2.5.3).
  defp button_errors(%Widget{type: "Button", props: props, children: children}, path, acc) do
    acc =
      if String.trim(props.label) == "" do
        error = %{
          path: path,
          field: :props,
          reason: :blank_label,
          prop: :label,
          message:
            "a Button's :label is its visible text and its accessible name, so it cannot be " <>
              "empty or only whitespace; set :label to text that says what the button does"
        }

        [error | acc]
      else
        acc
      end

    case children do
      [] ->
        acc

      [_ | _] ->
        error = %{
          path: path,
          field: :children,
          reason: :children_not_allowed,
          message:
            "a Button must have no children, its visible text comes from its :label prop; " <>
              "remove the children and set :label instead"
        }

        [error | acc]
    end
  end

  defp button_errors(_widget, _path, acc), do: acc

  # The errors of a `Button` that sets `action`, prepended to `acc`, in this
  # order: `:unknown_action`, `:action_without_on_press`,
  # `:duplicate_action`. Each check is independent.
  defp action_errors(
         %Widget{type: "Button", props: %{action: action}} = widget,
         path,
         {acc, seen},
         keymap
       )
       when is_binary(action) do
    acc =
      case __resolve_action__(keymap, action) do
        {:ok, _id} -> acc
        :error -> [unknown_action_error(path, action, keymap) | acc]
      end

    acc =
      if Map.has_key?(widget.events, :on_press) do
        acc
      else
        error = %{
          path: path,
          field: :props,
          reason: :action_without_on_press,
          prop: :action,
          message:
            "a Button with :action #{inspect(action)} must bind :on_press, because its " <>
              "hotkey triggers on_press; add events: [on_press: \"handler\"] or remove :action"
        }

        [error | acc]
      end

    case Map.fetch(seen, action) do
      {:ok, first_path} ->
        error = %{
          path: path,
          field: :props,
          reason: :duplicate_action,
          prop: :action,
          first_path: first_path,
          message:
            "the Button at #{inspect(path)} names :action #{inspect(action)}, which the widget " <>
              "at #{inspect(first_path)} already names; a hotkey must trigger exactly one " <>
              "control, so remove :action from one of them"
        }

        {[error | acc], seen}

      :error ->
        {acc, Map.put(seen, action, path)}
    end
  end

  defp action_errors(_widget, _path, state, _keymap), do: state

  defp unknown_action_error(path, action, keymap) do
    detail =
      case keymap do
        nil ->
          "there is no keymap; return one from keymap/1 in the UI App, or pass " <>
            "keymap: to render/2"

        %Keymap{} ->
          known = Enum.map(Keymap.actions(keymap), &Atom.to_string(&1.id))
          "the keymap has no such action, known actions: #{inspect(known)}"
      end

    %{
      path: path,
      field: :props,
      reason: :unknown_action,
      prop: :action,
      message: "a Button names :action #{inspect(action)}, but #{detail}"
    }
  end

  @doc false
  # The id of the action in `keymap` whose `Atom.to_string/1` equals
  # `action`, or `:error`. Never creates an atom. Shared with
  # `LiveViewNative.UI.App`.
  @spec __resolve_action__(Keymap.t() | nil, term()) :: {:ok, atom()} | :error
  def __resolve_action__(%Keymap{} = keymap, action) when is_binary(action) do
    case Enum.find(Keymap.actions(keymap), &(Atom.to_string(&1.id) == action)) do
      nil -> :error
      found -> {:ok, found.id}
    end
  end

  def __resolve_action__(_keymap, _action), do: :error

  defp invalid_tree([first | _] = errors) do
    %{
      op: nil,
      index: nil,
      reason: :invalid_tree,
      errors: errors,
      message: "the ops produce an invalid tree: #{first.message}"
    }
  end

  # HTML

  defp to_html(tree, keymap), do: tree |> render_node(keymap) |> IO.iodata_to_binary()

  defp render_node(text, _keymap) when is_binary(text), do: escape(text)

  defp render_node(%Widget{type: "Column"} = widget, keymap) do
    container("div", widget, "lvn-column", style("--lvn-spacing", widget.props[:spacing]), keymap)
  end

  defp render_node(%Widget{type: "Row"} = widget, keymap) do
    container("div", widget, "lvn-row", style("--lvn-spacing", widget.props[:spacing]), keymap)
  end

  defp render_node(%Widget{type: "Text"} = widget, keymap) do
    container("span", widget, "lvn-text", style("font-size", widget.props[:font_size]), keymap)
  end

  defp render_node(%Widget{type: "Button", props: props} = widget, keymap) do
    {aria, hint} = hotkey_attrs(keymap, props[:action])

    attrs =
      [
        id: widget.id,
        class: "lvn-button lvn-button--#{props.variant}",
        type: "button",
        disabled: props.disabled,
        style: style("width", props[:width]),
        "aria-keyshortcuts": aria
      ] ++ event_attrs(widget, :on_press, props.disabled)

    ["<button", attrs(attrs), ">", escape(props.label), hint, "</button>"]
  end

  defp render_node(%Widget{type: "Container", props: props} = widget, keymap) do
    class =
      case props[:color] do
        nil -> "lvn-container"
        color -> "lvn-container lvn-container--#{color}"
      end

    box(widget, class, size_pairs(props, @size_props), [], keymap)
  end

  defp render_node(%Widget{type: "Padding", props: props} = widget, keymap) do
    pairs = size_pairs(props, [:padding, :padding_x, :padding_y])
    box(widget, "lvn-padding", pairs, [], keymap)
  end

  defp render_node(%Widget{type: "Center"} = widget, keymap) do
    box(widget, "lvn-align lvn-align--center", [], [], keymap)
  end

  defp render_node(%Widget{type: "Align", props: props} = widget, keymap) do
    box(widget, "lvn-align lvn-align--#{css_name(props.alignment)}", [], [], keymap)
  end

  defp render_node(%Widget{type: "SizedBox", props: props} = widget, keymap) do
    box(widget, "lvn-sized-box", size_pairs(props, [:width, :height]), [], keymap)
  end

  defp render_node(%Widget{type: "Spacer", props: props} = widget, keymap) do
    box(widget, "lvn-spacer", flex_pairs(props), ["aria-hidden": "true"], keymap)
  end

  defp render_node(%Widget{type: "Expanded", props: props} = widget, keymap) do
    box(widget, "lvn-expanded", flex_pairs(props), [], keymap)
  end

  defp render_node(%Widget{type: "Flexible", props: props} = widget, keymap) do
    box(widget, "lvn-flexible lvn-flexible--#{props.fit}", flex_pairs(props), [], keymap)
  end

  defp render_node(%Widget{type: "Stack", props: props} = widget, keymap) do
    box(widget, "lvn-stack lvn-stack--#{css_name(props.alignment)}", [], [], keymap)
  end

  defp render_node(%Widget{type: "Positioned", props: props} = widget, keymap) do
    pairs = size_pairs(props, [:top, :bottom, :start, :end, :width, :height])
    box(widget, "lvn-positioned", pairs, [], keymap)
  end

  defp render_node(%Widget{type: "Wrap", props: props} = widget, keymap) do
    class =
      "lvn-wrap lvn-wrap--#{props.direction} lvn-wrap--align-#{css_name(props.alignment)} " <>
        "lvn-wrap--cross-#{props.cross_alignment}"

    box(widget, class, size_pairs(props, [:spacing, :run_spacing]), [], keymap)
  end

  defp container(tag, %Widget{id: id, children: children}, class, style, keymap) do
    [
      "<",
      tag,
      attrs(id: id, class: class, style: style),
      ">",
      Enum.map(children, &render_node(&1, keymap)),
      "</",
      tag,
      ">"
    ]
  end

  # A box layout `<div>` (R-020). `pairs` are `{custom_property, value}`
  # strings, `nil` values dropped, joined with `;`; no pairs left means no
  # `style`. `extra` is `[]` or `["aria-hidden": "true"]`, which goes
  # before `style`, as in the exact `Spacer` output of docs/adr/R-020.md.
  defp box(%Widget{id: id, children: children}, class, pairs, extra, keymap) do
    style =
      case for({property, value} <- pairs, value != nil, do: "#{property}:#{value}") do
        [] -> nil
        declarations -> Enum.join(declarations, ";")
      end

    [
      "<div",
      attrs([id: id, class: class] ++ extra ++ [style: style]),
      ">",
      Enum.map(children, &render_node(&1, keymap)),
      "</div>"
    ]
  end

  # `{"--lvn-<prop>", "<n/16>rem"}` for each of `names`, `nil` when unset.
  defp size_pairs(props, names) do
    for name <- names do
      value = if props[name], do: "#{__rem__(props[name])}rem"
      {"--lvn-#{css_name(name)}", value}
    end
  end

  # The flex factor is a unitless integer; the default `1` is already filled.
  defp flex_pairs(props), do: [{"--lvn-flex", Integer.to_string(props.flex)}]

  defp css_name(atom), do: atom |> Atom.to_string() |> String.replace("_", "-")

  # `{aria_keyshortcuts, hint_iodata}` for a `Button`'s `action`, or
  # `{nil, []}` when there is no effective `:web` hotkey. Both values come
  # from the one `Keymap.describe/3` result, so they never disagree. The
  # hint follows the label with no whitespace; CSS adds the gap, so the
  # accessible name gets no trailing space.
  defp hotkey_attrs(keymap, action) do
    with {:ok, id} <- __resolve_action__(keymap, action),
         %{aria_keyshortcuts: aria, hotkey_text: text} when is_binary(aria) <-
           Keymap.describe(keymap, id, :web) do
      {aria, [~s(<kbd class="lvn-hotkey" aria-hidden="true">), escape(text), "</kbd>"]}
    else
      _no_hotkey -> {nil, []}
    end
  end

  # The `phx-*` attributes for one bound event, or none when the event is
  # unbound or the widget is disabled. Only `phx-click` is ever emitted: it
  # fires on pointer up and on Enter and Space of a native `<button>`, so
  # keyboard and pointer share one path (WCAG 2.1.1, 2.5.2). See
  # `@dom_bindings`.
  defp event_attrs(%Widget{type: type, id: id, events: events}, event, disabled) do
    case {events, disabled} do
      {%{^event => handler}, false} ->
        [
          {Map.fetch!(@dom_bindings, {type, event}), handler},
          "phx-value-lvn_widget": id,
          "phx-value-lvn_event": Atom.to_string(event)
        ]

      _unbound_or_disabled ->
        []
    end
  end

  defp style(_property, nil), do: nil
  defp style(property, n), do: "#{property}:#{__rem__(n)}rem"

  # Keeps the order of `attrs`, drops nil and false values.
  defp attrs(attrs) do
    for {name, value} <- attrs, value != nil and value != false do
      case value do
        true -> [" ", Atom.to_string(name)]
        value -> [" ", Atom.to_string(name), "=\"", escape(value), "\""]
      end
    end
  end

  defp escape(value), do: Phoenix.HTML.Engine.html_escape(value)

  @doc false
  # `n / 16` with at most 4 decimals and no trailing zeros. Not
  # `Float.to_string/1`, which uses exponent form for large values.
  @spec __rem__(number()) :: String.t()
  def __rem__(n) do
    string = :erlang.float_to_binary(n / 16, decimals: 4)

    string =
      if String.contains?(string, ".") do
        string |> String.trim_trailing("0") |> String.trim_trailing(".")
      else
        string
      end

    if string == "-0", do: "0", else: string
  end
end
