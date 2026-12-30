// Tests for the LvnDrawer hook in priv/static/live_view_native_ui.js
// (docs/adr/R-030.md, D8). Run with `node --test test/js/drawer.test.mjs`
// (Node 18+, no npm). The ExUnit test
// test/live_view_native/ui/hotkeys_js_test.exs runs every test/js/*.test.mjs.

import {test, describe, afterEach} from "node:test"
import assert from "node:assert/strict"
import {loadHooks} from "./load_module.mjs"

const {
  Hooks,
  LvnDrawer,
  drawerFocusTarget,
  drawerCloseMessage,
  handleDrawerKeydown,
  restoreOpenerFocus
} = await loadHooks()

// Fakes

function documentFake() {
  const byId = new Map()
  const body = {tag: "body"}
  return {
    body,
    activeElement: body,
    getElementById(id) {
      return byId.get(id) || null
    },
    add(id, el) {
      byId.set(id, el)
      return el
    }
  }
}

function element(doc, attrs = {}, {disabled = false} = {}) {
  const attributes = {...attrs}
  if (disabled) attributes.disabled = ""
  return {
    disabled,
    isConnected: true,
    focusCalls: 0,
    getAttribute(name) {
      return Object.prototype.hasOwnProperty.call(attributes, name) ? attributes[name] : null
    },
    hasAttribute(name) {
      return Object.prototype.hasOwnProperty.call(attributes, name)
    },
    focus() {
      this.focusCalls += 1
      doc.activeElement = this
    }
  }
}

// An open drawer with a close button and items home, inbox (current unless
// `current` says otherwise) and trash (disabled); plus the opener "menu".
function drawer({current = "inbox", closeClick = "close_drawer", firstDisabled = false} = {}) {
  const doc = documentFake()
  const closeAttrs = {class: "lvn-drawer__close", type: "button"}
  if (closeClick !== null) {
    Object.assign(closeAttrs, {
      "phx-click": closeClick,
      "phx-value-lvn_widget": "drawer",
      "phx-value-lvn_event": "on_close"
    })
  }
  const close = element(doc, closeAttrs)
  const item = (value, opts = {}) =>
    element(
      doc,
      {class: "lvn-nav-item", value, ...(current === value ? {"aria-current": "page"} : {})},
      opts
    )
  const items = [item("home", {disabled: firstDisabled}), item("inbox"), item("trash", {disabled: true})]
  const listeners = {}
  const el = {
    ...element(doc, {id: "drawer", "data-lvn-opener": "menu"}),
    querySelector(selector) {
      assert.equal(selector, ".lvn-drawer__close")
      return close
    },
    querySelectorAll(selector) {
      assert.equal(selector, ".lvn-nav-item")
      return items
    },
    addEventListener(type, fn) {
      listeners[type] = fn
    }
  }
  const opener = doc.add("menu", element(doc, {id: "menu"}))
  return {doc, el, close, items, opener, listeners}
}

function keydown(key) {
  return {
    key,
    prevented: false,
    defaultPrevented: false,
    preventDefault() {
      this.prevented = true
      this.defaultPrevented = true
    }
  }
}

const savedDocument = globalThis.document

afterEach(() => {
  globalThis.document = savedDocument
})

describe("drawerFocusTarget", () => {
  test("is the current item", () => {
    const {el, items} = drawer()
    assert.equal(drawerFocusTarget(el), items[1])
  })

  test("is the first enabled item when no item is current", () => {
    const {el, items} = drawer({current: null})
    assert.equal(drawerFocusTarget(el), items[0])
    const skip = drawer({current: null, firstDisabled: true})
    assert.equal(drawerFocusTarget(skip.el), skip.items[1])
  })

  test("skips a disabled current item", () => {
    const {el, items} = drawer({current: "trash"})
    assert.equal(drawerFocusTarget(el), items[0])
  })
})

describe("Escape", () => {
  test("pushes the close button's message with on_close and calls preventDefault", () => {
    const {el} = drawer()
    const pushes = []
    const event = keydown("Escape")
    handleDrawerKeydown({el, pushEvent: (...args) => pushes.push(args)}, event)
    assert.equal(event.prevented, true)
    assert.deepEqual(pushes, [["close_drawer", {lvn_widget: "drawer", lvn_event: "on_close"}]])
    assert.deepEqual(drawerCloseMessage(el), {
      event: "close_drawer",
      payload: {lvn_widget: "drawer", lvn_event: "on_close"}
    })
  })

  test("sends nothing when the close button has no phx-click", () => {
    const {el} = drawer({closeClick: null})
    const pushes = []
    const event = keydown("Escape")
    handleDrawerKeydown({el, pushEvent: (...args) => pushes.push(args)}, event)
    assert.equal(event.prevented, false)
    assert.deepEqual(pushes, [])
  })

  test("Tab, Shift+Tab and other keys are not handled (no focus trap)", () => {
    const {el} = drawer()
    const pushes = []
    for (const key of ["Tab", "Enter", "ArrowDown", " "]) {
      const event = keydown(key)
      handleDrawerKeydown({el, pushEvent: (...args) => pushes.push(args)}, event)
      assert.equal(event.prevented, false, key)
    }
    assert.deepEqual(pushes, [])
  })
})

describe("restoreOpenerFocus", () => {
  test("focuses the opener when focus fell to body", () => {
    const {doc, opener} = drawer()
    assert.equal(restoreOpenerFocus(doc, "menu"), opener)
    assert.equal(opener.focusCalls, 1)
  })

  test("focuses the opener when the focused element left the page", () => {
    const {doc, items, opener} = drawer()
    items[1].focus()
    items[1].isConnected = false
    assert.equal(restoreOpenerFocus(doc, "menu"), opener)
  })

  test("leaves focus alone when it is elsewhere, for example after a navigation", () => {
    const {doc, opener} = drawer()
    const other = element(doc, {id: "tab-security"})
    other.focus()
    assert.equal(restoreOpenerFocus(doc, "menu"), null)
    assert.equal(opener.focusCalls, 0)
    assert.equal(doc.activeElement, other)
  })

  test("does nothing for a missing or disabled opener", () => {
    const {doc} = drawer()
    assert.equal(restoreOpenerFocus(doc, "nope"), null)
    doc.add("off", element(doc, {id: "off"}, {disabled: true}))
    assert.equal(restoreOpenerFocus(doc, "off"), null)
    assert.equal(restoreOpenerFocus(doc, null), null)
  })
})

describe("LvnDrawer", () => {
  test("is exported in Hooks", () => {
    assert.equal(Hooks.LvnDrawer, LvnDrawer)
  })

  test("mounted focuses the current item and listens for keydown; destroyed restores the opener", () => {
    const {doc, el, items, opener, listeners} = drawer()
    globalThis.document = doc
    const pushes = []
    const hook = {el, pushEvent: (...args) => pushes.push(args), ...LvnDrawer}
    hook.mounted()
    assert.equal(items[1].focusCalls, 1)
    assert.equal(typeof listeners.keydown, "function")

    listeners.keydown(keydown("Escape"))
    assert.equal(pushes.length, 1)

    // The server removed the drawer: the focused item is gone.
    items[1].isConnected = false
    hook.destroyed()
    assert.equal(opener.focusCalls, 1)
  })
})
