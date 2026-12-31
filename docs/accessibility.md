# Accessibility: how LiveViewNative.UI meets WCAG 2.1 AA

This document says, for every WCAG 2.1 level A and AA success criterion,
whether the framework meets it, shares it with the app, or leaves it to the
app, and which tests prove it. It then lists, for every core widget
(`LiveViewNative.UI.Widgets.core/0`), what assistive technology is told
and how the widget is used from a keyboard. It was written for roadmap item
R-035 (`docs/adr/R-035.md`); later platform items extend it.

The audit behind it:

- `test/live_view_native/ui/accessibility_audit_test.exs` checks every
  state of every core widget from the catalog in
  `test/support/accessibility_catalog.ex`: no problem from
  `LiveViewNative.UI.Test.accessibility_problems/2`, the role, name, value
  and state listed below through `assert_widget/2`, decorative content
  hidden, hotkeys exposed and removable, live regions, non-color cues, and
  every state change through the keyboard-equivalent helpers in a running
  App.
- `test/live_view_native/ui/contrast_audit_test.exs` checks that the
  stylesheet's default colors equal `LiveViewNative.UI.Theme.default/0`,
  that every color pair the stylesheet uses reaches its minimum and is a
  pair `LiveViewNative.UI.Theme.contrast_pairs/0` validates, that every
  focusable element has a visible focus outline, and that nothing blocks
  zoom.
- `test/docs/accessibility_doc_test.exs` checks this document's structure.

## Statuses

- **met by the framework**: every app built from the core widgets meets it
  without doing anything.
- **shared**: the framework provides the means, and the app must use them
  correctly (for example, give a meaningful label).
- **app responsibility**: content or behavior the framework cannot know.
- **not applicable**: the framework renders nothing the criterion covers.

## Success criteria

