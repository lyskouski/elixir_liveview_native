// Tests for priv/static/live_view_native_ui.js (docs/adr/R-061.md).
// Run with `node --test test/js/hotkeys.test.mjs` (Node 18+, no npm). The
// ExUnit test test/live_view_native/ui/hotkeys_js_test.exs runs it too.

import {test, describe} from "node:test"
import assert from "node:assert/strict"
import {loadHooks} from "./load_module.mjs"

const {
  Hooks,
  KEYS,
  commandAttribute,
  focusSelector,
  handleKeydown,
  hotkeyFromEvent,
  isEditingKey,
  isSingleCharacter,
  isTypingTarget,
  ownsEditingKeys,
  pushFromAttribute
} = await loadHooks()

// Fakes

function element(tag, attrs = {}, props = {}) {
  const attributes = {...attrs}
  return {
    tagName: tag.toUpperCase(),
    isContentEditable: false,
    disabled: false,
    children: [],
    ...props,
    getAttribute(name) {
      return Object.prototype.hasOwnProperty.call(attributes, name) ? attributes[name] : null
    },
    hasAttribute(name) {
      return Object.prototype.hasOwnProperty.call(attributes, name)
    },
    setAttribute(name, value) {
      attributes[name] = value
    },
    querySelectorAll(selector) {
      assert.equal(selector, "[aria-keyshortcuts]")
      const out = []
      const walk = (el) => {
        for (const child of el.children) {
          if (child.hasAttribute("aria-keyshortcuts")) out.push(child)
          walk(child)
        }
      }
      walk(this)
      return out
    }
  }
}

function button(id, aria, {click = id, disabled = false, disabledProp = false} = {}) {
  const attrs = {id, type: "button", "aria-keyshortcuts": aria}
  if (click !== null) {
    attrs["phx-click"] = click
    attrs["phx-value-lvn_widget"] = id
    attrs["phx-value-lvn_event"] = "on_press"
  }
  if (disabled) attrs.disabled = ""
  return element("button", attrs, {disabled: disabled || disabledProp})
}

function root(...children) {
  const el = element("div", {class: "lvn-app", id: "lvn-app", "phx-hook": "LvnHotkeys"})
  el.children = children
  return el
}

function hook(el) {
  const pushed = []
  return {el, pushed, pushEvent: (event, payload) => pushed.push([event, payload])}
}

function keydown(fields) {
  const event = {
    key: "",
    code: "",
    ctrlKey: false,
    altKey: false,
    metaKey: false,
    shiftKey: false,
    isComposing: false,
    repeat: false,
    defaultPrevented: false,
    target: element("body"),
    prevented: 0,
    ...fields,
    preventDefault() {
      this.prevented += 1
    }
  }
  return event
}

const CTRL_S = {key: "s", code: "KeyS", ctrlKey: true}

