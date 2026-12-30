// Browser hooks for LiveViewNative.UI.App: web hotkeys (`LvnHotkeys`,
// docs/adr/R-061.md), focus on screen switches (`LvnScreen`,
// docs/adr/R-063.md), which also replays screen transitions
// (docs/adr/R-016.md), the screen size report for adaptive layouts
// (`LvnEnvironment`, docs/adr/R-093.md), keyboard support for the app
// structure widgets (`LvnTabs` and `LvnDrawer`, docs/adr/R-030.md), and the
// overlays (`LvnDialog`, `LvnSnackbar` and `LvnTooltip`, docs/adr/R-031.md),
// and focus when an AnimatedSwitcher swaps its child (`LvnSwitcher`,
// docs/adr/R-033.md).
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

// The open modal overlays (docs/adr/R-031.md): a Dialog or BottomSheet.
const OPEN_MODAL = "dialog.lvn-dialog[open], dialog.lvn-sheet[open]"

/**
 * Returns true when a Dialog or BottomSheet is open in the document of
 * `el` and `el` is outside it, so the page behind is inert and a hotkey must
 * not reach `el` (docs/adr/R-031.md, D8).
 */
export function outsideOpenModal(el) {
  if (!el) return false
  const doc = el.ownerDocument || globalThis.document
  const modal = doc && typeof doc.querySelector === "function" ? doc.querySelector(OPEN_MODAL) : null
  if (!modal) return false
  return !(modal === el || (typeof modal.contains === "function" && modal.contains(el)))
}

/**
 * Returns whether `el` is inside an `inert` subtree (or is inert itself),
 * for example a hidden `AnimatedOpacity`. Such an element is invisible to
 * screen readers and cannot take focus, so a hotkey must not reach it
 * either (docs/adr/R-033.md, D7).
 */