| Criterion | Name | Level | Status | How it is met | Tests |
|---|---|---|---|---|---|
| 1.1.1 | Non-text Content | A | shared | `Image` needs `alt` or `decorative: true`; `Icon` and `Avatar` need `label` or `decorative: true`; `IconButton` and `FloatingActionButton` need `label`. Decorative content is hidden from assistive technology (`LiveViewNative.UI.WidgetDef.hidden?/2`). The app writes the text. | `test/live_view_native/ui/accessibility_audit_test.exs`, `test/live_view_native/ui/widgets/text_media_test.exs`, `test/live_view_native/ui/widgets/display_test.exs` |
| 1.2.1 | Audio-only and Video-only (Prerecorded) | A | not applicable | No core widget plays audio or video. | — |
| 1.2.2 | Captions (Prerecorded) | A | not applicable | No core widget plays media. | — |
| 1.2.3 | Audio Description or Media Alternative (Prerecorded) | A | not applicable | No core widget plays media. | — |
| 1.2.4 | Captions (Live) | AA | not applicable | No core widget plays media. | — |
| 1.2.5 | Audio Description (Prerecorded) | AA | not applicable | No core widget plays media. | — |
| 1.3.1 | Info and Relationships | A | met by the framework | Every widget declares a role, name, value and state (`LiveViewNative.UI.WidgetDef` `accessibility`); `LiveViewNative.UI.HTMLRenderer` renders native elements first and ARIA where none fits; labels are tied to inputs, errors to fields, tabs to panels. | `test/live_view_native/ui/accessibility_audit_test.exs`, `test/live_view_native/ui/assert_accessible_test.exs`, `test/live_view_native/ui/html_renderer_test.exs` |
| 1.3.2 | Meaningful Sequence | A | met by the framework | DOM order equals tree order; `Scaffold` puts its slots in a fixed reading order; `Stack` and `Positioned` never reorder the DOM. | `test/live_view_native/ui/widgets/app_structure_test.exs`, `test/live_view_native/ui/widgets/stack_layout_test.exs` |
| 1.3.3 | Sensory Characteristics | A | app responsibility | Instructions written by the app must not rely on shape, place or sound. | — |
| 1.3.4 | Orientation | AA | met by the framework | No widget or stylesheet rule locks orientation; `Adaptive` picks a layout by width, not by orientation. | `test/live_view_native/ui/widgets/adaptive_test.exs` |
| 1.3.5 | Identify Input Purpose | AA | shared | `TextField` renders a native labelled input; the framework has no `autocomplete` prop yet, so the app cannot set the purpose of personal-data fields. Recorded as an open point for a later item. | `test/live_view_native/ui/widgets/inputs_test.exs` |
| 1.4.1 | Use of Color | A | met by the framework | Every state that changes color also changes an ARIA state, text, an icon or the border: selected `ListTile` and `Chip` (`aria-pressed`, check icon), current `NavigationItem` (`aria-current`), selected `Tab` (`aria-selected`), invalid fields (`aria-invalid`, message), `Switch` (`checked`). | `test/live_view_native/ui/accessibility_audit_test.exs`, `test/live_view_native/ui/stylesheet_test.exs` |
| 1.4.2 | Audio Control | A | not applicable | No core widget plays sound. | — |
| 1.4.3 | Contrast (Minimum) | AA | met by the framework | `LiveViewNative.UI.Theme` rejects any theme below 4.5:1 for every text pair the stylesheet uses (`contrast_pairs/0`), in both variants. Disabled controls are exempt (incidental text). The `TextField` placeholder uses the text color (fixed in "Audit R-035"). | `test/live_view_native/ui/contrast_audit_test.exs`, `test/live_view_native/ui/theme_test.exs` |
| 1.4.4 | Resize Text | AA | met by the framework | Every font size is in `rem` or `em`; no `px` font size, no fixed text heights, no `maximum-scale` or `user-scalable=no`. | `test/live_view_native/ui/contrast_audit_test.exs`, `test/live_view_native/ui/stylesheet_test.exs` |
| 1.4.5 | Images of Text | AA | app responsibility | The framework renders text as text; the app must not put text in images. | — |
| 1.4.10 | Reflow | AA | met by the framework | Rows, bars and grids wrap; boxes reflow at 320 CSS px; only `ScrollView` with `direction: :horizontal` scrolls in two dimensions. | `test/live_view_native/ui/stylesheet_test.exs` |
| 1.4.11 | Non-text Contrast | AA | met by the framework | `Theme` rejects any theme below 3:1 for borders, focus rings, fills and indicators on background and surface. | `test/live_view_native/ui/contrast_audit_test.exs`, `test/live_view_native/ui/theme_test.exs` |
| 1.4.12 | Text Spacing | AA | met by the framework | Line heights are unitless and no text container has a fixed height, so user text-spacing styles do not clip text. | `test/live_view_native/ui/stylesheet_test.exs` |
| 1.4.13 | Content on Hover or Focus | AA | met by the framework | A `Tooltip` bubble stays while hovered, closes with Escape without moving focus, and never hides the control. | `test/js/tooltip.test.mjs`, `test/live_view_native/ui/widgets/overlays_test.exs` |
| 2.1.1 | Keyboard | A | met by the framework | Every control is a native button or input, or has `tabindex="0"` and Enter and Space; `assert_accessible/2` reports `:unreachable` and `:pointer_only`; every gesture has a button. | `test/live_view_native/ui/accessibility_audit_test.exs`, `test/live_view_native/ui/assert_accessible_test.exs`, `test/live_view_native/ui/widgets/gesture_detector_test.exs` |
| 2.1.2 | No Keyboard Trap | A | met by the framework | Open `Dialog`, `BottomSheet` and `Drawer` close with Escape and return focus to the opener. | `test/js/dialog.test.mjs`, `test/js/drawer.test.mjs` |
| 2.1.4 | Character Key Shortcuts | A | met by the framework | Hotkeys come from `LiveViewNative.UI.Action.Keymap`, where each can be remapped or turned off; `aria-keyshortcuts` and the visible hint follow the effective hotkey and disappear when it is off; `assert_accessible/2` reports `:hotkey_conflict`. | `test/live_view_native/ui/accessibility_audit_test.exs`, `test/live_view_native/ui/action/keymap_test.exs`, `test/js/hotkeys.test.mjs` |
| 2.2.1 | Timing Adjustable | A | shared | A `Snackbar` auto-closes after `duration`, pauses while hovered or focused, and stays open with an action or `duration: :infinity`. The app chooses the duration. | `test/js/snackbar.test.mjs`, `test/live_view_native/ui/widgets/overlays_test.exs` |
| 2.2.2 | Pause, Stop, Hide | A | met by the framework | Transitions and implicit animations are short (300 ms and 400 ms by default) and are turned off under `prefers-reduced-motion: reduce`. | `test/live_view_native/ui/widgets/animations_test.exs`, `test/live_view_native/ui/stylesheet_test.exs` |
| 2.3.1 | Three Flashes or Below Threshold | A | met by the framework | No widget flashes; no test checks it beyond the reduced-motion rules. | — |
| 2.4.1 | Bypass Blocks | A | shared | `Scaffold` renders a `<main>` landmark, `AppBar` a banner and the bars navigation landmarks; the app uses `Scaffold`. | `test/live_view_native/ui/widgets/app_structure_test.exs` |
| 2.4.2 | Page Titled | A | shared | `LiveViewNative.UI.App` sets `:page_title` from `title:`; the app gives a meaningful title. | `test/live_view_native/ui/app_test.exs` |
| 2.4.3 | Focus Order | A | met by the framework | Focus follows tree order; overlays move focus in and back to the opener; screen changes move focus to the new screen. | `test/js/dialog.test.mjs`, `test/js/drawer.test.mjs`, `test/js/screen_focus.test.mjs`, `test/js/switcher_focus.test.mjs` |
| 2.4.4 | Link Purpose (In Context) | A | shared | The form error summary links name the field and the error; other link text is the app's. | `test/live_view_native/ui/widgets/form_test.exs` |
| 2.4.5 | Multiple Ways | AA | app responsibility | Navigation structure is the app's. | — |
| 2.4.6 | Headings and Labels | AA | shared | Every input, bar and overlay needs a label or title (a blank one is a validation error); the app writes descriptive text. | `test/live_view_native/ui/widgets/inputs_test.exs`, `test/live_view_native/ui/widgets/app_structure_test.exs` |
| 2.4.7 | Focus Visible | AA | met by the framework | Every focusable element the HTML renderer emits for a catalog entry has a `:focus-visible` outline of at least 2px in `--lvn-color-focus`. | `test/live_view_native/ui/contrast_audit_test.exs`, `test/live_view_native/ui/stylesheet_test.exs` |
| 2.5.1 | Pointer Gestures | A | met by the framework | Every `GestureDetector` gesture (double tap, long press, swipes) has a single-pointer button; `assert_accessible/2` reports any other path-based event as `:pointer_only`. | `test/live_view_native/ui/widgets/gesture_detector_test.exs`, `test/js/gesture.test.mjs` |
| 2.5.2 | Pointer Cancellation | A | met by the framework | Only `phx-click` is emitted, which fires on pointer up on native buttons. | `test/live_view_native/ui/html_renderer_test.exs`, `test/js/gesture.test.mjs` |
| 2.5.3 | Label in Name | A | met by the framework | The visible label is the accessible name; the hotkey hint is `aria-hidden`; `assert_accessible/2` reports `:adjacent_text`. | `test/live_view_native/ui/accessibility_audit_test.exs`, `test/live_view_native/ui/assert_accessible_test.exs` |
| 2.5.4 | Motion Actuation | A | not applicable | No core widget reacts to device motion. | — |
| 3.1.1 | Language of Page | A | shared | The root layout example in the `LiveViewNative.UI.App` documentation sets `<html lang="en">`; the root layout is the app's, so the app sets its language. No test covers it. | — |
| 3.1.2 | Language of Parts | AA | app responsibility | The framework has no per-widget language prop. | — |
| 3.2.1 | On Focus | A | met by the framework | No widget changes context on focus. | `test/live_view_native/ui/accessibility_audit_test.exs` |
| 3.2.2 | On Input | A | shared | Inputs send `on_change`; a `Form` submits only on Enter or its submit button. What the app does with a change is the app's. | `test/live_view_native/ui/widgets/form_test.exs`, `test/live_view_native/ui/widgets/inputs_test.exs` |
| 3.2.3 | Consistent Navigation | AA | app responsibility | The app keeps its navigation consistent. | — |
| 3.2.4 | Consistent Identification | AA | app responsibility | The app names the same function the same way. | — |
| 3.3.1 | Error Identification | A | met by the framework | A field with `error` is `aria-invalid` and described by the message; a `Form` shows an error summary (`role="alert"`) that links to each field. | `test/live_view_native/ui/widgets/form_test.exs`, `test/live_view_native/ui/accessibility_audit_test.exs` |
| 3.3.2 | Labels or Instructions | A | met by the framework | Every input has a required visible label; a placeholder never replaces it. | `test/live_view_native/ui/widgets/inputs_test.exs`, `test/live_view_native/ui/widgets/choice_inputs_test.exs` |
| 3.3.3 | Error Suggestion | AA | app responsibility | The app writes error messages that say how to fix the input. | — |
| 3.3.4 | Error Prevention (Legal, Financial, Data) | AA | shared | `Dialog` provides confirmation; the app decides when to ask. | `test/live_view_native/ui/widgets/overlays_test.exs` |
| 4.1.1 | Parsing | A | met by the framework | The HTML renderer's output is frozen byte for byte in snapshots: well-formed, unique ids, escaped values. | `test/live_view_native/ui/html_renderer_test.exs` |
| 4.1.2 | Name, Role, Value | A | met by the framework | Role, name, value and state come from each widget's declaration and are checked for every catalog state with `assert_widget/2`. | `test/live_view_native/ui/accessibility_audit_test.exs`, `test/live_view_native/ui/test_renderer_test.exs` |
| 4.1.3 | Status Messages | AA | met by the framework | An open `Snackbar` is `role="status"`; a `Form` error summary is `role="alert"`; `LinearProgress` and `CircularProgress` are polite live regions; none of them takes focus. | `test/live_view_native/ui/accessibility_audit_test.exs`, `test/js/snackbar.test.mjs` |