describe("hotkeyFromEvent", () => {
  test("builds the WAI-ARIA string from the ticket's examples", () => {
    assert.equal(hotkeyFromEvent({key: "s", ctrlKey: true}), "Control+S")
    assert.equal(hotkeyFromEvent({key: "Z", metaKey: true, shiftKey: true}), "Meta+Shift+Z")
    assert.equal(hotkeyFromEvent({key: "ß", code: "KeyS", altKey: true}), "Alt+S")
    assert.equal(hotkeyFromEvent({key: "!", code: "Digit1", shiftKey: true}), "Shift+1")
    assert.equal(hotkeyFromEvent({key: " ", code: "Space"}), "Space")
    assert.equal(hotkeyFromEvent({key: "Shift"}), null)
  })

  test("orders modifiers Control, Alt, Meta, Shift like Hotkey.to_aria/1", () => {
    const event = {key: "K", ctrlKey: true, altKey: true, metaKey: true, shiftKey: true}
    assert.equal(hotkeyFromEvent(event), "Control+Alt+Meta+Shift+K")
  })

  test("returns null for every modifier key and for unknown keys", () => {
    for (const key of ["Control", "Alt", "Meta", "Shift", "AltGraph", "CapsLock", "OS", "Fn"]) {
      assert.equal(hotkeyFromEvent({key, ctrlKey: true}), null, key)
    }
    assert.equal(hotkeyFromEvent({key: "Unidentified", code: "IntlRo"}), null)
    assert.equal(hotkeyFromEvent({key: "Dead", code: ""}), null)
  })

  test("returns null for AltGr characters", () => {
    const event = {
      key: "@",
      code: "KeyQ",
      ctrlKey: true,
      altKey: true,
      getModifierState: (m) => m === "AltGraph"
    }
    assert.equal(hotkeyFromEvent(event), null)
  })

  test("maps named and function keys from event.key", () => {
    assert.equal(hotkeyFromEvent({key: "Escape"}), "Escape")
    assert.equal(hotkeyFromEvent({key: "ArrowUp", altKey: true}), "Alt+ArrowUp")
    assert.equal(hotkeyFromEvent({key: "F5"}), "F5")
    assert.equal(hotkeyFromEvent({key: "?", code: "Slash", shiftKey: true}), "Shift+/")
  })

  test("KEYS has the 86 Hotkey.keys/0 names without duplicates", () => {
    assert.equal(new Set(KEYS).size, KEYS.length)
    assert.equal(KEYS.length, 26 + 10 + 24 + 15 + 11)
  })
})

describe("isTypingTarget", () => {
  test("text fields, select, contenteditable and text roles are typing targets", () => {
    assert.equal(isTypingTarget(element("input")), true)
    assert.equal(isTypingTarget(element("input", {}, {type: "text"})), true)
    assert.equal(isTypingTarget(element("input", {}, {type: "search"})), true)
    assert.equal(isTypingTarget(element("input", {}, {type: "EMAIL"})), true)
    assert.equal(isTypingTarget(element("textarea")), true)
    assert.equal(isTypingTarget(element("select")), true)
    assert.equal(isTypingTarget(element("div", {}, {isContentEditable: true})), true)

    for (const role of ["textbox", "searchbox", "combobox", "spinbutton"]) {
      assert.equal(isTypingTarget(element("div", {role})), true, role)
    }
  })

  test("buttons, non-text inputs and null are not typing targets", () => {
    assert.equal(isTypingTarget(null), false)
    assert.equal(isTypingTarget(element("button")), false)
    assert.equal(isTypingTarget(element("div")), false)

    for (const type of ["checkbox", "radio", "button", "submit", "reset", "range", "color", "file", "image"]) {
      assert.equal(isTypingTarget(element("input", {}, {type})), false, type)
    }
  })
})

describe("isSingleCharacter", () => {
  test("follows Hotkey.single_character?/1", () => {
    for (const aria of ["K", "Shift+K", "/", "1", "Shift+1", "`"]) {
      assert.equal(isSingleCharacter(aria), true, aria)
    }

    for (const aria of ["Control+S", "Alt+K", "Meta+Shift+Z", "F5", "Escape", "Shift+F5", "Space", "Shift+Space"]) {
      assert.equal(isSingleCharacter(aria), false, aria)
    }
  })
})

describe("isEditingKey and ownsEditingKeys", () => {
  test("editing keys are unmodified or Shift-only navigation and editing keys", () => {
    for (const aria of ["Backspace", "Delete", "ArrowUp", "Shift+ArrowLeft", "Home", "End", "PageDown", "Shift+Space"]) {
      assert.equal(isEditingKey(aria), true, aria)
    }

    for (const aria of ["Control+Backspace", "Alt+ArrowUp", "F5", "Escape", "K", "Control+S", ""]) {
      assert.equal(isEditingKey(aria), false, aria)
    }
  })

  test("typing targets and every input own editing keys; buttons do not", () => {
    assert.equal(ownsEditingKeys(element("textarea")), true)
    assert.equal(ownsEditingKeys(element("input", {}, {type: "radio"})), true)
    assert.equal(ownsEditingKeys(element("input", {}, {type: "range"})), true)
    assert.equal(ownsEditingKeys(element("button")), false)
    assert.equal(ownsEditingKeys(element("div")), false)
    assert.equal(ownsEditingKeys(null), false)
  })
})

