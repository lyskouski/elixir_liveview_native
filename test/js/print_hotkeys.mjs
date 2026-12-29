// Helper for test/live_view_native/ui/hotkeys_js_test.exs.
//
//   node test/js/print_hotkeys.mjs --keys
//     prints KEYS, one per line.
//
//   node test/js/print_hotkeys.mjs ctrl,shift:S alt:1 :Space ...
//     for each `modifiers:key` argument builds the KeyboardEvent-like object a
//     browser would send on a US layout and prints hotkeyFromEvent(event) on
//     one line (`null` when it returns null).

import {loadHooks} from "./load_module.mjs"

const {KEYS, hotkeyFromEvent} = await loadHooks()

const CODES = {
  "-": "Minus", "=": "Equal", "[": "BracketLeft", "]": "BracketRight", "\\": "Backslash",
  ";": "Semicolon", "'": "Quote", ",": "Comma", ".": "Period", "/": "Slash", "`": "Backquote"
}

// What US-layout `event.key` reports for a character key with Shift held.
const SHIFTED = {
  "1": "!", "2": "@", "3": "#", "4": "$", "5": "%", "6": "^", "7": "&", "8": "*", "9": "(",
  "0": ")", "-": "_", "=": "+", "[": "{", "]": "}", "\\": "|", ";": ":", "'": "\"", ",": "<",
  ".": ">", "/": "?", "`": "~"
}

function buildEvent(mods, key) {
  const event = {
    ctrlKey: mods.includes("ctrl"),
    altKey: mods.includes("alt"),
    metaKey: mods.includes("meta"),
    shiftKey: mods.includes("shift")
  }

  if (/^[A-Z]$/.test(key)) {
    event.key = event.shiftKey ? key : key.toLowerCase()
    event.code = `Key${key}`
  } else if (/^[0-9]$/.test(key)) {
    event.key = event.shiftKey ? SHIFTED[key] : key
    event.code = `Digit${key}`
  } else if (key in CODES) {
    event.key = event.shiftKey ? SHIFTED[key] : key
    event.code = CODES[key]
  } else if (key === "Space") {
    event.key = " "
    event.code = "Space"
  } else {
    event.key = key
    event.code = key
  }

  return event
}

const args = process.argv.slice(2)

if (args[0] === "--keys") {
  process.stdout.write(KEYS.join("\n") + "\n")
} else {
  const lines = args.map((arg) => {
    const index = arg.indexOf(":")
    const mods = arg.slice(0, index).split(",").filter((m) => m !== "")
    const key = arg.slice(index + 1)
    const result = hotkeyFromEvent(buildEvent(mods, key))
    return result === null ? "null" : result
  })
  process.stdout.write(lines.join("\n") + "\n")
}