## Exemptions

- **Disabled controls** are exempt from the contrast minimums (1.4.3 calls
  the text of inactive components incidental). They still show their state
  without color: a dashed outline or a line-through.
- **The dialog scrim** (`.lvn-dialog__scrim`, `opacity: 0.5`) is
  decorative: it is `aria-hidden`, has `tabindex="-1"` and is not checked.

## Platforms

Today's checks run on the Web renderer, `LiveViewNative.UI.HTMLRenderer`,
which the desktop app also uses in its WebView (ADR 0001), and on the
platform-neutral `LiveViewNative.UI.TestRenderer`. The browser engine maps
the HTML to UIA, `NSAccessibility` and AT-SPI on the desktop; that mapping
is not verified here, and no check runs with a real screen reader. On
desktop, hotkeys follow the platform's modifier keys, native menu items
carry the same hotkey as the on-screen hint, and hotkeys that the system or
a screen reader owns are turned off and reported by `assert_accessible/1`
as `:system_shortcut` (2.1.4; [R-064](implementation-flow/R-064.md)).
SwiftUI and Jetpack Compose semantics are added by R-065, which runs the
same catalog against those renderers.

## Composite widgets

An app can build its own widgets from the core widgets below
([how-to](implementation-flow/R-036.md), `docs/implementation-flow/R-036.md`).
A composite widget has no semantics of its own: it is replaced by the
widgets its `build/1` returns before any renderer sees the tree, and it
must not declare `accessibility/1`. Assistive technology gets exactly the
role, name, value, state, keyboard use and hotkeys of those core widgets,
as listed in their sections. The app is responsible for giving them
meaningful names, as for any core widget; a blank name inside a composite
is reported at the composite. A composite cannot add classes, styles,
`tabindex` or hooks, so contrast, focus order and reflow are those of its
widgets. Checked by `test/live_view_native/ui/composite_test.exs` for the
documented `SettingRow` example.