describe("handleKeydown", () => {
  test("a matching hotkey pushes the click message with lvn_hotkey", () => {
    const h = hook(root(button("save", "Control+S")))
    const event = keydown(CTRL_S)
    handleKeydown(h, event)

    assert.deepEqual(h.pushed, [
      ["save", {lvn_widget: "save", lvn_event: "on_press", lvn_hotkey: "Control+S"}]
    ])
    assert.equal(event.prevented, 1)
  })

  test("uses the phx-click value as the event name", () => {
    const h = hook(root(button("save", "Control+S", {click: "do_save"})))
    handleKeydown(h, keydown(CTRL_S))
    assert.deepEqual(h.pushed, [
      ["do_save", {lvn_widget: "save", lvn_event: "on_press", lvn_hotkey: "Control+S"}]
    ])
  })

  test("matches whole tokens, not substrings", () => {
    const h = hook(root(button("other", "Control+Shift+S")))
    const event = keydown(CTRL_S)
    handleKeydown(h, event)
    assert.deepEqual(h.pushed, [])
    assert.equal(event.prevented, 0)

    const h2 = hook(root(button("save", "Alt+X Control+S")))
    handleKeydown(h2, keydown(CTRL_S))
    assert.equal(h2.pushed.length, 1)
  })

  test("skips a match inside an [inert] subtree, such as a hidden AnimatedOpacity (R-033)", () => {
    const hidden = button("hidden", "Control+S")
    hidden.closest = (selector) => (selector === "[inert]" ? element("div", {inert: ""}) : null)
    const visible = button("visible", "Control+S")
    visible.closest = () => null

    const h = hook(root(hidden, visible))
    handleKeydown(h, keydown(CTRL_S))
    assert.deepEqual(h.pushed.map(([, p]) => p.lvn_widget), ["visible"])

    const only = hook(root(hidden))
    const event = keydown(CTRL_S)
    handleKeydown(only, event)
    assert.deepEqual(only.pushed, [])
    assert.equal(event.prevented, 0)
  })

  test("picks the first enabled, bound match in document order", () => {
    const h = hook(
      root(
        button("off", "Control+S", {disabled: true}),
        button("unbound", "Control+S", {click: null}),
        button("first", "Control+S"),
        button("second", "Control+S")
      )
    )
    handleKeydown(h, keydown(CTRL_S))
    assert.deepEqual(h.pushed.map(([, p]) => p.lvn_widget), ["first"])
  })

  const typingTargets = [
    ["text input", () => element("input", {}, {type: "text"})],
    ["textarea", () => element("textarea")],
    ["select", () => element("select")],
    ["contenteditable", () => element("div", {}, {isContentEditable: true})],
    ["role=textbox", () => element("div", {role: "textbox"})],
    ["role=searchbox", () => element("div", {role: "searchbox"})],
    ["role=combobox", () => element("div", {role: "combobox"})],
    ["role=spinbutton", () => element("div", {role: "spinbutton"})]
  ]

  const nonTypingTargets = [
    ["button", () => element("button")],
    ["checkbox", () => element("input", {}, {type: "checkbox"})]
  ]

  const singles = [
    ["K", {key: "k", code: "KeyK"}],
    ["Shift+K", {key: "K", code: "KeyK", shiftKey: true}],
    ["/", {key: "/", code: "Slash"}]
  ]

  for (const [aria, fields] of singles) {
    for (const [name, target] of typingTargets) {
      test(`single-character ${aria} does nothing in a ${name}`, () => {
        const h = hook(root(button("b", aria)))
        const event = keydown({...fields, target: target()})
        handleKeydown(h, event)
        assert.deepEqual(h.pushed, [])
        assert.equal(event.prevented, 0)
      })
    }

    for (const [name, target] of nonTypingTargets) {
      test(`single-character ${aria} fires on a ${name}`, () => {
        const h = hook(root(button("b", aria)))
        const event = keydown({...fields, target: target()})
        handleKeydown(h, event)
        assert.equal(h.pushed.length, 1)
        assert.equal(event.prevented, 1)
      })
    }
  }

  for (const [name, target] of [...typingTargets, ...nonTypingTargets]) {
    test(`modified Control+S fires in a ${name}`, () => {
      const h = hook(root(button("save", "Control+S")))
      const event = keydown({...CTRL_S, target: target()})
      handleKeydown(h, event)
      assert.equal(h.pushed.length, 1)
      assert.equal(event.prevented, 1)
    })
  }

  const editingKeys = [
    ["Backspace", {key: "Backspace", code: "Backspace"}],
    ["Delete", {key: "Delete", code: "Delete"}],
    ["ArrowLeft", {key: "ArrowLeft", code: "ArrowLeft"}],
    ["Shift+ArrowRight", {key: "ArrowRight", code: "ArrowRight", shiftKey: true}],
    ["Home", {key: "Home", code: "Home"}],
    ["Shift+Space", {key: " ", code: "Space", shiftKey: true}]
  ]

  const editingOwners = [
    ...typingTargets,
    ["radio", () => element("input", {}, {type: "radio"})],
    ["range", () => element("input", {}, {type: "range"})],
    ["checkbox", () => element("input", {}, {type: "checkbox"})]
  ]

  for (const [aria, fields] of editingKeys) {
    for (const [name, target] of editingOwners) {
      test(`editing key ${aria} stays with a focused ${name}`, () => {
        const h = hook(root(button("b", aria)))
        const event = keydown({...fields, target: target()})
        handleKeydown(h, event)
        assert.deepEqual(h.pushed, [])
        assert.equal(event.prevented, 0)
      })
    }

    test(`editing key ${aria} fires on a focused button`, () => {
      const h = hook(root(button("b", aria)))
      const event = keydown({...fields, target: element("button")})
      handleKeydown(h, event)
      assert.equal(h.pushed.length, 1)
      assert.equal(event.prevented, 1)
    })
  }

  test("a modified editing key (Control+Backspace) fires in a text input", () => {
    const h = hook(root(button("b", "Control+Backspace")))
    const event = keydown({
      key: "Backspace",
      code: "Backspace",
      ctrlKey: true,
      target: element("input", {}, {type: "text"})
    })
    handleKeydown(h, event)
    assert.equal(h.pushed.length, 1)
  })

  for (const flag of ["isComposing", "repeat", "defaultPrevented"]) {
    test(`ignores an event with ${flag}`, () => {
      const h = hook(root(button("save", "Control+S")))
      const event = keydown({...CTRL_S, [flag]: true})
      handleKeydown(h, event)
      assert.deepEqual(h.pushed, [])
      assert.equal(event.prevented, 0)
    })
  }

  test("ignores an unmatched key, a disabled match and a match without phx-click", () => {
    const cases = [
      [root(button("save", "Control+O")), CTRL_S],
      [root(button("save", "Control+S", {disabled: true})), CTRL_S],
      [root(button("save", "Control+S", {disabledProp: true})), CTRL_S],
      [root(button("save", "Control+S", {click: null})), CTRL_S]
    ]

    for (const [el, fields] of cases) {
      const h = hook(el)
      const event = keydown(fields)
      handleKeydown(h, event)
      assert.deepEqual(h.pushed, [])
      assert.equal(event.prevented, 0)
    }
  })

  test("Tab, Shift+Tab, Enter and Space are left to the browser", () => {
    const h = hook(root(button("save", "Control+S"), button("open", "Control+O")))
    const keys = [
      {key: "Tab", code: "Tab"},
      {key: "Tab", code: "Tab", shiftKey: true},
      {key: "Enter", code: "Enter"},
      {key: " ", code: "Space"}
    ]

    for (const fields of keys) {
      const event = keydown({...fields, target: element("button")})
      handleKeydown(h, event)
      assert.equal(event.prevented, 0, fields.key)
    }

    assert.deepEqual(h.pushed, [])
  })

  test("reads aria-keyshortcuts at key press time", () => {
    const save = button("save", "Control+S")
    const h = hook(root(save))

    handleKeydown(h, keydown(CTRL_S))
    assert.equal(h.pushed.length, 1)

    save.setAttribute("aria-keyshortcuts", "Control+Shift+S")

    const old = keydown(CTRL_S)
    handleKeydown(h, old)
    assert.equal(h.pushed.length, 1)
    assert.equal(old.prevented, 0)

    handleKeydown(h, keydown({key: "S", code: "KeyS", ctrlKey: true, shiftKey: true}))
    assert.equal(h.pushed.length, 2)
    assert.equal(h.pushed[1][1].lvn_hotkey, "Control+Shift+S")
  })
})

