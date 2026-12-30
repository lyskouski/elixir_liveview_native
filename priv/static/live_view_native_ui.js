// Browser hooks for LiveViewNative.UI.App: web hotkeys (`LvnHotkeys`,
// docs/adr/R-061.md), focus on screen switches (`LvnScreen`,
// docs/adr/R-063.md), which also replays screen transitions
// (docs/adr/R-016.md), the screen size report for adaptive layouts
// (`LvnEnvironment`, docs/adr/R-093.md), and keyboard support for the app
// structure widgets (`LvnTabs` and `LvnDrawer`, docs/adr/R-030.md).
//
// An ES module with no imports and no dependencies. Register all hooks in
// your LiveSocket:
//
//   import {Hooks as LvnUiHooks} from "../../deps/live_view_native/priv/static/live_view_native_ui.js"
//   let liveSocket = new LiveSocket("/live", Socket, {hooks: {...LvnUiHooks}})
//
// LvnScreen: LiveViewNative.UI.ScreenHost renders the current screen in
// `#lvn-screen` with a navigation counter in `data-lvn-nav`, and after a
// "back" the id of the widget that opened the screen in `data-lvn-focus`.
// When the counter changes, the hook focuses that widget, or the container
// when the widget is missing or disabled. It does nothing on page load, on
// renders that do not navigate, and on the first update after a reconnect.
// It moves focus at once and never waits for an animation, so it works the
// same with `prefers-reduced-motion`.
//
// LvnHotkeys: the server renders `aria-keyshortcuts` on every widget bound to an action
// (buttons, checkboxes, switches, radios, and the submit button of a form).
// On each key press the hook builds the WAI-ARIA string of the key, finds the
// first enabled element in its root whose `aria-keyshortcuts` holds it, and
// pushes the same message a click on that element sends, plus `lvn_hotkey`.
// It reads the DOM on every key press and caches nothing, so a remap applies
// as soon as LiveView patches the page.
//
// KEEP IN STEP WITH Elixir: `KEYS` must equal
// `LiveViewNative.UI.Action.Hotkey.keys/0`, and the modifier order must be
// that of `Hotkey.to_aria/1` (Control, Alt, Meta, Shift). The test
// `test/live_view_native/ui/hotkeys_js_test.exs` checks both.

const LETTERS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".split("")
const DIGITS = "0123456789".split("")
const FUNCTION_KEYS = Array.from({length: 24}, (_, i) => `F${i + 1}`)
const NAMED_KEYS = [
  "Enter", "Escape", "Tab", "Space", "Backspace", "Delete", "Insert", "Home", "End",
  "PageUp", "PageDown", "ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight"
]
const PUNCTUATION = ["`", "-", "=", "[", "]", "\\", ";", "'", ",", ".", "/"]

// The key names of `Hotkey.keys/0`, in the same order.
export const KEYS = [...LETTERS, ...DIGITS, ...FUNCTION_KEYS, ...NAMED_KEYS, ...PUNCTUATION]

const KEY_SET = new Set(KEYS)
const CHARACTER_KEYS = new Set([...LETTERS, ...DIGITS, ...PUNCTUATION])

const MODIFIER_KEYS = new Set([
  "Control", "Alt", "Meta", "Shift", "AltGraph", "CapsLock", "OS", "Fn"
])

// `event.code` → key name, used when `event.key` is not a key name, so that
// Shift+1 (`key: "!"`) and Alt+S on macOS (`key: "ß"`) still match.
const CODE_KEYS = (() => {
  const map = {
    Minus: "-", Equal: "=", BracketLeft: "[", BracketRight: "]", Backslash: "\\",
    Semicolon: ";", Quote: "'", Comma: ",", Period: ".", Slash: "/", Backquote: "`",
    Space: "Space"
  }
  for (const letter of LETTERS) map[`Key${letter}`] = letter
  for (const digit of DIGITS) map[`Digit${digit}`] = digit
  return map
})()

// Input types that do not take typed text, so single-character hotkeys work
// while they are focused.
const NON_TEXT_INPUT_TYPES = new Set([
  "checkbox", "radio", "button", "submit", "reset", "range", "color", "file", "image"
])