## Widgets

Each section lists the roles the audit expects for the widget on the
`Role:` line (checked by `test/docs/accessibility_doc_test.exs`).

### Column

- Role: `generic`
- Name: none.
- Value: none.
- States: none.
- Keyboard: not focusable; its children keep tree order.
- Hotkeys: none.

### Row

- Role: `generic`
- Name: none.
- Value: none.
- States: none.
- Keyboard: not focusable; children keep tree order and wrap.
- Hotkeys: none.

### Text

- Role: `text`
- Name: its text children.
- Value: none.
- States: none.
- Keyboard: not focusable.
- Hotkeys: none.

### Button

- Role: `button`
- Name: `label`, also the visible text.
- Value: none.
- States: `disabled`.
- Keyboard: native button; Tab, Enter and Space.
- Hotkeys: `action`; `aria-keyshortcuts` and a visible hint.

### Container

- Role: `generic`
- Name: none.
- Value: none.
- States: none.
- Keyboard: not focusable.
- Hotkeys: none.

### Padding

- Role: `generic`
- Name: none.
- Value: none.
- States: none.
- Keyboard: not focusable.
- Hotkeys: none.

### Center

- Role: `generic`
- Name: none.
- Value: none.
- States: none.
- Keyboard: not focusable.
- Hotkeys: none.