// A checkbox, switch or radio bound to an action (docs/adr/R-026.md, D6):
// `phx-click` holds a LiveView JS push command with the wire format.
function toggleInput(id, aria, {type = "checkbox", handler = id, value = "true", disabled = false} = {}) {
  const push = [["push", {event: handler, value: {lvn_event: "on_change", lvn_widget: id, value}}]]
  const attrs = {id, type, "aria-keyshortcuts": aria, "phx-click": JSON.stringify(push)}
  if (disabled) attrs.disabled = ""
  return element("input", attrs, {type, disabled})
}

describe("pushFromAttribute (R-026)", () => {
  test("reads the event and payload of a JS push command and adds lvn_hotkey", () => {
    const el = toggleInput("terms", "Control+Shift+T", {handler: "terms_changed", value: "false"})
    assert.deepEqual(pushFromAttribute(el, "Control+Shift+T"), {
      event: "terms_changed",
      payload: {lvn_event: "on_change", lvn_widget: "terms", value: "false", lvn_hotkey: "Control+Shift+T"}
    })
  })

  test("returns null for invalid JSON and for a command list without a push", () => {
    const bad = element("input", {"phx-click": "[[\"push\",", "aria-keyshortcuts": "Control+S"})
    assert.equal(pushFromAttribute(bad, "Control+S"), null)

    const noPush = element("input", {"phx-click": JSON.stringify([["focus", {}]])})
    assert.equal(pushFromAttribute(noPush, "Control+S"), null)

    const notList = element("input", {"phx-click": "[]"})
    assert.equal(pushFromAttribute(notList, "Control+S"), null)
  })

  test("keeps the button payload for a plain handler", () => {
    assert.deepEqual(pushFromAttribute(button("save", "Control+S"), "Control+S"), {
      event: "save",
      payload: {lvn_widget: "save", lvn_event: "on_press", lvn_hotkey: "Control+S"}
    })
  })

  test("sends phx-value-lvn_event and the value of a Tab or NavigationItem (R-030)", () => {
    const tab = element("button", {
      role: "tab",
      value: "security",
      "phx-click": "pick",
      "phx-value-lvn_widget": "tabs",
      "phx-value-lvn_event": "on_select",
      "aria-keyshortcuts": "Alt+2"
    })
    assert.deepEqual(pushFromAttribute(tab, "Alt+2"), {
      event: "pick",
      payload: {lvn_widget: "tabs", lvn_event: "on_select", lvn_hotkey: "Alt+2", value: "security"}
    })
  })

  test("returns null without phx-click", () => {
    assert.equal(pushFromAttribute(element("input"), "Control+S"), null)
    assert.equal(pushFromAttribute(null, "Control+S"), null)
  })
})