const TEXT_ROLES = new Set(["textbox", "searchbox", "combobox", "spinbutton"])

function keyName(event) {
  const key = event.key
  if (typeof key === "string") {
    if (key.length === 1 && /[a-z]/i.test(key)) return key.toUpperCase()
    if (KEY_SET.has(key) && key !== "Space") return key
  }
  const code = event.code
  if (typeof code === "string" && Object.prototype.hasOwnProperty.call(CODE_KEYS, code)) {
    return CODE_KEYS[code]
  }
  return null
}

/**
 * Returns the WAI-ARIA `aria-keyshortcuts` string of a KeyboardEvent-like
 * object (`"Control+S"`, `"Meta+Shift+Z"`), or `null` for a modifier key, an
 * AltGr character, or a key that is not in `KEYS`.
 */
export function hotkeyFromEvent(event) {
  if (!event || MODIFIER_KEYS.has(event.key)) return null
  // On Windows AltGr arrives as Ctrl+Alt; typing `@` must never match.
  if (typeof event.getModifierState === "function" && event.getModifierState("AltGraph")) {
    return null
  }
  const key = keyName(event)
  if (key === null) return null
  const parts = []
  if (event.ctrlKey) parts.push("Control")
  if (event.altKey) parts.push("Alt")
  if (event.metaKey) parts.push("Meta")
  if (event.shiftKey) parts.push("Shift")
  parts.push(key)
  return parts.join("+")
}

/**
 * Returns true when `el` takes typed text, so a single-character hotkey must
 * not fire while it has focus (WCAG 2.1.4).
 */
export function isTypingTarget(el) {
  if (!el) return false
  if (el.isContentEditable === true) return true
  const role = typeof el.getAttribute === "function" ? el.getAttribute("role") : null
  if (role && TEXT_ROLES.has(String(role).toLowerCase())) return true
  const tag = String(el.tagName || "").toLowerCase()
  if (tag === "textarea" || tag === "select") return true
  if (tag === "input") {
    const type = String(el.type || "text").toLowerCase()
    return !NON_TEXT_INPUT_TYPES.has(type)
  }
  return false
}

/**
 * Returns true for a WCAG 2.1.4 character key shortcut, the rule of
 * `Hotkey.single_character?/1`: no modifier or only Shift, and a letter,
 * digit or punctuation key. Takes a string from `hotkeyFromEvent`.
 */
export function isSingleCharacter(aria) {
  if (typeof aria !== "string" || aria === "") return false
  const parts = aria.split("+")
  const key = parts.pop()
  const modifiers = parts
  const onlyShift = modifiers.length === 0 || (modifiers.length === 1 && modifiers[0] === "Shift")
  return onlyShift && CHARACTER_KEYS.has(key)
}

// Keys that a focused form control uses for editing, moving the caret or
// changing its value (Backspace in a text field, arrows in a radio group or
// a range slider, Shift+Space while typing).
const EDITING_KEYS = new Set([
  "Space", "Backspace", "Delete", "Insert", "Home", "End", "PageUp", "PageDown",
  "ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight", "Enter", "Tab"
])

/**
 * Returns true for a hotkey with no modifier or only Shift whose key is an
 * editing or navigation key (`Backspace`, `ArrowLeft`, `Shift+Space`, ...).
 * Takes a string from `hotkeyFromEvent`.
 */
export function isEditingKey(aria) {
  if (typeof aria !== "string" || aria === "") return false
  const parts = aria.split("+")
  const key = parts.pop()
  const onlyShift = parts.length === 0 || (parts.length === 1 && parts[0] === "Shift")
  return onlyShift && EDITING_KEYS.has(key)
}

/**
 * Returns true when `el` uses editing and navigation keys itself: every
 * typing target, and every `input` (a radio group and a range slider move
 * with the arrow keys). Such keys then stay with the control (WCAG 2.1.1).
 */
export function ownsEditingKeys(el) {
  if (isTypingTarget(el)) return true
  return String((el && el.tagName) || "").toLowerCase() === "input"
}

function isDisabled(el) {
  return el.disabled === true || (typeof el.hasAttribute === "function" && el.hasAttribute("disabled"))
}