### Align

- Role: `generic`
- Name: none.
- Value: none.
- States: none.
- Keyboard: not focusable.
- Hotkeys: none.

### SizedBox

- Role: `generic`
- Name: none.
- Value: none.
- States: none.
- Keyboard: not focusable.
- Hotkeys: none.

### Spacer

- Role: none; decorative and hidden from assistive technology.
- Name: none.
- Value: none.
- States: none.
- Keyboard: not focusable.
- Hotkeys: none.

### Expanded

- Role: `generic`
- Name: none.
- Value: none.
- States: none.
- Keyboard: not focusable.
- Hotkeys: none.

### Flexible

- Role: `generic`
- Name: none.
- Value: none.
- States: none.
- Keyboard: not focusable.
- Hotkeys: none.

### Stack

- Role: `generic`
- Name: none.
- Value: none.
- States: none.
- Keyboard: not focusable; layers keep DOM order, and a focused layer is raised.
- Hotkeys: none.

### Positioned

- Role: `generic`
- Name: none.
- Value: none.
- States: none.
- Keyboard: not focusable.
- Hotkeys: none.

### Wrap

- Role: `generic`
- Name: none.
- Value: none.
- States: none.
- Keyboard: not focusable.
- Hotkeys: none.

### ScrollView

- Role: `group`
- Name: `label`.
- Value: none.
- States: none.
- Keyboard: focusable region; arrow keys scroll it.
- Hotkeys: none.

### ListView

- Role: `list`
- Name: `label`.
- Value: none.
- States: none; static, selectable and stream modes.
- Keyboard: with `on_select` each item is a native button.
- Hotkeys: through the items' own actions.

### GridView

- Role: `list`
- Name: `label`.
- Value: none.
- States: none; fixed columns or as many as fit.
- Keyboard: not focusable; items keep tree order.
- Hotkeys: through the items' own actions.

### Adaptive

- Role: `generic`
- Name: none.
- Value: none.
- States: none; only the chosen layout is rendered.
- Keyboard: not focusable.
- Hotkeys: none.

### AdaptiveLayout

- Role: `generic`
- Name: none.
- Value: none.
- States: none.
- Keyboard: not focusable.
- Hotkeys: none.

### SafeArea

- Role: `generic`
- Name: none.
- Value: none.
- States: none.
- Keyboard: not focusable.
- Hotkeys: none.

### RichText

- Role: `text`
- Name: the text of all its spans.
- Value: none.
- States: none.
- Keyboard: not focusable.
- Hotkeys: none.

### Span

- Role: `generic`
- Name: none; part of its `RichText`'s name.
- Value: none.
- States: none.
- Keyboard: not focusable.
- Hotkeys: none.

### Image

- Role: `image`
- Name: `alt`; hidden with `decorative: true`.
- Value: none.
- States: decorative or labelled.
- Keyboard: not focusable.
- Hotkeys: none.