describe("handleKeydown with input widgets (R-026)", () => {
  const CTRL_SHIFT_T = {key: "T", code: "KeyT", ctrlKey: true, shiftKey: true}

  test("pushes the decoded on_change of a checkbox target", () => {
    const h = hook(root(toggleInput("terms", "Control+Shift+T")))
    const event = keydown(CTRL_SHIFT_T)
    handleKeydown(h, event)

    assert.deepEqual(h.pushed, [
      ["terms", {lvn_event: "on_change", lvn_widget: "terms", value: "true", lvn_hotkey: "Control+Shift+T"}]
    ])
    assert.equal(event.prevented, 1)
  })

  test("pushes a radio's own value", () => {
    const h = hook(root(toggleInput("size-m", "Alt+M", {type: "radio", handler: "size", value: "m"})))
    handleKeydown(h, keydown({key: "m", code: "KeyM", altKey: true}))
    assert.deepEqual(h.pushed, [
      ["size", {lvn_event: "on_change", lvn_widget: "size-m", value: "m", lvn_hotkey: "Alt+M"}]
    ])
  })

  test("skips a disabled toggle and leaves an unreadable command to the browser", () => {
    const h = hook(root(toggleInput("terms", "Control+Shift+T", {disabled: true})))
    const event = keydown(CTRL_SHIFT_T)
    handleKeydown(h, event)
    assert.deepEqual(h.pushed, [])
    assert.equal(event.prevented, 0)

    const broken = element("input", {"aria-keyshortcuts": "Control+Shift+T", "phx-click": "[oops"})
    const h2 = hook(root(broken))
    const event2 = keydown(CTRL_SHIFT_T)
    handleKeydown(h2, event2)
    assert.deepEqual(h2.pushed, [])
    assert.equal(event2.prevented, 0)
  })
})