/**
 * Returns the command a click on `el` runs: its `phx-click`, or, for the
 * `<button type="submit">` of a Form, its form's `phx-submit`
 * (docs/adr/R-028.md, D7). Returns `null` when there is none.
 */
export function commandAttribute(el) {
  if (!el || typeof el.getAttribute !== "function") return null
  const click = el.getAttribute("phx-click")
  if (typeof click === "string" && click !== "") return click
  const tag = String(el.tagName || "").toLowerCase()
  const type = String(el.getAttribute("type") || "").toLowerCase()
  if (tag !== "button" || type !== "submit") return null
  const form = el.form || (typeof el.closest === "function" ? el.closest("form") : null)
  if (!form || typeof form.getAttribute !== "function") return null
  const submit = form.getAttribute("phx-submit")
  return typeof submit === "string" && submit !== "" ? submit : null
}

/**
 * Returns the selector of the first `["focus", {"to": selector}]` entry of
 * a LiveView JS command, or `null`. A Form's submit moves focus to its first
 * invalid field this way (docs/adr/R-028.md, D7).
 */
export function focusSelector(attr) {
  if (typeof attr !== "string" || !attr.trimStart().startsWith("[")) return null
  let commands
  try {
    commands = JSON.parse(attr)
  } catch (_error) {
    return null
  }
  if (!Array.isArray(commands)) return null
  const focus = commands.find((c) => Array.isArray(c) && c[0] === "focus" && c[1])
  return focus && typeof focus[1].to === "string" ? focus[1].to : null
}

function findTarget(root, aria) {
  if (!root || typeof root.querySelectorAll !== "function") return null
  for (const el of Array.from(root.querySelectorAll("[aria-keyshortcuts]"))) {
    const tokens = String(el.getAttribute("aria-keyshortcuts") || "").split(/\s+/)
    if (!tokens.includes(aria)) continue
    if (commandAttribute(el) === null) continue
    // `aria-disabled` is not `disabled`: the submit button of an invalid
    // Form stays a target, so the server records the blocked attempt.
    if (isDisabled(el)) continue
    return el
  }
  return null
}

/**
 * Handles one `keydown` for `hook` (an object with `el` and `pushEvent`).
 * Calls `preventDefault()` and `pushEvent` only for a key that matches an
 * enabled, bound element, so every other key keeps its normal behaviour.
 */
export function handleKeydown(hook, event) {
  if (!event || event.isComposing || event.repeat || event.defaultPrevented) return
  const aria = hotkeyFromEvent(event)
  if (aria === null) return
  if (isSingleCharacter(aria) && isTypingTarget(event.target)) return
  if (isEditingKey(aria) && ownsEditingKeys(event.target)) return
  const el = findTarget(hook.el, aria)
  if (el === null) return
  const message = pushFromAttribute(el, aria)
  if (message === null) return
  event.preventDefault()
  hook.pushEvent(message.event, message.payload)
  // The same focus move as a click: a blocked Form submit focuses the
  // first invalid field (docs/adr/R-028.md, D7).
  const selector = focusSelector(commandAttribute(el))
  if (selector !== null) {
    const doc = el.ownerDocument || globalThis.document
    let target = null
    try {
      target = doc && typeof doc.querySelector === "function" ? doc.querySelector(selector) : null
    } catch (_error) {
      // A selector the browser rejects moves no focus; the push is sent.
      target = null
    }
    if (target && typeof target.focus === "function") target.focus()
  }
}

/**
 * Returns `{event, payload}`, the message a click on `el` sends plus
 * `lvn_hotkey: aria`, or `null` when it can't be read. A `phx-click` that
 * starts with `[` is a LiveView JS command (checkboxes, switches and radios,
 * docs/adr/R-026.md): its first `push` gives the event and the payload. Any
 * other `phx-click` is a handler, sent with the element's
 * `phx-value-lvn_event` (`on_press` when it has none) and, when the element
 * has a `value` attribute (a Tab or a NavigationItem, docs/adr/R-030.md),
 * that `value`.
 */