### Icon

- Role: `image`
- Name: `label`; hidden with `decorative: true`.
- Value: none.
- States: decorative or labelled.
- Keyboard: not focusable.
- Hotkeys: none.

### ElevatedButton

- Role: `button`
- Name: `label`.
- Value: none.
- States: `disabled`.
- Keyboard: native button; Tab, Enter and Space.
- Hotkeys: `action`.

### TextButton

- Role: `button`
- Name: `label`.
- Value: none.
- States: `disabled`.
- Keyboard: native button; Tab, Enter and Space.
- Hotkeys: `action`.

### OutlinedButton

- Role: `button`
- Name: `label`.
- Value: none.
- States: `disabled`.
- Keyboard: native button; Tab, Enter and Space.
- Hotkeys: `action`.

### IconButton

- Role: `button`
- Name: `label` (the icon is hidden).
- Value: none.
- States: `disabled`; `expanded` when it opens an overlay.
- Keyboard: native button; Tab, Enter and Space.
- Hotkeys: `action`.

### FloatingActionButton

- Role: `button`
- Name: `label`, visible when `extended: true`.
- Value: none.
- States: `disabled`; compact or extended.
- Keyboard: native button; Tab, Enter and Space.
- Hotkeys: `action`.

### TextField

- Role: `textbox`
- Name: `label`.
- Value: `value`; a masked field is a native password input.
- States: `disabled`, `invalid` (described by `error`).
- Keyboard: native input; typing changes it, Enter submits it.
- Hotkeys: none; text-editing keys stay with the field.

### Checkbox

- Role: `checkbox`
- Name: `label`.
- Value: none.
- States: `checked`, `disabled`, `invalid`.
- Keyboard: native checkbox; Space toggles it.
- Hotkeys: `action`.

### Switch

- Role: `switch`
- Name: `label`.
- Value: none.
- States: `checked` (on or off), `disabled`, `invalid`.
- Keyboard: native checkbox with `role="switch"`; Space toggles it.
- Hotkeys: `action`.

### Radio

- Role: `radio`
- Name: `label`.
- Value: none.
- States: `checked`, `disabled`, `invalid`.
- Keyboard: native radio; arrow keys move within the group.
- Hotkeys: `action`.

### Slider

- Role: `slider`
- Name: `label`.
- Value: `value`, with `value_text` as `aria-valuetext`.
- States: `disabled`, `invalid`; at the minimum, in the middle and at the maximum.
- Keyboard: native range input; arrows, Home, End, Page Up and Page Down.
- Hotkeys: none; its keys stay with it.

### Dropdown

- Role: `combobox`
- Name: `label`.
- Value: `value`.
- States: `disabled`, `invalid`.
- Keyboard: native select; arrows and type-ahead.
- Hotkeys: none.

### DropdownItem

- Role: `option`
- Name: `label`.
- Value: none.
- States: `disabled`.
- Keyboard: chosen through its `Dropdown`.
- Hotkeys: none.

### DatePicker

- Role: `textbox`
- Name: `label`.
- Value: `value` (an ISO date).
- States: `disabled`, `invalid`.
- Keyboard: native date input.
- Hotkeys: none.

### Form

- Role: `form`
- Name: `label`.
- Value: none.
- States: valid or invalid; an invalid form shows an error summary (`role="alert"`).
- Keyboard: Enter in a field or the native submit button submits it.
- Hotkeys: `action` on the submit button.

### Theme

- Role: `generic`
- Name: none.
- Value: none.
- States: light, dark or inherit; every variant passes `Theme`'s contrast check.
- Keyboard: not focusable.
- Hotkeys: none.

### Scaffold

- Role: `generic`
- Name: none; its body is a `<main>` landmark.
- Value: none.
- States: none.
- Keyboard: not focusable; slots in a fixed order.
- Hotkeys: none.

### AppBar

- Role: `banner`
- Name: `title`.
- Value: none.
- States: none.
- Keyboard: not focusable; its actions are.
- Hotkeys: through its actions.

### TabBar

