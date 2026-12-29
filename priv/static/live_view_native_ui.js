// Web hotkeys for LiveViewNative.UI.App (docs/adr/R-061.md).
//
// An ES module with no imports and no dependencies. Register the hook in
// your LiveSocket:
//
//   import {Hooks as LvnUiHooks} from "../../deps/live_view_native/priv/static/live_view_native_ui.js"
//   let liveSocket = new LiveSocket("/live", Socket, {hooks: {...LvnUiHooks}})
//
// The server renders `aria-keyshortcuts` on every Button bound to an action.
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

function findTarget(root, aria) {
  if (!root || typeof root.querySelectorAll !== "function") return null
  for (const el of Array.from(root.querySelectorAll("[aria-keyshortcuts]"))) {
    const tokens = String(el.getAttribute("aria-keyshortcuts") || "").split(/\s+/)
    if (!tokens.includes(aria)) continue
    if (!el.hasAttribute("phx-click")) continue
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
  event.preventDefault()
  hook.pushEvent(el.getAttribute("phx-click"), {
    lvn_widget: el.getAttribute("phx-value-lvn_widget"),
    lvn_event: "on_press",
    lvn_hotkey: aria
  })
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

export const Hooks = {LvnHotkeys}