export function pushFromAttribute(el, aria) {
  if (!el || typeof el.getAttribute !== "function") return null
  const click = commandAttribute(el)
  if (typeof click !== "string" || click === "") return null
  if (!click.trimStart().startsWith("[")) {
    const payload = {
      lvn_widget: el.getAttribute("phx-value-lvn_widget"),
      lvn_event: el.getAttribute("phx-value-lvn_event") || "on_press",
      lvn_hotkey: aria
    }
    if (typeof el.hasAttribute === "function" && el.hasAttribute("value")) {
      payload.value = el.getAttribute("value")
    }
    return {event: click, payload}
  }
  let commands
  try {
    commands = JSON.parse(click)
  } catch (_error) {
    return null
  }
  if (!Array.isArray(commands)) return null
  const push = commands.find((c) => Array.isArray(c) && c[0] === "push" && c[1])
  if (!push || typeof push[1].event !== "string") return null
  const value = push[1].value && typeof push[1].value === "object" ? push[1].value : {}
  return {event: push[1].event, payload: {...value, lvn_hotkey: aria}}
}

export const LvnHotkeys = {
  mounted() {
    this.onKeydown = (event) => handleKeydown(this, event)
    globalThis.window.addEventListener("keydown", this.onKeydown)
  },
  destroyed() {
    globalThis.window.removeEventListener("keydown", this.onKeydown)
  }
}

/**
 * Returns true when the user asked the system for reduced motion. `win` is
 * a Window-like object; a missing `matchMedia` counts as no preference.
 * `LvnScreen` uses it to skip replaying a screen transition (R-016);
 * focus never depends on it.
 */
export function prefersReducedMotion(win) {
  return !!(
    win &&
    typeof win.matchMedia === "function" &&
    win.matchMedia("(prefers-reduced-motion: reduce)").matches
  )
}

/**
 * Returns the element to focus after a screen switch: the element named by
 * the container's `data-lvn-focus` when it exists inside the container and
 * is not disabled, otherwise the container itself (WCAG 2.4.3).
 */
export function focusTarget(container) {
  const id = container.getAttribute("data-lvn-focus")
  if (id) {
    const doc = container.ownerDocument || globalThis.document
    const el = doc && typeof doc.getElementById === "function" ? doc.getElementById(id) : null
    if (el && el !== container && container.contains(el) && !isDisabled(el)) return el
  }
  return container
}

const TRANSITION = "lvn-transition"

/**
 * Replays the screen transition of `el` (docs/adr/R-016.md). A CSS
 * animation starts only when its class is added, and LiveView keeps the
 * same container across switches, so two navigations in a row with the
 * same transition would not animate again. Removes the `lvn-transition`
 * classes, forces a style flush and adds them back. Returns true when it
 * restarted, false when `el` has no transition class (nothing is touched).
 * Adds no listener: nothing waits for the animation to end.
 */
export function restartTransition(el) {
  if (!el || !el.classList) return false
  const names = Array.from(el.classList).filter(
    (c) => c === TRANSITION || c.startsWith(TRANSITION + "--")
  )
  if (names.length === 0) return false
  el.classList.remove(...names)
  void el.offsetWidth // forces a style flush so the re-added classes start a new animation
  el.classList.add(...names)
  return true
}

export const LvnScreen = {
  mounted() {
    // Record the counter only: focus is not taken on page load.
    this.nav = this.el.getAttribute("data-lvn-nav")
  },
  disconnected() {
    // A rejoin renders the counter from 0 again; that is not a navigation.
    this.resync = true
  },
  reconnected() {
    // LiveView calls this after the join patch. The join patch may not have
    // changed the counter (or the element), so `updated()` may not have
    // cleared the flag; clear it here, or the next real navigation would
    // be skipped and focus would fall to <body>.
    this.nav = this.el.getAttribute("data-lvn-nav")
    this.resync = false
  },
  updated() {
    const nav = this.el.getAttribute("data-lvn-nav")
    if (nav === this.nav) return
    this.nav = nav
    if (this.resync) {
      this.resync = false
      return
    }
    // Focus first and synchronously; never wait for the animation (R-063).
    focusTarget(this.el).focus()
    if (!prefersReducedMotion(globalThis.window)) restartTransition(this.el)
  }
}