describe("handleKeydown with choice inputs (R-027)", () => {
  // The controls as HTMLRenderer renders them (docs/adr/R-027.md, D3).
  const select = () => element("select", {id: "size", class: "lvn-dropdown__select", name: "value"})
  const date = () =>
    element("input", {id: "start", class: "lvn-date-picker__input", name: "value"}, {type: "date"})
  const range = () =>
    element("input", {id: "volume", class: "lvn-slider__input", name: "value"}, {type: "range"})

  test("a <select> and a date input are typing targets; a range input is not", () => {
    assert.equal(isTypingTarget(select()), true)
    assert.equal(isTypingTarget(date()), true)
    assert.equal(isTypingTarget(range()), false)
    assert.equal(ownsEditingKeys(range()), true)
  })

  for (const [name, target] of [["select", select], ["date input", date]]) {
    test(`a single-character hotkey is ignored while a ${name} has focus`, () => {
      const control = target()
      const h = hook(root(button("go", "K"), control))
      const event = keydown({key: "k", code: "KeyK", target: control})
      handleKeydown(h, event)
      assert.deepEqual(h.pushed, [])
      assert.equal(event.prevented, 0)
    })
  }

  for (const key of ["ArrowLeft", "ArrowRight", "ArrowUp", "ArrowDown", "Home", "End", "PageUp", "PageDown"]) {
    test(`${key} stays with a focused range input even when it is a hotkey`, () => {
      const control = range()
      const h = hook(root(button("go", key), control))
      const event = keydown({key, code: key, target: control})
      handleKeydown(h, event)
      assert.deepEqual(h.pushed, [])
      assert.equal(event.prevented, 0)
    })
  }

  test("the same single-character hotkey still fires when a button has focus", () => {
    const h = hook(root(button("go", "K"), select(), date(), range()))
    const event = keydown({key: "k", code: "KeyK", target: element("button")})
    handleKeydown(h, event)
    assert.equal(h.pushed.length, 1)
    assert.equal(event.prevented, 1)
  })
})

// A Form (docs/adr/R-028.md, D7): a <form phx-submit> whose submit button
// carries aria-keyshortcuts and no phx-click.
const FORM_PUSH = ["push", {event: "signup", value: {lvn_event: "on_submit", lvn_widget: "signup"}}]

function formSubmit(aria, commands, {ariaDisabled = false} = {}) {
  const form = element("form", {id: "signup", "phx-submit": JSON.stringify(commands)})
  const attrs = {type: "submit", "aria-keyshortcuts": aria}
  if (ariaDisabled) attrs["aria-disabled"] = "true"
  const submit = element("button", attrs, {form})
  form.children = [submit]
  return {form, submit}
}