- Role: `tablist`
- Name: `label`.
- Value: none.
- States: one tab selected, or none.
- Keyboard: each tab is a native button; the panel is focusable.
- Hotkeys: through the tabs' actions.

### Tab

- Role: `tab`
- Name: `label`.
- Value: none.
- States: `selected`, `disabled`.
- Keyboard: native button; Enter and Space select it.
- Hotkeys: `action`.

### BottomNavigationBar

- Role: `navigation`
- Name: `label`.
- Value: none.
- States: one item current, or none.
- Keyboard: each item is a native button.
- Hotkeys: through the items' actions.

### Drawer

- Role: `navigation`
- Name: `label`.
- Value: none.
- States: open or closed; its opener has `expanded`.
- Keyboard: Escape and the close button close it and return focus to the opener.
- Hotkeys: through the items' actions.

### NavigationItem

- Role: `button`
- Name: `label`.
- Value: none.
- States: `current`, `disabled`.
- Keyboard: native button in a `BottomNavigationBar` or a `Drawer`.
- Hotkeys: `action`.

### Dialog

- Role: `dialog`
- Name: `title`.
- Value: none.
- States: open or closed (closed renders nothing); its opener has `expanded`.
- Keyboard: focus moves in when it opens; Escape and the close button close it and return focus to the opener.
- Hotkeys: through its actions.

### DialogAction

- Role: `button`
- Name: `label`.
- Value: none.
- States: `disabled`.
- Keyboard: native button.
- Hotkeys: `action`.

### BottomSheet

- Role: `dialog`
- Name: `title`.
- Value: none.
- States: open or closed (closed renders nothing).
- Keyboard: as `Dialog`.
- Hotkeys: none of its own.

### Snackbar

- Role: `status`
- Name: `message`.
- Value: none.
- States: open or closed; announced without taking focus.
- Keyboard: its action and close buttons are native buttons.
- Hotkeys: `action` on its action button.

### Tooltip

- Role: `tooltip`
- Name: `message`, also the description of its child.
- Value: none.
- States: automatic, server-mode open and server-mode closed.
- Keyboard: shown on focus of its child; Escape hides it.
- Hotkeys: none.

### Card

- Role: `generic`, `group`
- Name: `label`; a card with a label is a group.
- Value: none.
- States: plain or labelled.
- Keyboard: not focusable.
- Hotkeys: none.

### ListTile

- Role: `text`, `button`
- Name: `title`; described by `subtitle` and `trailing_text`.
- Value: none.
- States: `pressed` (selected), `disabled`; a tile without `on_press` is text.
- Keyboard: a pressable tile is a native button.
- Hotkeys: `action`.

### Divider

- Role: `separator`
- Name: none.
- Value: none.
- States: horizontal or vertical; hidden with `decorative: true`.
- Keyboard: not focusable.
- Hotkeys: none.

### Chip

- Role: `text`, `button`
- Name: `label`; the remove button is named by `delete_label`.
- Value: none.
- States: `pressed` (toggle), `disabled`; static, pressable, toggle and deletable.
- Keyboard: the chip and its remove button are native buttons.
- Hotkeys: `action` and `delete_action`.

### Badge

- Role: `generic`
- Name: none; its `label` describes the marked control.
- Value: none.
- States: a count, over its max, a dot, or hidden at zero.
- Keyboard: not focusable.
- Hotkeys: none.

### Avatar

- Role: `image`
- Name: `label`; hidden with `decorative: true`.
- Value: none.
- States: picture or initials; decorative or labelled.
- Keyboard: not focusable.
- Hotkeys: none.

### LinearProgress

- Role: `progressbar`
- Name: `label`.
- Value: `value` between `min` and `max`, with `value_text`.
- States: `busy` when indeterminate; a polite live region.
- Keyboard: not focusable.
- Hotkeys: none.

### CircularProgress

- Role: `progressbar`
- Name: `label`.
- Value: `value` between `min` and `max`, with `value_text`.
- States: `busy` when indeterminate; a polite live region.
- Keyboard: not focusable.
- Hotkeys: none.

### AnimatedContainer