// LvnEnvironment (docs/adr/R-093.md): LiveViewNative.UI.App renders a hidden,
// empty `#lvn-environment` element with this hook. It reports the width and
// the primary input type, so the server can choose one layout of every
// Adaptive widget. It listens only to three media queries, so it pushes on
// mount, on reconnect and when the width class or the input type changes,
// never on every resize and never by polling. After the reply it puts focus
// back when the layout switch dropped it to <body>.

const MEDIUM_QUERY = "(min-width: 600px)"
const EXPANDED_QUERY = "(min-width: 840px)"
const COARSE_QUERY = "(pointer: coarse)"

/** The media queries `LvnEnvironment` listens to, in order. */
export const ENVIRONMENT_QUERIES = [MEDIUM_QUERY, EXPANDED_QUERY, COARSE_QUERY]

// Elements that can take keyboard focus, used after a layout switch.
const FOCUSABLE =
  'a[href], button:not([disabled]), input:not([disabled]), select:not([disabled]), ' +
  'textarea:not([disabled]), [tabindex]:not([tabindex="-1"])'

function mediaMatches(win, query) {
  return !!(win && typeof win.matchMedia === "function" && win.matchMedia(query).matches)
}

/**
 * Returns the payload of `"lvn:environment"`: `{width, input}`, where `width`
 * is `win.innerWidth` in CSS pixels and `input` is `"touch"` when the primary
 * pointer is coarse, otherwise `"pointer"`.
 */
export function readEnvironment(win) {
  const width = win && typeof win.innerWidth === "number" ? win.innerWidth : 0
  return {width, input: mediaMatches(win, COARSE_QUERY) ? "touch" : "pointer"}
}

/**
 * Returns `"<width class>|<input>"` from the three media queries, for
 * example `"expanded|pointer"`. The hook pushes only when it changes.
 */
export function environmentKey(win) {
  const widthClass = mediaMatches(win, EXPANDED_QUERY)
    ? "expanded"
    : mediaMatches(win, MEDIUM_QUERY)
      ? "medium"
      : "compact"
  return `${widthClass}|${readEnvironment(win).input}`
}

/**
 * Returns what `restoreFocus` needs: the `id` of the focused element and the
 * `id` of its closest `.lvn-adaptive`, each `null` when missing.
 */
export function savedFocus(doc) {
  const el = doc ? doc.activeElement : null
  if (!el || el === doc.body) return {id: null, adaptiveId: null}
  const id = (typeof el.getAttribute === "function" && el.getAttribute("id")) || null
  const adaptive = typeof el.closest === "function" ? el.closest(".lvn-adaptive") : null
  const adaptiveId =
    (adaptive && typeof adaptive.getAttribute === "function" && adaptive.getAttribute("id")) ||
    null
  return {id, adaptiveId}
}

function canTakeFocus(el) {
  if (!el || typeof el.focus !== "function" || isDisabled(el)) return false
  return typeof el.matches === "function" ? el.matches(FOCUSABLE) : true
}

/**
 * Restores focus after a layout switch (WCAG 2.4.3). Does nothing unless
 * focus is on `<body>` (or nowhere). Then focuses the element with
 * `saved.id` when it exists, is enabled and can take focus; otherwise the
 * first focusable element inside the element with `saved.adaptiveId`.
 * Returns the focused element, or `null`.
 */
export function restoreFocus(doc, saved) {
  if (!doc || !saved) return null
  const active = doc.activeElement
  if (active && active !== doc.body) return null
  if (saved.id) {
    const el = doc.getElementById(saved.id)
    if (canTakeFocus(el)) {
      el.focus()
      return el
    }
  }
  if (saved.adaptiveId) {
    const container = doc.getElementById(saved.adaptiveId)
    const first =
      container && typeof container.querySelector === "function"
        ? container.querySelector(FOCUSABLE)
        : null
    if (first && typeof first.focus === "function") {
      first.focus()
      return first
    }
  }
  return null
}