describe("Form submit buttons (R-028)", () => {
  test("commandAttribute reads phx-click, else the form's phx-submit for a submit button", () => {
    const {submit} = formSubmit("Control+Enter", [FORM_PUSH])
    assert.equal(commandAttribute(submit), JSON.stringify([FORM_PUSH]))
    assert.equal(commandAttribute(button("save", "Control+S")), "save")
    assert.equal(commandAttribute(element("button", {type: "button"})), null)
    assert.equal(commandAttribute(element("button", {type: "submit"})), null)
    assert.equal(commandAttribute(null), null)
  })

  test("focusSelector returns the first focus target of a JS command, or null", () => {
    const commands = [FORM_PUSH, ["focus", {to: "#email"}], ["focus", {to: "#other"}]]
    assert.equal(focusSelector(JSON.stringify(commands)), "#email")
    assert.equal(focusSelector(JSON.stringify([FORM_PUSH])), null)
    assert.equal(focusSelector("save"), null)
    assert.equal(focusSelector("[not json"), null)
    assert.equal(focusSelector(null), null)
  })

  test("the hotkey pushes the form's submit with lvn_hotkey", () => {
    const {form} = formSubmit("Control+Enter", [FORM_PUSH])
    const h = hook(root(form))
    const event = keydown({key: "Enter", code: "Enter", ctrlKey: true})
    handleKeydown(h, event)
    assert.deepEqual(h.pushed, [
      ["signup", {lvn_event: "on_submit", lvn_widget: "signup", lvn_hotkey: "Control+Enter"}]
    ])
    assert.equal(event.prevented, 1)
  })

  test("an aria-disabled submit button stays a target, and focus moves like a click", () => {
    const focused = []
    const email = {focus: () => focused.push("email")}
    const commands = [FORM_PUSH, ["focus", {to: "#email"}]]
    const {form, submit} = formSubmit("Control+Enter", commands, {ariaDisabled: true})
    submit.ownerDocument = {
      querySelector: (selector) => (selector === "#email" ? email : null)
    }
    const h = hook(root(form))
    handleKeydown(h, keydown({key: "Enter", code: "Enter", ctrlKey: true}))
    assert.equal(h.pushed.length, 1)
    assert.equal(h.pushed[0][1].lvn_hotkey, "Control+Enter")
    assert.deepEqual(focused, ["email"])
  })
})

describe("LvnHotkeys", () => {
  test("Hooks exposes LvnHotkeys", () => {
    assert.equal(typeof Hooks.LvnHotkeys.mounted, "function")
    assert.equal(typeof Hooks.LvnHotkeys.destroyed, "function")
  })

  test("mounted() adds one keydown listener on window and destroyed() removes the same one", () => {
    const listeners = []
    const removed = []
    const previous = globalThis.window

    globalThis.window = {
      addEventListener: (type, fn, opts) => listeners.push([type, fn, opts]),
      removeEventListener: (type, fn, opts) => removed.push([type, fn, opts])
    }

    try {
      const pushed = []
      const instance = Object.create(Hooks.LvnHotkeys)
      instance.el = root(button("save", "Control+S"))
      instance.pushEvent = (event, payload) => pushed.push([event, payload])

      instance.mounted()
      assert.equal(listeners.length, 1)
      assert.equal(listeners[0][0], "keydown")
      assert.equal(typeof listeners[0][1], "function")

      // The listener drives handleKeydown with the hook's own root.
      listeners[0][1](keydown(CTRL_S))
      assert.equal(pushed.length, 1)

      instance.destroyed()
      assert.equal(removed.length, 1)
      assert.equal(removed[0][0], "keydown")
      assert.equal(removed[0][1], listeners[0][1])
      assert.equal(removed[0][2], listeners[0][2])
    } finally {
      globalThis.window = previous
    }
  })
})
