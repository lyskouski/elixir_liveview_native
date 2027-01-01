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
  | `Column` | `<div class="lvn-column">…children…</div>` | `spacing: n` → `style="--lvn-spacing:<n/16>rem"`; `spacing: token` → `style="--lvn-spacing:var(--lvn-space-<token>)"` |
  | `Row` | `<div class="lvn-row">…children…</div>` | `spacing: n` → `style="--lvn-spacing:<n/16>rem"`; `spacing: token` → `style="--lvn-spacing:var(--lvn-space-<token>)"` |
  | `Text` | `<span class="lvn-text">…children…</span>` | `font_size: n` → `style="font-size:<n/16>rem"`; `style` other than `:body` → class `lvn-text--<style>`; `weight` `:medium` or `:bold` → class `lvn-text--<weight>`; `italic: true` → class `lvn-text--italic`; `align: a` → class `lvn-text--align-<a>`; classes in this order |
  | `Button` | `<button class="lvn-button lvn-button--<variant>" type="button">label</button>` | `disabled: true` → `disabled`; `width: n` → `style="width:<n/16>rem"`; `action: "id"` with an effective `:web` hotkey → `aria-keyshortcuts="<aria>"` and `label<kbd class="lvn-hotkey" aria-hidden="true"><hint></kbd>` |

  | `Container` | `<div class="lvn-container">…child…</div>` | `color: c` → class `lvn-container--<c>`; `padding`, `padding_x`, `padding_y`, `margin`, `margin_x`, `margin_y`, `width`, `height`, `border`, `radius` → `style="--lvn-<prop with _ as ->:<n/16>rem;…"`, in this order, only when set |
  | `Padding` | `<div class="lvn-padding">…child…</div>` | `padding`, `padding_x`, `padding_y` → `--lvn-padding`, `--lvn-padding-x`, `--lvn-padding-y` in `style`; a spacing token `t` → `var(--lvn-space-<t>)` |
  | `Center` | `<div class="lvn-align lvn-align--center">…child…</div>` | none |
  | `Align` | `<div class="lvn-align lvn-align--<alignment>">…child…</div>` | `alignment` with `_` replaced by `-` (`bottom_end` → `lvn-align--bottom-end`) |
  | `SizedBox` | `<div class="lvn-sized-box">…child…</div>` | `width`, `height` → `--lvn-width`, `--lvn-height` in `style` |
  | `Spacer` | `<div class="lvn-spacer" aria-hidden="true" style="--lvn-flex:<flex>"></div>` | `flex: n` → `--lvn-flex:<n>` |
  | `Expanded` | `<div class="lvn-expanded" style="--lvn-flex:<flex>">…child…</div>` | `flex: n` → `--lvn-flex:<n>` |
  | `Flexible` | `<div class="lvn-flexible lvn-flexible--<fit>" style="--lvn-flex:<flex>">…child…</div>` | `flex: n` → `--lvn-flex:<n>` |
  | `Stack` | `<div class="lvn-stack lvn-stack--<alignment>">…children…</div>` | `alignment` with `_` replaced by `-` (`bottom_end` → `lvn-stack--bottom-end`) |
  | `Positioned` | `<div class="lvn-positioned">…child…</div>` | `top`, `bottom`, `start`, `end`, `width`, `height` → `--lvn-top`, `--lvn-bottom`, `--lvn-start`, `--lvn-end`, `--lvn-width`, `--lvn-height` in `style`, in this order, only when set |
  | `Wrap` | `<div class="lvn-wrap lvn-wrap--<direction> lvn-wrap--align-<alignment> lvn-wrap--cross-<cross_alignment>">…children…</div>` | `spacing`, `run_spacing` → `--lvn-spacing`, `--lvn-run-spacing` in `style`; `alignment` with `_` replaced by `-` |
  | `ScrollView` | `<div class="lvn-scroll-view lvn-scroll-view--<direction>" role="group" aria-label="<label>" tabindex="0">…children…</div>` | `height` → `style="--lvn-height:<n/16>rem"` |
  | `ListView` | `<ul class="lvn-list-view" role="list" aria-label="<label>">` and per child `<li id="<child id>" class="lvn-list-view__item">…child without its id…</li>` | `height` → class `lvn-list-view--scroll`; `spacing`, `height` → `--lvn-spacing`, `--lvn-height` in `style`; bound `on_select` → each child inside `<button class="lvn-list-view__select" type="button" value="<child id>" phx-click="<handler>" phx-value-lvn_widget="<list id>" phx-value-lvn_event="on_select">`; `stream` → `phx-update="stream"` and no children (filled by `LiveViewNative.UI.App`) |
  | `GridView` | `<ul class="lvn-grid-view lvn-grid-view--<columns\\|extent>" role="list" aria-label="<label>">` and per child `<li id="<child id>" class="lvn-grid-view__item">…child without its id…</li>` | `columns: n` → class `lvn-grid-view--columns` and `--lvn-columns:<n>`; `max_item_extent: n` → class `lvn-grid-view--extent` and `--lvn-max-extent:<n/16>rem`; `spacing`, `run_spacing` → `--lvn-spacing`, `--lvn-run-spacing`; all in `style`, in this order, only when set |
  | `Adaptive` | `<div id="<id>" class="lvn-adaptive" data-lvn-width="<compact\\|medium\\|expanded>" data-lvn-input="<touch\\|pointer>">…chosen layout only…</div>` | the width class and input of the `environment:` option; layouts that are not chosen are not rendered at all |
  | `AdaptiveLayout` | `<div class="lvn-adaptive-layout">…child…</div>` | none (`min_width` and `input` only choose the layout) |
  | `SafeArea` | `<div class="lvn-safe-area">…child…</div>` | each of `top`, `right`, `bottom`, `left` set to `false` → class `lvn-safe-area--no-<edge>`, in this order; `minimum: n` above `0` → `style="--lvn-safe-minimum:<n/16>rem"` |
  | `RichText` | `<p class="lvn-rich-text">…children…</p>` | `style` and `align` → the same classes as on `Text` |
  | `Span` | `<span class="lvn-span">…text…</span>` | `weight` and `italic` → the same classes as on `Text`; `monospace: true` → class `lvn-span--monospace` |
  | `Image` | `<img class="lvn-image lvn-image--<fit>" src="<src>" alt="<alt>">` | `fit` with `_` replaced by `-`; `asset: p` → `src="/<p>"`; `url: u` → `src="<u>"`; `decorative: true` → `alt=""`; `width`, `height` → `--lvn-width`, `--lvn-height` in `style` |
  | `Icon` | `<svg class="lvn-icon" viewBox="0 0 24 24" focusable="false" role="img" aria-label="<label>" style="--lvn-icon-size:<n/16>rem">…glyph…</svg>` | `decorative: true` → `aria-hidden="true"` instead of `role` and `aria-label`; `size: n` → `--lvn-icon-size`; the glyph is `LiveViewNative.UI.Icons.svg(name)` |
  | `ElevatedButton` | `<button class="lvn-button lvn-button--elevated" type="button">label</button>` | as `Button` |
  | `TextButton` | `<button class="lvn-button lvn-button--text" type="button">label</button>` | as `Button` |
  | `OutlinedButton` | `<button class="lvn-button lvn-button--outlined" type="button">label</button>` | as `Button` |
  | `IconButton` | `<button class="lvn-button lvn-button--icon" type="button" aria-label="<label>"><svg class="lvn-icon" viewBox="0 0 24 24" focusable="false" aria-hidden="true">…glyph…</svg></button>` | `disabled` and `action` as `Button`, the hint after the `<svg>`; no `width` |
  | `FloatingActionButton` | `<button class="lvn-button lvn-button--fab" type="button" aria-label="<label>"><svg …aria-hidden="true">…glyph…</svg></button>` | `extended: true` → class `lvn-button--fab lvn-button--fab-extended`, no `aria-label`, content `<svg …aria-hidden="true">…</svg>label`; `disabled` and `action` as `Button` |
  | `TextField` | `<label class="lvn-text-field"><span class="lvn-text-field__label">label</span><input id="<id>" class="lvn-text-field__input" type="text" value="<value>"></label>` | `obscure: true` → `type="password"`; `placeholder: p` → `placeholder="<p>"`; `disabled: true` → `disabled`; any bound event → the `<label>` inside `<form class="lvn-text-field__form" phx-submit="…">` and `name="value"` on the input; bound `on_change` → `phx-change` on the input |
  | `Checkbox` | `<label class="lvn-checkbox"><input id="<id>" class="lvn-checkbox__input" type="checkbox">label</label>` | `checked: true` → `checked`; `disabled: true` → `disabled`; bound `on_change` → `phx-click`; `action` as `Button`, the hint after the label |
  | `Switch` | `<label class="lvn-switch"><input id="<id>" class="lvn-switch__input" type="checkbox" role="switch">label</label>` | as `Checkbox` |
  | `Radio` | `<label class="lvn-radio"><input id="<id>" class="lvn-radio__input" type="radio" name="<group>" value="<value>">label</label>` | as `Checkbox` |
  | `Slider` | `<label class="lvn-slider"><span class="lvn-slider__label">label</span><input id="<id>" class="lvn-slider__input" type="range" min="<min>" max="<max>" step="<step>" value="<value>"><span class="lvn-slider__value" aria-hidden="true">value</span></label>` | `value_text: t` → `aria-valuetext="<t>"` and `t` in the visible value; `disabled: true` → `disabled`; bound `on_change` → the `<label>` inside `<form class="lvn-slider__form" phx-submit="[]">`, `name="value"` and `phx-change` on the input |
  | `Dropdown` | `<label class="lvn-dropdown"><span class="lvn-dropdown__label">label</span><select id="<id>" class="lvn-dropdown__select">…one <option> per DropdownItem…</select></label>` | `value: v` → `selected` on the item whose `value` is `v`; no `value` → a first `<option value="" disabled selected>placeholder</option>`; `disabled: true` → `disabled`; bound `on_change` → as `Slider`, with `lvn-dropdown__form` |
  | `DropdownItem` | `<option value="<value>">label</option>`, only inside its `Dropdown` | `id` → `id`; chosen → `selected`; `disabled: true` → `disabled` |
  | `DatePicker` | `<label class="lvn-date-picker"><span class="lvn-date-picker__label">label</span><input id="<id>" class="lvn-date-picker__input" type="date" value="<value>"></label>` | `min`, `max` → `min="<min>"`, `max="<max>"` before `value`; `disabled: true` → `disabled`; bound `on_change` → as `Slider`, with `lvn-date-picker__form` |
  | `Form` | `<form id="<id>" class="lvn-form" aria-label="<label>" phx-submit="…">children<button class="lvn-button lvn-button--filled lvn-form__submit" type="submit">submit_label</button></form>` | errors shown → `<div class="lvn-form__summary" role="alert"><ul class="lvn-form__summary-list"><li><a class="lvn-form__summary-link" href="#<input id>">Label: message</a></li>…</ul></div>` before the button; changeset invalid → `aria-disabled="true"` on the button and a JS `focus` to the first invalid input in `phx-submit`; `action: "id"` with an enabled action and an effective `:web` hotkey → `aria-keyshortcuts` and the `lvn-hotkey` hint on the button |
  | `Theme` | `<div class="lvn-theme">…child…</div>` | each token set in `overrides` → its custom property in `style`, with the names and order of `theme_attrs/1`; the effective brightness after the widget, when `:light` or `:dark` → `data-lvn-brightness="<light\\|dark>"`; `id` → `id` |
  | `Scaffold` | `<div class="lvn-scaffold">[AppBar][Drawer]<main class="lvn-scaffold__body">…body…</main>[BottomNavigationBar]<div class="lvn-scaffold__fab">[FloatingActionButton]</div></div>` | the slots of `LiveViewNative.UI.Navigation.slots/1`, always in this order; an empty slot writes nothing |
  | `AppBar` | `<header class="lvn-app-bar"><h1 class="lvn-app-bar__title">title</h1><div class="lvn-app-bar__actions">…children…</div></header>` | no children → no actions `<div>` |
  | `TabBar` | `<div id="<id>" class="lvn-tab-bar" role="tablist" aria-label="<label>" phx-hook="LvnTabs">` and per `Tab` `<button class="lvn-tab" type="button" role="tab" tabindex="0" value="<value>" aria-selected="<true\\|false>" aria-controls="<panel>">[icon]<span class="lvn-tab__label">label</span></button>` | selected tab → class `lvn-tab lvn-tab--selected`, `aria-selected="true"`; `disabled: true` → `disabled`, no `tabindex`, no `phx-*`; bound `on_select` → `phx-click="<handler>" phx-value-lvn_widget="<bar id>" phx-value-lvn_event="on_select"` on each enabled tab; `icon` → the `aria-hidden` glyph before the label; `action` as `Button`; the widget whose id is `panel` gets `role="tabpanel"`, `aria-labelledby="<selected tab id>"` (or `aria-label="<label>"`) and `tabindex="0"` |
  | `BottomNavigationBar` | `<nav class="lvn-bottom-nav" aria-label="<label>">` and per `NavigationItem` `<button class="lvn-nav-item" type="button" value="<value>">[icon]<span class="lvn-nav-item__label">label</span></button>` | current item → class `lvn-nav-item lvn-nav-item--current` and `aria-current="page"`; `disabled`, `on_select`, `icon` and `action` as on `TabBar` |
  | `Drawer` | `open: true` → `<nav id="<id>" class="lvn-drawer" aria-label="<label>" data-lvn-opener="<opener>" phx-hook="LvnDrawer"><button class="lvn-drawer__close" type="button" phx-click="<on_close handler>" phx-value-lvn_widget="<id>" phx-value-lvn_event="on_close">close_label</button>…items as BottomNavigationBar…</nav>`; `open: false` → nothing | the widget whose id is `opener` gets `aria-expanded="<true\\|false>"`, and `aria-controls="<drawer id>"` while open |
  | `Tab`, `NavigationItem` | only inside their bars, see above | |
  | `Dialog` | `open: true` → `<dialog id="<id>" class="lvn-dialog" open aria-modal="true" aria-labelledby="<id>-title" data-lvn-opener="<opener>" data-lvn-dismissible="<true\\|false>" phx-hook="LvnDialog">[scrim]<div class="lvn-dialog__panel"><h2 id="<id>-title" class="lvn-dialog__title">title</h2>[close]<div class="lvn-dialog__content">…content…</div><div class="lvn-dialog__actions">…actions…</div></div></dialog>`; `open: false` → nothing | `dismissible: true` → the scrim `<button class="lvn-dialog__scrim" type="button" tabindex="-1" aria-hidden="true" …on_dismiss…></button>` and the close `<button class="lvn-dialog__close" type="button" …on_dismiss…>close_label</button>`; no content or no actions → no `<div>` for it; the widget whose id is `opener` gets `aria-haspopup="dialog"`, `aria-expanded="<true\\|false>"`, and `aria-controls="<id>"` while open (`docs/adr/R-031.md`) |
  | `DialogAction` | only inside its `Dialog`: `<button class="lvn-dialog__action" type="button" value="<value>" phx-click="<on_result handler>" phx-value-lvn_widget="<dialog id>" phx-value-lvn_event="on_result">label</button>` | `disabled: true` → class `lvn-dialog__action lvn-dialog__action--disabled`, `disabled`, no `phx-*`; `action` as `Button` |
  | `BottomSheet` | as `Dialog`, with class `lvn-dialog lvn-sheet`, every child in the content `<div>`, no actions `<div>`, and the close button always | `dismissible: false` → no scrim, `data-lvn-dismissible="false"` |
  | `Snackbar` | `<div id="<id>" class="lvn-snackbar" role="status" data-lvn-duration="<ms>" phx-hook="LvnSnackbar"></div>`, also while closed | `open: true` → class `lvn-snackbar lvn-snackbar--open` and content `<span class="lvn-snackbar__message">message</span>[action]<button class="lvn-snackbar__close" type="button" …on_dismiss…>close_label</button>`; `action_label` → `<button class="lvn-snackbar__action" type="button" …on_action…>action_label</button>`, `action` as `Button`, `action_disabled: true` → `disabled` and no `phx-*`; `action_label` set or `duration: :infinity` → no `data-lvn-duration` |
  | `Tooltip` | `<span id="<id>" class="lvn-tooltip" data-lvn-mode="auto" phx-hook="LvnTooltip">…child…<span id="<id>-text" class="lvn-tooltip__bubble" role="tooltip" hidden>message</span></span>` | the child's control gets `aria-describedby="<id>-text"` (after its error message's id); `open: true\\|false` → `data-lvn-mode="server"`, `data-lvn-dismiss="<on_dismiss handler>"`, and `hidden` only when `false` |
  | `Card` | `<div class="lvn-card lvn-card--elevation-<n> lvn-card--padding-<padding>">…children…</div>` | `label` → `role="group" aria-label="<label>"` (`docs/adr/R-032.md`) |
  | `ListTile` | `<div class="lvn-list-tile">[leading]<span class="lvn-list-tile__text"><span class="lvn-list-tile__title">title</span>[<span class="lvn-list-tile__subtitle">subtitle</span>]</span>[<span class="lvn-list-tile__trailing">trailing_text[glyph]</span>]</div>` | bound `on_press` → `<button id="<id>" class="lvn-list-tile lvn-list-tile--pressable" type="button" aria-labelledby="<id>-title" aria-describedby="<id>-subtitle <id>-trailing" aria-pressed="<selected>" phx-click=…>` with ids on the title, subtitle and trailing spans, `selected: true` → class `lvn-list-tile--selected`, `disabled: true` → class `lvn-list-tile--disabled`, `disabled` and no `phx-*`, `action` as `Button`; `leading_icon` or the `Avatar` child → the leading content; icons are `aria-hidden` glyphs |
  | `Divider` | `<hr class="lvn-divider">` | `axis: :vertical` → class `lvn-divider--vertical` and `aria-orientation="vertical"`; `inset` → class `lvn-divider--inset-<inset>`; `decorative: true` → `aria-hidden="true"` and no `aria-orientation` |
  | `Chip` | `<span id="<id>" class="lvn-chip">[glyph]label</span>` | bound `on_press` → the content in `<button id="<id>" class="lvn-chip__main" type="button" phx-click=…>` and no `id` on the `<span>`, `selected` set → `aria-pressed="<selected>"`, `selected: true` → class `lvn-chip--selected` and an `aria-hidden` check glyph first; bound `on_delete` → `<button class="lvn-chip__delete" type="button" aria-label="<delete_label>" phx-click=… phx-value-lvn_event="on_delete"><svg … aria-hidden="true">close</svg></button>` last; `disabled: true` → class `lvn-chip--disabled` and `disabled` on both buttons, `delete_disabled: true` on the remove button only; `action` and `delete_action` as `Button` |
  | `Badge` | `<span id="<id>" class="lvn-badge">…child…<span class="lvn-badge__count" aria-hidden="true">text</span><span id="<id>-label" hidden>label</span></span>` | the child's control gets `aria-describedby="<id>-label"` (before a `Tooltip` bubble's id); no `count` → class `lvn-badge__count lvn-badge__count--dot` and no text; a count above `max` → `<max>+`; `count: 0` and `show_zero: false` → only the child, no count, no label |
  | `Avatar` | `<img id="<id>" class="lvn-avatar lvn-avatar--<size>" src="<src>" alt="<label>">` | no `asset` or `url` → `<span class="lvn-avatar lvn-avatar--<size>" role="img" aria-label="<label>"><span class="lvn-avatar__initials" aria-hidden="true">initials</span></span>`, or the `aria-hidden` person glyph without `initials`; `decorative: true` → `alt=""`, or `aria-hidden="true"` instead of `role` and `aria-label` |
  | `LinearProgress` | `<div id="<id>" class="lvn-linear-progress" aria-live="polite"><span class="lvn-linear-progress__label" aria-hidden="true">label</span><div class="lvn-linear-progress__bar" role="progressbar" aria-label="<label>" aria-valuemin="<min>" aria-valuemax="<max>" aria-valuenow="<value>"><span class="lvn-linear-progress__track" aria-hidden="true"><span class="lvn-linear-progress__fill" style="--lvn-progress:<percent>"></span></span></div></div>` | `value_text` → `aria-valuetext`; no `value` → class `lvn-linear-progress--indeterminate`, `aria-busy="true"`, no `aria-valuenow`, `aria-valuetext` or `style`; `show_label: false` → no label `<span>` |
  | `CircularProgress` | `<div id="<id>" class="lvn-circular-progress lvn-circular-progress--<size>" aria-live="polite"><div class="lvn-circular-progress__bar" role="progressbar" … style="--lvn-progress:<percent>"><svg class="lvn-circular-progress__ring" viewBox="0 0 24 24" focusable="false" aria-hidden="true">…two circles…</svg></div><span class="lvn-circular-progress__label" aria-hidden="true">label</span></div>` | as `LinearProgress`, with class `lvn-circular-progress--indeterminate` |
  | `AnimatedContainer` | `<div class="lvn-container lvn-animated lvn-animated--<curve>" style="--lvn-animation-duration:<n>ms">…child…</div>` | as `Container`: `color: c` → class `lvn-container--<c>` before `lvn-animated`, and the size custom properties before `--lvn-animation-duration`; `curve` → `linear`, `ease`, `ease-in`, `ease-out` or `ease-in-out` (`_` as `-`) |
  | `AnimatedOpacity` | `<div class="lvn-animated-opacity lvn-animated lvn-animated--<curve>" style="--lvn-opacity:<v>;--lvn-animation-duration:<n>ms">…child…</div>` | hidden (`opacity: 0` or `decorative: true`, `WidgetDef.hidden?/2`) → `aria-hidden="true" inert` before `style` |
  | `AnimatedSwitcher` | `<div id="<id>" class="lvn-animated-switcher" phx-hook="LvnSwitcher" tabindex="-1" data-lvn-child="<child id>" style="--lvn-animation-duration:<n>ms"><div id="<id>--<child id>" class="lvn-animated-switcher__child lvn-animated lvn-animated--<curve>">…child…</div></div>` | a new child `id` gives a new wrapper `id`, so LiveView inserts a new element, which fades in; the switcher needs an `id` (`:missing_id`) |
  | `GestureDetector` | `<div id="<id>" class="lvn-gesture-detector" phx-hook="LvnGesture" data-lvn-gestures="<bound and enabled events>" data-lvn-on-<event>="<handler>"…><div class="lvn-gesture-detector__surface" role="group" aria-label="<label>">…child…</div>[<div class="lvn-gesture-detector__actions">…one button per bound non-tap gesture…</div>]</div>` | bound `on_tap` → the surface is `role="button" tabindex="0" aria-label="<label>"` with `aria-keyshortcuts` and the `<kbd>` hint after the child for `action`, and `phx-click=… phx-value-lvn_event="on_tap"`; each bound part event (`on_double_tap`, `on_long_press`, `on_swipe_down`, `on_swipe_left`, `on_swipe_right`, `on_swipe_up`, in that order) → `<button class="lvn-gesture-detector__action" type="button" data-lvn-gesture="on_<g>" aria-label="<g>_label" phx-click=…><g>_label[hint]</button>` (`data-lvn-gesture` lets the hook find a disabled button, which has no `phx-*`); `disabled: true` → class `lvn-gesture-detector--disabled`, `aria-disabled="true"` and no `tabindex` or `phx-*` on the surface, `disabled` on every button, empty `data-lvn-gestures`; `<g>_disabled: true` → `disabled` on that button and the gesture left out of the `data-` attributes; bound and enabled swipes → surface class `--pan-y` (left/right), `--pan-x` (up/down) or `--pinch-zoom` (both), else `--manipulation` with double tap; `--long-press` with long press; `phx-hook` only with a bound event (`docs/adr/R-034.md`) |

  Class names: `lvn-column`, `lvn-row`, `lvn-text`, `lvn-button`,
  `lvn-button--filled`, `lvn-button--outlined`, `lvn-button--elevated`,
  `lvn-button--text`, `lvn-button--icon`, `lvn-button--fab`,
  `lvn-button--fab-extended`, `lvn-hotkey`,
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
  `lvn-wrap--cross-center`, `lvn-wrap--cross-end`, `lvn-scroll-view`,
  `lvn-scroll-view--vertical`, `lvn-scroll-view--horizontal`,
  `lvn-list-view`, `lvn-list-view--scroll`, `lvn-list-view__item`,
  `lvn-list-view__select`, `lvn-grid-view`, `lvn-grid-view--columns`,
  `lvn-grid-view--extent`, `lvn-grid-view__item`, `lvn-adaptive`,
  `lvn-adaptive-layout`, `lvn-safe-area`, `lvn-safe-area--no-top`,
  `lvn-safe-area--no-right`, `lvn-safe-area--no-bottom`,
  `lvn-safe-area--no-left`, `lvn-text--display`, `lvn-text--headline`,
  `lvn-text--title`, `lvn-text--label`, `lvn-text--caption`,
  `lvn-text--medium`, `lvn-text--bold`, `lvn-text--italic`,
  `lvn-text--align-start`, `lvn-text--align-center`,
  `lvn-text--align-end`, `lvn-text--align-justify`, `lvn-rich-text`,
  `lvn-span`, `lvn-span--monospace`, `lvn-image`, `lvn-image--contain`,
  `lvn-image--cover`, `lvn-image--fill`, `lvn-image--none`,
  `lvn-image--scale-down`, `lvn-icon`, `lvn-text-field`,
  `lvn-text-field__form`, `lvn-text-field__label`, `lvn-text-field__input`,
  `lvn-checkbox`, `lvn-checkbox__input`, `lvn-switch`, `lvn-switch__input`,
  `lvn-radio`, `lvn-radio__input`, `lvn-slider`, `lvn-slider__form`,
  `lvn-slider__label`, `lvn-slider__input`, `lvn-slider__value`,
  `lvn-dropdown`, `lvn-dropdown__form`, `lvn-dropdown__label`,
  `lvn-dropdown__select`, `lvn-date-picker`, `lvn-date-picker__form`,
  `lvn-date-picker__label`, `lvn-date-picker__input`, `lvn-form`,
  `lvn-form__error`, `lvn-form__summary`, `lvn-form__summary-list`,
  `lvn-form__summary-link`, `lvn-form__submit`, `lvn-theme`,
  `lvn-scaffold`, `lvn-scaffold__body`, `lvn-scaffold__fab`,
  `lvn-app-bar`, `lvn-app-bar__title`, `lvn-app-bar__actions`,
  `lvn-tab-bar`, `lvn-tab`, `lvn-tab--selected`, `lvn-tab__label`,
  `lvn-bottom-nav`, `lvn-nav-item`, `lvn-nav-item--current`,
  `lvn-nav-item__label`, `lvn-drawer` and `lvn-drawer__close`
  (`docs/adr/R-030.md`), and the display widgets of `docs/adr/R-032.md`:
  `lvn-card`, `lvn-card--elevation-<0..3>`,
  `lvn-card--padding-<none|small|medium|large>`, `lvn-list-tile`,
  `lvn-list-tile--pressable`, `lvn-list-tile--selected`,
  `lvn-list-tile--disabled`, `lvn-list-tile__text`, `lvn-list-tile__title`,
  `lvn-list-tile__subtitle`, `lvn-list-tile__trailing`, `lvn-divider`,
  `lvn-divider--vertical`, `lvn-divider--inset-start`,
  `lvn-divider--inset-both`, `lvn-chip`, `lvn-chip--selected`,
  `lvn-chip--disabled`, `lvn-chip__main`, `lvn-chip__delete`,
  `lvn-chip__check`, `lvn-badge`, `lvn-badge__count`,
  `lvn-badge__count--dot`, `lvn-avatar`, `lvn-avatar--<size>`,
  `lvn-avatar__initials`, `lvn-linear-progress`,
  `lvn-linear-progress--indeterminate`, `lvn-linear-progress__label`,
  `lvn-linear-progress__bar`, `lvn-linear-progress__track`,
  `lvn-linear-progress__fill`, `lvn-circular-progress`,
  `lvn-circular-progress--<size>`, `lvn-circular-progress--indeterminate`,
  `lvn-circular-progress__bar`, `lvn-circular-progress__ring`,
  `lvn-circular-progress__track`, `lvn-circular-progress__fill`,
  `lvn-circular-progress__label`, `lvn-animated`, `lvn-animated--linear`,
  `lvn-animated--ease`, `lvn-animated--ease-in`, `lvn-animated--ease-out`,
  `lvn-animated--ease-in-out`, `lvn-animated-opacity`,
  `lvn-animated-switcher`, `lvn-animated-switcher__child`, and the
  `GestureDetector` classes of `docs/adr/R-034.md`: `lvn-gesture-detector`,
  `lvn-gesture-detector--disabled`, `lvn-gesture-detector__surface`,
  `lvn-gesture-detector__surface--pan-x`,
  `lvn-gesture-detector__surface--pan-y`,
  `lvn-gesture-detector__surface--pinch-zoom`,
  `lvn-gesture-detector__surface--manipulation`,
  `lvn-gesture-detector__surface--long-press`,
  `lvn-gesture-detector__actions` and `lvn-gesture-detector__action`.
  `--lvn-progress` is the filled part of a
  progress widget as a unitless percentage (`40` for 40 %), so the same
  value sets the bar's width and the ring's `stroke-dasharray`.
  `--lvn-animation-duration` (milliseconds, with `ms`) and `--lvn-opacity`
  (unitless, `0` to `1`) carry the implicit animation props
  (`docs/adr/R-033.md`). Body text has no style class of
  its own: `.lvn-text` and `.lvn-rich-text` carry the `:body` size.

  Custom properties: `--lvn-spacing`, `--lvn-padding`, `--lvn-padding-x`,
  `--lvn-padding-y`, `--lvn-margin`, `--lvn-margin-x`, `--lvn-margin-y`,
  `--lvn-width`, `--lvn-height`, `--lvn-border`, `--lvn-radius`,
  `--lvn-flex`, `--lvn-top`, `--lvn-bottom`, `--lvn-start`, `--lvn-end`,
  `--lvn-run-spacing`, `--lvn-columns` (a unitless integer, like
  `--lvn-flex`), `--lvn-max-extent` and `--lvn-safe-minimum`, plus the
  color tokens `--lvn-color-surface` and `--lvn-color-error`
  (`docs/adr/R-028.md`). `ScrollView` and `ListView` reuse
  `--lvn-height` and `--lvn-spacing`; `GridView` reuses `--lvn-spacing` and
  `--lvn-run-spacing`. `--lvn-icon-size` sizes an `Icon`; `Image` reuses
  `--lvn-width` and `--lvn-height`. The type scale is
  `--lvn-text-<style>-size` and `--lvn-text-<style>-line-height` for each
  `style`, on `:root`. Themes (`docs/adr/R-029.md`) add
  `--lvn-light-color-<token>` and `--lvn-dark-color-<token>` for each
  color token (`text`, `background`, `primary`, `on-primary`, `border`,
  `focus`, `surface`, `error`), `--lvn-font-family`,
  `--lvn-font-family-mono` and the spacing scale
  `--lvn-space-xs|s|m|l|xl`. The stylesheet's `--lvn-base-text`,
  `--lvn-base-focus`, `--lvn-base-error`, `--lvn-button-quiet`,
  `--lvn-root-color-<token>` and
  `--lvn-safe-inset-top|right|bottom|left` are internal. See
  `docs/adr/R-020.md`, `docs/adr/R-021.md`, `docs/adr/R-022.md`,
  `docs/adr/R-023.md`, `docs/adr/R-093.md`, `docs/adr/R-024.md`,
  `docs/adr/R-025.md`, `docs/adr/R-026.md`, `docs/adr/R-027.md`,
  `docs/adr/R-028.md` and `docs/adr/R-029.md`.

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

    * **Attributes** come in a fixed order, `id`, `class`, `href`, `src`, `alt`,
      `viewBox`, `focusable`, `type`, `role`, `name`,
      `aria-label`, `tabindex`, `min`, `max`, `step`, `value`,
      `placeholder`, `checked`, `selected`, `disabled`, `aria-invalid`,
      `aria-describedby`, `aria-disabled`,
      `aria-valuetext`, `aria-hidden`,
      `style`, `data-lvn-width`, `data-lvn-input`, `data-lvn-brightness`,
      `aria-keyshortcuts`,
      `phx-update`, `phx-click`, `phx-change`, `phx-submit`,
      `phx-value-lvn_widget`, `phx-value-lvn_event`, each only when
      present (`docs/adr/R-027.md` adds `min`, `max`, `step`, `selected`
      and `aria-valuetext`; `docs/adr/R-028.md` adds `href`,
      `aria-invalid`, `aria-describedby` and `aria-disabled`;
      `docs/adr/R-029.md` adds `data-lvn-brightness`;
      `docs/adr/R-030.md` adds `aria-labelledby` before `tabindex`,
      `aria-selected`, `aria-controls`, `aria-current` and `aria-expanded`
      after `aria-disabled`, `data-lvn-opener` after
      `data-lvn-brightness`, and `phx-hook` after `aria-keyshortcuts`). The placeholder `<option>` of a `Dropdown` is
      written `<option value="" disabled selected>`. Values are
      double-quoted. `checked`, `selected` and `disabled` are written as
      the bare word.
    * **`id`:** a widget's non-nil `id` becomes the `id` attribute, without a
      prefix. Unkeyed widgets get no `id`.
    * **Text nodes** are emitted exactly as given, untrimmed. No whitespace
      is added between tags.
    * **Escaping:** every text node and attribute value goes through
      `Phoenix.HTML.Engine.html_escape/1`. The one exception is an
      `Icon`'s glyph, trusted markup read from `priv/icons/` at compile
      time by `LiveViewNative.UI.Icons`.
    * **Sizes:** integer props are CSS pixels at the default text size and
      are written as `n / 16` `rem`, with at most 4 decimals and no trailing
      zeros (`16` → `1rem`, `20` → `1.25rem`, `8` → `0.5rem`), so they follow
      the user's text size.
    * **Defaults** are applied before rendering, so a `Button` without
      `:variant` gets `lvn-button--filled`.
    * **Button widgets** are `Button`, `ElevatedButton`, `TextButton`,
      `OutlinedButton`, `IconButton` and `FloatingActionButton`
      (`docs/adr/R-025.md`). Every rule below that names a `Button` applies
      to all six, with that widget's name in the error message.
    * **Events.** An enabled `Button` with a bound `on_press` handler gets
      `phx-click="<handler>" phx-value-lvn_widget="<id>"
      phx-value-lvn_event="on_press"`, which is the wire format of
      `LiveViewNative.UI.Event`. A disabled `Button` gets no `phx-*`
      attribute. Only `phx-click` is emitted: it fires on pointer up and on
      Enter and Space of the native `<button>`. No key, mouse-down, pointer
      or touch binding is ever added, and the only `tabindex` is the
      `tabindex="0"` of a `ScrollView`. See `docs/adr/R-009.md`. A
      `ListView` that binds `on_select` puts each item in a
      `<button class="lvn-list-view__select">` with the same three
      attributes, naming the list, plus `value="<item id>"`, which the
      browser sends as the event's value (`docs/adr/R-022.md`).
    * **Input events** (`docs/adr/R-026.md`). The input widgets carry the
      same wire format inside a LiveView JS `push` command,
      `[["push",{"event":"<handler>","value":{"lvn_event":…,"lvn_widget":…,"value":…}}]]`,
      because LiveView form events take `phx-value-*` from the form only
      and drop the value of an unchecked checkbox. A `Checkbox` or
      `Switch` gets it in `phx-click` with the new state (`"true"` when
      unchecked, `"false"` when checked) as `value`; a `Radio` gets it in
      `phx-click` with its own `value` (choosing a checked radio sends it
      again). A `TextField` with a bound event is wrapped in a `<form>`:
      `on_change` is `phx-change` on the input and `on_submit` is
      `phx-submit` on the form, and the text arrives as the form field
      `value`. A form without a bound `on_submit` gets `phx-submit="[]"`, so
      Enter does nothing instead of reloading the page. A disabled input
      gets no `phx-*` attribute, also not on its form. No key, mouse-down,
      pointer or touch binding and no `tabindex` is added: the native
      inputs fire `click` for Space and arrow keys, and `input` and
      `submit` for typing and Enter. A `Slider`, `Dropdown` or
      `DatePicker` with a bound event is wrapped in a `<form>` like a
      `TextField` (`docs/adr/R-027.md`): `on_change` is `phx-change` on the
      control, the chosen value arrives as the form field `value`, and the
      form always gets `phx-submit="[]"` unless the control is disabled.
    * **Input widgets** are `TextField`, `Checkbox`, `Switch`, `Radio`,
      `Slider`, `Dropdown` and `DatePicker`.
      Each must have a non-blank `label` (`:blank_label`), which is its
      visible label and its accessible name, and no children
      (`:children_not_allowed`, except a `Dropdown`), checked right after
      the `Button` checks.
      Inside an item of a `ListView` that binds `on_select` each is
      `:nested_interactive`, bound or not. `Checkbox`, `Switch` and `Radio`
      accept `action` like a `Button`, with `:action_without_on_change`
      instead of `:action_without_on_press`; `:duplicate_action` is shared
      with the buttons. Two `Radio` widgets of one `group` that are both
      `checked: true` give `:duplicate_checked_radio` (with `first_path`)
      for the later one, right after the `action` checks; one checked
      radio per group is allowed in each layout of an `Adaptive`.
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
      names an action in it, and whose effective hotkey on the render
      platform is on, gets `aria-keyshortcuts` and, right after the label
      with no space between them,
      `<kbd class="lvn-hotkey" aria-hidden="true">hint</kbd>`. Both values
      come only from `LiveViewNative.UI.Action.Keymap.describe/3` with that
      platform (`aria_keyshortcuts` and `hotkey_text`), so they never
      disagree. When the hotkey is turned off, or the OS or a screen reader
      owns it on that platform, neither is emitted, and the button is the
      same as one without `action`. A disabled button keeps both and still
      gets no `phx-*` attribute. The render platform is the option
      `platform:` (one of `LiveViewNative.UI.Action.platforms/0`, default
      `:web`); `LiveViewNative.UI.App` passes the build target, so a macOS
      desktop app shows `⌘S` and exposes `Meta+S` for a `Mod+S` hotkey
      (`docs/adr/R-064.md`). On `:web` there is no OS detection, so a Mac
      browser shows and uses `Ctrl+S`, not `⌘S`. A `Button` with `action` is rejected with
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
      `:not_in_stack`. `docs/adr/R-022.md` adds: a `ScrollView` or
      `ListView` must have a non-blank `label` (`:blank_label`); a
      `ListView` must have an `id`, and so must every item of a static
      `ListView`, text included (`:missing_id`, with `field: :id`); a
      `ListView` with `stream` set has no children
      (`:children_not_allowed`); `height` and `spacing` must be `0` or
      more (`:out_of_range`); a widget with events, a `Button` or a
      `ScrollView` (a tab stop) inside an item of a `ListView` that binds
      `on_select` is `:nested_interactive`;
      and a widget with events inside a stream item is
      `:events_in_stream_item` (checked by `render_list_item/3`). These
      two come after `:not_in_stack`. `docs/adr/R-023.md` adds: a
      `GridView` must have a non-blank `label` (`:blank_label`) and an
      `id`, and so must every item, text included (`:missing_id`, with
      `field: :id`); `columns` and `max_item_extent` must be `1` or more
      and `spacing` and `run_spacing` `0` or more (`:out_of_range`); and
      exactly one of `columns` and `max_item_extent` must be set
      (`:invalid_grid_layout`, with `field: :props`, right after
      `:not_in_stack`). `docs/adr/R-093.md` adds: an `AdaptiveLayout` or a
      `SafeArea` holds at most one child (`:too_many_children`); a
      `SafeArea` `minimum` must be `0` or more (`:out_of_range`); a
      `ListView` with `stream` set inside an `AdaptiveLayout` is
      `:stream_in_adaptive`, and an `Adaptive` or `AdaptiveLayout` inside a
      stream item is `:adaptive_in_stream_item`, both after
      `:events_in_stream_item`; and the structure rules of
      `LiveViewNative.UI.Adaptive.resolve/2`, checked once every other
      rule passes. `docs/adr/R-024.md` adds, right after
      `:invalid_grid_layout`: a `Span` must be a direct child of a
      `RichText` (`:not_in_rich_text`, with `field: :type`) and holds only
      text (`:children_not_allowed`); a `RichText` holds only `Span`s and
      text (`:invalid_rich_text_child`, with `field: :children`, once per
      bad child); an `Image` sets exactly one of a relative `asset` (not
      absolute, no `..`, no `\\`, no control character, no scheme) and an
      `http` or `https` `url` with a host (`:invalid_image_source`, with
      `field: :props`); a non-decorative `Image` or `Icon` needs a non-blank `alt` or `label`
      (`:missing_alt`) and a decorative one must not have one
      (`:conflicting_alt`), both with `field: :props` and the `prop`. An
      `Image` or `Icon` has no children (`:children_not_allowed`), its
      `width` and `height` must be `0` or more and an `Icon`'s `size` `1`
      or more (`:out_of_range`).
    * **Choice inputs** (`docs/adr/R-027.md`), checked right after the
      input checks, props first in declaration order and then the
      children in child order. A `Slider`'s `min` must be below its `max`
      (`:invalid_range`, `prop: :max`), its `step` above `0`
      (`:invalid_range`, `prop: :step`), and, when the range is valid, its
      `value` within `min..max` (`:out_of_range`, `prop: :value`). A
      `Dropdown` holds only `DropdownItem` children
      (`:invalid_dropdown_child`, with `field: :children` and the child's
      path) and at least one (`:empty_dropdown`, `field: :children`); its
      `value`, when set, must be the `value` of an item (`:unknown_value`,
      `prop: :value`), and two items must not share a `value`
      (`:duplicate_item_value`, with the later item's path and
      `first_path`). A `DropdownItem` must have a non-blank `label`
      (`:blank_label`) and be a direct child of a `Dropdown`
      (`:not_in_dropdown`, `field: :type`). A `DatePicker`'s `value` (when
      not `""`), `min` and `max` must be ISO 8601 dates (`:invalid_date`,
      with the `prop`), its `min` must not be after its `max`
      (`:invalid_range`, `prop: :max`), and its `value` must lie between
      them (`:out_of_range`, `prop: :value`).
    * **Forms** (`docs/adr/R-028.md`). Before rendering,
      `LiveViewNative.UI.FormErrors.resolve/1` copies the shown changeset
      errors of each `Form` into the `error` prop of its inputs. Inside a
      `Form` an input renders no `lvn-*__form` wrapper of its own, so the
      output of a `Form` holds exactly one `<form>`; a bound value input
      (`TextField`, `Slider`, `Dropdown`, `DatePicker`) is named by its
      `id` and its push carries `"lvn_value_name":"<id>"`, which names the
      form field that holds the value; `Checkbox`, `Switch` and `Radio`
      keep their `phx-click` push. Enter in a single-line field submits the
      `Form`. An input whose `error` is non-blank, inside a `Form` or not,
      gets `aria-invalid="true"` and `aria-describedby="<id>-error"`, and
      `<p class="lvn-form__error" id="<id>-error">message</p>` right after
      its `<label>`; for a `Radio` group the message follows the last radio
      of the group and every radio points to it. The `phx-submit` of a
      `Form` is the push of `on_submit`, plus a JS `focus` to the first
      invalid input while the changeset is invalid. `LiveViewNative.UI.App`
      blocks the submit while the changeset is invalid. Checked right
      after the choice inputs: a `Form` must have an `id` (`:missing_id`,
      `field: :id`), a non-blank `label` and `submit_label`
      (`:blank_label`, with the `prop`), a bound `on_submit`
      (`:form_without_on_submit`, `field: :events`, also when it has an
      `action`), no `Form` around it (`:nested_form`, `field: :type`) and a
      changeset of the shape `FormErrors.status/1` reads
      (`:invalid_changeset`, `prop: :changeset`); a `TextField` inside a
      `Form` must not bind `on_submit` (`:field_submit_in_form`,
      `field: :events`). A `Form` inside an item of a `ListView` that binds
      `on_select` is `:nested_interactive`. A `Form`'s `action` follows
      the button rules (`:unknown_action`, `:duplicate_action`); its
      hotkey is shown only while the action is enabled, because a form has
      no disabled state.
    * **Themes** (`docs/adr/R-029.md`). The `theme:` option is the app
      theme, a `LiveViewNative.UI.Theme` (default `Theme.default()`); the
      app root writes it with `theme_attrs/1`. A `Theme` widget's subtree
      uses its `overrides` merged over the theme in effect around it.
      Checked right after the `Form` checks, in this order: a `Theme`
      holds at most one child (`:too_many_children`, `field: :children`),
      its `overrides` must be valid theme tokens
      (`:invalid_theme_override`, `field: :props`, `prop: :overrides`,
      with the `LiveViewNative.UI.Theme` errors in `errors`), and the
      merged theme must meet every contrast pair of
      `LiveViewNative.UI.Theme` in both variants
      (`:insufficient_contrast`, `field: :props`, `prop: :overrides`,
      with `variant`, `pair` and `ratio`, one error per failing pair),
      also when the failing token comes from an ancestor `Theme`. After a
      failing `Theme` its subtree is checked against the parent's theme,
      so one bad override gives one error. `Column`/`Row` `spacing` and
      `Padding` `padding`, `padding_x` and `padding_y` also take a spacing
      token (`:xs`, `:s`, `:m`, `:l`, `:xl`), written as
      `var(--lvn-space-<token>)`.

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
      role, name and state with no ARIA, except the `role` and
      `aria-label` of `ScrollView`, `ListView`, `GridView` and a labelled
      `Icon`, the `aria-label` of an `IconButton` and of a
      `FloatingActionButton` that is not extended, and the `aria-hidden`
      of `Spacer`, a decorative `Icon` and the glyph of an icon button.
      See "Accessibility" below.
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
      without them. The input widgets are native `<input>` elements in a
      `<label>` (see "Inputs" below). No `role` and no `aria-label`
      attribute is emitted, with exactly eight exceptions (`docs/adr/R-022.md`,
      `docs/adr/R-023.md`, `docs/adr/R-024.md`, `docs/adr/R-025.md`,
      `docs/adr/R-026.md`, `docs/adr/R-028.md`): a `Form` is
      `<form aria-label="<label>">`, because a `<form>` is exposed as a
      form landmark only when it has a name; its error summary is
      `<div role="alert">`, so the appearance of errors is announced
      without moving focus; a `Switch` is
      `<input type="checkbox" role="switch">`, because HTML has no native
      switch and screen readers then say on/off instead of checked/not
      checked; an
      `IconButton` and a `FloatingActionButton` that is not extended are a
      `<button aria-label="<label>">` whose glyph `<svg>` is
      `aria-hidden="true"`, because they show no text, so the icon is never
      read twice; an extended `FloatingActionButton` is named by its
      visible label text and its glyph is `aria-hidden` too; a labelled `Icon` is an
      inline `<svg role="img" aria-label="<label>">`, because an `<svg>`
      has no native text alternative; `ListView` is
      `<ul role="list" aria-label="<label>">` with one `<li>` per item, so
      screen readers announce its name and item count; `role="list"` is
      kept on purpose, because with `list-style: none` Safari and
      VoiceOver drop the list semantics of a plain `<ul>`. `GridView` is
      the same labelled `<ul role="list">` with one `<li>` per item, for
      the same reason. It is not `role="grid"`, because an ARIA grid
      promises arrow-key navigation between cells that a layout container
      does not offer; the grid is not focusable and adds no tab stop, and
      CSS grid fills rows in DOM order, so reading, focus and visual order
      agree. `ScrollView`
      is `<div role="group" aria-label="<label>">`, because it is a focus
      stop and a focused element needs a role and a name; a group is used
      instead of a landmark region so many scroll areas don't flood the
      landmark list. A blank `label` is rejected (`:blank_label`). A
      selectable item is a native `<button>` named by its text; no
      `aria-selected` is emitted, because selecting is a one-off action,
      not a state the list keeps.
    * **Inputs (1.3.1, 2.1.1, 2.4.3, 2.5.3, 3.3.2, 4.1.2;
      `docs/adr/R-026.md`).** `TextField`, `Checkbox`, `Switch` and `Radio`
      are native `<input>` elements inside a `<label>` whose text is
      exactly `label`, so the visible label is the accessible name and
      clicking it operates the control. No `aria-label`, `aria-checked`,
      `aria-disabled` or `tabindex` is emitted: state is the native
      `checked`, `disabled` and `value`. A placeholder never replaces the
      label. Radios of one `group` share `name`, so the arrow keys move
      between them. Changing `checked`, `value` or `disabled` keeps the
      same elements, so focus stays on the input. `Slider`, `Dropdown` and
      `DatePicker` (`docs/adr/R-027.md`) are a native
      `<input type="range">`, `<select>` and `<input type="date">` in the
      same kind of `<label>`; the browser exposes their value, bounds and
      options, so no `aria-valuenow`, `aria-valuemin`, `aria-valuemax`,
      `role` or `tabindex` is emitted. A slider's `value_text` becomes
      `aria-valuetext`, and its visible value is `aria-hidden` so it is
      read once.
    * **Forms (1.3.1, 2.1.1, 2.4.3, 3.3.1, 3.3.2, 3.3.3, 4.1.2, 4.1.3;
      `docs/adr/R-028.md`).** An input with an error gets
      `aria-invalid="true"` and `aria-describedby` pointing to the visible
      message, so the label stays the accessible name and the message is
      read as its description; it is never put into `aria-label`. The
      summary lists each shown message, prefixed by its field's label, as
      a link to the field, and is rendered only while errors are shown.
      The submit button is a native `<button type="submit">` named by
      `submit_label`; while the changeset is invalid it gets
      `aria-disabled="true"`, never `disabled`, so it stays in the tab
      order and screen readers announce why nothing happened. The focus
      order is the fields in tree order, then the summary links, then the
      button. Adding or removing errors adds only `<p>`, `<div>`, `<ul>`,
      `<li>` and `<a>` elements and never replaces an `<input>`, `<select>`
      or `<button>`, so focus stays on the control. No `tabindex` and no
      key handler is emitted, so nothing traps focus.
    * **Decorative widgets (1.1.1, 1.3.1).** `Spacer` always, and `Image`
      and `Icon` when `decorative: true`. A `Spacer` and a decorative
      `Icon` get `aria-hidden="true"`; a decorative `Image` gets the native
      `alt=""` and no ARIA. None of them can have children, so they never
      hide content.
    * **Text and media (1.1.1, 1.3.1, 4.1.2; `docs/adr/R-024.md`).**
      `Text`, `RichText` and `Span` are `<span>` and `<p>` with no `role`
      or `aria-*`, so screen readers read the paragraph as one run of
      text; bold, italic and monospace are visual only and every word
      stays in the text. A labelled `Image` is an `<img>` with its native
      `alt`. Every `Image` and `Icon` is either named or explicitly
      decorative: a missing name is `:missing_alt`, and a decorative one
      with a name is `:conflicting_alt`, so the two never disagree. None
      of the four is focusable or emits `tabindex` or `phx-*`, and every
      icon `<svg>` has `focusable="false"`. Text takes its color only
      from `--lvn-color-text`, icons draw with `currentColor`, sizes are
      in `rem`, line heights are unitless, long words wrap and nothing is
      clipped (1.4.3, 1.4.4, 1.4.10, 1.4.11, 1.4.12). `style: :headline`
      is visual only and is not a heading.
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
      rejected on the server (`LiveViewNative.UI.Event`). The one
      `tabindex` is `tabindex="0"` on `ScrollView`, so keyboard users can
      reach a scroll area and scroll it with the arrow keys, Page Up, Page
      Down, Home and End in every engine, without script; it is never
      positive. Each selectable `ListView` item is a native `<button>`,
      reached with Tab and activated with Enter or Space through
      `phx-click`. DOM order is tree order for static items and stream
      order for stream items.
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
      action exposes its effective hotkey for the render platform (`:web`
      unless `platform:` is given) as `aria-keyshortcuts` and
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
      `ScrollView` and `ListView` follow the same rules: `height` is `rem`
      and only a `max-block-size`, both have `max-width: 100%`, a vertical
      `ScrollView` and a `ListView` never scroll sideways because of their
      own rules, the select button inherits color and has a transparent
      background, and `.lvn-scroll-view:focus-visible` and
      `.lvn-list-view__select:focus-visible` have a 2px outline in
      `--lvn-color-focus`. Scroll areas have 0.25rem padding and the
      select ring is inset, so `overflow` never clips a focus ring.
      `GridView` sizes in `rem`, has no fixed row height or aspect ratio,
      sets no `overflow`, `outline` or color, uses `minmax(0, 1fr)`
      columns and items with `min-width: 0` and `overflow-wrap: anywhere`,
      and its `max_item_extent` layout drops to one full-width column on
      a narrow screen, so it never scrolls sideways at 320 CSS pixels.
    * **Adaptive layouts and safe areas (1.3.1, 1.3.4, 1.4.4, 1.4.10,
      2.1.1, 2.1.4, 2.4.3, 2.4.7, 4.1.2).** `Adaptive`, `AdaptiveLayout`
      and `SafeArea` are `<div>`s with no `role`, `aria-*` or `tabindex`.
      Only the chosen layout is rendered, so layouts that are not chosen
      never reach a screen reader and hold no hidden control. The same
      `id` and `action` may be used in every layout, so the `LvnEnvironment`
      hook can put focus back on the same control after a switch, and its
      hotkey keeps working. Selection reads width class and input only,
      never orientation, and 320 CSS pixels is `:compact`. The stylesheet
      rules for them set no color, background, overflow, outline, order or
      display; `minimum` is in `rem`. See `docs/adr/R-093.md`.
    * **Hotkeys for lists (2.1.4).** `ScrollView`, `ListView` and
      `GridView` have no `action` prop, because a hotkey can't name one
      item of a changing list. A `Button` with `action` inside a
      `GridView` item keeps its `aria-keyshortcuts` and hint. A `Button`
      with `action` inside a static `ListView` without `on_select` keeps
      its `aria-keyshortcuts` and hint; it can't be in an `on_select`
      item (`:nested_interactive`) or in a stream item
      (`:events_in_stream_item`).

  Not applicable here, or left to later items:

    * Mobile hotkey semantics: R-065. Desktop platforms and the OS and
      screen reader shortcuts that are never used are R-064 (`platform:`
      and `LiveViewNative.UI.Action.SystemShortcuts`). Conflict checks:
      `LiveViewNative.UI.Test.assert_accessible/1`.
    * **Status messages (4.1.3).** The only live region this module emits
      is the `role="status"` region of a
      `LiveViewNative.UI.Widgets.Snackbar`. `LiveViewNative.UI.ScreenHost`
      adds one that announces screen switches. Inserting into or deleting
      from a `ListView` is not announced by the list; apps announce
      changes with a `Snackbar` (`docs/adr/R-031.md`).
    * Arrow-key roving focus between `ListView` items, and moving focus
      when the focused item is deleted or the list is reset: no roadmap
      item covers these yet.
    * Keeping focus on a moved element in the live DOM, and moving focus
      after the focused element is removed: no roadmap item covers this
      yet. Screen switches are handled by `LiveViewNative.UI.ScreenHost`.
      `LiveViewNative.UI.App`
      delivers the HTML through LiveView's DOM patching, which matches
      elements by `id`.
    * **Hotkeys for layout (2.1.4)** are not applicable: the box and stack
      layout widgets have no events and no actions. A `Button` inside them
      keeps its `aria-keyshortcuts`.
    * A reusable check: `LiveViewNative.UI.Test.assert_accessible/1`.
    * **Themes and dark mode (1.4.1, 1.4.3, 1.4.11, 2.4.7).** Every theme
      that can render meets WCAG 2.1 AA: `LiveViewNative.UI.Theme` checks
      text at 4.5:1 and borders and focus rings at 3:1 for the light and
      the dark colors, `render/2` rejects a `Theme` widget whose merged
      theme fails a pair (`:insufficient_contrast`), and an invalid
      `theme:` raises. `.lvn-app` and `.lvn-theme` paint their own
      background and text color, so the checked pairs are the pairs on
      screen. Brightness `:system` follows `prefers-color-scheme`;
      `:light` and `:dark` force a set with `data-lvn-brightness`, and
      `color-scheme` makes native controls match. Themes change color
      values only; no state signal depends on them. Type sizes and spacing
      are written in `rem` and line heights without a unit, so they follow
      the user's text size. The `Theme` widget's `<div>` has no `role`,
      `aria-*`, `tabindex` or key handler.
  """

  @behaviour LiveViewNative.UI.Renderer

  alias LiveViewNative.UI.{
    Adaptive,
    Diff,
    Display,
    Environment,
    FormErrors,
    Icons,
    Navigation,
    Overlay,
    Theme,
    Transition,
    Widget,
    WidgetDef,
    Widgets
  }

  alias LiveViewNative.UI.Action.Keymap
  alias LiveViewNative.UI.Widgets.AnimatedOpacity
  alias LiveViewNative.UI.Transition.{FadeTransition, SlideTransition, SwapTransition}

  defstruct tree: nil,
            html: "",
            keymap: nil,
            environment: %Environment{},
            theme: nil,
            platform: :web

  @typedoc """
  The renderer state: the tree as given or patched, its HTML, and the
  keymap, environment, theme and hotkey platform it was rendered with,
  which `apply_ops/2` reuses.
  """
  @type t :: %__MODULE__{
          tree: Widget.t(),
          html: String.t(),
          keymap: Keymap.t() | nil,
          environment: Environment.t(),
          theme: Theme.t() | nil,
          platform: LiveViewNative.UI.Action.platform()
        }

  @typedoc """
  Returned for a button widget (`Button`, `ElevatedButton`, `TextButton`,
  `OutlinedButton`, `IconButton`, `FloatingActionButton`), `Checkbox`,
  `Switch` or `Radio` whose `action` cannot be used: `:unknown_action`
  (no keymap, or no such action), `:action_without_on_press` (a button's
  `on_press` is not bound) or `:duplicate_action` (an earlier widget names
  the same action; `first_path` is that widget's path). A `ListTile` and a
  `Chip` get the same errors for `action`, and a `Chip` also for
  `delete_action` (`prop: :delete_action`), with
  `:action_without_on_delete` when `on_delete` is not bound
  (`docs/adr/R-032.md`, D5). A `GestureDetector` gets them for `action` and
  each `<g>_action` (`prop` is that prop), with `:action_without_event`
  when the matching event is not bound (`docs/adr/R-034.md`, D4).
  """
  @type action_error :: %{
          required(:path) => Widget.path(),
          required(:field) => :props,
          required(:reason) =>
            :unknown_action
            | :action_without_on_press
            | :action_without_on_delete
            | :action_without_event
            | :duplicate_action,
          required(:prop) => atom(),
          required(:message) => String.t(),
          optional(:first_path) => Widget.path()
        }

  @typedoc """
  Returned for a `Checkbox`, `Switch` or `Radio` that sets `action` but
  does not bind `on_change`, which its hotkey triggers
  (`docs/adr/R-026.md`).
  """
  @type action_without_on_change_error :: %{
          path: Widget.path(),
          field: :props,
          reason: :action_without_on_change,
          prop: :action,
          message: String.t()
        }

  @typedoc """
  Returned for a `Radio` that is `checked: true` when an earlier `Radio`
  of the same `group` in the tree is checked too; `first_path` is that
  radio's path (`docs/adr/R-026.md`).
  """
  @type duplicate_checked_radio_error :: %{
          path: Widget.path(),
          field: :props,
          reason: :duplicate_checked_radio,
          prop: :checked,
          first_path: Widget.path(),
          message: String.t()
        }

  @typedoc """
  Returned for a button widget, an input widget (`TextField`, `Checkbox`,
  `Switch`, `Radio`, `Slider`, `DatePicker`), `Spacer`, `Image` or `Icon`
  that has children,
  for a `Span` with a widget child, and for a `ListView` with `stream` set
  that has children.
  """
  @type children_error :: %{
          path: Widget.path(),
          field: :children,
          reason: :children_not_allowed,
          message: String.t()
        }

  @typedoc """
  Returned for a button widget, an input widget, a `DropdownItem`,
  `ScrollView`, `ListView`, `GridView` or `Form` whose `label` is empty or
  only whitespace, and for a `Form` whose `submit_label` is
  (`prop: :submit_label`).
  """
  @type blank_label_error :: %{
          path: Widget.path(),
          field: :props,
          reason: :blank_label,
          prop: :label | :submit_label,
          message: String.t()
        }

  @typedoc """
  Returned for a negative size, padding, margin, border or radius, or a
  `flex` below `1`, of a box layout widget, for a negative `Positioned`
  offset or size or `Wrap` spacing, for a negative `ScrollView` or
  `ListView` `height` or `ListView` `spacing`, and for a `GridView`
  `columns` or `max_item_extent` below `1` or a negative `spacing` or
  `run_spacing`, a negative `SafeArea` `minimum`, a negative `Image`
  `width` or `height`, an `Icon` `size` below `1`, a `Slider` `value`
  outside `min..max`, and a `DatePicker` `value` before its `min` or after
  its `max` (`prop: :value`).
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

  @typedoc """
  Returned for a widget that has events but no `id` (`field: :events`),
  and for a `ListView`, `GridView` or `Form` without an `id` or an item of a
  static `ListView` or of a `GridView` without an `id` (`field: :id`).
  """
  @type missing_id_error :: %{
          path: Widget.path(),
          field: :events | :id,
          reason: :missing_id,
          message: String.t()
        }

  @typedoc """
  Returned for a widget with events (`field: :events`), or a button widget,
  an input widget or a `ScrollView` without events (`field: :type`), inside
  an item of a
  `ListView` that binds `on_select`. Each such item is already one button,
  and a control or tab stop inside a button has no usable name.
  """
  @type nested_interactive_error :: %{
          path: Widget.path(),
          field: :events | :type,
          reason: :nested_interactive,
          message: String.t()
        }

  @typedoc """
  Returned for a widget with events inside a stream item of a `ListView`.
  Its events could not be decoded, because the server tree does not hold
  stream items.
  """
  @type events_in_stream_item_error :: %{
          path: Widget.path(),
          field: :events,
          reason: :events_in_stream_item,
          message: String.t()
        }

  @typedoc """
  Returned for a `GridView` that sets both `columns` and
  `max_item_extent`, or neither. Exactly one of them chooses the layout.
  """
  @type invalid_grid_layout_error :: %{
          path: Widget.path(),
          field: :props,
          reason: :invalid_grid_layout,
          message: String.t()
        }

  @typedoc """
  Returned for an `Adaptive` or `AdaptiveLayout` inside a stream item of a
  `ListView` (`field: :type`). Stream items are rendered once and never
  resolved again, so a layout could not follow the screen size.
  """
  @type adaptive_in_stream_item_error :: %{
          path: Widget.path(),
          field: :type,
          reason: :adaptive_in_stream_item,
          message: String.t()
        }

  @typedoc """
  Returned for a `ListView` with `stream` set anywhere inside an
  `AdaptiveLayout`. A layout switch would replace the stream container,
  and the server keeps no stream items to fill the new one.
  """
  @type stream_in_adaptive_error :: %{
          path: Widget.path(),
          field: :props,
          reason: :stream_in_adaptive,
          prop: :stream,
          message: String.t()
        }

  @typedoc """
  Returned for a `Span` that is the root or whose parent is not a
  `RichText` (`docs/adr/R-024.md`).
  """
  @type not_in_rich_text_error :: %{
          path: Widget.path(),
          field: :type,
          reason: :not_in_rich_text,
          message: String.t()
        }

  @typedoc """
  Returned once for each child of a `RichText` that is neither a `Span`
  nor text. The path is the `RichText`'s.
  """
  @type invalid_rich_text_child_error :: %{
          path: Widget.path(),
          field: :children,
          reason: :invalid_rich_text_child,
          message: String.t()
        }

  @typedoc """
  Returned for an `Image` that sets both or neither of `asset` and `url`,
  an `asset` that is blank, absolute, holds `..`, `\\` or a control
  character, or has a scheme,
  or a `url` that is not `http` or `https` with a host. The message never
  includes the source.
  """
  @type invalid_image_source_error :: %{
          path: Widget.path(),
          field: :props,
          reason: :invalid_image_source,
          message: String.t()
        }

  @typedoc """
  Returned for an `Image` (`prop: :alt`) or `Icon` (`prop: :label`) that is
  not decorative and has no non-blank name (`:missing_alt`), or that is
  decorative and has one (`:conflicting_alt`).
  """
  @type alt_error :: %{
          path: Widget.path(),
          field: :props,
          reason: :missing_alt | :conflicting_alt,
          prop: :alt | :label,
          message: String.t()
        }

  @typedoc """
  Returned for a `Slider` whose `min` is not below its `max`
  (`prop: :max`) or whose `step` is not above `0` (`prop: :step`), and for
  a `DatePicker` whose `min` is after its `max` (`prop: :max`)
  (`docs/adr/R-027.md`).
  """
  @type invalid_range_error :: %{
          path: Widget.path(),
          field: :props,
          reason: :invalid_range,
          prop: :max | :step,
          message: String.t()
        }

  @typedoc """
  Returned for a `DatePicker` `value` (unless `""`), `min` or `max` that
  `Date.from_iso8601/1` rejects.
  """
  @type invalid_date_error :: %{
          path: Widget.path(),
          field: :props,
          reason: :invalid_date,
          prop: :value | :min | :max,
          message: String.t()
        }

  @typedoc """
  Returned for a `Dropdown`: `:invalid_dropdown_child` once per child that
  is text or not a `DropdownItem` (the path is the child's),
  `:empty_dropdown` when no child is a `DropdownItem`, and `:unknown_value`
  when its `value` matches no item.
  """
  @type dropdown_error ::
          %{
            path: Widget.path(),
            field: :children,
            reason: :invalid_dropdown_child | :empty_dropdown,
            message: String.t()
          }
          | %{
              path: Widget.path(),
              field: :props,
              reason: :unknown_value,
              prop: :value,
              message: String.t()
            }

  @typedoc """
  Returned for a `DropdownItem` whose `value` an earlier item of the same
  `Dropdown` already has. `first_path` is the earlier item's path.
  """
  @type duplicate_item_value_error :: %{
          path: Widget.path(),
          field: :props,
          reason: :duplicate_item_value,
          prop: :value,
          first_path: Widget.path(),
          message: String.t()
        }

  @typedoc "Returned for a `DropdownItem` that is the root or whose parent is not a `Dropdown`."
  @type not_in_dropdown_error :: %{
          path: Widget.path(),
          field: :type,
          reason: :not_in_dropdown,
          message: String.t()
        }

  @typedoc """
  Returned for a `Form` (`docs/adr/R-028.md`): `:form_without_on_submit`
  (`field: :events`) when `on_submit` is not bound, `:nested_form`
  (`field: :type`) inside another `Form`, and `:invalid_changeset`
  (`field: :props`, `prop: :changeset`) for a changeset that
  `LiveViewNative.UI.FormErrors.status/1` cannot read; and for a
  `TextField` that binds `on_submit` inside a `Form`
  (`:field_submit_in_form`, `field: :events`).
  """
  @type form_error :: %{
          required(:path) => Widget.path(),
          required(:field) => :events | :type | :props,
          required(:reason) =>
            :form_without_on_submit | :nested_form | :invalid_changeset | :field_submit_in_form,
          optional(:prop) => :changeset,
          required(:message) => String.t()
        }

  @typedoc """
  Returned for a `Theme` widget whose `overrides` are malformed
  (`:invalid_theme_override`, with the `LiveViewNative.UI.Theme` errors in
  `errors`) or whose merged theme fails a contrast pair
  (`:insufficient_contrast`, one error per failing pair). See
  `docs/adr/R-029.md`.
  """
  @type theme_error :: %{
          required(:path) => Widget.path(),
          required(:field) => :props,
          required(:reason) => :invalid_theme_override | :insufficient_contrast,
          required(:prop) => :overrides,
          optional(:errors) => [Theme.error(), ...],
          optional(:variant) => Theme.variant(),
          optional(:pair) => {Theme.color_token(), Theme.color_token()},
          optional(:ratio) => float(),
          required(:message) => String.t()
        }

  @typedoc "A `render/2` error."
  @type render_error ::
          form_error()
          | theme_error()
          | invalid_range_error()
          | invalid_date_error()
          | dropdown_error()
          | duplicate_item_value_error()
          | not_in_dropdown_error()
          | not_in_rich_text_error()
          | invalid_rich_text_child_error()
          | invalid_image_source_error()
          | alt_error()
          | Widget.error()
          | WidgetDef.error()
          | Adaptive.error()
          | adaptive_in_stream_item_error()
          | stream_in_adaptive_error()
          | blank_label_error()
          | children_error()
          | action_error()
          | action_without_on_change_error()
          | duplicate_checked_radio_error()
          | missing_id_error()
          | range_error()
          | too_many_children_error()
          | not_in_flex_parent_error()
          | not_in_stack_error()
          | invalid_grid_layout_error()
          | nested_interactive_error()
          | events_in_stream_item_error()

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

  # Every button widget type (docs/adr/R-025.md, D2). Each one is a native
  # `<button type="button">` with `:label`, `:disabled`, `:action` and
  # `on_press`, and shares the button checks: `:blank_label`,
  # `:children_not_allowed`, the action checks, the hotkey output and
  # `:nested_interactive`. A new button kind is added here.
  @button_types ~w(Button ElevatedButton TextButton OutlinedButton IconButton FloatingActionButton)

  # The input widgets (docs/adr/R-026.md, D3; docs/adr/R-027.md, D4). Each
  # is a native `<input>` or `<select>` inside a `<label>`, and shares the
  # input checks: `:blank_label`, `:children_not_allowed` (except a
  # `Dropdown`, whose children are its items) and `:nested_interactive`
  # even when unbound.
  @input_types ~w(TextField Checkbox Switch Radio Slider Dropdown DatePicker)

  # The inputs that hold their options or items as children.
  @parent_input_types ~w(Dropdown)

  # The inputs that are toggled by a click and may bind an action
  # (docs/adr/R-026.md, D5).
  @toggle_types ~w(Checkbox Switch Radio)

  # Every widget type that may set `action`: its hotkey triggers the
  # widget's one event (`on_press` for buttons, `on_change` for toggles,
  # `on_submit` for a `Form`, docs/adr/R-028.md, D5).
  # A `DialogAction` sends its dialog's `on_result`, and a `Snackbar`'s
  # `action` presses its action button (docs/adr/R-031.md, D5).
  # A pressable `ListTile` or `Chip` is a button too, and a `Chip`'s
  # `delete_action` presses its remove button (docs/adr/R-032.md, D5).
  @action_types @button_types ++
                  @toggle_types ++
                  [
                    "Form",
                    "Tab",
                    "NavigationItem",
                    "DialogAction",
                    "Snackbar",
                    "ListTile",
                    "Chip",
                    "GestureDetector"
                  ]

  # The events of a `GestureDetector`, each a `phx-click` on the surface
  # (`on_tap`) or on its part button (docs/adr/R-034.md, D4).
  @gesture_events [
    :on_tap,
    :on_double_tap,
    :on_long_press,
    :on_swipe_down,
    :on_swipe_left,
    :on_swipe_right,
    :on_swipe_up
  ]

  # The core widget types whose definition declares `part:` events, with
  # those parts (`Display.part_specs/1`). Part actions are checked for
  # every one of them (docs/adr/R-034.md, D4).
  @part_types %{
    "Chip" => Display.part_specs(LiveViewNative.UI.Widgets.Chip.__widget_def__().events),
    "GestureDetector" =>
      Display.part_specs(LiveViewNative.UI.Widgets.GestureDetector.__widget_def__().events)
  }

  # The display widgets that are a native button when they bind `on_press`
  # (docs/adr/R-032.md). They are not in `@button_types`, whose `label`
  # and `:blank_label` rules do not fit them.
  @pressable_types ~w(ListTile Chip)

  # The overlays (docs/adr/R-031.md). Each carries a LiveView hook, so each
  # needs an `id`.
  @overlay_types ~w(Dialog BottomSheet Snackbar Tooltip)

  # The bars of the app structure widgets (docs/adr/R-030.md). Each item is
  # a native button whose click and hotkey send the bar's `on_select` with
  # the item's `value`.
  @bar_types ~w(TabBar BottomNavigationBar Drawer)

  # The inputs that carry a typed or chosen value in a form field. Inside a
  # `Form` a bound one is named by its `id` (docs/adr/R-028.md, D3).
  @value_input_types ~w(TextField Slider Dropdown DatePicker)

  # The Web binding for each declared event of a core widget. The inputs
  # carry the wire format in a LiveView JS `push` command
  # (docs/adr/R-026.md, D2).
  @dom_bindings @button_types
                |> Map.new(&{{&1, :on_press}, :"phx-click"})
                |> Map.put({"ListView", :on_select}, :"phx-click")
                |> Map.put({"TextField", :on_change}, :"phx-change")
                |> Map.put({"TextField", :on_submit}, :"phx-submit")
                |> Map.put({"Slider", :on_change}, :"phx-change")
                |> Map.put({"Dropdown", :on_change}, :"phx-change")
                |> Map.put({"DatePicker", :on_change}, :"phx-change")
                |> Map.merge(Map.new(@toggle_types, &{{&1, :on_change}, :"phx-click"}))
                |> Map.merge(Map.new(@bar_types, &{{&1, :on_select}, :"phx-click"}))
                |> Map.put({"Drawer", :on_close}, :"phx-click")
                |> Map.put({"Dialog", :on_result}, :"phx-click")
                |> Map.put({"Dialog", :on_dismiss}, :"phx-click")
                |> Map.put({"BottomSheet", :on_dismiss}, :"phx-click")
                |> Map.put({"Snackbar", :on_action}, :"phx-click")
                |> Map.put({"Snackbar", :on_dismiss}, :"phx-click")
                |> Map.put({"ListTile", :on_press}, :"phx-click")
                |> Map.put({"Chip", :on_press}, :"phx-click")
                |> Map.put({"Chip", :on_delete}, :"phx-click")
                |> Map.merge(Map.new(@gesture_events, &{{"GestureDetector", &1}, :"phx-click"}))

  # The buttons that show only a glyph, named by `aria-label`.
  @icon_button_types ~w(IconButton FloatingActionButton)

  @doc false
  # The button widget types, shared with `LiveViewNative.UI.App`.
  @spec __button_types__() :: [String.t()]
  def __button_types__, do: @button_types

  @doc false
  # The widget types that may set `action`, shared with
  # `LiveViewNative.UI.App` (docs/adr/R-026.md, D5).
  @spec __action_types__() :: [String.t()]
  def __action_types__, do: @action_types

  @doc false
  # The core widget types with `part:` events, each with its
  # `Display.part_specs/1`, shared with `LiveViewNative.UI.App`
  # (docs/adr/R-034.md, D6).
  @spec __part_types__() :: %{String.t() => [{atom(), atom() | nil, atom() | nil}]}
  def __part_types__, do: @part_types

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
    "AnimatedContainer" => Enum.map(@size_props, &{&1, 0}),
    "Padding" => [padding: 0, padding_x: 0, padding_y: 0],
    "SizedBox" => [width: 0, height: 0],
    "Spacer" => [flex: 1],
    "Expanded" => [flex: 1],
    "Flexible" => [flex: 1],
    "Positioned" => [top: 0, bottom: 0, start: 0, end: 0, width: 0, height: 0],
    "Wrap" => [spacing: 0, run_spacing: 0],
    "ScrollView" => [height: 0],
    "ListView" => [spacing: 0, height: 0],
    "GridView" => [columns: 1, max_item_extent: 1, spacing: 0, run_spacing: 0],
    "SafeArea" => [minimum: 0],
    "Image" => [width: 0, height: 0],
    "Icon" => [size: 1]
  }

  # Text and media (docs/adr/R-024.md, D5). The name prop and the noun of
  # the two widgets whose instances are either named or decorative.
  @media_name_props %{"Image" => {:alt, "an Image"}, "Icon" => {:label, "an Icon"}}

  # Scrolling lists (docs/adr/R-022.md). The context of a node while its
  # errors are collected: the parent's type, whether it is an item of a
  # static `ListView` (and so needs an `id`), whether it is inside an item
  # of a `ListView` that binds `on_select` (so inside a button), whether
  # it is inside a stream item, whether it is inside an
  # `AdaptiveLayout` (docs/adr/R-093.md, D6), and whether it is inside a
  # `Form` (docs/adr/R-028.md, D5).
  @root_ctx %{
    parent: nil,
    list_item?: false,
    select_item?: false,
    stream_item?: false,
    in_adaptive?: false,
    form?: false,
    theme: nil
  }

  @single_child_types ~w(Container Padding Center Align SizedBox Expanded Flexible Positioned
                         AdaptiveLayout SafeArea)

  @safe_edges [:top, :right, :bottom, :left]
  @flex_child_types ~w(Spacer Expanded Flexible)
  @flex_parent_types ~w(Column Row)

  @doc """
  Renders `tree` from scratch and returns a new state.

  `opts` is `[]` or `[keymap: keymap]`, where `keymap` is a
  `LiveViewNative.UI.Action.Keymap` or `nil`. `[]` and `[keymap: nil]` give
  the same output. `platform:` (default `:web`) picks the platform whose
  effective hotkeys are shown (`docs/adr/R-064.md`); without it the output
  is the same as before. The keymap supplies the effective hotkey of every
  button widget (`Button`, `ElevatedButton`, `TextButton`,
  `OutlinedButton`, `IconButton`, `FloatingActionButton`) that sets
  `action` (see "Hotkeys" in the module documentation). Below, `Button`
  stands for any of the six.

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

  Scrolling lists (`docs/adr/R-022.md`) add: `%{..., reason: :blank_label}`
  for a `ScrollView` or `ListView` with a blank `label`, right after the
  `Button` checks; `%{path: path, field: :id, reason: :missing_id, message:
  message}` for a `ListView` without an `id` (once, even when it binds
  `on_select`) and for an item of a static `ListView` without an `id`,
  including a text child; `:out_of_range` for a negative `height` or
  `spacing`; `:children_not_allowed` for a `ListView` with `stream` set and
  any child; then `%{path: path, field: :events | :type, reason:
  :nested_interactive, message: message}` for a widget with events, a
  `Button` or a `ScrollView` inside an item of a `ListView` that binds
  `on_select`; and
  `%{path: path, field: :events, reason: :events_in_stream_item, message:
  message}` for a widget with events inside a stream item (see
  `render_list_item/3`).

  Grids (`docs/adr/R-023.md`) add: `:blank_label` for a `GridView` with a
  blank `label`; `%{path: path, field: :id, reason: :missing_id, message:
  message}` for a `GridView` without an `id` and for an item of a
  `GridView` without an `id`, including a text child; `:out_of_range` for
  `columns` or `max_item_extent` below `1` and a negative `spacing` or
  `run_spacing`; and `%{path: path, field: :props, reason:
  :invalid_grid_layout, message: message}` for a `GridView` that sets both
  or neither of `columns` and `max_item_extent`, right after
  `:not_in_stack`.

  Adaptive layouts and safe areas (`docs/adr/R-093.md`) add the option
  `environment:`, a `%LiveViewNative.UI.Environment{}` (default
  `LiveViewNative.UI.Environment.default/0`). The whole tree, every layout
  included, is checked first, so an error never depends on the
  environment. Then `LiveViewNative.UI.Adaptive.resolve/2` keeps only the
  chosen layout of every `Adaptive`, and only that layout is rendered; its
  structure errors (`:missing_id`, `:invalid_adaptive_child`,
  `:missing_default_layout`, `:multiple_default_layouts`,
  `:duplicate_layout_conditions`, `:not_in_adaptive`) are returned when the
  checks above pass. The checks add: `:out_of_range` for a negative
  `SafeArea` `minimum`; `:too_many_children` for an `AdaptiveLayout` or a
  `SafeArea` with two or more children; and `%{path: path, field: :props,
  reason: :stream_in_adaptive, prop: :stream, message: message}` for a
  `ListView` with `stream` set inside an `AdaptiveLayout`, right after
  `:events_in_stream_item`. `render_list_item/3` adds `%{path: path, field:
  :type, reason: :adaptive_in_stream_item, message: message}` for an
  `Adaptive` or `AdaptiveLayout` inside a stream item. `:duplicate_action`
  is checked per layout: the same `action` may be named once in each
  layout of one `Adaptive`.

  Text and media (`docs/adr/R-024.md`) add, right after
  `:invalid_grid_layout`: `%{path: path, field: :type, reason:
  :not_in_rich_text, message: message}` for a `Span` that is not a direct
  child of a `RichText`, then `:children_not_allowed` for a `Span` with a
  widget child; `%{path: path, field: :children, reason:
  :invalid_rich_text_child, message: message}` once per child of a
  `RichText` that is neither a `Span` nor text; `%{path: path, field:
  :props, reason: :invalid_image_source, message: message}` for an `Image`
  source that is not exactly one relative `asset` or `http(s)` `url`; then
  `%{path: path, field: :props, reason: :missing_alt | :conflicting_alt,
  prop: :alt | :label, message: message}` for an `Image` or `Icon` that is
  neither named nor decorative, or both. The layout checks add
  `:out_of_range` for a negative `Image` `width` or `height` and an `Icon`
  `size` below `1`, and `:children_not_allowed` for an `Image` or `Icon`
  with any child.

  Inputs (`docs/adr/R-026.md`) add, right after the `Button` checks:
  `:blank_label` for a `TextField`, `Checkbox`, `Switch` or `Radio` with a
  blank `label`, then `:children_not_allowed` for one with any child. The
  `action` checks also apply to `Checkbox`, `Switch` and `Radio`, with
  `%{path: path, field: :props, reason: :action_without_on_change, prop:
  :action, message: message}` when `on_change` is not bound; then
  `%{path: path, field: :props, reason: :duplicate_checked_radio, prop:
  :checked, first_path: first_path, message: message}` for a checked
  `Radio` whose `group` already has a checked radio earlier in pre-order.
  `:nested_interactive` (`field: :type`) also covers an input without
  events inside an item of a `ListView` that binds `on_select`.

  Choice inputs (`docs/adr/R-027.md`) are input widgets too (a `Dropdown`
  may have children) and add, right after the input checks:
  `:invalid_range`, `:out_of_range`, `:invalid_date`,
  `:invalid_dropdown_child`, `:empty_dropdown`, `:duplicate_item_value`
  (with `first_path`), `:unknown_value`, and for a `DropdownItem`
  `:blank_label` and `:not_in_dropdown`; see "Choice inputs" in the module
  documentation.

  A `Form` (`docs/adr/R-028.md`) adds, right after the choice input
  checks: `:blank_label` for `label` and then `submit_label`,
  `:form_without_on_submit`, `:nested_form` and `:invalid_changeset`, and
  `:field_submit_in_form` for a `TextField` that binds `on_submit` inside
  it; a `Form` without an `id` is `:missing_id` (`field: :id`). Its
  `action` gets the button checks (`:unknown_action`,
  `:duplicate_action`). Before rendering, the shown changeset errors are
  copied into the inputs with `LiveViewNative.UI.FormErrors.resolve/1`;
  see "Forms" in the module documentation.

  Themes (`docs/adr/R-029.md`) add the option `theme:`, a
  `%LiveViewNative.UI.Theme{}` that passes `LiveViewNative.UI.Theme.validate/1`
  (default `LiveViewNative.UI.Theme.default/0`). It is the theme in effect
  at the root; the output for the default theme is the same as without the
  option. A `Theme` widget adds, right after the `Form` checks:
  `:too_many_children` for two or more children, then `%{path: path,
  field: :props, reason: :invalid_theme_override, prop: :overrides, errors:
  errors, message: message}` for malformed `overrides`, or `%{path: path,
  field: :props, reason: :insufficient_contrast, prop: :overrides, variant:
  variant, pair: pair, ratio: ratio, message: message}` once per contrast
  pair that the overrides merged with the inherited theme fail; see
  "Themes" in the module documentation.

  App structure widgets (`docs/adr/R-030.md`) add, right after the theme
  checks: `%{path: path, field: :events, reason: :drawer_without_on_close,
  message: message}` for a `Drawer` that does not bind `on_close`, then
  `%{path: item_path, field: :props, reason: :action_without_on_select,
  prop: :action, message: message}` for each `Tab` or `NavigationItem`
  with an `action` whose bar does not bind `on_select`; their `action`
  also gets `:unknown_action` and `:duplicate_action`. A `TabBar` or a
  `Drawer` without an `id` is `:missing_id` (`field: :id`). The structure
  rules (`:misplaced_item`, `:duplicate_slot`, `:unknown_panel` and the
  others) come from `LiveViewNative.UI.WidgetDef.validate_tree/2`; after
  `LiveViewNative.UI.Adaptive.resolve/2`, a `TabBar` panel that is only in
  a layout that was not chosen is reported as `:unknown_panel` again.
  Before rendering, `LiveViewNative.UI.Navigation.resolve/1` sets the
  selected tab and the current item from each bar's `selected`.

  Overlay widgets (`docs/adr/R-031.md`) add, right after the app
  structure checks: `%{path: path, field: :events, reason:
  :dialog_without_on_dismiss, message: message}` for a dismissible
  `Dialog`, any `BottomSheet` or `Snackbar`, or a `Tooltip` whose `open`
  is a boolean, that does not bind `on_dismiss`; then `reason:
  :dialog_without_on_result` for a `Dialog` with a `DialogAction` that
  does not bind `on_result`; then `reason: :action_without_on_action` for
  a `Snackbar` with `action_label` that does not bind `on_action`. A
  `DialogAction` or `Snackbar` `action` also gets `:unknown_action` and
  `:duplicate_action`. A `Dialog`, `BottomSheet`, `Snackbar` or `Tooltip`
  without an `id` is `:missing_id` (`field: :id`). After
  `LiveViewNative.UI.Adaptive.resolve/2`, `:no_way_out` and
  `:stacked_modal` are checked again on the tree that is shown.

  Raises `ArgumentError` for any other `opts`: another key, a repeated key,
  a value that is not a keyword list, a `keymap` that is neither `nil`
  nor a `%LiveViewNative.UI.Action.Keymap{}`, an `environment` that is
  not a valid `%LiveViewNative.UI.Environment{}`, or a `theme` that is not
  a valid `%LiveViewNative.UI.Theme{}`, or a `platform` that is not in
  `LiveViewNative.UI.Action.platforms/0`.
  """
  @impl LiveViewNative.UI.Renderer
  @spec render(Widget.t(), keyword()) :: {:ok, t()} | {:error, [render_error(), ...]}
  def render(tree, opts) do
    {keymap, environment, theme, platform} = check_opts!(opts)

    with {:ok, filled} <- validate(tree, keymap, theme),
         {:ok, resolved} <- Adaptive.resolve(filled, environment),
         :ok <- check_panels(resolved),
         :ok <- check_overlays(resolved) do
      html = to_html(resolve_items(resolved), render_keymap(keymap, platform), environment, theme)

      {:ok,
       %__MODULE__{
         tree: tree,
         html: html,
         keymap: keymap,
         environment: environment,
         theme: theme,
         platform: platform
       }}
    end
  end

  @doc """
  Returns the attributes the app root carries for `theme`, as
  `[style: style, "data-lvn-brightness": brightness]` with absent entries
  left out, in the documented attribute order.

  `style` holds only the tokens whose value differs from
  `LiveViewNative.UI.Theme.default/0`, in this order:
  `--lvn-light-color-<token>` and then `--lvn-dark-color-<token>` for each
  color token (`_` written as `-`), `--lvn-font-family`,
  `--lvn-font-family-mono`, then for each `Text` style
  `--lvn-text-<style>-size` (`n/16` `rem`) and
  `--lvn-text-<style>-line-height` (no unit), then `--lvn-space-<name>`
  (`n/16` `rem`). `data-lvn-brightness` is `"light"` or `"dark"` when
  `brightness` is not `:system`.

      iex> alias LiveViewNative.UI.{HTMLRenderer, Theme}
      iex> HTMLRenderer.theme_attrs(Theme.default())
      []
      iex> {:ok, theme} = Theme.new(brightness: :dark, spacing: %{m: 20})
      iex> HTMLRenderer.theme_attrs(theme)
      [style: "--lvn-space-m:1.25rem", "data-lvn-brightness": "dark"]

  Raises `ArgumentError` when `theme` is not a valid theme.
  """
  @spec theme_attrs(Theme.t()) :: [{atom(), String.t()}]
  def theme_attrs(theme) do
    case Theme.validate(theme) do
      :ok ->
        default = Theme.default()
        style = theme_style(theme, &(token_value(theme, &1) != token_value(default, &1)))

        [style: style, "data-lvn-brightness": brightness_value(theme.brightness)]
        |> Enum.reject(fn {_name, value} -> is_nil(value) end)

      {:error, errors} ->
        raise ArgumentError,
              "#{inspect(__MODULE__)}.theme_attrs/1 expects a valid LiveViewNative.UI.Theme, " <>
                "invalid fields: #{inspect(Enum.map(errors, & &1.field))}"
    end
  end

  @doc """
  Applies `ops` in list order and returns the new state.

  Uses `LiveViewNative.UI.Diff.patch/2`, then checks the final tree the same
  way `render/2` does, resolves it with the environment the state was
  rendered with and renders it with the state's keymap.

  Returns the `patch/2` error unchanged when an op cannot be applied, and
  `{:error, %{op: nil, index: nil, reason: :invalid_tree, errors: errors,
  message: message}}` when the final tree is invalid. The given state is
  never changed. Never raises for any `ops` value.
  """
  @impl LiveViewNative.UI.Renderer
  @spec apply_ops(t(), [Diff.op()]) :: {:ok, t()} | {:error, error()}
  def apply_ops(%__MODULE__{tree: tree, keymap: keymap, environment: environment} = state, ops) do
    theme = state.theme || Theme.default()

    with {:ok, new_tree} <- Diff.patch(tree, ops) do
      with {:ok, filled} <- validate(new_tree, keymap, theme),
           {:ok, resolved} <- Adaptive.resolve(filled, environment),
           :ok <- check_panels(resolved),
           :ok <- check_overlays(resolved) do
        render_keymap = render_keymap(keymap, state.platform || :web)
        html = to_html(resolve_items(resolved), render_keymap, environment, theme)
        {:ok, %{state | tree: new_tree, html: html}}
      else
        {:error, errors} -> {:error, invalid_tree(errors)}
      end
    end
  end

  @doc """
  Returns the HTML of the state's tree as a binary, with prop defaults
  applied.

  A `ListView` with `stream` set is an empty
  `<ul … phx-update="stream"></ul>` here: its items exist only in the
  client. `LiveViewNative.UI.App` fills it from the LiveView stream.
  """
  @spec html(t()) :: String.t()
  def html(%__MODULE__{html: html}), do: html

  @doc """
  Checks and renders one stream item of the `ListView` `list`.

  `opts` takes `keymap:` as `render/2` does. `item` is checked with
  `LiveViewNative.UI.WidgetDef.validate_tree/2` against
  `LiveViewNative.UI.Widgets.core/0`, then with the `render/2` rules as an
  item of `list`: the item needs an `id` (`:missing_id`, `field: :id`), no
  widget inside it may have events (`:events_in_stream_item`), and, when
  `list` binds `on_select`, no `Button` or `ScrollView` either
  (`:nested_interactive`).
  Error paths are relative to the item: `[]` is the item itself.

  Returns `{:ok, iodata}` with the inner HTML of the item's
  `<li class="lvn-list-view__item">`: the item without its `id` (the
  `<li>` carries it), wrapped in the select button when `list` binds
  `on_select`. The `<li>` itself is written by the caller, because
  LiveView needs the stream's DOM id on it.

      iex> alias LiveViewNative.UI.{HTMLRenderer, Widget}
      iex> list = Widget.new("ListView", id: "notes", label: "Notes", stream: "notes")
      iex> item = Widget.new("Text", [id: "notes-1"], ["Milk"])
      iex> {:ok, html} = HTMLRenderer.render_list_item(list, item, [])
      iex> IO.iodata_to_binary(html)
      ~s(<span class="lvn-text">Milk</span>)

  `opts` also takes `theme:`, the theme in effect at `list` (default
  `LiveViewNative.UI.Theme.default/0`); `Theme` widgets inside the item
  are checked and rendered against it.

  Raises `ArgumentError` when `list` is not a `ListView` widget, or for
  `opts` that `render/2` would reject.
  """
  @spec render_list_item(Widget.t(), Widget.t() | term(), keyword()) ::
          {:ok, iodata()} | {:error, [render_error(), ...]}
  def render_list_item(%Widget{type: "ListView"} = list, item, opts) do
    {keymap, _environment, theme, platform} = check_opts!(opts, "render_list_item/3")
    ctx = %{@root_ctx | parent: "ListView", list_item?: true, stream_item?: true, theme: theme}
    ctx = %{ctx | select_item?: is_map(list.events) and is_map_key(list.events, :on_select)}

    with {:ok, filled} <- WidgetDef.validate_tree(item, Widgets.core()),
         {:ok, filled} <- check(filled, keymap, ctx) do
      marked = mark_themes(filled, theme)

      {:ok,
       list
       |> item_content(marked, render_keymap(keymap, platform))
       |> segments()
       |> Enum.map(&segment_html/1)}
    end
  end

  def render_list_item(list, _item, _opts) do
    raise ArgumentError,
          "#{inspect(__MODULE__)}.render_list_item/3 expects a ListView widget as the list, " <>
            "got: #{inspect(list)}"
  end

  @doc false
  # The HTML of the state's tree split around each `ListView` with
  # `stream` set: binaries and `{:stream, %{id: id, stream: name, attrs:
  # attrs, list: list}}`, where `attrs` are the `<ul>` attributes in the
  # documented order and `list` is the default-filled `ListView`. A tree
  # without such a list gives `[html(state)]`. Read by
  # `LiveViewNative.UI.App` (docs/adr/R-022.md, D4).
  @spec __segments__(t()) :: [String.t() | {:stream, map()}, ...]
  def __segments__(%__MODULE__{tree: tree, html: html, keymap: keymap} = state) do
    if stream_list?(tree) do
      theme = state.theme || Theme.default()
      {:ok, filled} = validate(tree, keymap, theme)
      {:ok, resolved} = Adaptive.resolve(filled, state.environment)

      resolved
      |> resolve_items()
      |> mark_adaptive(state.environment)
      |> mark_forms()
      |> mark_themes(theme)
      |> mark_navigation()
      |> render_node(render_keymap(keymap, state.platform || :web))
      |> segments()
    else
      [html]
    end
  end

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
  Returns the HTML of the hot reload compile error panel
  (`docs/adr/R-095.md`, D8).

  `error` is the `error` of a `LiveViewNative.UI.HotReload.Status`. The
  panel is a non-modal `<section role="alert">` named by its "Compile
  error" heading. It holds a native "Hide" button (named "Hide compile
  error"), the file and line, and the compiler message in a `<pre>`
  inside a focusable region that scrolls by itself. Every value is
  escaped.

  ## Options

    * `:hotkey` - `{aria_keyshortcuts, hint_text}` of the Hide action, or
      `nil` for no hotkey. Defaults to `nil`.

        iex> html = LiveViewNative.UI.HTMLRenderer.hot_reload_overlay(
        ...>   %{file: "lib/a.ex", line: 3, message: "oops <b>"}, hotkey: {"Escape", "Esc"})
        iex> html =~ ~s(role="alert")
        true
        iex> html =~ "oops &lt;b&gt;"
        true
  """
  @spec hot_reload_overlay(map(), keyword()) :: String.t()
  def hot_reload_overlay(%{message: message} = error, opts \\ []) do
    {shortcut, hint} =
      case Keyword.get(opts, :hotkey) do
        {aria, text} when is_binary(aria) ->
          {[~s( aria-keyshortcuts="), escape(aria), ~s(")],
           [~s(<kbd class="lvn-hotkey" aria-hidden="true">), escape(text), "</kbd>"]}

        nil ->
          {[], []}
      end

    where =
      case error do
        %{file: file, line: line} when is_binary(file) and is_integer(line) ->
          [escape(file), ", line ", Integer.to_string(line)]

        %{file: file} when is_binary(file) ->
          escape(file)

        _unknown ->
          "Unknown file"
      end

    IO.iodata_to_binary([
      ~s(<section class="lvn-hot-reload" id="lvn-hot-reload" role="alert" ),
      ~s(aria-labelledby="lvn-hot-reload-title">),
      ~s(<h2 class="lvn-hot-reload__title" id="lvn-hot-reload-title">Compile error</h2>),
      ~s(<button class="lvn-button lvn-button--text lvn-hot-reload__hide" type="button" ),
      ~s(id="lvn-hot-reload-hide" phx-click="lvn:hot_reload_hide" ),
      ~s(phx-value-lvn_widget="lvn-hot-reload-hide" aria-label="Hide compile error"),
      shortcut,
      ">Hide",
      hint,
      "</button>",
      ~s(<p class="lvn-hot-reload__where">),
      where,
      "</p>",
      ~s(<div class="lvn-hot-reload__message" tabindex="0" role="region" ),
      ~s(aria-label="Compiler message"><pre>),
      escape(to_string(message)),
      "</pre></div></section>"
    ])
  end

  @doc """
  Returns the polite live region `#lvn-announcer` with `text`, the same
  markup `LiveViewNative.UI.ScreenHost` renders. Used for hot reload
  notices in an app without screens (`docs/adr/R-095.md`, D6).

      iex> LiveViewNative.UI.HTMLRenderer.announcer("Compile error fixed")
      ~s(<div class="lvn-visually-hidden" id="lvn-announcer" role="status" aria-live="polite" aria-atomic="true">Compile error fixed</div>)
  """
  @spec announcer(String.t()) :: String.t()
  def announcer(text) when is_binary(text) do
    IO.iodata_to_binary([
      ~s(<div class="lvn-visually-hidden" id="lvn-announcer" role="status" ),
      ~s(aria-live="polite" aria-atomic="true">),
      escape(text),
      "</div>"
    ])
  end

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

  # Returns `{keymap, environment, theme, platform}`. `[]` and `[keymap: nil]`
  # are the same. Each of `:keymap`, `:environment`, `:theme` and `:platform`
  # may appear once, in any order.
  defp check_opts!(opts, fun \\ "render/2") do
    case validate_opts(opts) do
      {:ok, checked} -> checked
      :error -> raise_opts!(opts, fun)
    end
  end

  # Returns :error instead of raising in `else`: Elixir 1.17 compiles `else`
  # into an anonymous function, which Dialyzer reports when it never returns.
  defp validate_opts([]), do: {:ok, {nil, Environment.default(), Theme.default(), :web}}

  defp validate_opts(opts) do
    keys = if is_list(opts) and Keyword.keyword?(opts), do: Keyword.keys(opts), else: nil

    with [_ | _] = keys <- keys || [:invalid],
         [] <- keys -- [:keymap, :environment, :theme, :platform],
         true <- length(Enum.uniq(keys)) == length(keys),
         {:ok, keymap} <- check_keymap(Keyword.get(opts, :keymap)),
         {:ok, environment} <- check_environment(Keyword.get(opts, :environment)),
         {:ok, theme} <- check_theme(Keyword.get(opts, :theme)),
         {:ok, platform} <- check_platform(Keyword.get(opts, :platform)) do
      {:ok, {keymap, environment, theme, platform}}
    else
      _invalid -> :error
    end
  end

  defp check_platform(nil), do: {:ok, :web}

  defp check_platform(platform) do
    if platform in LiveViewNative.UI.Action.platforms(), do: {:ok, platform}, else: :error
  end

  # The keymap the render functions carry: the keymap itself on `:web`, so
  # the output without `platform:` is unchanged, and otherwise
  # `{:on_platform, keymap, platform}` for `hotkey_attrs/2`.
  defp render_keymap(nil, _platform), do: nil
  defp render_keymap(keymap, :web), do: keymap
  defp render_keymap(keymap, platform), do: {:on_platform, keymap, platform}

  # A struct built by hand that `Theme.validate/1` rejects is as wrong as
  # any other value (docs/adr/R-029.md, D3).
  defp check_theme(nil), do: {:ok, Theme.default()}

  defp check_theme(%Theme{} = theme) do
    if Theme.validate(theme) == :ok, do: {:ok, theme}, else: :error
  end

  defp check_theme(_other), do: :error

  defp check_keymap(nil), do: {:ok, nil}
  defp check_keymap(%Keymap{} = keymap), do: {:ok, keymap}
  defp check_keymap(_other), do: :error

  # A struct whose fields `Environment.new/1` would reject is as wrong as any
  # other value (docs/adr/R-093.md, D5).
  defp check_environment(nil), do: {:ok, Environment.default()}

  defp check_environment(%Environment{width: width, input: input, insets: insets} = env) do
    case Environment.new(width: width, input: input, insets: insets) do
      {:ok, ^env} -> {:ok, env}
      _invalid -> :error
    end
  end

  defp check_environment(_other), do: :error

  defp raise_opts!(opts, fun) do
    raise ArgumentError,
          "#{inspect(__MODULE__)}.#{fun} takes no options other than :keymap and " <>
            ":environment and :theme and :platform, expected a keyword list with at most " <>
            "one keymap: %LiveViewNative.UI.Action.Keymap{} | nil, at most one environment: " <>
            "%LiveViewNative.UI.Environment{}, at most one theme: a valid " <>
            "%LiveViewNative.UI.Theme{} and at most one platform: one of " <>
            "#{inspect(LiveViewNative.UI.Action.platforms())}, got: #{inspect(opts)}"
  end

  defp validate(tree, keymap, theme) do
    with {:ok, filled} <- WidgetDef.validate_tree(tree, Widgets.core()) do
      check(filled, keymap, %{@root_ctx | theme: theme})
    end
  end

  # The shown form errors and the selected or current state of every bar
  # item, copied into the children (docs/adr/R-028.md, docs/adr/R-030.md).
  defp resolve_items(tree), do: tree |> FormErrors.resolve() |> Navigation.resolve()

  # A `TabBar` panel checked on the validated tree may sit in an `Adaptive`
  # layout that was not chosen (docs/adr/R-030.md, D3).
  defp check_panels(resolved) do
    case Navigation.__missing_panels__(resolved) do
      [] -> :ok
      errors -> {:error, errors}
    end
  end

  # `:no_way_out` and `:stacked_modal` again on the tree that is shown,
  # after a layout was chosen (docs/adr/R-031.md, D3).
  defp check_overlays(resolved) do
    case Overlay.__render_errors__(resolved) do
      [] -> :ok
      errors -> {:error, errors}
    end
  end

  # The `render/2` rules for a validated, default-filled tree whose root
  # sits in `ctx`.
  defp check(filled, keymap, ctx) do
    {errors, _seen} = node_errors(filled, [], {[], %{}}, keymap, ctx)

    case Enum.reverse(errors) do
      [] -> {:ok, filled}
      errors -> {:error, errors}
    end
  end

  # Collects the errors of every node in pre-order, prepended to `acc`. `seen`
  # maps each `action` string already named to the path of the first widget
  # that named it. `ctx` is the node's context (see `@root_ctx`). Per node:
  # the `Button` checks, `:blank_label` of a `ScrollView`, `ListView` or
  # `GridView`, the
  # `action` checks, `:missing_id`, the layout checks,
  # `:invalid_grid_layout`, the rich text checks, the image and icon checks,
  # `:nested_interactive`, `:events_in_stream_item`, the adaptive checks,
  # then the children. The input checks come right after the `Button`
  # checks, and `:duplicate_checked_radio` right after the `action` checks
  # (docs/adr/R-026.md, D3).
  defp node_errors(%Widget{} = widget, path, {acc, seen}, keymap, ctx) do
    acc = button_errors(widget, path, acc)
    acc = input_errors(widget, path, acc)
    acc = choice_errors(widget, path, ctx, acc)
    acc = form_errors(widget, path, ctx, acc)
    acc = theme_errors(widget, path, ctx, acc)
    acc = nav_errors(widget, path, acc)
    acc = overlay_errors(widget, path, acc)
    acc = label_errors(widget, path, acc)
    {acc, seen} = action_errors(widget, path, {acc, seen}, keymap)
    {acc, seen} = part_action_errors(widget, path, {acc, seen}, keymap)
    {acc, seen} = radio_errors(widget, path, {acc, seen})
    acc = id_errors(widget, path, ctx, acc)
    acc = box_errors(widget, path, ctx.parent, acc)
    acc = grid_errors(widget, path, acc)
    acc = rich_text_errors(widget, path, ctx, acc)
    acc = media_errors(widget, path, acc)
    acc = item_errors(widget, path, ctx, acc)
    acc = adaptive_errors(widget, path, ctx, acc)
    child_ctx = child_ctx(widget, ctx)

    case widget.type do
      # Each layout of an `Adaptive` starts from the same `seen` map, so one
      # action may be named once per layout (docs/adr/R-093.md, D3). The
      # maps are merged afterwards, keeping the first path of each action.
      "Adaptive" ->
        widget.children
        |> Enum.with_index()
        |> Enum.reduce({acc, seen}, fn {child, i}, {acc, merged} ->
          {acc, child_seen} = node_errors(child, path ++ [i], {acc, seen}, keymap, child_ctx)
          {acc, Map.merge(child_seen, merged)}
        end)

      _other ->
        widget.children
        |> Enum.with_index()
        |> Enum.reduce({acc, seen}, fn {child, i}, state ->
          node_errors(child, path ++ [i], state, keymap, child_ctx)
        end)
    end
  end

  # A text item of a static `ListView` or a `GridView` has no `id`, so it
  # can't be an item.
  defp node_errors(text, path, {acc, seen}, _keymap, %{list_item?: true} = ctx)
       when is_binary(text) do
    error = %{
      path: path,
      field: :id,
      reason: :missing_id,
      message:
        "every item of a #{item_owner(ctx.parent)} must be a widget with an id, got the " <>
          "text #{inspect(text)}; wrap it in a widget such as a Text and set :id"
    }

    {[error | acc], seen}
  end

  defp node_errors(_text, _path, state, _keymap, _ctx), do: state

  # The errors of a `Theme` widget (docs/adr/R-029.md, D3), prepended to
  # `acc`: `:too_many_children`, then `:invalid_theme_override` or one
  # `:insufficient_contrast` per failing pair. Shared with
  # `LiveViewNative.UI.TestRenderer` through `Theme.__widget_errors__/3`.
  defp theme_errors(%Widget{type: "Theme"} = widget, path, ctx, acc) do
    {errors, _theme} = Theme.__widget_errors__(widget, path, ctx.theme || Theme.default())
    Enum.reverse(errors, acc)
  end

  defp theme_errors(_widget, _path, _ctx, acc), do: acc

  # The render errors of a bar (docs/adr/R-030.md, D5), prepended to `acc`:
  # `:drawer_without_on_close` for a `Drawer` whose close button would do
  # nothing, then `:action_without_on_select` per item with an `action` in
  # a bar that does not bind `on_select`, at the item's path. The other
  # action checks of an item are those of `action_errors/4`.
  defp nav_errors(%Widget{type: type, events: events, children: children}, path, acc)
       when type in @bar_types do
    acc =
      if type == "Drawer" and not Map.has_key?(events, :on_close) do
        error = %{
          path: path,
          field: :events,
          reason: :drawer_without_on_close,
          message:
            "a Drawer must bind :on_close, which its close button and Escape send; add " <>
              "events: [on_close: \"handler\"] and set :open to false in it"
        }

        [error | acc]
      else
        acc
      end

    if Map.has_key?(events, :on_select) do
      acc
    else
      children
      |> Enum.with_index()
      |> Enum.reduce(acc, fn
        {%Widget{type: item_type, props: %{action: action}}, i}, acc when is_binary(action) ->
          error = %{
            path: path ++ [i],
            field: :props,
            reason: :action_without_on_select,
            prop: :action,
            message:
              "a #{item_type} with :action #{inspect(action)} sends its #{type}'s on_select, " <>
                "but the #{type} does not bind it; add events: [on_select: \"handler\"] to " <>
                "the #{type} or remove :action"
          }

          [error | acc]

        _other, acc ->
          acc
      end)
    end
  end

  defp nav_errors(_widget, _path, acc), do: acc

  # The render errors of an overlay (docs/adr/R-031.md, D5), prepended to
  # `acc`, in this order: `:dialog_without_on_dismiss` when a close button,
  # Escape or the timer would send an unbound `on_dismiss` (a dismissible
  # `Dialog`, every `BottomSheet` and `Snackbar`, a server-mode
  # `Tooltip`), `:dialog_without_on_result` for a `Dialog` with actions,
  # then `:action_without_on_action` for a `Snackbar` with an action.
  defp overlay_errors(
         %Widget{type: type, props: props, events: events, children: children},
         path,
         acc
       )
       when type in @overlay_types do
    needs_dismiss? =
      case type do
        "Dialog" -> props.dismissible
        "Tooltip" -> is_boolean(props[:open])
        _sheet_or_snackbar -> true
      end

    acc =
      if needs_dismiss? and not Map.has_key?(events, :on_dismiss) do
        error = %{
          path: path,
          field: :events,
          reason: :dialog_without_on_dismiss,
          message:
            "#{article(type)} #{type} #{dismiss_cause(type)} sends :on_dismiss, but it is not " <>
              "bound; add events: [on_dismiss: \"handler\"] and set :open to false in it"
        }

        [error | acc]
      else
        acc
      end

    acc =
      if type == "Dialog" and not Map.has_key?(events, :on_result) and
           Enum.any?(children, &match?(%Widget{type: "DialogAction"}, &1)) do
        error = %{
          path: path,
          field: :events,
          reason: :dialog_without_on_result,
          message:
            "a Dialog with DialogActions sends :on_result when one is pressed, but it is not " <>
              "bound; add events: [on_result: \"handler\"]"
        }

        [error | acc]
      else
        acc
      end

    if type == "Snackbar" and is_binary(props[:action_label]) and
         not Map.has_key?(events, :on_action) do
      error = %{
        path: path,
        field: :events,
        reason: :action_without_on_action,
        message:
          "a Snackbar with :action_label shows an action button that sends :on_action, but " <>
            "it is not bound; add events: [on_action: \"handler\"] or remove :action_label"
      }

      [error | acc]
    else
      acc
    end
  end

  defp overlay_errors(_widget, _path, acc), do: acc

  defp dismiss_cause("Dialog"), do: "with dismissible: true has a close button and Escape, which"
  defp dismiss_cause("BottomSheet"), do: "always has a close button, which"
  defp dismiss_cause("Snackbar"), do: "has a close button and a timer, which"
  defp dismiss_cause("Tooltip"), do: "with :open set by the server is closed by Escape, which"

  defp article(<<first, _rest::binary>>) when first in ~c"AEIOU", do: "an"
  defp article(_type), do: "a"

  defp child_ctx(%Widget{type: "ListView", props: props, events: events}, ctx) do
    %{
      ctx
      | parent: "ListView",
        list_item?: is_nil(props[:stream]),
        select_item?: ctx.select_item? or is_map_key(events, :on_select)
    }
  end

  # Every child of a `GridView` is an item (docs/adr/R-023.md). The
  # `select_item?` and `stream_item?` flags are kept, so the rules of an
  # enclosing `ListView` item still apply inside the grid.
  defp child_ctx(%Widget{type: "GridView"}, ctx),
    do: %{ctx | parent: "GridView", list_item?: true}

  # Everything below an `AdaptiveLayout` may be replaced by a layout switch
  # (docs/adr/R-093.md, D6).
  defp child_ctx(%Widget{type: "AdaptiveLayout"}, ctx),
    do: %{ctx | parent: "AdaptiveLayout", list_item?: false, in_adaptive?: true}

  # Everything below a `Form` is inside its one `<form>` (docs/adr/R-028.md,
  # D5).
  defp child_ctx(%Widget{type: "Form"}, ctx),
    do: %{ctx | parent: "Form", list_item?: false, form?: true}

  # The subtree of a `Theme` is checked against its merged theme, or the
  # parent's when the override fails, so one bad override gives one error
  # (docs/adr/R-029.md, D3).
  defp child_ctx(%Widget{type: "Theme"} = widget, ctx) do
    {_errors, theme} = Theme.__widget_errors__(widget, [], ctx.theme || Theme.default())
    %{ctx | parent: "Theme", list_item?: false, theme: theme}
  end

  defp child_ctx(%Widget{type: type}, ctx), do: %{ctx | parent: type, list_item?: false}

  # `:adaptive_in_stream_item` and then `:stream_in_adaptive` of one node,
  # prepended to `acc` (docs/adr/R-093.md, D6).
  defp adaptive_errors(%Widget{type: type, props: props}, path, ctx, acc) do
    acc =
      if ctx.stream_item? and type in ["Adaptive", "AdaptiveLayout"] do
        error = %{
          path: path,
          field: :type,
          reason: :adaptive_in_stream_item,
          message:
            "an #{type} can't be used inside a stream item, because stream items are " <>
              "rendered once and never re-resolved; choose the layout outside the ListView"
        }

        [error | acc]
      else
        acc
      end

    if ctx.in_adaptive? and type == "ListView" and is_binary(props[:stream]) do
      error = %{
        path: path,
        field: :props,
        reason: :stream_in_adaptive,
        prop: :stream,
        message:
          "a ListView with :stream #{inspect(props[:stream])} can't be inside an " <>
            "AdaptiveLayout, because a layout switch would replace the list and the server " <>
            "keeps no stream items to fill it again; put the stream ListView outside the " <>
            "Adaptive"
      }

      [error | acc]
    else
      acc
    end
  end

  # The widget named in a `:missing_id` message for an item.
  defp item_owner("GridView"), do: "GridView"
  defp item_owner(_list), do: "static ListView"

  # `:blank_label` of a `ScrollView`, `ListView` or `GridView`, prepended
  # to `acc`.
  defp label_errors(%Widget{type: type, props: %{label: label}}, path, acc)
       when type in ["ScrollView", "ListView", "GridView"] do
    if String.trim(label) == "" do
      noun =
        case type do
          "ListView" -> "list"
          "GridView" -> "grid"
          "ScrollView" -> "scroll area"
        end

      error = %{
        path: path,
        field: :props,
        reason: :blank_label,
        prop: :label,
        message:
          "a #{type}'s :label is the accessible name of the #{noun}, so it cannot be empty " <>
            "or only whitespace; set :label to text that names the #{noun}"
      }

      [error | acc]
    else
      acc
    end
  end

  defp label_errors(_widget, _path, acc), do: acc

  # `:missing_id` of one node, prepended to `acc`. A `ListView` and an item
  # of a static `ListView` get one error with `field: :id`; any other
  # widget with events gets one with `field: :events`.
  defp id_errors(%Widget{id: nil, type: "ListView"}, path, _ctx, acc) do
    error = %{
      path: path,
      field: :id,
      reason: :missing_id,
      message:
        "a ListView must have an id: its items' selection events name it, and LiveView " <>
          "needs it to keep its items; set :id"
    }

    [error | acc]
  end

  defp id_errors(%Widget{id: nil, type: "GridView"}, path, _ctx, acc) do
    error = %{
      path: path,
      field: :id,
      reason: :missing_id,
      message: "a GridView must have an id, which keys it across updates; set :id"
    }

    [error | acc]
  end

  defp id_errors(%Widget{id: nil}, path, %{list_item?: true, parent: "GridView"}, acc) do
    error = %{
      path: path,
      field: :id,
      reason: :missing_id,
      message:
        "every item of a GridView must have an id, which keys the item across updates; " <>
          "set :id"
    }

    [error | acc]
  end

  defp id_errors(%Widget{id: nil}, path, %{list_item?: true}, acc) do
    error = %{
      path: path,
      field: :id,
      reason: :missing_id,
      message:
        "every item of a ListView must have an id, which keys the item across updates " <>
          "and is the value of on_select; set :id"
    }

    [error | acc]
  end

  # A `Form` always needs an `id`: its submit names it, and a blocked
  # attempt is recorded under it (docs/adr/R-028.md, D5).
  defp id_errors(%Widget{id: nil, type: "Form"}, path, _ctx, acc) do
    error = %{
      path: path,
      field: :id,
      reason: :missing_id,
      message:
        "a Form must have an id: its submit names it, and a blocked submit is " <>
          "remembered under it; set :id"
    }

    [error | acc]
  end

  # A `TabBar` and a `Drawer` carry a LiveView hook, which needs an id
  # (docs/adr/R-030.md, D5).
  defp id_errors(%Widget{id: nil, type: type}, path, _ctx, acc)
       when type in ["TabBar", "Drawer" | @overlay_types] do
    error = %{
      path: path,
      field: :id,
      reason: :missing_id,
      message: "a #{type} must have an id: its keyboard hook and its events name it; set :id"
    }

    [error | acc]
  end

  # A `Badge` names its label element `<id>-label`, which its child's
  # `aria-describedby` points to (docs/adr/R-032.md, D1).
  defp id_errors(%Widget{id: nil, type: "Badge"}, path, _ctx, acc) do
    error = %{
      path: path,
      field: :id,
      reason: :missing_id,
      message:
        "a Badge must have an id: its label element is named after it, so the marked " <>
          "widget can point to it; set :id"
    }

    [error | acc]
  end

  # An `AnimatedSwitcher` carries the `LvnSwitcher` hook, which needs an id
  # (docs/adr/R-033.md, D4).
  defp id_errors(%Widget{id: nil, type: "AnimatedSwitcher"}, path, _ctx, acc) do
    error = %{
      path: path,
      field: :id,
      reason: :missing_id,
      message:
        "an AnimatedSwitcher must have an id: its focus hook and its child's wrapper are " <>
          "named after it; set :id"
    }

    [error | acc]
  end

  defp id_errors(%Widget{id: nil, events: events}, path, _ctx, acc) when map_size(events) > 0 do
    error = %{
      path: path,
      field: :events,
      reason: :missing_id,
      message:
        "a widget with events must have an id, because events find their widget by " <>
          "id; set :id"
    }

    [error | acc]
  end

  defp id_errors(_widget, _path, _ctx, acc), do: acc

  # `:nested_interactive` and then `:events_in_stream_item` of one node,
  # prepended to `acc`.
  defp item_errors(%Widget{type: type, events: events}, path, ctx, acc) do
    acc =
      cond do
        not ctx.select_item? ->
          acc

        map_size(events) > 0 ->
          [nested_interactive_error(path, :events, "a widget with events") | acc]

        type in @button_types or type in @input_types or type == "Form" ->
          [nested_interactive_error(path, :type, noun(type)) | acc]

        # A ScrollView is a tab stop (`tabindex="0"`), and a focusable
        # element inside a button is invalid HTML and unreachable.
        type == "ScrollView" ->
          [nested_interactive_error(path, :type, "a ScrollView, which is a tab stop,") | acc]

        true ->
          acc
      end

    if ctx.stream_item? and map_size(events) > 0 do
      error = %{
        path: path,
        field: :events,
        reason: :events_in_stream_item,
        message:
          "a widget inside a stream item of a ListView cannot have events, because the " <>
            "server does not keep stream items and could not decode them; remove the " <>
            "events and act on the item with the ListView's on_select"
      }

      [error | acc]
    else
      acc
    end
  end

  defp nested_interactive_error(path, field, what) do
    %{
      path: path,
      field: field,
      reason: :nested_interactive,
      message:
        "#{what} is inside an item of a ListView that binds on_select, so it would be a " <>
          "control inside the item's button, which has no usable name; remove the control " <>
          "or the ListView's on_select"
    }
  end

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
    acc = stream_children_errors(type, props, children, path, acc)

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

  # `:invalid_grid_layout` of a `GridView` that sets both or neither of
  # `columns` and `max_item_extent` (docs/adr/R-023.md, D3), prepended to
  # `acc`.
  defp grid_errors(%Widget{type: "GridView", props: props}, path, acc) do
    got =
      case {props[:columns], props[:max_item_extent]} do
        {nil, nil} -> "got neither; set one"
        {nil, _extent} -> nil
        {_columns, nil} -> nil
        {_columns, _extent} -> "got both; remove one"
      end

    if got do
      error = %{
        path: path,
        field: :props,
        reason: :invalid_grid_layout,
        message:
          "a GridView sets exactly one of :columns (a fixed number of columns) and " <>
            ":max_item_extent (as many columns as fit, none wider than this), #{got}"
      }

      [error | acc]
    else
      acc
    end
  end

  defp grid_errors(_widget, _path, acc), do: acc

  # The rich text errors of one node (docs/adr/R-024.md, D5), prepended to
  # `acc`: for a `Span`, `:not_in_rich_text` and then one
  # `:children_not_allowed` when it has any widget child; for a `RichText`,
  # one `:invalid_rich_text_child` per child that is neither a `Span` nor
  # text.
  defp rich_text_errors(%Widget{type: "Span", children: children}, path, ctx, acc) do
    acc =
      if ctx.parent == "RichText" do
        acc
      else
        error = %{
          path: path,
          field: :type,
          reason: :not_in_rich_text,
          message:
            "a Span is one run of text inside a RichText, but it is #{where(ctx.parent)}; " <>
              "place it directly in a RichText"
        }

        [error | acc]
      end

    if Enum.any?(children, &is_struct(&1, Widget)) do
      error = %{
        path: path,
        field: :children,
        reason: :children_not_allowed,
        message: "a Span holds only text; move the widget out of the Span"
      }

      [error | acc]
    else
      acc
    end
  end

  defp rich_text_errors(%Widget{type: "RichText", children: children}, path, _ctx, acc) do
    children
    |> Enum.with_index()
    |> Enum.reduce(acc, fn
      {%Widget{type: "Span"}, _i}, acc ->
        acc

      {%Widget{type: type}, i}, acc ->
        error = %{
          path: path,
          field: :children,
          reason: :invalid_rich_text_child,
          message:
            "child #{i} of a RichText is a #{type}; a RichText holds only Span widgets " <>
              "and text"
        }

        [error | acc]

      {_text, _i}, acc ->
        acc
    end)
  end

  defp rich_text_errors(_widget, _path, _ctx, acc), do: acc

  # The errors of an `Image` or `Icon` (docs/adr/R-024.md, D5), prepended to
  # `acc`: `:invalid_image_source` (`Image` only), then `:missing_alt` or
  # `:conflicting_alt`. Messages never include the rejected source.
  defp media_errors(%Widget{type: type, props: props}, path, acc)
       when is_map_key(@media_name_props, type) do
    acc =
      case type == "Image" && image_source_problem(props) do
        problem when is_binary(problem) ->
          error = %{
            path: path,
            field: :props,
            reason: :invalid_image_source,
            message:
              "an Image shows either a relative :asset path from the app's static files " <>
                "or an http(s) :url, but #{problem}"
          }

          [error | acc]

        _valid ->
          acc
      end

    {prop, noun} = Map.fetch!(@media_name_props, type)
    blank? = blank?(props[prop])

    cond do
      props.decorative and not blank? ->
        error = %{
          path: path,
          field: :props,
          reason: :conflicting_alt,
          prop: prop,
          message:
            "a decorative #{String.replace_prefix(noun, "an ", "")} is hidden from screen " <>
              "readers, so its #{inspect(prop)} would never be read; remove #{inspect(prop)} " <>
              "or set decorative: false"
        }

        [error | acc]

      not props.decorative and blank? ->
        error = %{
          path: path,
          field: :props,
          reason: :missing_alt,
          prop: prop,
          message:
            "#{noun} needs #{inspect(prop)}, the text a screen reader reads instead of it; " <>
              "set #{inspect(prop)}, or set decorative: true when it adds no information"
        }

        [error | acc]

      true ->
        acc
    end
  end

  defp media_errors(_widget, _path, acc), do: acc

  defp blank?(nil), do: true
  defp blank?(text) when is_binary(text), do: String.trim(text) == ""

  # Why the `Image` source is invalid, or `nil` when it is valid. The rule
  # is shared with `Avatar` (docs/adr/R-032.md, Option 6A).
  defp image_source_problem(props), do: Display.image_source_problem(props)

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

  # An `<img>` is a void element and an icon's content is its glyph, so
  # children would be dropped silently (docs/adr/R-024.md, D5).
  defp child_count_errors(type, [_ | _], path, acc) when type in ["Image", "Icon"] do
    noun = if type == "Image", do: "an Image", else: "an Icon"

    error = %{
      path: path,
      field: :children,
      reason: :children_not_allowed,
      message:
        "#{noun} has no children; its text alternative is a prop, so move the children " <>
          "out of it"
    }

    [error | acc]
  end

  defp child_count_errors(_type, _children, _path, acc), do: acc

  defp stream_children_errors("ListView", %{stream: stream}, [_ | _], path, acc)
       when is_binary(stream) do
    error = %{
      path: path,
      field: :children,
      reason: :children_not_allowed,
      message:
        "a ListView with :stream #{inspect(stream)} gets its items from the stream, so it " <>
          "cannot have children; remove the children and build each item in list_item/3"
    }

    [error | acc]
  end

  defp stream_children_errors(_type, _props, _children, _path, acc), do: acc

  defp range_error(path, prop, min, value) do
    %{
      path: path,
      field: :props,
      reason: :out_of_range,
      prop: prop,
      message: "#{inspect(prop)} must be #{min} or more, got: #{inspect(value)}"
    }
  end

  # The errors of one button widget, prepended to `acc`: a blank label (no
  # accessible name, WCAG 4.1.2) and then children (WCAG 2.5.3).
  defp button_errors(%Widget{type: type, props: props, children: children}, path, acc)
       when type in @button_types do
    noun = button_noun(type)

    acc =
      if String.trim(props.label) == "" do
        error = %{
          path: path,
          field: :props,
          reason: :blank_label,
          prop: :label,
          message: blank_button_label_message(type, noun)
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
          message: button_children_message(type, noun)
        }

        [error | acc]
    end
  end

  defp button_errors(_widget, _path, acc), do: acc

  defp blank_button_label_message(type, noun) when type in @icon_button_types do
    "#{noun}'s :label is its accessible name, which screen readers read because the " <>
      "button shows only an icon, so it cannot be empty or only whitespace; set :label " <>
      "to text that says what the button does"
  end

  defp blank_button_label_message(_type, noun) do
    "#{noun}'s :label is its visible text and its accessible name, so it cannot be " <>
      "empty or only whitespace; set :label to text that says what the button does"
  end

  defp button_children_message(type, noun) when type in @icon_button_types do
    "#{noun} must have no children, its content comes from its :icon and :label props; " <>
      "remove the children"
  end

  defp button_children_message(_type, noun) do
    "#{noun} must have no children, its visible text comes from its :label prop; " <>
      "remove the children and set :label instead"
  end

  # The errors of one input widget, prepended to `acc`: a blank label (no
  # accessible name, WCAG 3.3.2, 4.1.2) and then children
  # (docs/adr/R-026.md, D3).
  defp input_errors(%Widget{type: type, props: props, children: children}, path, acc)
       when type in @input_types do
    acc =
      if String.trim(props.label) == "" do
        what = input_what(type)

        error = %{
          path: path,
          field: :props,
          reason: :blank_label,
          prop: :label,
          message:
            "a #{type}'s :label is its visible label and its accessible name, so it cannot " <>
              "be empty or only whitespace; set :label to text that names the #{what}"
        }

        [error | acc]
      else
        acc
      end

    case children do
      [] ->
        acc

      [_ | _] when type in @parent_input_types ->
        acc

      [_ | _] ->
        error = %{
          path: path,
          field: :children,
          reason: :children_not_allowed,
          message:
            "a #{type} must have no children, its label comes from its :label prop; " <>
              "remove the children"
        }

        [error | acc]
    end
  end

  defp input_errors(_widget, _path, acc), do: acc

  defp input_what("TextField"), do: "field"
  defp input_what("Checkbox"), do: "checkbox"
  defp input_what("Switch"), do: "switch"
  defp input_what("Radio"), do: "option"
  defp input_what("Slider"), do: "slider"
  defp input_what("Dropdown"), do: "list"
  defp input_what("DatePicker"), do: "date field"

  # The noun of a button or input widget type in error messages, with its
  # article.
  defp noun("Checkbox"), do: "a Checkbox"
  defp noun("Switch"), do: "a Switch"
  defp noun("Radio"), do: "a Radio"
  defp noun("TextField"), do: "a TextField"
  defp noun("Slider"), do: "a Slider"
  defp noun("Dropdown"), do: "a Dropdown"
  defp noun("DatePicker"), do: "a DatePicker"
  defp noun("Form"), do: "a Form"
  defp noun("Tab"), do: "a Tab"
  defp noun("NavigationItem"), do: "a NavigationItem"
  defp noun("DialogAction"), do: "a DialogAction"
  defp noun("Snackbar"), do: "a Snackbar"
  defp noun("ListTile"), do: "a ListTile"
  defp noun("Chip"), do: "a Chip"
  defp noun("GestureDetector"), do: "a GestureDetector"
  defp noun(type), do: button_noun(type)

  # The errors of a `Form`, and of a `TextField` that binds `on_submit`
  # inside one (docs/adr/R-028.md, D5), prepended to `acc`, in this order:
  # `:blank_label` for `label` and then `submit_label`,
  # `:form_without_on_submit`, `:nested_form`, `:invalid_changeset`.
  defp form_errors(%Widget{type: "Form", props: props, events: events}, path, ctx, acc) do
    names = [
      label: "the accessible name of the form",
      submit_label: "the visible text and accessible name of its submit button"
    ]

    blank =
      for {prop, what} <- names, String.trim(props[prop]) == "" do
        %{
          path: path,
          field: :props,
          reason: :blank_label,
          prop: prop,
          message:
            "a Form's #{inspect(prop)} is #{what}, so it cannot be empty or only " <>
              "whitespace; set #{inspect(prop)} to text"
        }
      end

    unbound =
      if Map.has_key?(events, :on_submit) do
        []
      else
        [
          %{
            path: path,
            field: :events,
            reason: :form_without_on_submit,
            message:
              "a Form must bind :on_submit, which its submit button, Enter in a field" <>
                "#{if is_binary(props[:action]), do: " and its :action hotkey", else: ""} " <>
                "trigger; add events: [on_submit: \"handler\"]"
          }
        ]
      end

    nested =
      if ctx.form? do
        [
          %{
            path: path,
            field: :type,
            reason: :nested_form,
            message:
              "a Form can't be inside another Form, because HTML does not allow nested " <>
                "forms and Enter would submit only one of them; move it out of the outer Form"
          }
        ]
      else
        []
      end

    changeset =
      case FormErrors.status(props.changeset) do
        {:ok, _status} ->
          []

        :error ->
          [
            %{
              path: path,
              field: :props,
              reason: :invalid_changeset,
              prop: :changeset,
              message:
                "a Form's :changeset must be a map or struct whose :valid? is a boolean or " <>
                  "absent, and whose :errors is a list of {field, {message, opts}} or " <>
                  "{field, message}, as in an Ecto.Changeset"
            }
          ]
      end

    Enum.reverse(blank ++ unbound ++ nested ++ changeset, acc)
  end

  defp form_errors(%Widget{type: "TextField", events: %{on_submit: _}}, path, %{form?: true}, acc) do
    error = %{
      path: path,
      field: :events,
      reason: :field_submit_in_form,
      message:
        "a TextField inside a Form can't bind :on_submit, because Enter in the field " <>
          "submits the Form; remove :on_submit and handle the Form's on_submit"
    }

    [error | acc]
  end

  defp form_errors(_widget, _path, _ctx, acc), do: acc

  # The errors of the choice inputs and of a `DropdownItem`
  # (docs/adr/R-027.md, D4), prepended to `acc`. Per node: the prop errors
  # in declaration order, then the errors of the children in child order.
  defp choice_errors(%Widget{type: "DropdownItem", props: props}, path, ctx, acc) do
    blank =
      if String.trim(props.label) == "" do
        [
          %{
            path: path,
            field: :props,
            reason: :blank_label,
            prop: :label,
            message:
              "a DropdownItem's :label is its visible text and its accessible name, so it " <>
                "cannot be empty or only whitespace; set :label to text that names the option"
          }
        ]
      else
        []
      end

    outside =
      if ctx.parent == "Dropdown" do
        []
      else
        [
          %{
            path: path,
            field: :type,
            reason: :not_in_dropdown,
            message:
              "a DropdownItem is one option of a Dropdown and renders only inside one; " <>
                "move it into a Dropdown"
          }
        ]
      end

    Enum.reverse(blank ++ outside, acc)
  end

  defp choice_errors(%Widget{type: "Slider", props: props}, path, _ctx, acc) do
    %{value: value, min: min, max: max, step: step} = props
    range_ok? = min < max

    out =
      if range_ok? and (value < min or value > max) do
        [
          %{
            path: path,
            field: :props,
            reason: :out_of_range,
            prop: :value,
            message:
              "a Slider's :value must be within :min..:max (#{min}..#{max}), " <>
                "got: #{inspect(value)}"
          }
        ]
      else
        []
      end

    bad_range =
      if range_ok? do
        []
      else
        [
          invalid_range_error(
            path,
            :max,
            "a Slider's :max must be greater than its :min, got min #{inspect(min)} and " <>
              "max #{inspect(max)}"
          )
        ]
      end

    bad_step =
      if step > 0 do
        []
      else
        [
          invalid_range_error(
            path,
            :step,
            "a Slider's :step must be greater than 0, got: #{inspect(step)}"
          )
        ]
      end

    Enum.reverse(out ++ bad_range ++ bad_step, acc)
  end

  defp choice_errors(%Widget{type: "DatePicker", props: props}, path, _ctx, acc) do
    {value, value_errors} = parse_date(props.value, :value, path, true)
    {min, min_errors} = parse_date(props[:min], :min, path, false)
    {max, max_errors} = parse_date(props[:max], :max, path, false)

    bad_range =
      if min != nil and max != nil and Date.compare(min, max) == :gt do
        [
          invalid_range_error(
            path,
            :max,
            "a DatePicker's :max must not be before its :min, got min #{props.min} and " <>
              "max #{props.max}"
          )
        ]
      else
        []
      end

    out =
      cond do
        is_nil(value) or bad_range != [] ->
          []

        (min != nil and Date.compare(value, min) == :lt) or
            (max != nil and Date.compare(value, max) == :gt) ->
          [
            %{
              path: path,
              field: :props,
              reason: :out_of_range,
              prop: :value,
              message:
                "a DatePicker's :value must be within :min..:max " <>
                  "(#{props[:min] || "any"}..#{props[:max] || "any"}), got: #{props.value}"
            }
          ]

        true ->
          []
      end

    Enum.reverse(value_errors ++ min_errors ++ max_errors ++ bad_range ++ out, acc)
  end

  defp choice_errors(%Widget{type: "Dropdown"} = widget, path, _ctx, acc) do
    %Widget{props: props, children: children} = widget

    items =
      for {%Widget{type: "DropdownItem"} = item, i} <- Enum.with_index(children),
          do: {item, path ++ [i]}

    unknown =
      if is_binary(props[:value]) and
           not Enum.any?(items, fn {item, _} -> item.props.value == props.value end) do
        [
          %{
            path: path,
            field: :props,
            reason: :unknown_value,
            prop: :value,
            message:
              "a Dropdown's :value must be the :value of one of its DropdownItem children, " <>
                "got: #{inspect(props.value)}; add the item or change :value"
          }
        ]
      else
        []
      end

    empty =
      if items == [] do
        [
          %{
            path: path,
            field: :children,
            reason: :empty_dropdown,
            message:
              "a Dropdown needs at least one DropdownItem child to choose from; " <>
                "add DropdownItem children"
          }
        ]
      else
        []
      end

    {child_errors, _seen} =
      children
      |> Enum.with_index()
      |> Enum.reduce({[], %{}}, fn
        {%Widget{type: "DropdownItem", props: %{value: value}}, i}, {errors, seen} ->
          case seen do
            %{^value => first_path} ->
              error = %{
                path: path ++ [i],
                field: :props,
                reason: :duplicate_item_value,
                prop: :value,
                first_path: first_path,
                message:
                  "two DropdownItems of one Dropdown have the :value #{inspect(value)}, so " <>
                    "the server could not tell them apart; give each item its own :value"
              }

              {[error | errors], seen}

            _new ->
              {errors, Map.put(seen, value, path ++ [i])}
          end

        {child, i}, {errors, seen} ->
          what = if is_binary(child), do: "text", else: "a #{child.type}"

          error = %{
            path: path ++ [i],
            field: :children,
            reason: :invalid_dropdown_child,
            message:
              "a Dropdown holds only DropdownItem children, got #{what}; " <>
                "wrap each option in a DropdownItem"
          }

          {[error | errors], seen}
      end)

    child_errors ++ Enum.reverse(unknown ++ empty, acc)
  end

  defp choice_errors(_widget, _path, _ctx, acc), do: acc

  defp invalid_range_error(path, prop, message) do
    %{path: path, field: :props, reason: :invalid_range, prop: prop, message: message}
  end

  # A `DatePicker` date prop as a `Date`, or `nil` when it is absent, `""`
  # (for `:value`) or not an ISO 8601 date, with its `:invalid_date` error.
  defp parse_date(nil, _prop, _path, _blank_ok?), do: {nil, []}
  defp parse_date("", _prop, _path, true), do: {nil, []}

  defp parse_date(string, prop, path, _blank_ok?) do
    case Date.from_iso8601(string) do
      {:ok, date} ->
        {date, []}

      {:error, _reason} ->
        error = %{
          path: path,
          field: :props,
          reason: :invalid_date,
          prop: prop,
          message:
            "a DatePicker's #{inspect(prop)} must be an ISO 8601 date such as " <>
              "\"2026-12-30\"#{if prop == :value, do: " or \"\"", else: ""}, got: " <>
              inspect(string)
        }

        {nil, [error]}
    end
  end

  # The noun of a button widget type in error messages, with its article.
  defp button_noun("Button"), do: "a Button"
  defp button_noun("ElevatedButton"), do: "an ElevatedButton"
  defp button_noun("TextButton"), do: "a TextButton"
  defp button_noun("OutlinedButton"), do: "an OutlinedButton"
  defp button_noun("IconButton"), do: "an IconButton"
  defp button_noun("FloatingActionButton"), do: "a FloatingActionButton"

  # The errors of a widget that sets `action` (a button, `Checkbox`,
  # `Switch` or `Radio`), prepended to `acc`, in this order:
  # `:unknown_action`, `:action_without_on_press` (buttons) or
  # `:action_without_on_change` (toggles), `:duplicate_action`. Each check is
  # independent. `seen` is shared by all action types, so two different
  # kinds naming one action are a duplicate.
  defp action_errors(
         %Widget{type: type, props: %{action: action}} = widget,
         path,
         {acc, seen},
         keymap
       )
       when type in @action_types and is_binary(action) do
    noun = noun(type)

    acc =
      case __resolve_action__(keymap, action) do
        {:ok, _id} -> acc
        :error -> [unknown_action_error(path, action, keymap, noun) | acc]
      end

    acc =
      cond do
        (type in @button_types or type in @pressable_types) and
            not Map.has_key?(widget.events, :on_press) ->
          error = %{
            path: path,
            field: :props,
            reason: :action_without_on_press,
            prop: :action,
            message:
              "#{noun} with :action #{inspect(action)} must bind :on_press, because its " <>
                "hotkey triggers on_press; add events: [on_press: \"handler\"] or remove :action"
          }

          [error | acc]

        type == "GestureDetector" and not Map.has_key?(widget.events, :on_tap) ->
          [action_without_event_error(path, :action, action, :on_tap, "taps the surface") | acc]

        type in @toggle_types and not Map.has_key?(widget.events, :on_change) ->
          error = %{
            path: path,
            field: :props,
            reason: :action_without_on_change,
            prop: :action,
            message:
              "#{noun} with :action #{inspect(action)} must bind :on_change, because its " <>
                "hotkey triggers on_change; add events: [on_change: \"handler\"] or remove " <>
                ":action"
          }

          [error | acc]

        true ->
          acc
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
            "the #{type} at #{inspect(path)} names :action #{inspect(action)}, which the widget " <>
              "at #{inspect(first_path)} already names; a hotkey must trigger exactly one " <>
              "control, so remove :action from one of them"
        }

        {[error | acc], seen}

      :error ->
        {acc, Map.put(seen, action, path)}
    end
  end

  defp action_errors(_widget, _path, state, _keymap), do: state

  # The errors of every part action of a widget (a `Chip`'s `delete_action`,
  # docs/adr/R-032.md, D5, and a `GestureDetector`'s `<g>_action`,
  # docs/adr/R-034.md, D4), part by part in `Display.part_specs/1` order,
  # prepended to `acc`, in this order per part: `:unknown_action`,
  # `:action_without_on_delete` (Chip) or `:action_without_event`,
  # `:duplicate_action`. It shares `seen` with every other action, so a
  # widget whose `action` equals one of its part actions is a duplicate too.
  defp part_action_errors(%Widget{type: type} = widget, path, state, keymap)
       when is_map_key(@part_types, type) do
    @part_types
    |> Map.fetch!(type)
    |> Enum.reduce(state, fn
      {event, prop, _disabled}, state when is_atom(prop) and not is_nil(prop) ->
        part_action_error(widget, path, state, keymap, event, prop)

      _no_action, state ->
        state
    end)
  end

  defp part_action_errors(_widget, _path, state, _keymap), do: state

  defp part_action_error(%Widget{type: type} = widget, path, {acc, seen}, keymap, event, prop) do
    case Map.get(widget.props, prop) do
      action when is_binary(action) ->
        noun = noun(type)

        acc =
          case __resolve_action__(keymap, action) do
            {:ok, _id} -> acc
            :error -> [%{unknown_action_error(path, action, keymap, noun) | prop: prop} | acc]
          end

        acc =
          cond do
            Map.has_key?(widget.events, event) ->
              acc

            type == "Chip" ->
              error = %{
                path: path,
                field: :props,
                reason: :action_without_on_delete,
                prop: prop,
                message:
                  "a Chip with :delete_action #{inspect(action)} must bind :on_delete, because " <>
                    "its hotkey presses the remove button; add events: [on_delete: " <>
                    "\"handler\"] or remove :delete_action"
              }

              [error | acc]

            true ->
              [action_without_event_error(path, prop, action, event, "presses its button") | acc]
          end

        case Map.fetch(seen, action) do
          {:ok, first_path} ->
            error = %{
              path: path,
              field: :props,
              reason: :duplicate_action,
              prop: prop,
              first_path: first_path,
              message:
                "the #{type} at #{inspect(path)} names #{inspect(prop)} #{inspect(action)}, " <>
                  "which the widget at #{inspect(first_path)} already names; a hotkey must " <>
                  "trigger exactly one control, so use another action"
            }

            {[error | acc], seen}

          :error ->
            {acc, Map.put(seen, action, path)}
        end

      _none ->
        {acc, seen}
    end
  end

  # `:action_without_event` of a `GestureDetector` (docs/adr/R-034.md, D4):
  # `prop` names `action`, but `event`, which its hotkey sends, is unbound.
  defp action_without_event_error(path, prop, action, event, what) do
    %{
      path: path,
      field: :props,
      reason: :action_without_event,
      prop: prop,
      message:
        "a GestureDetector with #{inspect(prop)} #{inspect(action)} must bind #{inspect(event)}, " <>
          "because its hotkey #{what}; add events: [#{event}: \"handler\"] or remove " <>
          inspect(prop)
    }
  end

  # `:duplicate_checked_radio` of one node, prepended to `acc`
  # (docs/adr/R-026.md, D3). `seen` records the first checked radio of each
  # group under `{:checked_radio, group}`; action keys are strings, so the
  # two never clash. Each `Adaptive` layout starts from the same `seen`, so
  # one checked radio per group per layout is allowed.
  defp radio_errors(
         %Widget{type: "Radio", props: %{checked: true, group: group}},
         path,
         {acc, seen}
       ) do
    key = {:checked_radio, group}

    case Map.fetch(seen, key) do
      {:ok, first_path} ->
        error = %{
          path: path,
          field: :props,
          reason: :duplicate_checked_radio,
          prop: :checked,
          first_path: first_path,
          message:
            "the Radio at #{inspect(path)} is checked, but the Radio at " <>
              "#{inspect(first_path)} in group #{inspect(group)} is already checked; a radio " <>
              "group has at most one checked radio, so set checked: false on one of them"
        }

        {[error | acc], seen}

      :error ->
        {acc, Map.put(seen, key, path)}
    end
  end

  defp radio_errors(_widget, _path, state), do: state

  defp unknown_action_error(path, action, keymap, noun) do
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
      message: "#{noun} names :action #{inspect(action)}, but #{detail}"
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

  # A tree without a stream-mode `ListView` takes the plain path; otherwise
  # the iodata holds `{:stream_list, list, attrs}` markers (see
  # `segments/1`), each written as an empty `<ul>`.
  defp to_html(tree, keymap, environment, theme) do
    iodata =
      tree
      |> mark_adaptive(environment)
      |> mark_forms()
      |> mark_themes(theme)
      |> mark_navigation()
      |> render_node(keymap)

    if stream_list?(tree) do
      iodata |> segments() |> Enum.map(&segment_html/1) |> IO.iodata_to_binary()
    else
      IO.iodata_to_binary(iodata)
    end
  end

  # Gives every `Theme` widget of a checked tree the theme in effect after
  # it, whose `brightness` is the effective one (Option 5A of
  # docs/adr/R-029.md), under an internal prop key, so its `render_node/2`
  # clause can write the token values and `data-lvn-brightness`. The tree
  # passed the theme checks, so `Theme.apply_widget/3` succeeds.
  defp mark_themes(%Widget{type: "Theme", props: props, children: children} = widget, theme) do
    {:ok, applied} = Theme.apply_widget(theme, props.overrides, props.brightness)
    props = Map.put(props, :__lvn_theme__, applied)
    %{widget | props: props, children: Enum.map(children, &mark_themes(&1, applied))}
  end

  defp mark_themes(%Widget{children: children} = widget, theme) do
    %{widget | children: Enum.map(children, &mark_themes(&1, theme))}
  end

  defp mark_themes(text, _theme), do: text

  # Gives the widgets the bars name by id their extra attributes
  # (docs/adr/R-030.md, D5), under internal prop keys: the panel of a
  # `TabBar` gets `__lvn_panel__`, the opener of a `Drawer` (a button)
  # `__lvn_opener__`. Only the first widget with an id is marked.
  #
  # The openers of a `Dialog` or a `BottomSheet` (docs/adr/R-031.md, D5) get
  # `__lvn_opener__` too, with `popup: "dialog"`. When one id opens both a
  # `Drawer` and an overlay, the `Drawer` wins.
  defp mark_navigation(tree) do
    refs = Navigation.references(tree)

    overlay_openers =
      Map.new(Overlay.references(tree).openers, fn {id, info} ->
        {id, %{drawer_id: info.overlay_id, open: info.open, popup: "dialog"}}
      end)

    refs = %{refs | openers: Map.merge(overlay_openers, refs.openers)}

    if map_size(refs.panels) == 0 and map_size(refs.openers) == 0 do
      tree
    else
      {tree, _done} = do_mark_navigation(tree, refs, MapSet.new())
      tree
    end
  end

  defp do_mark_navigation(%Widget{id: id, type: type, props: props} = widget, refs, done) do
    button? = type in @button_types

    {props, done} =
      if is_binary(id) and not MapSet.member?(done, id) do
        props =
          case refs.panels do
            %{^id => panel} -> Map.put(props, :__lvn_panel__, panel)
            _ -> props
          end

        props =
          case refs.openers do
            %{^id => opener} when button? ->
              Map.put(props, :__lvn_opener__, opener)

            _ ->
              props
          end

        {props, MapSet.put(done, id)}
      else
        {props, done}
      end

    {children, done} =
      Enum.map_reduce(widget.children, done, &do_mark_navigation(&1, refs, &2))

    {%{widget | props: props, children: children}, done}
  end

  defp do_mark_navigation(text, _refs, done), do: {text, done}

  # The attributes of a `TabBar` panel, in the documented order, or none.
  # It is named by the selected tab, or by the bar's label when no tab is
  # selected or the selected tab has no id.
  defp panel_attrs(%Widget{props: %{__lvn_panel__: panel}}) do
    {labelledby, label} =
      if is_binary(panel.tab_id), do: {panel.tab_id, nil}, else: {nil, panel.label}

    [role: "tabpanel", "aria-labelledby": labelledby, "aria-label": label, tabindex: "0"]
  end

  defp panel_attrs(_widget), do: []

  # Gives every `Adaptive` of a resolved tree the environment's width class
  # and input, under internal prop keys that no widget definition declares,
  # so its `render_node/2` clause can write `data-lvn-width` and
  # `data-lvn-input`. Only the renderer's private copy is marked; the
  # state keeps the tree as given.
  defp mark_adaptive(%Widget{type: "Adaptive", children: children} = widget, environment) do
    props = %{__lvn_width__: environment.width_class, __lvn_input__: environment.input}
    %{widget | props: props, children: Enum.map(children, &mark_adaptive(&1, environment))}
  end

  defp mark_adaptive(%Widget{children: children} = widget, environment) do
    %{widget | children: Enum.map(children, &mark_adaptive(&1, environment))}
  end

  defp mark_adaptive(text, _environment), do: text

  # Marks the renderer's private copy for forms (docs/adr/R-028.md, D3),
  # under internal prop keys that no widget definition declares: every
  # input inside a `Form` gets `__lvn_in_form__: true`, and every input
  # with a non-blank `error` gets `__lvn_error_id__` (the
  # `aria-describedby` target) and `__lvn_error_here__` (whether the
  # message follows this control). The radios of one `group` with an
  # error in one scope (one `Form`, or the tree outside forms) all point
  # to the message after the last of them.
  defp mark_forms(tree) do
    last_radios = collect_error_radios(tree, :root, %{})
    do_mark_forms(tree, :root, false, last_radios)
  end

  defp collect_error_radios(%Widget{type: "Form", id: id, children: children}, _scope, acc) do
    Enum.reduce(children, acc, &collect_error_radios(&1, {:form, id}, &2))
  end

  defp collect_error_radios(%Widget{type: "Radio", id: id, props: props}, scope, acc)
       when is_binary(id) do
    if present_error(props[:error]), do: Map.put(acc, {scope, props.group}, id), else: acc
  end

  defp collect_error_radios(%Widget{children: children}, scope, acc) do
    Enum.reduce(children, acc, &collect_error_radios(&1, scope, &2))
  end

  defp collect_error_radios(_text, _scope, acc), do: acc

  defp do_mark_forms(%Widget{type: "Form", id: id} = form, _scope, _in_form?, last_radios) do
    children = Enum.map(form.children, &do_mark_forms(&1, {:form, id}, true, last_radios))
    %{form | children: children}
  end

  defp do_mark_forms(%Widget{type: type} = input, scope, in_form?, last_radios)
       when type in @input_types do
    props = if in_form?, do: Map.put(input.props, :__lvn_in_form__, true), else: input.props

    props =
      cond do
        is_nil(present_error(props[:error])) or is_nil(input.id) ->
          props

        type == "Radio" ->
          last = Map.get(last_radios, {scope, props.group}, input.id)

          props
          |> Map.put(:__lvn_error_id__, last <> "-error")
          |> Map.put(:__lvn_error_here__, last == input.id)

        true ->
          props
          |> Map.put(:__lvn_error_id__, input.id <> "-error")
          |> Map.put(:__lvn_error_here__, true)
      end

    %{input | props: props}
  end

  defp do_mark_forms(%Widget{children: children} = widget, scope, in_form?, last_radios) do
    %{widget | children: Enum.map(children, &do_mark_forms(&1, scope, in_form?, last_radios))}
  end

  defp do_mark_forms(text, _scope, _in_form?, _last_radios), do: text

  defp present_error(error) when is_binary(error) do
    if String.trim(error) == "", do: nil, else: error
  end

  defp present_error(_error), do: nil

  # `{error_id, message_iodata}` of an input: the `aria-describedby`
  # target and the `<p class="lvn-form__error">` that follows the control
  # (`[]` when another radio of its group carries it), or `{nil, []}` when
  # the input has no error. An input rendered without `mark_forms/1` (a
  # stream item) carries its own message.
  defp error_parts(%Widget{id: id, props: props}) do
    case present_error(props[:error]) do
      nil ->
        {nil, []}

      message ->
        error_id = Map.get(props, :__lvn_error_id__, id && id <> "-error")

        if Map.get(props, :__lvn_error_here__, true) do
          {error_id,
           [
             "<p",
             attrs(class: "lvn-form__error", id: error_id),
             ">",
             escape(message),
             "</p>"
           ]}
        else
          {error_id, []}
        end
    end
  end

  # The `aria-invalid` and `aria-describedby` attributes of an input, in
  # the documented order, or none without an error.
  # The child of a `Tooltip` is also described by the tooltip's bubble,
  # after the error message (docs/adr/R-031.md, D5).
  defp error_attrs(%Widget{props: props}, error_id) do
    tooltip = Map.get(props, :__lvn_described_by__)

    if present_error(props[:error]) do
      described_by =
        case Enum.reject([error_id, tooltip], &is_nil/1) do
          [] -> nil
          ids -> Enum.join(ids, " ")
        end

      ["aria-invalid": "true", "aria-describedby": described_by]
    else
      ["aria-describedby": tooltip]
    end
  end

  defp in_form?(%Widget{props: props}), do: Map.get(props, :__lvn_in_form__) == true

  defp stream_list?(%Widget{type: "ListView", props: %{stream: stream}}) when is_binary(stream),
    do: true

  defp stream_list?(%Widget{children: children}) when is_list(children),
    do: Enum.any?(children, &stream_list?/1)

  defp stream_list?(_text), do: false

  # Splits rendered iodata at each stream-list marker into binaries and
  # `{:stream, info}` segments. Handles improper iolists, as
  # `Phoenix.HTML.Engine.html_escape/1` may return them.
  defp segments(iodata) do
    {segments, buffer} = collect(iodata, {[], []})
    Enum.reverse([buffer_html(buffer) | segments])
  end

  defp collect([head | tail], acc), do: collect(tail, collect(head, acc))
  defp collect([], acc), do: acc

  defp collect({:stream_list, %Widget{} = list, attrs}, {segments, buffer}) do
    info = %{id: list.id, stream: list.props.stream, attrs: attrs, list: list}
    {[{:stream, info}, buffer_html(buffer) | segments], []}
  end

  defp collect(binary_or_byte, {segments, buffer}), do: {segments, [binary_or_byte | buffer]}

  defp buffer_html(buffer), do: buffer |> Enum.reverse() |> IO.iodata_to_binary()

  defp segment_html({:stream, %{attrs: attrs}}), do: ["<ul", attrs(attrs), "></ul>"]
  defp segment_html(binary) when is_binary(binary), do: binary

  defp render_node(text, _keymap) when is_binary(text), do: escape(text)

  defp render_node(%Widget{type: "Column"} = widget, keymap) do
    container("div", widget, "lvn-column", style("--lvn-spacing", widget.props[:spacing]), keymap)
  end

  defp render_node(%Widget{type: "Row"} = widget, keymap) do
    container("div", widget, "lvn-row", style("--lvn-spacing", widget.props[:spacing]), keymap)
  end

  # docs/adr/R-029.md, D3: only the tokens the widget's `overrides` set, with
  # the values of the merged theme, and the effective brightness.
  defp render_node(
         %Widget{type: "Theme", id: id, props: props, children: children} = widget,
         keymap
       ) do
    theme =
      case props do
        %{__lvn_theme__: %Theme{} = theme} ->
          theme

        _unmarked ->
          {:ok, theme} = Theme.apply_widget(Theme.default(), props.overrides, props.brightness)
          theme
      end

    style = theme_style(theme, &Theme.__overridden__?(props.overrides, &1))

    [
      "<div",
      attrs(
        [id: id, class: "lvn-theme"] ++
          panel_attrs(widget) ++
          [style: style, "data-lvn-brightness": brightness_value(theme.brightness)]
      ),
      ">",
      Enum.map(children, &render_node(&1, keymap)),
      "</div>"
    ]
  end

  defp render_node(%Widget{type: "Text", props: props} = widget, keymap) do
    container(
      "span",
      widget,
      text_class("lvn-text", props),
      style("font-size", props[:font_size]),
      keymap
    )
  end

  # Text and media (docs/adr/R-024.md, D6).
  defp render_node(%Widget{type: "RichText", props: props} = widget, keymap) do
    container("p", widget, text_class("lvn-rich-text", props), nil, keymap)
  end

  defp render_node(%Widget{type: "Span", props: props} = widget, keymap) do
    container("span", widget, text_class("lvn-span", props), nil, keymap)
  end

  defp render_node(%Widget{type: "Image", props: props} = widget, _keymap) do
    src = if props[:asset], do: "/" <> props.asset, else: props.url

    attrs = [
      id: widget.id,
      class: "lvn-image lvn-image--#{css_name(props.fit)}",
      src: src,
      alt: if(props.decorative, do: "", else: props.alt),
      style: join_style(size_pairs(props, [:width, :height])),
      # Only as the child of a `Badge` (docs/adr/R-032.md, D5).
      "aria-describedby": if(props.decorative, do: nil, else: props[:__lvn_described_by__])
    ]

    ["<img", attrs(attrs), ">"]
  end

  defp render_node(%Widget{type: "Icon", props: props} = widget, _keymap) do
    {role, label, hidden} =
      if props.decorative, do: {nil, nil, "true"}, else: {"img", props.label, nil}

    attrs = [
      id: widget.id,
      class: "lvn-icon",
      viewBox: "0 0 24 24",
      focusable: "false",
      role: role,
      "aria-label": label,
      "aria-hidden": hidden,
      style: "--lvn-icon-size:#{__rem__(props.size)}rem",
      # Only as the child of a `Badge` (docs/adr/R-032.md, D5).
      "aria-describedby": if(props.decorative, do: nil, else: props[:__lvn_described_by__])
    ]

    # Trusted markup read from priv/icons at compile time, not escaped.
    ["<svg", attrs(attrs), ">", Icons.svg(props.name), "</svg>"]
  end

  defp render_node(%Widget{type: "Button", props: props} = widget, keymap) do
    button(widget, keymap, "lvn-button lvn-button--#{props.variant}", nil, escape(props.label))
  end

  defp render_node(%Widget{type: "ElevatedButton", props: props} = widget, keymap) do
    button(widget, keymap, "lvn-button lvn-button--elevated", nil, escape(props.label))
  end

  defp render_node(%Widget{type: "TextButton", props: props} = widget, keymap) do
    button(widget, keymap, "lvn-button lvn-button--text", nil, escape(props.label))
  end

  defp render_node(%Widget{type: "OutlinedButton", props: props} = widget, keymap) do
    button(widget, keymap, "lvn-button lvn-button--outlined", nil, escape(props.label))
  end

  defp render_node(%Widget{type: "IconButton", props: props} = widget, keymap) do
    button(widget, keymap, "lvn-button lvn-button--icon", props.label, glyph(props.icon))
  end

  defp render_node(%Widget{type: "FloatingActionButton", props: props} = widget, keymap) do
    if props.extended do
      button(
        widget,
        keymap,
        "lvn-button lvn-button--fab lvn-button--fab-extended",
        nil,
        [glyph(props.icon), escape(props.label)]
      )
    else
      button(widget, keymap, "lvn-button lvn-button--fab", props.label, glyph(props.icon))
    end
  end

  # A `TextField` (docs/adr/R-026.md, D2): a native `<input>` inside a
  # `<label>` whose first child is the label text. A field that binds an
  # event sits in a `<form>`, so Enter submits it; `phx-change` is on the
  # input and `phx-submit` on the form. A form without a bound `on_submit`
  # gets `phx-submit="[]"`, an empty JS command, so Enter never reloads
  # the page. A disabled field gets no `phx-*` at all.
  defp render_node(%Widget{type: "TextField", props: props, events: events} = widget, _keymap) do
    in_form? = in_form?(widget)
    form? = map_size(events) > 0 and not in_form?
    wire = value_wire(widget)
    {error_id, message} = error_parts(widget)

    input_attrs =
      [
        id: widget.id,
        class: "lvn-text-field__input",
        type: if(props.obscure, do: "password", else: "text"),
        name: choice_name(widget),
        value: props.value,
        placeholder: props[:placeholder],
        disabled: props.disabled
      ] ++ error_attrs(widget, error_id) ++ input_event_attr(widget, :on_change, wire)

    field = [
      ~s(<label class="lvn-text-field"><span class="lvn-text-field__label">),
      escape(props.label),
      "</span><input",
      attrs(input_attrs),
      "></label>",
      message
    ]

    if form? do
      submit =
        case input_event_attr(widget, :on_submit, wire) do
          [] when props.disabled -> []
          [] -> ["phx-submit": "[]"]
          submit -> submit
        end

      ["<form", attrs([{:class, "lvn-text-field__form"} | submit]), ">", field, "</form>"]
    else
      field
    end
  end

  defp render_node(%Widget{type: "Checkbox", props: props} = widget, keymap) do
    toggle(widget, keymap, "lvn-checkbox", [type: "checkbox"], to_string(not props.checked))
  end

  defp render_node(%Widget{type: "Switch", props: props} = widget, keymap) do
    toggle(
      widget,
      keymap,
      "lvn-switch",
      [type: "checkbox", role: "switch"],
      to_string(not props.checked)
    )
  end

  defp render_node(%Widget{type: "Radio", props: props} = widget, keymap) do
    toggle(
      widget,
      keymap,
      "lvn-radio",
      [type: "radio", name: props.group, value: props.value],
      props.value
    )
  end

  # A `Slider` (docs/adr/R-027.md, D3): a native `<input type="range">`
  # inside a `<label>`, then the visible value, which is `aria-hidden` so it
  # is read once, through `aria-valuetext` or the native value. `min`,
  # `max` and `step` come before `value`, so a patch sets the bounds first.
  defp render_node(%Widget{type: "Slider", props: props} = widget, _keymap) do
    shown = props[:value_text] || to_string(props.value)
    {error_id, message} = error_parts(widget)

    input_attrs =
      [
        id: widget.id,
        class: "lvn-slider__input",
        type: "range",
        name: choice_name(widget),
        min: to_string(props.min),
        max: to_string(props.max),
        step: to_string(props.step),
        value: to_string(props.value),
        disabled: props.disabled
      ] ++
        error_attrs(widget, error_id) ++
        ["aria-valuetext": props[:value_text]] ++
        input_event_attr(widget, :on_change, value_wire(widget))

    choice_form(widget, "lvn-slider", [
      ~s(<label class="lvn-slider"><span class="lvn-slider__label">),
      escape(props.label),
      "</span><input",
      attrs(input_attrs),
      ~s(><span class="lvn-slider__value" aria-hidden="true">),
      escape(shown),
      "</span></label>",
      message
    ])
  end

  # A `Dropdown` (docs/adr/R-027.md, D3): a native `<select>` inside a
  # `<label>`, with one `<option>` per `DropdownItem` child. Without a
  # `value`, a first disabled, selected `<option value="">` holds the
  # placeholder, so the browser never shows an item the server has not
  # chosen. A `DropdownItem` is rendered only here.
  defp render_node(%Widget{type: "Dropdown", props: props} = widget, _keymap) do
    {error_id, message} = error_parts(widget)

    select_attrs =
      [
        id: widget.id,
        class: "lvn-dropdown__select",
        name: choice_name(widget),
        disabled: props.disabled
      ] ++
        error_attrs(widget, error_id) ++
        input_event_attr(widget, :on_change, value_wire(widget))

    placeholder =
      if is_nil(props[:value]) do
        [
          "<option",
          attrs(value: "", disabled: true, selected: true),
          ">",
          escape(props[:placeholder] || ""),
          "</option>"
        ]
      else
        []
      end

    options =
      for %Widget{type: "DropdownItem", props: item} = option <- widget.children do
        option_attrs = [
          id: option.id,
          value: item.value,
          selected: item.value == props[:value],
          disabled: item.disabled
        ]

        ["<option", attrs(option_attrs), ">", escape(item.label), "</option>"]
      end

    choice_form(widget, "lvn-dropdown", [
      ~s(<label class="lvn-dropdown"><span class="lvn-dropdown__label">),
      escape(props.label),
      "</span><select",
      attrs(select_attrs),
      ">",
      placeholder,
      options,
      "</select></label>",
      message
    ])
  end

  # A `DatePicker` (docs/adr/R-027.md, D3): a native `<input type="date">`
  # inside a `<label>`. `value` is always written, `""` for no date.
  defp render_node(%Widget{type: "DatePicker", props: props} = widget, _keymap) do
    {error_id, message} = error_parts(widget)

    input_attrs =
      [
        id: widget.id,
        class: "lvn-date-picker__input",
        type: "date",
        name: choice_name(widget),
        min: props[:min],
        max: props[:max],
        value: props.value,
        disabled: props.disabled
      ] ++
        error_attrs(widget, error_id) ++
        input_event_attr(widget, :on_change, value_wire(widget))

    choice_form(widget, "lvn-date-picker", [
      ~s(<label class="lvn-date-picker"><span class="lvn-date-picker__label">),
      escape(props.label),
      "</span><input",
      attrs(input_attrs),
      "></label>",
      message
    ])
  end

  # A `Form` (docs/adr/R-028.md, D3): a native `<form>` named by
  # `aria-label`, holding the children, then the error summary while errors
  # are shown, then a native submit button. While the changeset is invalid
  # the button is `aria-disabled="true"`, never `disabled`, so it stays
  # focusable and Enter in a field still submits; the server blocks the
  # submit, and `phx-submit` moves focus to the first invalid field.
  defp render_node(%Widget{type: "Form", props: props} = widget, keymap) do
    {valid?, shown?} =
      case FormErrors.status(props.changeset) do
        {:ok, status} -> {status.valid?, status.shown?}
        :error -> {true, false}
      end

    {aria, hint} = form_hotkey_attrs(keymap, props[:action])

    form_attrs = [
      id: widget.id,
      class: "lvn-form",
      "aria-label": props.label,
      "phx-submit": form_submit(widget, FormErrors.first_invalid(widget))
    ]

    button_attrs = [
      class: "lvn-button lvn-button--filled lvn-form__submit",
      type: "submit",
      "aria-disabled": if(valid?, do: nil, else: "true"),
      "aria-keyshortcuts": aria
    ]

    summary = if shown?, do: FormErrors.summary(widget), else: []

    [
      "<form",
      attrs(form_attrs),
      ">",
      Enum.map(widget.children, &render_node(&1, keymap)),
      form_summary(summary),
      "<button",
      attrs(button_attrs),
      ">",
      escape(props.submit_label),
      hint,
      "</button></form>"
    ]
  end

  defp render_node(%Widget{type: "Container", props: props} = widget, keymap) do
    class =
      case props[:color] do
        nil -> "lvn-container"
        color -> "lvn-container lvn-container--#{color}"
      end

    box(widget, class, size_pairs(props, @size_props), [], keymap)
  end

  # Implicit animations (docs/adr/R-033.md, D5). The `AnimatedContainer`
  # sizes are those of `Container`, byte for byte.
  defp render_node(%Widget{type: "AnimatedContainer", props: props} = widget, keymap) do
    class =
      Enum.join(
        ["lvn-container"] ++
          if(props[:color], do: ["lvn-container--#{props[:color]}"], else: []) ++
          ["lvn-animated", curve_class(props.curve)],
        " "
      )

    box(widget, class, size_pairs(props, @size_props) ++ [duration_pair(props)], [], keymap)
  end

  defp render_node(%Widget{type: "AnimatedOpacity", props: props} = widget, keymap) do
    class = "lvn-animated-opacity lvn-animated " <> curve_class(props.curve)
    pairs = [{"--lvn-opacity", opacity_value(props.opacity)}, duration_pair(props)]

    extra =
      if WidgetDef.hidden?(AnimatedOpacity.__widget_def__(), widget),
        do: ["aria-hidden": "true", inert: true],
        else: []

    box(widget, class, pairs, extra, keymap)
  end

  # The wrapper id joins the switcher id and the child id, so no id appears
  # twice and a new child id makes LiveView insert a new wrapper, which
  # starts the fade (docs/adr/R-033.md, Option 2A).
  defp render_node(
         %Widget{type: "AnimatedSwitcher", id: id, props: props, children: [child]} = widget,
         keymap
       ) do
    child_id = child.id

    [
      "<div",
      attrs(
        [id: id, class: "lvn-animated-switcher"] ++
          panel_attrs(widget) ++
          [
            "phx-hook": "LvnSwitcher",
            tabindex: "-1",
            "data-lvn-child": child_id,
            style: join_style([duration_pair(props)])
          ]
      ),
      "><div",
      attrs(
        id: "#{id}--#{child_id}",
        class: "lvn-animated-switcher__child lvn-animated " <> curve_class(props.curve)
      ),
      ">",
      render_node(child, keymap),
      "</div></div>"
    ]
  end

  # A `GestureDetector` (docs/adr/R-034.md, D4): the root carries the
  # `LvnGesture` hook and the handlers, the surface holds the child and is
  # a `role="button"` Tab stop when `on_tap` is bound, and each bound part
  # event gets a native button in the actions row after the surface, so no
  # button is nested in the surface.
  defp render_node(
         %Widget{type: "GestureDetector", props: props, events: events} = widget,
         keymap
       ) do
    disabled = props.disabled
    tap? = is_map_key(events, :on_tap)
    enabled = Display.gesture_events(widget)
    hook? = map_size(events) > 0

    handlers = for event <- enabled, do: {gesture_data_attr(event), Map.fetch!(events, event)}

    root =
      [
        id: widget.id,
        class:
          Enum.join(
            ["lvn-gesture-detector"] ++
              if(disabled, do: ["lvn-gesture-detector--disabled"], else: []),
            " "
          ),
        "phx-hook": if(hook?, do: "LvnGesture"),
        "data-lvn-gestures": if(hook?, do: Enum.map_join(enabled, " ", &Atom.to_string/1))
      ] ++ handlers

    surface_class = Enum.join(["lvn-gesture-detector__surface" | surface_modifiers(enabled)], " ")

    {surface_attrs, hint} =
      if tap? do
        {aria, hint} = hotkey_attrs(keymap, props[:action])

        attrs =
          [
            class: surface_class,
            role: "button",
            tabindex: if(disabled, do: nil, else: "0"),
            "aria-label": props.label,
            "aria-disabled": if(disabled, do: "true"),
            "aria-describedby": props[:__lvn_described_by__],
            "aria-keyshortcuts": aria
          ] ++ event_attrs(widget, :on_tap, disabled)

        {attrs, hint}
      else
        {[class: surface_class, role: "group", "aria-label": props.label], []}
      end

    surface = [
      "<div",
      attrs(surface_attrs),
      ">",
      Enum.map(widget.children, &render_node(&1, keymap)),
      hint,
      "</div>"
    ]

    buttons =
      for {event, action_prop, disabled_prop} <- Map.fetch!(@part_types, "GestureDetector"),
          is_map_key(events, event) do
        part_disabled = disabled or Map.get(props, disabled_prop) == true
        {aria, hint} = hotkey_attrs(keymap, props[action_prop])
        label = Map.get(props, gesture_label_prop(event))

        attrs =
          [
            class: "lvn-gesture-detector__action",
            type: "button",
            disabled: part_disabled,
            "data-lvn-gesture": Atom.to_string(event),
            "aria-label": label,
            "aria-keyshortcuts": aria
          ] ++ event_attrs(widget, event, part_disabled)

        ["<button", attrs(attrs), ">", escape(label || ""), hint, "</button>"]
      end

    actions =
      case buttons do
        [] -> []
        buttons -> [~s(<div class="lvn-gesture-detector__actions">), buttons, "</div>"]
      end

    ["<div", attrs(root), ">", surface, actions, "</div>"]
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

  # Adaptive layouts and safe areas (docs/adr/R-093.md, D6). The tree is
  # already resolved, so an `Adaptive` holds only the chosen layout.
  defp render_node(%Widget{type: "Adaptive", props: props} = widget, keymap) do
    attrs =
      [id: widget.id, class: "lvn-adaptive"] ++
        panel_attrs(widget) ++
        [
          "data-lvn-width": Atom.to_string(props.__lvn_width__),
          "data-lvn-input": Atom.to_string(props.__lvn_input__)
        ]

    ["<div", attrs(attrs), ">", Enum.map(widget.children, &render_node(&1, keymap)), "</div>"]
  end

  defp render_node(%Widget{type: "AdaptiveLayout"} = widget, keymap) do
    box(widget, "lvn-adaptive-layout", [], [], keymap)
  end

  defp render_node(%Widget{type: "SafeArea", props: props} = widget, keymap) do
    class =
      Enum.join(
        [
          "lvn-safe-area"
          | for(edge <- @safe_edges, !props[edge], do: "lvn-safe-area--no-#{edge}")
        ],
        " "
      )

    minimum = if props.minimum > 0, do: "#{__rem__(props.minimum)}rem"
    box(widget, class, [{"--lvn-safe-minimum", minimum}], [], keymap)
  end

  defp render_node(%Widget{type: "ScrollView", props: props} = widget, keymap) do
    attrs = [
      id: widget.id,
      class: "lvn-scroll-view lvn-scroll-view--#{props.direction}",
      role: "group",
      "aria-label": props.label,
      tabindex: "0",
      style: join_style(size_pairs(props, [:height]))
    ]

    ["<div", attrs(attrs), ">", Enum.map(widget.children, &render_node(&1, keymap)), "</div>"]
  end

  defp render_node(%Widget{type: "ListView", props: props} = widget, keymap) do
    class =
      if props[:height], do: "lvn-list-view lvn-list-view--scroll", else: "lvn-list-view"

    attrs = [
      id: widget.id,
      class: class,
      role: "list",
      "aria-label": props.label,
      style: join_style(size_pairs(props, [:spacing, :height])),
      "phx-update": if(props[:stream], do: "stream")
    ]

    case props[:stream] do
      nil ->
        items = Enum.map(widget.children, &list_item(widget, &1, "lvn-list-view__item", keymap))
        ["<ul", attrs(attrs), ">", items, "</ul>"]

      _stream ->
        # Replaced by `segments/1`: the items come from the LiveView stream.
        [{:stream_list, widget, attrs}]
    end
  end

  # A labelled list laid out as a CSS grid (docs/adr/R-023.md, D2). The
  # layout check guarantees exactly one of `columns` and `max_item_extent`.
  defp render_node(%Widget{type: "GridView", props: props} = widget, keymap) do
    mode = if props[:columns], do: "columns", else: "extent"

    attrs = [
      id: widget.id,
      class: "lvn-grid-view lvn-grid-view--#{mode}",
      role: "list",
      "aria-label": props.label,
      style: join_style(grid_pairs(props))
    ]

    items = Enum.map(widget.children, &list_item(widget, &1, "lvn-grid-view__item", keymap))
    ["<ul", attrs(attrs), ">", items, "</ul>"]
  end

  # The slots of a `Scaffold`, always in this DOM order (2.4.3): app bar,
  # drawer, body in `<main>`, bottom bar, floating action button.
  defp render_node(%Widget{type: "Scaffold"} = widget, keymap) do
    slots = Navigation.slots(widget)
    slot = fn node -> if node, do: render_node(node, keymap), else: [] end

    fab =
      case slots.fab do
        nil -> []
        fab -> [~s(<div class="lvn-scaffold__fab">), render_node(fab, keymap), "</div>"]
      end

    [
      "<div",
      attrs([id: widget.id, class: "lvn-scaffold"] ++ panel_attrs(widget)),
      ">",
      slot.(slots.app_bar),
      slot.(slots.drawer),
      ~s(<main class="lvn-scaffold__body">),
      Enum.map(slots.body, &render_node(&1, keymap)),
      "</main>",
      slot.(slots.bottom_bar),
      fab,
      "</div>"
    ]
  end

  defp render_node(%Widget{type: "AppBar", props: props, children: children} = widget, keymap) do
    actions =
      case children do
        [] ->
          []

        _actions ->
          [
            ~s(<div class="lvn-app-bar__actions">),
            Enum.map(children, &render_node(&1, keymap)),
            "</div>"
          ]
      end

    [
      "<header",
      attrs(id: widget.id, class: "lvn-app-bar"),
      ~s(><h1 class="lvn-app-bar__title">),
      escape(props.title),
      "</h1>",
      actions,
      "</header>"
    ]
  end

  defp render_node(%Widget{type: "TabBar", props: props} = widget, keymap) do
    attrs = [
      id: widget.id,
      class: "lvn-tab-bar",
      role: "tablist",
      "aria-label": props.label,
      "phx-hook": "LvnTabs"
    ]

    tabs = for %Widget{type: "Tab"} = tab <- widget.children, do: nav_item(widget, tab, keymap)
    ["<div", attrs(attrs), ">", tabs, "</div>"]
  end

  defp render_node(%Widget{type: "BottomNavigationBar", props: props} = widget, keymap) do
    items =
      for %Widget{type: "NavigationItem"} = item <- widget.children,
          do: nav_item(widget, item, keymap)

    ["<nav", attrs(id: widget.id, class: "lvn-bottom-nav", "aria-label": props.label), ">"] ++
      [items, "</nav>"]
  end

  # A closed drawer writes nothing at all, like a screen that is not shown.
  defp render_node(%Widget{type: "Drawer", props: %{open: false}}, _keymap), do: []

  defp render_node(%Widget{type: "Drawer", props: props} = widget, keymap) do
    attrs = [
      id: widget.id,
      class: "lvn-drawer",
      "aria-label": props.label,
      "data-lvn-opener": props[:opener],
      "phx-hook": "LvnDrawer"
    ]

    close =
      [class: "lvn-drawer__close", type: "button"] ++ event_attrs(widget, :on_close, false)

    items =
      for %Widget{type: "NavigationItem"} = item <- widget.children,
          do: nav_item(widget, item, keymap)

    [
      "<nav",
      attrs(attrs),
      "><button",
      attrs(close),
      ">",
      escape(props.close_label),
      "</button>",
      items,
      "</nav>"
    ]
  end

  # Overlays (docs/adr/R-031.md, D5). A closed `Dialog` or `BottomSheet`
  # writes nothing at all. An open one is a `<dialog>` that the server
  # renders `open`; the `LvnDialog` hook opens it again with `showModal()`,
  # so the rest of the page is inert.
  defp render_node(%Widget{type: type, props: %{open: false}}, _keymap)
       when type in ["Dialog", "BottomSheet"],
       do: []

  defp render_node(%Widget{type: type, props: props, children: children} = widget, keymap)
       when type in ["Dialog", "BottomSheet"] do
    sheet? = type == "BottomSheet"
    title_id = widget.id <> "-title"

    attrs = [
      id: widget.id,
      class: if(sheet?, do: "lvn-dialog lvn-sheet", else: "lvn-dialog"),
      open: true,
      "aria-modal": "true",
      "aria-labelledby": title_id,
      "data-lvn-opener": props[:opener],
      "data-lvn-dismissible": to_string(props.dismissible),
      "phx-hook": "LvnDialog"
    ]

    # The scrim is for the pointer only: the close button is its keyboard
    # and screen reader alternative (2.1.1, 2.5.1).
    scrim =
      if props.dismissible do
        scrim_attrs =
          [class: "lvn-dialog__scrim", type: "button", tabindex: "-1", "aria-hidden": "true"] ++
            event_attrs(widget, :on_dismiss, false)

        ["<button", attrs(scrim_attrs), "></button>"]
      else
        []
      end

    close =
      if sheet? or props.dismissible do
        close_attrs =
          [class: "lvn-dialog__close", type: "button"] ++ event_attrs(widget, :on_dismiss, false)

        ["<button", attrs(close_attrs), ">", escape(props.close_label), "</button>"]
      else
        []
      end

    {actions, content} =
      if sheet?,
        do: {[], children},
        else: Enum.split_with(children, &match?(%Widget{type: "DialogAction"}, &1))

    content_html =
      case content do
        [] ->
          []

        content ->
          [
            ~s(<div class="lvn-dialog__content">),
            Enum.map(content, &render_node(&1, keymap)),
            "</div>"
          ]
      end

    actions_html =
      case actions do
        [] ->
          []

        actions ->
          [
            ~s(<div class="lvn-dialog__actions">),
            Enum.map(actions, &dialog_action(widget, &1, keymap)),
            "</div>"
          ]
      end

    [
      "<dialog",
      attrs(attrs),
      ">",
      scrim,
      ~s(<div class="lvn-dialog__panel"><h2),
      attrs(id: title_id, class: "lvn-dialog__title"),
      ">",
      escape(props.title),
      "</h2>",
      close,
      content_html,
      actions_html,
      "</div></dialog>"
    ]
  end

  # A `Snackbar` always writes its `role="status"` region, so the message
  # is announced when it is filled (4.1.3). `data-lvn-duration` is there
  # only when the hook runs a timer: no action and a finite duration.
  defp render_node(%Widget{type: "Snackbar", props: props} = widget, keymap) do
    action? = is_binary(props[:action_label])

    duration =
      if not action? and is_integer(props.duration), do: Integer.to_string(props.duration)

    attrs = [
      id: widget.id,
      class: if(props.open, do: "lvn-snackbar lvn-snackbar--open", else: "lvn-snackbar"),
      role: "status",
      "data-lvn-duration": duration,
      "phx-hook": "LvnSnackbar"
    ]

    content =
      if props.open do
        action =
          if action? do
            {aria, hint} = hotkey_attrs(keymap, props[:action])

            action_attrs =
              [
                class: "lvn-snackbar__action",
                type: "button",
                disabled: props.action_disabled,
                "aria-keyshortcuts": aria
              ] ++ event_attrs(widget, :on_action, props.action_disabled)

            ["<button", attrs(action_attrs), ">", escape(props.action_label), hint, "</button>"]
          else
            []
          end

        close_attrs =
          [class: "lvn-snackbar__close", type: "button"] ++
            event_attrs(widget, :on_dismiss, false)

        [
          ~s(<span class="lvn-snackbar__message">),
          escape(props.message),
          "</span>",
          action,
          "<button",
          attrs(close_attrs),
          ">",
          escape(props.close_label),
          "</button>"
        ]
      else
        []
      end

    ["<div", attrs(attrs), ">", content, "</div>"]
  end

  # A `Tooltip` wraps its child, which gets `aria-describedby` to the
  # bubble. The bubble is always written. In automatic mode (`open: nil`)
  # it starts `hidden` and the `LvnTooltip` hook shows it on hover, focus
  # or long press; in server mode `open` alone decides.
  defp render_node(%Widget{type: "Tooltip", props: props, children: children} = widget, keymap) do
    bubble_id = widget.id <> "-text"
    server? = is_boolean(props[:open])

    attrs = [
      id: widget.id,
      class: "lvn-tooltip",
      "data-lvn-mode": if(server?, do: "server", else: "auto"),
      "data-lvn-dismiss": if(server?, do: widget.events[:on_dismiss]),
      "phx-hook": "LvnTooltip"
    ]

    # A `Badge` around the tooltip passes its label id through, before the
    # bubble's id (docs/adr/R-032.md, D5).
    described_by = join_ids([props[:__lvn_described_by__], bubble_id])

    child =
      Enum.map(children, fn
        %Widget{props: child_props} = child ->
          child
          |> Map.put(:props, Map.put(child_props, :__lvn_described_by__, described_by))
          |> render_node(keymap)

        text ->
          render_node(text, keymap)
      end)

    bubble = [
      id: bubble_id,
      class: "lvn-tooltip__bubble",
      role: "tooltip",
      hidden: props[:open] != true
    ]

    [
      "<span",
      attrs(attrs),
      ">",
      child,
      "<span",
      attrs(bubble),
      ">",
      escape(props.message),
      "</span></span>"
    ]
  end

  # Display widgets (docs/adr/R-032.md, D5)

  # A `Card` is a named group only with a `label`. As the panel of a
  # `TabBar` it takes the panel's role and name instead.
  defp render_node(%Widget{type: "Card", props: props, children: children} = widget, keymap) do
    label = present_error(props[:label])

    own =
      case panel_attrs(widget) do
        [] -> [role: if(label, do: "group"), "aria-label": label]
        panel -> panel
      end

    attrs =
      [
        id: widget.id,
        class:
          "lvn-card lvn-card--elevation-#{props.elevation} lvn-card--padding-#{props.padding}"
      ] ++ own

    ["<div", attrs(attrs), ">", Enum.map(children, &render_node(&1, keymap)), "</div>"]
  end

  # A pressable `ListTile` is a native button named by its title through
  # `aria-labelledby` and described by its subtitle and trailing text. A
  # static one is a `<div>` whose text is read in order.
  defp render_node(%Widget{type: "ListTile", props: props} = widget, keymap) do
    pressable? = Display.pressable?(widget)
    ids? = pressable? and is_binary(widget.id)
    subtitle? = present_error(props[:subtitle]) != nil
    trailing_text? = present_error(props[:trailing_text]) != nil
    title_id = if ids?, do: widget.id <> "-title"
    subtitle_id = if ids? and subtitle?, do: widget.id <> "-subtitle"
    trailing_id = if ids? and trailing_text?, do: widget.id <> "-trailing"

    leading =
      case widget.children do
        [%Widget{} = avatar] -> render_node(avatar, keymap)
        _none -> if props[:leading_icon], do: glyph(props.leading_icon), else: []
      end

    subtitle =
      if subtitle?,
        do: [
          "<span",
          attrs(id: subtitle_id, class: "lvn-list-tile__subtitle"),
          ">",
          escape(props.subtitle),
          "</span>"
        ],
        else: []

    trailing =
      if trailing_text? or props[:trailing_icon] do
        text = if trailing_text?, do: escape(props.trailing_text), else: []
        icon = if props[:trailing_icon], do: glyph(props.trailing_icon), else: []

        [
          "<span",
          attrs(id: trailing_id, class: "lvn-list-tile__trailing"),
          ">",
          text,
          icon,
          "</span>"
        ]
      else
        []
      end

    content = [
      leading,
      ~s(<span class="lvn-list-tile__text"><span),
      attrs(id: title_id, class: "lvn-list-tile__title"),
      ">",
      escape(props.title),
      "</span>",
      subtitle,
      "</span>",
      trailing
    ]

    if pressable? do
      {aria, hint} = hotkey_attrs(keymap, props[:action])

      class =
        Enum.join(
          ["lvn-list-tile", "lvn-list-tile--pressable"] ++
            if(props.selected, do: ["lvn-list-tile--selected"], else: []) ++
            if(props.disabled, do: ["lvn-list-tile--disabled"], else: []),
          " "
        )

      attrs =
        [
          id: widget.id,
          class: class,
          type: "button",
          disabled: props.disabled,
          "aria-labelledby": title_id,
          "aria-describedby": join_ids([subtitle_id, trailing_id, props[:__lvn_described_by__]]),
          "aria-pressed": to_string(props.selected),
          "aria-keyshortcuts": aria
        ] ++ event_attrs(widget, :on_press, props.disabled)

      ["<button", attrs(attrs), ">", content, hint, "</button>"]
    else
      ["<div", attrs(id: widget.id, class: "lvn-list-tile"), ">", content, "</div>"]
    end
  end

  # A `Divider` is a native `<hr>`, whose implicit role is `separator`.
  defp render_node(%Widget{type: "Divider", props: props} = widget, _keymap) do
    vertical? = props.axis == :vertical

    class =
      Enum.join(
        ["lvn-divider"] ++
          if(vertical?, do: ["lvn-divider--vertical"], else: []) ++
          case props.inset do
            :none -> []
            inset -> ["lvn-divider--inset-#{inset}"]
          end,
        " "
      )

    attrs = [
      id: widget.id,
      class: class,
      "aria-orientation": if(vertical? and not props.decorative, do: "vertical"),
      "aria-hidden": if(props.decorative, do: "true")
    ]

    ["<hr", attrs(attrs), ">"]
  end

  # A `Chip`: plain text, or a native main button when it binds `on_press`,
  # plus a separate remove button when it binds `on_delete`. The `id` is
  # on the main button when there is one, else on the root `<span>`.
  defp render_node(%Widget{type: "Chip", props: props, events: events} = widget, keymap) do
    pressable? = Display.pressable?(widget)
    selected = props[:selected]

    class =
      Enum.join(
        ["lvn-chip"] ++
          if(selected == true, do: ["lvn-chip--selected"], else: []) ++
          if(props.disabled, do: ["lvn-chip--disabled"], else: []),
        " "
      )

    check = if selected == true, do: glyph("check", "lvn-chip__check"), else: []
    icon = if props[:icon], do: glyph(props.icon), else: []
    content = [check, icon, escape(props.label)]

    main =
      if pressable? do
        {aria, hint} = hotkey_attrs(keymap, props[:action])

        attrs =
          [
            id: if(props[:__lvn_list_item__], do: nil, else: widget.id),
            class: "lvn-chip__main",
            type: "button",
            disabled: props.disabled,
            "aria-pressed": if(is_boolean(selected), do: to_string(selected)),
            "aria-describedby": props[:__lvn_described_by__],
            "aria-keyshortcuts": aria
          ] ++ event_attrs(widget, :on_press, props.disabled)

        ["<button", attrs(attrs), ">", content, hint, "</button>"]
      else
        content
      end

    delete =
      if is_map_key(events, :on_delete) do
        disabled = props.disabled or props.delete_disabled
        {aria, hint} = hotkey_attrs(keymap, props[:delete_action])

        attrs =
          [
            class: "lvn-chip__delete",
            type: "button",
            disabled: disabled,
            "aria-label": props[:delete_label],
            "aria-keyshortcuts": aria
          ] ++ event_attrs(widget, :on_delete, disabled)

        ["<button", attrs(attrs), ">", glyph("close"), hint, "</button>"]
      else
        []
      end

    root_id = if pressable?, do: nil, else: widget.id
    ["<span", attrs(id: root_id, class: class), ">", main, delete, "</span>"]
  end

  # A `Badge` gives its child `aria-describedby` to the hidden label, and
  # shows the count or dot `aria-hidden`. When nothing is shown, only the
  # child is rendered, without the description.
  defp render_node(%Widget{type: "Badge", props: props, children: children} = widget, keymap) do
    case Display.badge_text(widget) do
      nil ->
        [
          "<span",
          attrs(id: widget.id, class: "lvn-badge"),
          ">",
          Enum.map(children, &render_node(&1, keymap)),
          "</span>"
        ]

      text ->
        label_id = widget.id <> "-label"

        child =
          Enum.map(children, fn
            %Widget{props: child_props} = child ->
              described_by = join_ids([label_id, child_props[:__lvn_described_by__]])

              child
              |> Map.put(:props, Map.put(child_props, :__lvn_described_by__, described_by))
              |> render_node(keymap)

            other ->
              render_node(other, keymap)
          end)

        count_class =
          if text == "", do: "lvn-badge__count lvn-badge__count--dot", else: "lvn-badge__count"

        [
          "<span",
          attrs(id: widget.id, class: "lvn-badge"),
          ">",
          child,
          "<span",
          attrs(class: count_class, "aria-hidden": "true"),
          ">",
          escape(text),
          "</span><span",
          attrs(id: label_id, hidden: true),
          ">",
          escape(props.label),
          "</span></span>"
        ]
    end
  end

  # An `Avatar`: an `<img>` for a picture, else a `role="img"` `<span>`
  # with `aria-hidden` initials or a person glyph.
  defp render_node(%Widget{type: "Avatar", props: props} = widget, _keymap) do
    class = "lvn-avatar lvn-avatar--#{props.size}"
    described_by = props[:__lvn_described_by__]

    if props[:asset] || props[:url] do
      src = if props[:asset], do: "/" <> props.asset, else: props.url

      attrs = [
        id: widget.id,
        class: class,
        src: src,
        alt: if(props.decorative, do: "", else: props[:label]),
        "aria-describedby": if(props.decorative, do: nil, else: described_by)
      ]

      ["<img", attrs(attrs), ">"]
    else
      inner =
        case present_error(props[:initials]) do
          nil ->
            glyph("person")

          initials ->
            [
              ~s(<span class="lvn-avatar__initials" aria-hidden="true">),
              escape(String.trim(initials)),
              "</span>"
            ]
        end

      attrs =
        if props.decorative,
          do: [id: widget.id, class: class, "aria-hidden": "true"],
          else: [
            id: widget.id,
            class: class,
            role: "img",
            "aria-label": props[:label],
            "aria-describedby": described_by
          ]

      ["<span", attrs(attrs), ">", inner, "</span>"]
    end
  end

  defp render_node(%Widget{type: "LinearProgress", props: props} = widget, _keymap) do
    fraction = Display.progress_fraction(widget)

    class =
      if fraction,
        do: "lvn-linear-progress",
        else: "lvn-linear-progress lvn-linear-progress--indeterminate"

    fill_style = if fraction, do: "--lvn-progress:" <> percent(fraction)

    [
      "<div",
      attrs(id: widget.id, class: class, "aria-live": "polite"),
      ">",
      progress_label(props, "lvn-linear-progress__label"),
      "<div",
      attrs(progress_attrs(props, "lvn-linear-progress__bar", nil)),
      ~s(><span class="lvn-linear-progress__track" aria-hidden="true"><span),
      attrs(class: "lvn-linear-progress__fill", style: fill_style),
      "></span></span></div></div>"
    ]
  end

  # The ring is two circles of `pathLength="100"`, so the stylesheet draws
  # the fill with `stroke-dasharray` from the unitless `--lvn-progress`.
  defp render_node(%Widget{type: "CircularProgress", props: props} = widget, _keymap) do
    fraction = Display.progress_fraction(widget)

    class =
      Enum.join(
        ["lvn-circular-progress", "lvn-circular-progress--#{props.size}"] ++
          if(fraction, do: [], else: ["lvn-circular-progress--indeterminate"]),
        " "
      )

    style = if fraction, do: "--lvn-progress:" <> percent(fraction)

    [
      "<div",
      attrs(id: widget.id, class: class, "aria-live": "polite"),
      "><div",
      attrs(progress_attrs(props, "lvn-circular-progress__bar", style)),
      ~s(><svg class="lvn-circular-progress__ring" viewBox="0 0 24 24" focusable="false" ),
      ~s(aria-hidden="true"><circle class="lvn-circular-progress__track" cx="12" cy="12" ),
      ~s(r="10" pathLength="100"></circle><circle class="lvn-circular-progress__fill" ),
      ~s(cx="12" cy="12" r="10" pathLength="100"></circle></svg></div>),
      progress_label(props, "lvn-circular-progress__label"),
      "</div>"
    ]
  end

  # One `<li>` of a static `ListView` or a `GridView`, with the item
  # class `class`. The `<li>` carries the item's `id`, and the item's own
  # element is rendered without it, so no `id` appears twice
  # (docs/adr/R-022.md, Option 2A).
  defp list_item(list, %Widget{id: id} = item, class, keymap) do
    [
      "<li",
      attrs(id: id, class: class),
      ">",
      item_content(list, item, keymap),
      "</li>"
    ]
  end

  # The item without its `id`, inside the select button when the list binds
  # `on_select`. The button reuses the `LiveViewNative.UI.Event` wire format
  # and names the list, which is always in the server tree, with the item's
  # `id` as the value.
  defp item_content(list, %Widget{id: id} = item, keymap) do
    content = item |> mark_list_item() |> render_node(keymap) |> drop_root_id()

    case event_attrs(list, :on_select, false) do
      [] ->
        content

      event_attrs ->
        attrs = [class: "lvn-list-view__select", type: "button", value: id] ++ event_attrs
        ["<button", attrs(attrs), ">", content, "</button>"]
    end
  end

  # Removes the `id` attribute of the root element of rendered iodata. The
  # item is rendered with its `id`, so its own wiring (a `Button`'s
  # `phx-value-lvn_widget`) keeps it; only the attribute moves to the
  # `<li>`. Every element starts with `"<tag"` (or `"<", tag`) followed by
  # `attrs/1`, whose first entry is the `id` when there is one. A
  # stream-mode `ListView` keeps its `id`, because LiveView needs it on the
  # stream container.
  defp drop_root_id(["<", tag, [[" ", "id" | _] | attrs] | rest]), do: ["<", tag, attrs | rest]

  defp drop_root_id([open, [[" ", "id" | _] | attrs] | rest]) when is_binary(open),
    do: [open, attrs | rest]

  defp drop_root_id(iodata), do: iodata

  # A pressable `Chip` writes its `id` on the inner main button, not on its
  # root `<span>`, so `drop_root_id/1` cannot remove it. As a list item it
  # is told to leave the `id` out, which the `<li>` already carries.
  defp mark_list_item(%Widget{type: "Chip", props: props} = item) when is_map(props),
    do: %{item | props: Map.put(props, :__lvn_list_item__, true)}

  defp mark_list_item(item), do: item

  defp container(tag, %Widget{id: id, children: children} = widget, class, style, keymap) do
    [
      "<",
      tag,
      attrs([id: id, class: class] ++ panel_attrs(widget) ++ [style: style]),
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
  defp box(%Widget{id: id, children: children} = widget, class, pairs, extra, keymap) do
    [
      "<div",
      attrs([id: id, class: class] ++ panel_attrs(widget) ++ extra ++ [style: join_style(pairs)]),
      ">",
      Enum.map(children, &render_node(&1, keymap)),
      "</div>"
    ]
  end

  # The `style` value of `{custom_property, value}` pairs: `nil` values
  # dropped, joined with `;`, and `nil` when no pair is left.
  defp join_style(pairs) do
    case for({property, value} <- pairs, value != nil, do: "#{property}:#{value}") do
      [] -> nil
      declarations -> Enum.join(declarations, ";")
    end
  end

  # `{"--lvn-<prop>", "<n/16>rem"}` for each of `names`, `nil` when unset. A
  # spacing token (docs/adr/R-029.md, D3) gives `var(--lvn-space-<token>)`.
  defp size_pairs(props, names) do
    for name <- names do
      value = if props[name], do: length_value(props[name])
      {"--lvn-#{css_name(name)}", value}
    end
  end

  # The CSS class of an animation curve: `lvn-animated--ease-in-out` for
  # `:ease_in_out`. The class sets the CSS timing function of the same
  # name (docs/adr/R-033.md, Option 5A).
  defp curve_class(curve) when curve in [:linear, :ease, :ease_in, :ease_out, :ease_in_out],
    do: "lvn-animated--" <> String.replace(Atom.to_string(curve), "_", "-")

  defp duration_pair(props), do: {"--lvn-animation-duration", "#{props.duration}ms"}

  # The opacity as given, `0`, `1` or `0.5`; a whole float prints without
  # its fraction.
  defp opacity_value(n) when is_integer(n), do: Integer.to_string(n)
  defp opacity_value(n) when is_float(n) and n == trunc(n), do: Integer.to_string(trunc(n))
  defp opacity_value(n) when is_float(n), do: :erlang.float_to_binary(n, [:short])

  defp length_value(token) when is_atom(token), do: "var(--lvn-space-#{token})"
  defp length_value(n), do: "#{__rem__(n)}rem"

  # Themes (docs/adr/R-029.md, D3). Each token of a theme in the fixed
  # order of `theme_attrs/1`: its path in the struct and its custom
  # property.
  @theme_tokens for(
                  variant <- [:light, :dark],
                  token <- [
                    :text,
                    :background,
                    :primary,
                    :on_primary,
                    :border,
                    :focus,
                    :surface,
                    :error
                  ],
                  do:
                    {[:colors, variant, token],
                     "--lvn-#{variant}-color-#{String.replace(Atom.to_string(token), "_", "-")}"}
                ) ++
                  [
                    {[:typography, :font_family], "--lvn-font-family"},
                    {[:typography, :monospace_family], "--lvn-font-family-mono"}
                  ] ++
                  for(
                    style <- [:display, :headline, :title, :body, :label, :caption],
                    key <- [:size, :line_height],
                    do:
                      {[:typography, style, key],
                       "--lvn-text-#{style}-#{String.replace(Atom.to_string(key), "_", "-")}"}
                  ) ++
                  for(
                    name <- [:xs, :s, :m, :l, :xl],
                    do: {[:spacing, name], "--lvn-space-#{name}"}
                  )

  # The `style` of the tokens of `theme` whose path `keep?` accepts, joined
  # with `;`, or `nil` when none is kept.
  defp theme_style(theme, keep?) do
    pairs =
      for {path, property} <- @theme_tokens, keep?.(path) do
        {property, token_css(path, token_value(theme, path))}
      end

    join_style(pairs)
  end

  defp token_value(theme, path), do: theme |> Map.from_struct() |> get_in(path)

  # A `nil` font family writes `initial`, the guaranteed-invalid value. The
  # monospace rule then uses its fallback; `font-family:
  # var(--lvn-font-family)` becomes invalid at computed-value time and
  # inherits, so inside a `Theme` widget the surrounding font stays.
  defp token_css([:typography, _font], nil), do: "initial"
  defp token_css([:typography, _style, :size], n), do: "#{__rem__(n)}rem"

  defp token_css([:typography, _style, :line_height], n) when is_integer(n),
    do: Integer.to_string(n)

  defp token_css([:typography, _style, :line_height], x),
    do: :erlang.float_to_binary(x * 1.0, [:short])

  defp token_css([:spacing, _name], n), do: "#{__rem__(n)}rem"
  defp token_css(_path, value) when is_binary(value), do: value

  defp brightness_value(brightness) when brightness in [:light, :dark],
    do: Atom.to_string(brightness)

  defp brightness_value(_system), do: nil

  # The `style` pairs of a `GridView`, in prop declaration order. The column
  # count is a unitless integer, like the flex factor; `max_item_extent`
  # gets its own short property name, `--lvn-max-extent`.
  defp grid_pairs(props) do
    columns = if props[:columns], do: Integer.to_string(props[:columns])
    extent = if props[:max_item_extent], do: "#{__rem__(props[:max_item_extent])}rem"

    [{"--lvn-columns", columns}, {"--lvn-max-extent", extent}] ++
      size_pairs(props, [:spacing, :run_spacing])
  end

  # The flex factor is a unitless integer; the default `1` is already filled.
  defp flex_pairs(props), do: [{"--lvn-flex", Integer.to_string(props.flex)}]

  defp css_name(atom), do: atom |> Atom.to_string() |> String.replace("_", "-")

  # The class of a `Text`, `RichText` or `Span`: the base class, then the
  # style (not for `:body`), the weight (not for `:regular`), italic, the
  # alignment and monospace, each only when it applies to the widget.
  defp text_class(base, props) do
    [
      base,
      if(props[:style] not in [nil, :body], do: "lvn-text--#{props[:style]}"),
      if(props[:weight] in [:medium, :bold], do: "lvn-text--#{props[:weight]}"),
      if(props[:italic] == true, do: "lvn-text--italic"),
      if(props[:align], do: "lvn-text--align-#{props[:align]}"),
      if(props[:monospace] == true, do: "lvn-span--monospace")
    ]
    |> Enum.reject(&is_nil/1)
    |> Enum.join(" ")
  end

  # One button widget (docs/adr/R-025.md, D4): a native
  # `<button type="button">` with `class`, an optional `aria-label` (for a
  # button that shows only a glyph), `disabled`, the `width` style, the
  # hotkey attribute and the `on_press` binding, then `content` and the
  # hotkey hint last. `content` is already escaped iodata.
  defp button(%Widget{props: props} = widget, keymap, class, aria_label, content) do
    {aria, hint} = hotkey_attrs(keymap, props[:action])

    attrs =
      [
        id: widget.id,
        class: class,
        type: "button",
        "aria-label": aria_label,
        disabled: props.disabled
      ] ++
        opener_attrs(props) ++
        tooltip_attrs(props) ++
        [style: style("width", props[:width]), "aria-keyshortcuts": aria] ++
        event_attrs(widget, :on_press, props.disabled)

    ["<button", attrs(attrs), ">", content, hint, "</button>"]
  end

  # `aria-expanded` of the button that opens a `Drawer`, and
  # `aria-controls` only while the drawer is open, because a closed drawer
  # is not in the DOM (docs/adr/R-030.md, D5).
  # The opener of a `Dialog` or a `BottomSheet` also gets
  # `aria-haspopup="dialog"` first (docs/adr/R-031.md, D5).
  defp opener_attrs(%{__lvn_opener__: %{open: open, drawer_id: drawer_id} = opener}) do
    [
      "aria-haspopup": Map.get(opener, :popup),
      "aria-expanded": to_string(open),
      "aria-controls": if(open, do: drawer_id)
    ]
  end

  defp opener_attrs(_props), do: []

  # `aria-describedby` of the child of a `Tooltip`, pointing to the
  # tooltip's bubble (docs/adr/R-031.md, D5), or none.
  defp tooltip_attrs(props), do: ["aria-describedby": Map.get(props, :__lvn_described_by__)]

  # App structure widgets (docs/adr/R-030.md, D5)

  # One `Tab` of a `TabBar` (`bar`), already resolved, so `selected` is
  # the bar's choice. A disabled tab has no `tabindex` and no `phx-*`.
  defp nav_item(%Widget{type: "TabBar"} = bar, %Widget{props: props} = tab, keymap) do
    {aria, hint} = hotkey_attrs(keymap, props[:action])
    class = if props.selected, do: "lvn-tab lvn-tab--selected", else: "lvn-tab"

    attrs =
      [
        id: tab.id,
        class: class,
        type: "button",
        role: "tab",
        tabindex: if(props.disabled, do: nil, else: "0"),
        value: props.value,
        disabled: props.disabled,
        "aria-selected": to_string(props.selected),
        "aria-controls": bar.props.panel,
        "aria-keyshortcuts": aria
      ] ++ event_attrs(bar, :on_select, props.disabled)

    ["<button", attrs(attrs), ">", nav_item_content(props, "lvn-tab__label"), hint, "</button>"]
  end

  # One `NavigationItem` of a `BottomNavigationBar` or a `Drawer`.
  defp nav_item(bar, %Widget{props: props} = item, keymap) do
    {aria, hint} = hotkey_attrs(keymap, props[:action])
    class = if props.current, do: "lvn-nav-item lvn-nav-item--current", else: "lvn-nav-item"

    attrs =
      [
        id: item.id,
        class: class,
        type: "button",
        value: props.value,
        disabled: props.disabled,
        "aria-current": if(props.current, do: "page"),
        "aria-keyshortcuts": aria
      ] ++ event_attrs(bar, :on_select, props.disabled)

    [
      "<button",
      attrs(attrs),
      ">",
      nav_item_content(props, "lvn-nav-item__label"),
      hint,
      "</button>"
    ]
  end

  # One `DialogAction` of `dialog`: a native button that sends the dialog's
  # `on_result` with its `value`. A disabled action has `disabled`, a
  # class for its non-color cue (1.4.1) and no `phx-*`.
  defp dialog_action(dialog, %Widget{props: props} = action, keymap) do
    {aria, hint} = hotkey_attrs(keymap, props[:action])

    class =
      if props.disabled,
        do: "lvn-dialog__action lvn-dialog__action--disabled",
        else: "lvn-dialog__action"

    attrs =
      [
        id: action.id,
        class: class,
        type: "button",
        value: props.value,
        disabled: props.disabled,
        "aria-keyshortcuts": aria
      ] ++ event_attrs(dialog, :on_result, props.disabled)

    ["<button", attrs(attrs), ">", escape(props.label), hint, "</button>"]
  end

  # The decorative icon and the visible label of an item. The label is
  # always text, so it is the accessible name.
  defp nav_item_content(props, label_class) do
    icon = if props[:icon], do: glyph(props.icon), else: []
    [icon, "<span", attrs(class: label_class), ">", escape(props.label), "</span>"]
  end

  # The decorative glyph of an icon button. No inline size: `.lvn-icon`
  # resets `--lvn-icon-size` on itself, so the `1.5rem` fallback applies.
  # Trusted markup read from priv/icons at compile time, not escaped.
  defp glyph(name) do
    [
      ~s(<svg class="lvn-icon" viewBox="0 0 24 24" focusable="false" aria-hidden="true">),
      Icons.svg(name),
      "</svg>"
    ]
  end

  # The same decorative glyph with an extra class, for example the check
  # mark of a selected `Chip` (docs/adr/R-032.md, D5).
  defp glyph(name, class) do
    [
      ~s(<svg class="lvn-icon ),
      class,
      ~s(" viewBox="0 0 24 24" focusable="false" aria-hidden="true">),
      Icons.svg(name),
      "</svg>"
    ]
  end

  # Space-joined ids for `aria-describedby`, `nil` and duplicates dropped,
  # or `nil` when none is left. An id may already be a space-separated
  # list, passed on by a `Badge` or `Tooltip`.
  defp join_ids(ids) do
    case ids |> Enum.reject(&is_nil/1) |> Enum.flat_map(&String.split/1) |> Enum.uniq() do
      [] -> nil
      ids -> Enum.join(ids, " ")
    end
  end

  # The fill of a progress widget, `0.0..1.0`, as a unitless percentage
  # with at most 2 decimals and no trailing zeros, for `--lvn-progress`.
  defp percent(fraction) do
    string = :erlang.float_to_binary(fraction * 100, decimals: 2)
    string |> String.trim_trailing("0") |> String.trim_trailing(".")
  end

  # The visible label of a progress widget. It is `aria-hidden`, because
  # the same text is the bar's `aria-label` and would be read twice.
  defp progress_label(%{show_label: false}, _class), do: []

  defp progress_label(props, class) do
    ["<span", attrs(class: class, "aria-hidden": "true"), ">", escape(props.label), "</span>"]
  end

  # The `role="progressbar"` attributes, in the documented order. An
  # indeterminate bar has no value, but `aria-busy` (docs/adr/R-032.md, D5).
  defp progress_attrs(props, class, style) do
    value = props[:value]

    [
      class: class,
      role: "progressbar",
      "aria-label": props.label,
      "aria-valuemin": to_string(props.min),
      "aria-valuemax": to_string(props.max),
      "aria-valuenow": if(is_number(value), do: to_string(value)),
      "aria-valuetext": if(is_number(value), do: props[:value_text]),
      "aria-busy": if(is_nil(value), do: "true"),
      style: style
    ]
  end

  # `:"data-lvn-on-swipe-left"` for `:on_swipe_left`: the attribute that
  # holds the handler of one gesture event for the `LvnGesture` hook. And
  # `:swipe_left_label` for `:on_swipe_left`: the name of its button.
  for event <- @gesture_events do
    defp gesture_data_attr(unquote(event)),
      do: unquote(:"data-lvn-#{String.replace(Atom.to_string(event), "_", "-")}")

    defp gesture_label_prop(unquote(event)),
      do: unquote(:"#{String.replace_prefix(Atom.to_string(event), "on_", "")}_label")
  end

  # The `touch-action` and long press modifiers of a `GestureDetector`'s
  # surface for its bound and enabled `events` (docs/adr/R-034.md, D4):
  # only the axes with a swipe are taken from the browser, so the page
  # still scrolls along the other one, and pinch zoom always stays on.
  defp surface_modifiers(events) do
    horizontal? = :on_swipe_left in events or :on_swipe_right in events
    vertical? = :on_swipe_up in events or :on_swipe_down in events

    touch =
      cond do
        horizontal? and vertical? -> ["lvn-gesture-detector__surface--pinch-zoom"]
        horizontal? -> ["lvn-gesture-detector__surface--pan-y"]
        vertical? -> ["lvn-gesture-detector__surface--pan-x"]
        :on_double_tap in events -> ["lvn-gesture-detector__surface--manipulation"]
        true -> []
      end

    long_press =
      if :on_long_press in events, do: ["lvn-gesture-detector__surface--long-press"], else: []

    touch ++ long_press
  end

  # `{aria_keyshortcuts, hint_iodata}` for a button widget's `action`, or
  # `{nil, []}` when there is no effective hotkey on the platform. Both values come
  # from the one `Keymap.describe/3` result, so they never disagree. The
  # hint follows the label with no whitespace; CSS adds the gap, so the
  # accessible name gets no trailing space.
  # The keymap is `{:on_platform, keymap, platform}` when `render/2` got a
  # `platform:` other than `:web` (docs/adr/R-064.md, D7), so the platform
  # reaches here without a new argument on every render function.
  defp hotkey_attrs({:on_platform, keymap, platform}, action),
    do: hotkey_attrs(keymap, action, platform)

  defp hotkey_attrs(keymap, action), do: hotkey_attrs(keymap, action, :web)

  defp hotkey_attrs(keymap, action, platform) do
    with {:ok, id} <- __resolve_action__(keymap, action),
         %{aria_keyshortcuts: aria, hotkey_text: text} when is_binary(aria) <-
           Keymap.describe(keymap, id, platform) do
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

  # A `Checkbox`, `Switch` or `Radio` (docs/adr/R-026.md, D2): a native
  # `<input>` inside a `<label class="<class>">`, then the label text and
  # the hotkey hint. `type_attrs` are the `type`, `role`, `name` and `value`
  # attributes, in order. `new_value` is what a click sends: the new state
  # of a checkbox or switch, the radio's own value.
  defp toggle(%Widget{props: props} = widget, keymap, class, type_attrs, new_value) do
    {aria, hint} = hotkey_attrs(keymap, props[:action])
    wire = %{"lvn_widget" => widget.id, "value" => new_value}
    {error_id, message} = error_parts(widget)

    attrs =
      [id: widget.id, class: "#{class}__input"] ++
        type_attrs ++
        [checked: props.checked, disabled: props.disabled] ++
        error_attrs(widget, error_id) ++
        ["aria-keyshortcuts": aria] ++
        input_event_attr(widget, :on_change, wire)

    [~s(<label class="), class, ~s(">), "<input", attrs(attrs), ">", escape(props.label)] ++
      [hint, "</label>", message]
  end

  # The binding of one input event as a LiveView JS `push` command whose
  # value is the wire format (docs/adr/R-026.md, D2), or `[]` when the
  # event is unbound or the widget is disabled. `wire` holds the
  # `lvn_widget` and, for toggles, the `value` keys; `lvn_event` is added.
  defp input_event_attr(%Widget{type: type, events: events, props: props}, event, wire) do
    case {events, props.disabled} do
      {%{^event => handler}, false} ->
        value = Map.put(wire, "lvn_event", Atom.to_string(event))
        [{Map.fetch!(@dom_bindings, {type, event}), push_js(handler, value)}]

      _unbound_or_disabled ->
        []
    end
  end

  # The form field name of a bound `TextField` or choice input: `"value"`
  # inside its own form, so the value arrives as the form field `value`;
  # its `id` inside a `Form`, because LiveView sends every field with the
  # input's name (docs/adr/R-028.md, D3); else none.
  defp choice_name(%Widget{events: events} = widget) do
    cond do
      map_size(events) == 0 -> nil
      in_form?(widget) -> widget.id
      true -> "value"
    end
  end

  # The wire keys of a value-carrying input's push. Inside a `Form` it
  # also names the form field that holds the value (docs/adr/R-028.md,
  # D4).
  defp value_wire(%Widget{type: type, id: id} = widget) when type in @value_input_types do
    if in_form?(widget),
      do: %{"lvn_widget" => id, "lvn_value_name" => id},
      else: %{"lvn_widget" => id}
  end

  # A choice input (docs/adr/R-027.md, D3) that binds an event sits in a
  # `<form class="<class>__form">`, because `phx-change` needs a form. The
  # form gets `phx-submit="[]"`, an empty JS command, so Enter never
  # reloads the page; a disabled input's form gets no `phx-*` at all.
  # Inside a `Form` there is no own form (docs/adr/R-028.md, D3).
  defp choice_form(%Widget{events: events, props: props} = widget, class, field) do
    if map_size(events) > 0 and not in_form?(widget) do
      submit = if props.disabled, do: [], else: ["phx-submit": "[]"]
      ["<form", attrs([{:class, "#{class}__form"} | submit]), ">", field, "</form>"]
    else
      field
    end
  end

  # The `phx-submit` of a `Form`: the R-026 push of `on_submit`, then,
  # while the form is invalid, a JS `focus` to the first invalid input
  # (docs/adr/R-028.md, D3). `"[]"` when `on_submit` is unbound, which is
  # a render error anyway.
  defp form_submit(%Widget{id: id, events: events}, first_invalid) do
    case events do
      %{on_submit: handler} ->
        push = ["push", %{"event" => handler, "value" => submit_wire(id)}]

        focus =
          if first_invalid, do: [["focus", %{"to" => "#" <> css_id(first_invalid)}]], else: []

        Phoenix.json_library().encode!([push | focus])

      _unbound ->
        "[]"
    end
  end

  defp submit_wire(id), do: %{"lvn_event" => "on_submit", "lvn_widget" => id}

  # An id as a CSS selector part, escaped as the CSSOM `CSS.escape()`
  # algorithm does: NUL becomes U+FFFD; control characters, a leading
  # digit and a digit after a leading `-` become hex escapes; a lone `-` is
  # `\-`; letters, digits, `-`, `_` and non-ASCII characters stay as they
  # are; any other character is escaped with a backslash. So any id gives a
  # valid selector, and LiveView's `focus` command never throws on it.
  defp css_id("-"), do: "\\-"

  defp css_id(id) do
    id
    |> String.codepoints()
    |> Enum.with_index()
    |> Enum.map_join(fn {char, index} -> css_char(char, index, id) end)
  end

  defp css_char(<<0>>, _index, _id), do: "\uFFFD"

  defp css_char(<<c>>, _index, _id) when c in 0x01..0x1F or c == 0x7F, do: hex_escape(c)
  defp css_char(<<c>>, 0, _id) when c in ?0..?9, do: hex_escape(c)
  defp css_char(<<c>>, 1, "-" <> _) when c in ?0..?9, do: hex_escape(c)

  defp css_char(<<c>>, _index, _id)
       when c in ?a..?z or c in ?A..?Z or c in ?0..?9 or c in [?-, ?_],
       do: <<c>>

  defp css_char(<<c>>, _index, _id) when c < 0x80, do: "\\" <> <<c>>
  defp css_char(char, _index, _id), do: char

  defp hex_escape(c), do: "\\" <> String.downcase(Integer.to_string(c, 16)) <> " "

  # `{aria_keyshortcuts, hint}` of a `Form`'s `action`. Unlike a button, a
  # form has no disabled state to show, so a disabled action shows no
  # hotkey (docs/adr/R-028.md, D3).
  defp form_hotkey_attrs({:on_platform, keymap, platform}, action) do
    with {:ok, id} <- __resolve_action__(keymap, action),
         {:ok, %{enabled: true}} <- Keymap.action(keymap, id) do
      hotkey_attrs(keymap, action, platform)
    else
      _disabled_or_unknown -> {nil, []}
    end
  end

  defp form_hotkey_attrs(keymap, action) do
    with {:ok, id} <- __resolve_action__(keymap, action),
         {:ok, %{enabled: true}} <- Keymap.action(keymap, id) do
      hotkey_attrs(keymap, action)
    else
      _disabled_or_unknown -> {nil, []}
    end
  end

  # The error summary of a `Form` (docs/adr/R-028.md, D3): one `<li>` per
  # shown message, a link to its field when it has one, prefixed by the
  # field's label when it has one. Only app text is used.
  defp form_summary([]), do: []

  defp form_summary(items) do
    lis =
      for item <- items do
        text = if item.label, do: [item.label, ": ", item.message], else: [item.message]
        text = escape(IO.iodata_to_binary(text))

        case item.target_id do
          nil ->
            ["<li>", text, "</li>"]

          target ->
            link = [class: "lvn-form__summary-link", href: "#" <> target]
            ["<li><a", attrs(link), ">", text, "</a></li>"]
        end
      end

    [
      ~s(<div class="lvn-form__summary" role="alert"><ul class="lvn-form__summary-list">),
      lis,
      "</ul></div>"
    ]
  end

  # `[["push",{"event":handler,"value":value}]]` as JSON. Small maps encode
  # in sorted key order, so the output is stable. `attrs/1` escapes it.
  defp push_js(handler, value) do
    Phoenix.json_library().encode!([["push", %{"event" => handler, "value" => value}]])
  end

  defp style(_property, nil), do: nil
  defp style(property, n), do: "#{property}:#{length_value(n)}"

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