- Role: `generic`
- Name: none.
- Value: none.
- States: none.
- Keyboard: not focusable.
- Hotkeys: none.

### AnimatedOpacity

- Role: `generic`
- Name: none.
- Value: none.
- States: at opacity 0 it and its subtree are hidden and inert.
- Keyboard: not focusable; its children are while visible.
- Hotkeys: none.

### AnimatedSwitcher

- Role: `generic`
- Name: none.
- Value: none.
- States: before and after its child is replaced; focus moves to the new child when the old one had it.
- Keyboard: not focusable itself.
- Hotkeys: none.

### GestureDetector

- Role: `button`, `group`
- Name: `label`; each gesture button is named by its `<gesture>_label`.
- Value: none.
- States: `disabled`; each gesture can be disabled on its own; without `on_tap` it is a group.
- Keyboard: the tap surface takes Enter and Space; every other gesture is a native button.
- Hotkeys: `action` and one `<gesture>_action` per gesture.

## Audit R-035

Gaps the audit found, and what was done. Each fix has a regression test that
fails without it.

| Gap | Fix | Regression test | Fixtures changed |
|---|---|---|---|
| `Theme` did not check `primary` on `surface`, although primary text buttons, progress fills and the current navigation pill sit on surface (1.4.3, 1.4.11). | `lib/live_view_native/ui/theme.ex`: new pair `{:primary, :surface}` at 4.5:1 (text) and 3:1 (non-text); list public as `Theme.contrast_pairs/0`. | `test/live_view_native/ui/theme_test.exs`, `test/live_view_native/ui/widgets/theme_test.exs` | none |
| `Theme` did not check `border` on `surface`, although outlined controls sit on surface containers (1.4.11). | `lib/live_view_native/ui/theme.ex`: new pair `{:border, :surface}` at 3:1. | `test/live_view_native/ui/theme_test.exs`, `test/live_view_native/ui/widgets/theme_test.exs` | none |
| `LinearProgress` and `CircularProgress` had no live region (4.1.3). | `lib/live_view_native/ui/html_renderer.ex`: `aria-live="polite"` on the widget's outer element. | `test/live_view_native/ui/widgets/display_test.exs` | `display/linear_progress_determinate.html`, `display/linear_progress_indeterminate.html`, `display/circular_progress_determinate.html`, `display/circular_progress_indeterminate.html` |
| The tab panel is focusable (`tabindex="0"`) but had no `:focus-visible` rule (2.4.7). | `priv/static/live_view_native_ui.css`: `[role="tabpanel"][tabindex="0"]:focus-visible` with a 2px focus outline. | `test/live_view_native/ui/widgets/app_structure_test.exs` | none |
| The `TextField` placeholder is text drawn in `border`, which `Theme` checks only at 3:1, so a custom `border` between 3:1 and 4.5:1 passed `Theme.new/1` and gave a placeholder below 4.5:1 (1.4.3). | `priv/static/live_view_native_ui.css`: the placeholder uses `--lvn-color-text` (checked at 4.5:1 on `background`) and is italic, so it still looks different from an entered value without relying on color (1.4.1). `test/live_view_native/ui/stylesheet_test.exs` checked the old color and now checks the new one. | `test/live_view_native/ui/widgets/inputs_test.exs` | none |
| `assert_widget/2` raised a `KeyError` for an accessibility key of a closed `Dialog`, `BottomSheet` or server-mode `Tooltip`, which have no accessibility node. | `lib/live_view_native/ui/test.ex`: a clear failure that says the widget is not exposed to assistive technology. | `test/live_view_native/ui/widgets/overlays_test.exs` | none |

Open gaps, for a person to decide:

- **Input purpose (1.3.5).** `TextField` has no `autocomplete` prop.
- **Progress announcements.** The progress live region announces text
  changes inside the widget. Its visible label is `aria-hidden`, and
  browsers do not announce attribute-only changes (`aria-valuenow`) in a
  live region, so value updates are still read through the `progressbar`
  role when the user asks or when the screen reader reports progress bars
  itself. No real screen reader was used to confirm the behavior.