export const LvnEnvironment = {
  mounted() {
    const win = globalThis.window
    this.lists = []
    this.onChange = () => {
      if (environmentKey(globalThis.window) !== this.key) this.report()
    }
    if (win && typeof win.matchMedia === "function") {
      for (const query of ENVIRONMENT_QUERIES) {
        const list = win.matchMedia(query)
        if (typeof list.addEventListener === "function") {
          list.addEventListener("change", this.onChange)
        } else if (typeof list.addListener === "function") {
          list.addListener(this.onChange)
        }
        this.lists.push(list)
      }
    }
    this.report()
  },
  reconnected() {
    // A rejoin mounts the LiveView again with the default environment.
    this.report()
  },
  destroyed() {
    for (const list of this.lists || []) {
      if (typeof list.removeEventListener === "function") {
        list.removeEventListener("change", this.onChange)
      } else if (typeof list.removeListener === "function") {
        list.removeListener(this.onChange)
      }
    }
    this.lists = []
  },
  report() {
    const win = globalThis.window
    this.key = environmentKey(win)
    const saved = savedFocus(globalThis.document)
    // LiveView applies the patch of the event before it calls the reply
    // callback, so the new layout is in the page here.
    this.pushEvent("lvn:environment", readEnvironment(win), () =>
      restoreFocus(globalThis.document, saved)
    )
  }
}

// LvnTabs (docs/adr/R-030.md, D8): on the `role="tablist"` element of a
// TabBar. The server writes `tabindex="0"` on every enabled tab, so with JS
// off each tab is a Tab stop. The hook keeps one Tab stop (the selected tab)
// and moves focus with the arrow keys, Home and End (WAI-ARIA tabs pattern,
// manual activation). It never pushes: Enter and Space click the native
// `<button>`, which selects the tab.

function tabsOf(el) {
  if (!el || typeof el.querySelectorAll !== "function") return []
  return Array.from(el.querySelectorAll('[role="tab"]'))
}

/**
 * Returns the tab that `key` moves focus to from `current`, or `null` when
 * the key is not handled or no enabled tab exists. `ArrowRight` and
 * `ArrowLeft` move to the next and previous enabled tab and wrap; with
 * `rtl` true the two are swapped. `Home` and `End` go to the first and last
 * enabled tab. Disabled tabs are skipped.
 */
export function tabsKeyTarget(tabs, current, key, rtl) {
  const enabled = Array.from(tabs || []).filter((t) => !isDisabled(t))
  if (enabled.length === 0) return null
  if (key === "Home") return enabled[0]
  if (key === "End") return enabled[enabled.length - 1]
  if (key !== "ArrowRight" && key !== "ArrowLeft") return null
  const forward = (key === "ArrowRight") !== !!rtl
  const index = enabled.indexOf(current)
  if (index === -1) return forward ? enabled[0] : enabled[enabled.length - 1]
  const step = forward ? 1 : -1
  return enabled[(index + step + enabled.length) % enabled.length]
}

/**
 * Gives one enabled tab of the tablist `el` `tabindex="0"` and every other
 * tab `tabindex="-1"`. The kept tab is `focused` when it is an enabled tab
 * of `el`, else the focused tab of the document, else the selected enabled
 * tab, else the first enabled tab. Returns the kept tab, or `null`.
 */
export function applyRovingTabindex(el, focused) {
  const tabs = tabsOf(el)
  const enabled = tabs.filter((t) => !isDisabled(t))
  const doc = el && (el.ownerDocument || globalThis.document)
  const active = focused !== undefined ? focused : doc ? doc.activeElement : null
  const keep =
    (enabled.includes(active) && active) ||
    enabled.find((t) => t.getAttribute("aria-selected") === "true") ||
    enabled[0] ||
    null
  for (const tab of tabs) {
    if (tab === keep) tab.setAttribute("tabindex", "0")
    else if (isDisabled(tab)) tab.removeAttribute("tabindex")
    else tab.setAttribute("tabindex", "-1")
  }
  return keep
}

function isRtl(el) {
  const win = globalThis.window
  if (!win || typeof win.getComputedStyle !== "function") return false
  return win.getComputedStyle(el).direction === "rtl"
}

/**
 * Handles one `keydown` on the tablist of `hook` (an object with `el`).
 * Moves focus and the roving tabindex and calls `preventDefault()` for the
 * arrow keys, Home and End with no modifier; ignores every other key.
 * Pushes nothing.
 */