export function insideInert(el) {
  if (!el || typeof el.closest !== "function") return false
  return el.closest("[inert]") !== null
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
    // Behind an open modal the page is inert (docs/adr/R-031.md, D8).
    if (outsideOpenModal(el)) continue
    // Hidden content is inert too (docs/adr/R-033.md, D7).
    if (insideInert(el)) continue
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

// LvnSwitcher (docs/adr/R-033.md, D6): an AnimatedSwitcher renders its child
// inside a wrapper whose id changes with the child's id, and writes the
// child's id in `data-lvn-child`. When the server swaps the child, LiveView
// removes the old wrapper, and with it the focused element, if focus was
// there. The hook records before the patch whether focus was inside the
// switcher, and after it moves focus at once to the new child. It never
// waits for the fade: no timer and no animation event.

/**
 * Returns where focus goes after the child of `switcher` changed to the one
 * with id `key`: the first focusable element inside that child's wrapper,
 * otherwise `switcher` itself (it has `tabindex="-1"`).
 */
export function switcherFocusTarget(switcher, key) {
  const doc = switcher.ownerDocument || globalThis.document
  const switcherId = switcher.getAttribute("id")
  const wrapper =
    key && switcherId && doc && typeof doc.getElementById === "function"
      ? doc.getElementById(`${switcherId}--${key}`)
      : null
  if (wrapper && wrapper !== switcher && switcher.contains(wrapper)) {
    const first = typeof wrapper.querySelector === "function" ? wrapper.querySelector(FOCUSABLE) : null
    if (canTakeFocus(first)) return first
  }
  return switcher
}

function activeElementOf(el) {
  const doc = el.ownerDocument || globalThis.document
  return doc ? doc.activeElement : null
}

export const LvnSwitcher = {
  mounted() {
    this.key = this.el.getAttribute("data-lvn-child")
    this.hadFocus = false
  },
  beforeUpdate() {
    const active = activeElementOf(this.el)
    const doc = this.el.ownerDocument || globalThis.document
    this.hadFocus = !!active && active !== (doc && doc.body) && this.el.contains(active)
  },
  updated() {
    const key = this.el.getAttribute("data-lvn-child")
    const changed = key !== this.key
    const hadFocus = this.hadFocus
    this.key = key
    this.hadFocus = false
    if (!changed || !hadFocus) return
    const active = activeElementOf(this.el)
    const doc = this.el.ownerDocument || globalThis.document
    // Focus survived the patch (it was on the switcher itself): leave it.
    if (active && active !== (doc && doc.body) && this.el.contains(active)) return
    switcherFocusTarget(this.el, key).focus()
  },
  reconnected() {
    // A rejoin may render the same child again; that is not a switch.
    this.key = this.el.getAttribute("data-lvn-child")
    this.hadFocus = false
  }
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

// LvnDialog (docs/adr/R-031.md, D8): on the `<dialog>` of an open Dialog or
// BottomSheet. The server renders the dialog only while it is open, and
// renders it with `open` (LiveView 1.0 would otherwise drop an attribute
// set only on the client). `mounted()` closes it and opens it again with
// `showModal()`, so the page behind is inert and the dialog is in the top
// layer. Focus goes to the first enabled action, else the close button,
// else the dialog. `showModal()` keeps Tab and Shift+Tab inside, with no
// custom trap. Escape (the `cancel` close request) sends the close button's `on_dismiss` when the dialog is
// dismissible, and never closes it on the client: the server decides. On
// close focus goes back to the opener, else to the element focused before.

function hasClass(el, name) {
  if (!el || typeof el.getAttribute !== "function") return false
  return String(el.getAttribute("class") || "").split(/\s+/).includes(name)
}

function queryAll(el, selector) {
  if (!el || typeof el.querySelectorAll !== "function") return []
  return Array.from(el.querySelectorAll(selector))
}

function queryOne(el, selector) {
  return el && typeof el.querySelector === "function" ? el.querySelector(selector) : null
}

/**
 * Returns `{event, payload}`, the message of the close button `button`
 * (`phx-click` with `phx-value-lvn_widget`) with `lvn_event`, or `null`
 * when it has no plain `phx-click`.
 */
function buttonMessage(button, lvnEvent) {
  if (!button || typeof button.getAttribute !== "function") return null
  const click = button.getAttribute("phx-click")
  if (typeof click !== "string" || click === "" || click.trimStart().startsWith("[")) return null
  return {
    event: click,
    payload: {lvn_widget: button.getAttribute("phx-value-lvn_widget"), lvn_event: lvnEvent}
  }
}

/**
 * Returns the element of the open dialog `el` to focus when it opens: the
 * first enabled `.lvn-dialog__action`, else the enabled close button, else
 * `el` itself (WCAG 2.4.3).
 */
export function dialogFocusTarget(el) {
  const action = queryAll(el, ".lvn-dialog__action").find((a) => !isDisabled(a))
  if (action) return action
  const close = queryOne(el, ".lvn-dialog__close")
  if (close && !isDisabled(close)) return close
  return el || null
}

/**
 * Returns `{event, payload}`, the `on_dismiss` message of the dialog `el`,
 * or `null` when it is not dismissible (`data-lvn-dismissible` is not
 * `"true"`) or its close button is unbound.
 */
export function dismissMessage(el) {
  if (!el || typeof el.getAttribute !== "function") return null
  if (el.getAttribute("data-lvn-dismissible") !== "true") return null
  return buttonMessage(queryOne(el, ".lvn-dialog__close"), "on_dismiss")
}

/**
 * Handles the `cancel` close request (Escape, or the back gesture of a
 * WebView) of the dialog of `hook` (an object with `el` and `pushEvent`).
 * Always calls `preventDefault()`, so the client never closes the dialog,
 * then pushes `on_dismiss` when the dialog is dismissible. Returns true
 * when it pushed.
 */
export function handleDialogCancel(hook, event) {
  if (event && typeof event.preventDefault === "function") event.preventDefault()
  const message = dismissMessage(hook && hook.el)
  if (message === null) return false
  hook.pushEvent(message.event, message.payload)
  return true
}

/**
 * Opens the dialog `el` as a modal: `close()` first when the server
 * rendered it `open`, then `showModal()`. Returns true when `showModal()`
 * ran. Without `showModal()` (an old WebView) the dialog stays shown in
 * place and every button still works.
 */
export function openModal(el) {
  if (!el || typeof el.showModal !== "function") return false
  if (el.open && typeof el.close === "function") el.close()
  try {
    el.showModal()
    return true
  } catch (_error) {
    return false
  }
}

/**
 * Handles the `close` event of the dialog of `hook`. The hook's own
 * `close()` in `openModal/1` fires it after `showModal()`, when the dialog
 * is open again: nothing to do. When the browser closed a dialog that the
 * server still renders (a close watcher), it is opened again, and
 * `on_dismiss` is sent when dismissible. Returns true when it reopened.
 */
export function handleDialogClose(hook) {
  const el = hook && hook.el
  if (!el || el.isConnected === false || el.open) return false
  openModal(el)
  const message = dismissMessage(el)
  if (message !== null) hook.pushEvent(message.event, message.payload)
  return true
}

/**
 * Restores focus after the dialog closed, only when focus was lost: to the
 * opener `openerId` (`restoreOpenerFocus`), else to `saved`, the element
 * focused before the dialog opened, when it is still in the page and
 * enabled. Returns the focused element, or `null`.
 */
export function restoreDialogFocus(doc, openerId, saved) {
  if (!doc) return null
  const opener = restoreOpenerFocus(doc, openerId)
  if (opener) return opener
  const active = doc.activeElement
  const lost = !active || active === doc.body || active.isConnected === false
  if (!lost) return null
  if (!saved || saved === doc.body || saved.isConnected === false) return null
  if (typeof saved.focus !== "function" || isDisabled(saved)) return null
  saved.focus()
  return saved
}

export const LvnDialog = {
  mounted() {
    const doc = globalThis.document
    this.saved = doc ? doc.activeElement : null
    this.opener = this.el.getAttribute("data-lvn-opener")
    openModal(this.el)
    const target = dialogFocusTarget(this.el)
    if (target === this.el) this.el.setAttribute("tabindex", "-1")
    if (target && typeof target.focus === "function") target.focus()
    // Escape and the back gesture arrive as `cancel`; `showModal()` keeps
    // Tab inside and makes the page behind inert, so no keydown handler.
    this.onCancel = (event) => handleDialogCancel(this, event)
    this.onClose = () => handleDialogClose(this)
    this.el.addEventListener("cancel", this.onCancel)
    this.el.addEventListener("close", this.onClose)
  },
  updated() {
    this.opener = this.el.getAttribute("data-lvn-opener")
    // A patch that dropped `open` closed the modal; the server still shows it.
    if (!this.el.open) openModal(this.el)
  },
  destroyed() {
    restoreDialogFocus(globalThis.document, this.opener, this.saved)
  }
}

// LvnSnackbar (docs/adr/R-031.md, D8): on the `role="status"` region of a
// Snackbar, which is in the page also while closed. It never moves focus.
// When the snackbar is open and has `data-lvn-duration`, a timer sends the
// close button's `on_dismiss` when the time is up. The timer pauses while
// the pointer or the keyboard focus is inside and starts again from the
// full duration when both left. When the time is up while a modal is open
// (the snackbar is inert behind it), it starts again instead. Escape
// inside sends `on_dismiss` too.

/**
 * Returns `{event, payload}`, the `on_dismiss` message of the snackbar
 * `el`'s close button, or `null`.
 */
export function snackbarDismissMessage(el) {
  return buttonMessage(queryOne(el, ".lvn-snackbar__close"), "on_dismiss")
}

/**
 * Returns the timer of the snackbar `el`. `clock` has `setTimeout` and
 * `clearTimeout`. `start(onEnd)` (re)starts it from the full duration when
 * the snackbar is open, has a duration and is not paused; otherwise it
 * stops. `pointer(inside)` and `focus(inside)` pause it while either is
 * true and restart it when both are false. `running()` tells whether a
 * timeout is pending; `stop()` clears it.
 */
export function snackbarTimer(el, clock) {
  const state = {pointer: false, focus: false, handle: null, onEnd: null}
  const timers = clock || globalThis

  function duration() {
    const raw = el && typeof el.getAttribute === "function" ? el.getAttribute("data-lvn-duration") : null
    const ms = Number(raw)
    return raw !== null && Number.isFinite(ms) && ms > 0 ? ms : null
  }

  function stop() {
    if (state.handle !== null) timers.clearTimeout(state.handle)
    state.handle = null
  }

  function start(onEnd) {
    if (typeof onEnd === "function") state.onEnd = onEnd
    stop()
    const ms = duration()
    if (ms === null || !hasClass(el, "lvn-snackbar--open")) return
    if (state.pointer || state.focus) return
    state.handle = timers.setTimeout(() => {
      state.handle = null
      if (state.onEnd) state.onEnd()
    }, ms)
  }

  function pause(key, inside) {
    state[key] = !!inside
    if (state.pointer || state.focus) stop()
    else if (state.handle === null) start()
  }

  return {
    start,
    stop,
    pointer: (inside) => pause("pointer", inside),
    focus: (inside) => pause("focus", inside),
    running: () => state.handle !== null
  }
}

/**
 * What the timer of the snackbar of `hook` does when the time is up:
 * pushes `on_dismiss`, or, while a modal is open, starts again. Returns
 * true when it pushed.
 */
export function snackbarTimeUp(hook) {
  if (outsideOpenModal(hook.el)) {
    hook.timer.start()
    return false
  }
  const message = snackbarDismissMessage(hook.el)
  if (message === null) return false
  hook.pushEvent(message.event, message.payload)
  return true
}

/**
 * Handles one `keydown` inside the snackbar of `hook`: Escape calls
 * `preventDefault()` and pushes `on_dismiss`. Focus is never moved.
 */
export function handleSnackbarKeydown(hook, event) {
  if (!event || event.defaultPrevented || event.isComposing || event.key !== "Escape") return
  const message = snackbarDismissMessage(hook.el)
  if (message === null) return
  event.preventDefault()
  hook.pushEvent(message.event, message.payload)
}

function snackbarKey(el) {
  const message = queryOne(el, ".lvn-snackbar__message")
  const text = message && typeof message.textContent === "string" ? message.textContent : ""
  return `${hasClass(el, "lvn-snackbar--open")}|${text}`
}

export const LvnSnackbar = {
  mounted() {
    this.timer = snackbarTimer(this.el, globalThis)
    this.key = snackbarKey(this.el)
    this.onPointerEnter = () => this.timer.pointer(true)
    this.onPointerLeave = () => this.timer.pointer(false)
    this.onFocusIn = () => this.timer.focus(true)
    this.onFocusOut = (event) => {
      const next = event && event.relatedTarget
      if (!(next && typeof this.el.contains === "function" && this.el.contains(next))) {
        this.timer.focus(false)
      }
    }
    this.onKeydown = (event) => handleSnackbarKeydown(this, event)
    this.el.addEventListener("pointerenter", this.onPointerEnter)
    this.el.addEventListener("pointerleave", this.onPointerLeave)
    this.el.addEventListener("focusin", this.onFocusIn)
    this.el.addEventListener("focusout", this.onFocusOut)
    this.el.addEventListener("keydown", this.onKeydown)
    this.timer.start(() => snackbarTimeUp(this))
  },
  updated() {
    // A new message, or opening or closing, starts the timer from the full
    // duration again (or stops it).
    const key = snackbarKey(this.el)
    if (key === this.key) return
    this.key = key
    this.timer.start()
  },
  destroyed() {
    this.timer.stop()
  }
}

// LvnTooltip (docs/adr/R-031.md, D8): on the `<span class="lvn-tooltip">` of
// a Tooltip. In automatic mode (`data-lvn-mode="auto"`) it shows the bubble
// while the child has hover or focus, after a long press on touch, and while
// the pointer is over the bubble itself; it hides it when they all left and
// on Escape, which moves neither focus nor the pointer (WCAG 1.4.13). In
// server mode it never shows or hides the bubble: Escape sends `on_dismiss`
// (the handler in `data-lvn-dismiss`), and the server decides.

// How long a touch is held before it is a long press. Shared with the
// GestureDetector below (docs/adr/R-034.md, D7).
export const LONG_PRESS_MS = 500

/**
 * Returns the controller of the tooltip `el`. `clock` has `setTimeout` and
 * `clearTimeout` for the long press. The methods take what the hook's
 * listeners see: `hover(part, inside)` with part `"child"` or `"bubble"`,
 * `focus(inside)`, `pointerDown(event)`, `pointerUp()` and
 * `escape(event, hook)`. `visible()` tells whether the bubble is shown.
 */
export function tooltipController(el, clock) {
  const timers = clock || globalThis
  const bubble = queryOne(el, ".lvn-tooltip__bubble")
  const server = el && el.getAttribute("data-lvn-mode") === "server"
  const state = {child: false, bubble: false, focus: false, long: false, dismissed: false, press: null}

  function visible() {
    return !!bubble && !bubble.hasAttribute("hidden")
  }

  function engaged() {
    return state.child || state.bubble || state.focus || state.long
  }

  function update() {
    if (server || !bubble) return
    // Once every reason to show it is gone, a later hover or focus shows it again.
    if (!engaged()) state.dismissed = false
    const show = engaged() && !state.dismissed
    if (show && !visible()) bubble.removeAttribute("hidden")
    if (!show && visible()) bubble.setAttribute("hidden", "")
  }

  function clearPress() {
    if (state.press !== null) timers.clearTimeout(state.press)
    state.press = null
  }

  return {
    bubble,
    server,
    visible,
    hover(part, inside) {
      state[part === "bubble" ? "bubble" : "child"] = !!inside
      if (inside) state.dismissed = false
      update()
    },
    focus(inside) {
      state.focus = !!inside
      if (!inside) state.long = false
      update()
    },
    pointerDown(event) {
      clearPress()
      if (state.long) {
        // A second press on the child closes a tooltip a long press opened.
        state.long = false
        update()
        return
      }
      if (!event || event.pointerType !== "touch") return
      state.press = timers.setTimeout(() => {
        state.press = null
        state.long = true
        state.dismissed = false
        update()
      }, LONG_PRESS_MS)
    },
    pointerUp() {
      clearPress()
    },
    escape(event, hook) {
      if (!event || event.key !== "Escape" || event.defaultPrevented) return false
      // Behind an open modal the tooltip is inert: its Escape belongs to the
      // modal, whose `cancel` must not be prevented (docs/adr/R-031.md, D8).
      if (outsideOpenModal(el)) return false
      if (server) {
        if (!visible() || !engaged()) return false
        const handler = el.getAttribute("data-lvn-dismiss")
        if (!handler) return false
        event.preventDefault()
        hook.pushEvent(handler, {lvn_widget: el.getAttribute("id"), lvn_event: "on_dismiss"})
        return true
      }
      if (!visible()) return false
      event.preventDefault()
      state.dismissed = true
      state.long = false
      update()
      return true
    }
  }
}

export const LvnTooltip = {
  mounted() {
    this.tip = tooltipController(this.el, globalThis)
    const bubble = this.tip.bubble
    const first = this.el.firstElementChild
    this.child = first && first !== bubble ? first : null
    this.listeners = []
    const on = (target, type, fn) => {
      if (!target || typeof target.addEventListener !== "function") return
      target.addEventListener(type, fn)
      this.listeners.push([target, type, fn])
    }
    on(this.child, "pointerenter", () => this.tip.hover("child", true))
    on(this.child, "pointerleave", () => this.tip.hover("child", false))
    on(bubble, "pointerenter", () => this.tip.hover("bubble", true))
    on(bubble, "pointerleave", () => this.tip.hover("bubble", false))
    on(this.el, "focusin", () => this.tip.focus(true))
    on(this.el, "focusout", (event) => {
      const next = event && event.relatedTarget
      if (!(next && typeof this.el.contains === "function" && this.el.contains(next))) {
        this.tip.focus(false)
      }
    })
    on(this.child, "pointerdown", (event) => this.tip.pointerDown(event))
    on(this.child, "pointerup", () => this.tip.pointerUp())
    on(this.child, "pointercancel", () => this.tip.pointerUp())
    // Escape also works while only the pointer is over the child or bubble.
    on(globalThis.window, "keydown", (event) => this.tip.escape(event, this))
  },
  destroyed() {
    for (const [target, type, fn] of this.listeners || []) target.removeEventListener(type, fn)
    this.listeners = []
  }
}

// LvnGesture (docs/adr/R-034.md, D7): on the root `<div>` of a
// GestureDetector. It recognizes tap, double tap, long press and swipes on
// the surface (`.lvn-gesture-detector__surface`) with Pointer Events, so
// mouse, pen and touch share one path, and sends Enter and Space on a
// `role="button"` surface as `on_tap`. Each push is `{lvn_widget,
// lvn_event}` to the handler in the root's `data-lvn-on-<event>` attribute,
// the wire format of docs/adr/R-009.md. Nothing is sent on pointer down
// (WCAG 2.5.2). The part buttons are plain `phx-click` buttons; the hook
// never listens on them.
//
// The tap surface keeps its `phx-click`, so a screen reader's synthetic
// click and `el.click()` still send `on_tap`. A `click` that ends a pointer
// sequence the hook watched is stopped instead, because the hook already
// decided what that sequence was (a tap, possibly held for a double tap, a
// swipe or a long press). LiveView 1.0 listens for `click` on `window` in
// the bubble phase (`bindClick` in live_socket.js), so stopping it on the
// surface keeps it from LiveView (ADR R-034, assumption 1, verified).

export const TAP_SLOP_PX = 10
export const TAP_MAX_MS = 500
export const DOUBLE_TAP_MS = 300
export const DOUBLE_TAP_SLOP_PX = 30
export const SWIPE_MIN_PX = 48
export const SWIPE_MAX_MS = 1000

const defaultClock = {
  now: () => Date.now(),
  setTimeout: (fn, ms) => globalThis.setTimeout(fn, ms),
  clearTimeout: (id) => globalThis.clearTimeout(id)
}

function gestureAttribute(event) {
  return "data-lvn-" + String(event).replace(/_/g, "-")
}

/**
 * Returns `{event, payload}`, the push of `event` (for example
 * `"on_swipe_left"`) for the GestureDetector root `el`: the handler from its
 * `data-lvn-on-*` attribute and `{lvn_widget: id, lvn_event: event}`, or
 * `null` when the event has no handler.
 */
export function gestureMessage(el, event) {
  if (!el || typeof el.getAttribute !== "function") return null
  const handler = el.getAttribute(gestureAttribute(event))
  if (typeof handler !== "string" || handler === "") return null
  return {event: handler, payload: {lvn_widget: el.getAttribute("id"), lvn_event: event}}
}

/**
 * Returns whether the GestureDetector root `el` may send `event` now: the
 * detector is not disabled, `event` is in `data-lvn-gestures` (bound and
 * enabled), its part button is not `disabled`, and `el` is neither inside an
 * inert subtree nor behind an open modal.
 */
export function gestureEnabled(el, event) {
  if (!el || typeof el.getAttribute !== "function") return false
  if (hasClass(el, "lvn-gesture-detector--disabled")) return false
  const list = String(el.getAttribute("data-lvn-gestures") || "").split(/\s+/)
  if (!list.includes(event)) return false
  if (typeof el.querySelector === "function") {
    const part = el.querySelector(`.lvn-gesture-detector__action[data-lvn-gesture="${event}"]`)
    if (part && isDisabled(part)) return false
  }
  if (insideInert(el)) return false
  if (outsideOpenModal(el)) return false
  return true
}

/**
 * Returns the gesture recognizer of the GestureDetector root `el`. `clock`
 * has `now()`, `setTimeout` and `clearTimeout`; `hook` has `pushEvent`. The
 * methods take the DOM events the hook's surface listeners see:
 * `pointerDown`, `pointerMove`, `pointerUp`, `pointerCancel`, `click`,
 * `contextMenu`, `keyDown` and `keyUp`. `destroy()` clears every timer, and
 * `pending()` tells how many are running.
 */
export function gestureRecognizer(el, clock, hook) {
  const timers = clock || defaultClock
  const now = () => (typeof timers.now === "function" ? timers.now() : Date.now())
  const surface = queryOne(el, ".lvn-gesture-detector__surface")
  const state = {down: null, long: null, tap: null, held: null, watched: false, space: false}

  function send(event) {
    if (!gestureEnabled(el, event)) return
    const message = gestureMessage(el, event)
    if (message !== null && hook && typeof hook.pushEvent === "function") {
      hook.pushEvent(message.event, message.payload)
    }
  }

  function clearLong() {
    if (state.long !== null) timers.clearTimeout(state.long)
    state.long = null
  }

  function clearTap() {
    if (state.tap !== null) timers.clearTimeout(state.tap)
    state.tap = null
    state.held = null
  }

  function cancel() {
    clearLong()
    clearTap()
    state.down = null
  }

  function tap(x, y) {
    if (!gestureEnabled(el, "on_double_tap")) {
      send("on_tap")
      return
    }
    const held = state.held
    if (held !== null && Math.hypot(x - held.x, y - held.y) <= DOUBLE_TAP_SLOP_PX) {
      clearTap()
      send("on_double_tap")
      return
    }
    // A first tap, or a second one too far from the first: the earlier
    // tap is sent now, and this one waits for a second tap.
    if (held !== null) {
      clearTap()
      send("on_tap")
    }
    state.held = {x, y}
    state.tap = timers.setTimeout(() => {
      state.tap = null
      state.held = null
      send("on_tap")
    }, DOUBLE_TAP_MS)
  }

  function swipeEvent(dx, dy) {
    const ax = Math.abs(dx)
    const ay = Math.abs(dy)
    if (ax >= ay && ax >= SWIPE_MIN_PX) return dx < 0 ? "on_swipe_left" : "on_swipe_right"
    if (ay > ax && ay >= SWIPE_MIN_PX) return dy < 0 ? "on_swipe_up" : "on_swipe_down"
    return null
  }

  return {
    surface,
    pending() {
      return (state.long !== null ? 1 : 0) + (state.tap !== null ? 1 : 0)
    },
    pointerDown(event) {
      if (!event) return
      // One pointer at a time: a second pointer cancels the sequence. A new
      // press of the same pointer means its `pointerup` was lost (for
      // example released outside the window), so the stale sequence is
      // dropped and this press starts a new one.
      if (event.isPrimary === false || (state.down !== null && event.pointerId !== state.down.id)) {
        cancel()
        return
      }
      if (state.down !== null) {
        clearLong()
        state.down = null
      }
      if (typeof event.button === "number" && event.button !== 0) return
      state.watched = true
      state.down = {
        id: event.pointerId,
        type: event.pointerType,
        x: event.clientX,
        y: event.clientY,
        t: now()
      }
      if (surface && typeof surface.setPointerCapture === "function" && event.pointerId !== undefined) {
        try {
          surface.setPointerCapture(event.pointerId)
        } catch (_error) {
          // A pointer that is already gone cannot be captured.
        }
      }
      if (gestureEnabled(el, "on_long_press")) {
        state.long = timers.setTimeout(() => {
          state.long = null
          state.down = null
          send("on_long_press")
        }, LONG_PRESS_MS)
      }
    },
    pointerMove(event) {
      const down = state.down
      if (!event || down === null || event.pointerId !== down.id) return
      if (Math.hypot(event.clientX - down.x, event.clientY - down.y) > TAP_SLOP_PX) clearLong()
    },
    pointerUp(event) {
      const down = state.down
      if (!event || down === null || event.pointerId !== down.id) return
      state.down = null
      clearLong()
      const dx = event.clientX - down.x
      const dy = event.clientY - down.y
      const dt = now() - down.t
      if (Math.abs(dx) <= TAP_SLOP_PX && Math.abs(dy) <= TAP_SLOP_PX) {
        if (dt <= TAP_MAX_MS) tap(event.clientX, event.clientY)
        return
      }
      if (dt > SWIPE_MAX_MS) return
      const swipe = swipeEvent(dx, dy)
      if (swipe !== null) send(swipe)
    },
    pointerCancel() {
      cancel()
    },
    click(event) {
      if (!event) return
      // A click that ends a watched pointer sequence was already handled.
      // A synthetic click (detail 0, for example from a screen reader)
      // passes through to `phx-click`.
      const watched = state.watched
      state.watched = false
      if (watched && event.detail !== 0) {
        event.preventDefault()
        event.stopPropagation()
      }
    },
    contextMenu(event) {
      // A held touch must not open the browser menu over the long press.
      const down = state.down
      if (event && down !== null && down.type === "touch" && state.long !== null) {
        event.preventDefault()
      }
    },
    keyDown(event) {
      if (!event || event.defaultPrevented || event.isComposing) return
      if (event.target !== surface || !surface || surface.getAttribute("role") !== "button") return
      if (event.altKey || event.ctrlKey || event.metaKey || event.shiftKey) return
      if (event.key === "Enter") {
        if (event.repeat) return
        event.preventDefault()
        send("on_tap")
      } else if (event.key === " " || event.key === "Spacebar") {
        // As a native button: no page scroll, and the press is sent on key up.
        event.preventDefault()
        if (!event.repeat) state.space = true
      }
    },
    keyUp(event) {
      if (!event || !(event.key === " " || event.key === "Spacebar")) return
      if (!state.space) return
      state.space = false
      if (event.target !== surface) return
      event.preventDefault()
      send("on_tap")
    },
    destroy() {
      cancel()
      state.space = false
      state.watched = false
    }
  }
}

export const LvnGesture = {
  mounted() {
    this.recognizer = gestureRecognizer(this.el, this.clock || defaultClock, this)
    this.surface = this.recognizer.surface
    this.listeners = []
    const r = this.recognizer
    const on = (target, type, fn) => {
      if (!target || typeof target.addEventListener !== "function") return
      target.addEventListener(type, fn)
      this.listeners.push([target, type, fn])
    }
    on(this.surface, "pointerdown", (event) => r.pointerDown(event))
    on(this.surface, "pointermove", (event) => r.pointerMove(event))
    on(this.surface, "pointerup", (event) => r.pointerUp(event))
    on(this.surface, "pointercancel", (event) => r.pointerCancel(event))
    on(this.surface, "click", (event) => r.click(event))
    on(this.surface, "contextmenu", (event) => r.contextMenu(event))
    on(this.surface, "keydown", (event) => r.keyDown(event))
    on(this.surface, "keyup", (event) => r.keyUp(event))
  },
  updated() {
    // The recognizer reads the attributes when it sends, so only a new
    // surface element needs new listeners.
    if (queryOne(this.el, ".lvn-gesture-detector__surface") !== this.surface) {
      this.destroyed()
      this.mounted()
    }
  },
  destroyed() {
    for (const [target, type, fn] of this.listeners || []) target.removeEventListener(type, fn)
    this.listeners = []
    if (this.recognizer) this.recognizer.destroy()
  }
}

export const Hooks = {
  LvnHotkeys,
  LvnScreen,
  LvnEnvironment,
  LvnTabs,
  LvnDrawer,
  LvnDialog,
  LvnSnackbar,
  LvnTooltip,
  LvnSwitcher,
  LvnGesture
}