export function handleTabsKeydown(hook, event) {
  if (!event || event.defaultPrevented || event.isComposing) return
  if (event.ctrlKey || event.altKey || event.metaKey || event.shiftKey) return
  const tabs = tabsOf(hook.el)
  const current = tabs.find((t) => t === event.target) || null
  if (current === null) return
  const target = tabsKeyTarget(tabs, current, event.key, isRtl(hook.el))
  if (target === null) return
  event.preventDefault()
  applyRovingTabindex(hook.el, target)
  target.focus()
}

export const LvnTabs = {
  mounted() {
    this.onKeydown = (event) => handleTabsKeydown(this, event)
    this.el.addEventListener("keydown", this.onKeydown)
    applyRovingTabindex(this.el)
  },
  updated() {
    // A server patch writes `tabindex="0"` on every enabled tab again.
    applyRovingTabindex(this.el)
  },
  destroyed() {
    this.el.removeEventListener("keydown", this.onKeydown)
  }
}

// LvnDrawer (docs/adr/R-030.md, D8): on the `<nav class="lvn-drawer">` of an
// open Drawer. The server renders the drawer only while it is open, so
// `mounted()` means "opened" and `destroyed()` means "closed". On open it
// focuses the current item, else the first enabled item. Escape sends the
// close button's message. On close it puts focus back on the opener named
// by `data-lvn-opener`, but only when focus was lost. There is no focus
// trap: Tab and Shift+Tab are never handled.

/**
 * Returns the item of the drawer `el` to focus when it opens: the enabled
 * item with `aria-current="page"`, else the first enabled item, else `null`.
 */
export function drawerFocusTarget(el) {
  if (!el || typeof el.querySelectorAll !== "function") return null
  const items = Array.from(el.querySelectorAll(".lvn-nav-item")).filter((i) => !isDisabled(i))
  return items.find((i) => i.getAttribute("aria-current") === "page") || items[0] || null
}

/**
 * Returns `{event, payload}`, the message of the close button of the drawer
 * `el` with `lvn_event: "on_close"`, or `null` when it has no `phx-click`.
 */
export function drawerCloseMessage(el) {
  const close =
    el && typeof el.querySelector === "function" ? el.querySelector(".lvn-drawer__close") : null
  if (!close) return null
  const click = close.getAttribute("phx-click")
  if (typeof click !== "string" || click === "" || click.trimStart().startsWith("[")) return null
  return {
    event: click,
    payload: {lvn_widget: close.getAttribute("phx-value-lvn_widget"), lvn_event: "on_close"}
  }
}

/**
 * Handles one `keydown` inside the drawer of `hook` (an object with `el` and
 * `pushEvent`). Escape calls `preventDefault()` and pushes the close
 * message; every other key, Tab included, is left alone.
 */
export function handleDrawerKeydown(hook, event) {
  if (!event || event.defaultPrevented || event.isComposing || event.key !== "Escape") return
  const message = drawerCloseMessage(hook.el)
  if (message === null) return
  event.preventDefault()
  hook.pushEvent(message.event, message.payload)
}

/**
 * Focuses the element with id `openerId` after the drawer closed, when focus
 * was lost (`activeElement` is missing, `<body>` or no longer in the page)
 * and the opener exists and is enabled. Returns the focused element, or
 * `null` when focus was left where it was.
 */
export function restoreOpenerFocus(doc, openerId) {
  if (!doc || !openerId) return null
  const active = doc.activeElement
  const lost = !active || active === doc.body || active.isConnected === false
  if (!lost) return null
  const opener = doc.getElementById(openerId)
  if (!opener || typeof opener.focus !== "function" || isDisabled(opener)) return null
  opener.focus()
  return opener
}

export const LvnDrawer = {
  mounted() {
    this.opener = this.el.getAttribute("data-lvn-opener")
    this.onKeydown = (event) => handleDrawerKeydown(this, event)
    this.el.addEventListener("keydown", this.onKeydown)
    const target = drawerFocusTarget(this.el)
    if (target) target.focus()
  },
  updated() {
    this.opener = this.el.getAttribute("data-lvn-opener")
  },
  destroyed() {
    // The element is gone, so its listener goes with it.
    restoreOpenerFocus(globalThis.document, this.opener)
  }
}

export const Hooks = {LvnHotkeys, LvnScreen, LvnEnvironment, LvnTabs, LvnDrawer}
