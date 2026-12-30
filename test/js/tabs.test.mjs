// Tests for the LvnTabs hook in priv/static/live_view_native_ui.js
// (docs/adr/R-030.md, D8). Run with `node --test test/js/tabs.test.mjs`
// (Node 18+, no npm). The ExUnit test
// test/live_view_native/ui/hotkeys_js_test.exs runs every test/js/*.test.mjs.

import {test, describe, afterEach} from "node:test"
import assert from "node:assert/strict"
import {loadHooks} from "./load_module.mjs"

const {Hooks, LvnTabs, tabsKeyTarget, applyRovingTabindex, handleTabsKeydown} =
  await loadHooks()

// Fakes

function tab(value, {selected = false, disabled = false} = {}) {
  const attributes = {role: "tab", value, "aria-selected": String(selected)}
  if (!disabled) attributes.tabindex = "0"
  if (disabled) attributes.disabled = ""
  return {
    value,
    disabled,
    focusCalls: 0,
    getAttribute(name) {
      return Object.prototype.hasOwnProperty.call(attributes, name) ? attributes[name] : null
    },
    hasAttribute(name) {
      return Object.prototype.hasOwnProperty.call(attributes, name)
    },
    setAttribute(name, v) {
      attributes[name] = String(v)
    },
    removeAttribute(name) {
      delete attributes[name]
    },
    focus() {
      this.focusCalls += 1
      doc.activeElement = this
    }
  }
}

const doc = {activeElement: null}

// A tablist with tabs a (selected), b, c (disabled) and d.
function tablist({dir = "ltr", selected = "a"} = {}) {
  const tabs = [
    tab("a", {selected: selected === "a"}),
    tab("b", {selected: selected === "b"}),
    tab("c", {disabled: true}),
    tab("d", {selected: selected === "d"})
  ]
  const listeners = {}
  const el = {
    dir,
    ownerDocument: doc,
    querySelectorAll(selector) {
      assert.equal(selector, '[role="tab"]')
      return tabs
    },
    addEventListener(type, fn) {
      listeners[type] = fn
    },
    removeEventListener(type) {
      delete listeners[type]
    }
  }
  return {el, tabs, listeners}
}

function keydown(target, key, mods = {}) {
  return {
    key,
    target,
    ctrlKey: false,
    altKey: false,
    metaKey: false,
    shiftKey: false,
    ...mods,
    prevented: false,
    defaultPrevented: false,
    preventDefault() {
      this.prevented = true
      this.defaultPrevented = true
    }
  }
}

function tabindexes(tabs) {
  return tabs.map((t) => t.getAttribute("tabindex"))
}

const savedWindow = globalThis.window

function withDirection(dir) {
  globalThis.window = {getComputedStyle: (el) => ({direction: el.dir || dir})}
}

afterEach(() => {
  globalThis.window = savedWindow
  doc.activeElement = null
})

describe("tabsKeyTarget", () => {
  const {tabs} = tablist()
  const [a, b, , d] = tabs

  test("ArrowRight and ArrowLeft move to the next and previous enabled tab and wrap", () => {
    assert.equal(tabsKeyTarget(tabs, a, "ArrowRight", false), b)
    assert.equal(tabsKeyTarget(tabs, b, "ArrowRight", false), d, "skips the disabled tab")
    assert.equal(tabsKeyTarget(tabs, d, "ArrowRight", false), a, "wraps to the first")
    assert.equal(tabsKeyTarget(tabs, a, "ArrowLeft", false), d, "wraps to the last")
    assert.equal(tabsKeyTarget(tabs, d, "ArrowLeft", false), b, "skips the disabled tab")
  })

  test("in RTL the two arrows are swapped", () => {
    assert.equal(tabsKeyTarget(tabs, a, "ArrowLeft", true), b)
    assert.equal(tabsKeyTarget(tabs, a, "ArrowRight", true), d)
  })

  test("Home and End go to the first and last enabled tab", () => {
    assert.equal(tabsKeyTarget(tabs, b, "Home", false), a)
    assert.equal(tabsKeyTarget(tabs, b, "End", false), d)
  })

  test("other keys and lists with no enabled tab give null", () => {
    for (const key of ["Enter", " ", "Tab", "ArrowUp", "ArrowDown", "Escape"]) {
      assert.equal(tabsKeyTarget(tabs, a, key, false), null, key)
    }
    assert.equal(tabsKeyTarget([tab("x", {disabled: true})], null, "Home", false), null)
    assert.equal(tabsKeyTarget([], null, "ArrowRight", false), null)
  })
})

describe("applyRovingTabindex", () => {
  test("keeps tabindex 0 on the selected tab only and leaves the disabled tab out", () => {
    const {el, tabs} = tablist({selected: "b"})
    assert.deepEqual(tabindexes(tabs), ["0", "0", null, "0"], "server output: every enabled tab")
    assert.equal(applyRovingTabindex(el), tabs[1])
    assert.deepEqual(tabindexes(tabs), ["-1", "0", null, "-1"])
    assert.equal(tabindexes(tabs).filter((t) => t === "0").length, 1)
  })

  test("the focused tab keeps 0 over the selected one", () => {
    const {el, tabs} = tablist({selected: "a"})
    doc.activeElement = tabs[3]
    assert.equal(applyRovingTabindex(el), tabs[3])
    assert.deepEqual(tabindexes(tabs), ["-1", "-1", null, "0"])
  })

  test("with no selected tab the first enabled tab keeps 0", () => {
    const {el, tabs} = tablist({selected: "none"})
    assert.equal(applyRovingTabindex(el), tabs[0])
    assert.deepEqual(tabindexes(tabs), ["0", "-1", null, "-1"])
  })
})

describe("handleTabsKeydown", () => {
  test("moves focus and the roving tabindex, calls preventDefault and pushes nothing", () => {
    withDirection("ltr")
    const {el, tabs} = tablist()
    const pushes = []
    const hook = {el, pushEvent: (...args) => pushes.push(args)}
    const event = keydown(tabs[0], "ArrowRight")
    handleTabsKeydown(hook, event)
    assert.equal(event.prevented, true)
    assert.equal(tabs[1].focusCalls, 1)
    assert.deepEqual(tabindexes(tabs), ["-1", "0", null, "-1"])
    assert.deepEqual(pushes, [])
  })

  test("reads the direction from getComputedStyle", () => {
    withDirection("rtl")
    const {el, tabs} = tablist({dir: "rtl"})
    handleTabsKeydown({el}, keydown(tabs[0], "ArrowLeft"))
    assert.equal(tabs[1].focusCalls, 1)
  })

  test("Enter, Space, Tab, modified arrows and keys outside a tab are left alone", () => {
    withDirection("ltr")
    const {el, tabs} = tablist()
    for (const event of [
      keydown(tabs[0], "Enter"),
      keydown(tabs[0], " "),
      keydown(tabs[0], "Tab"),
      keydown(tabs[0], "ArrowRight", {altKey: true}),
      keydown(tabs[0], "ArrowRight", {shiftKey: true}),
      keydown({}, "ArrowRight")
    ]) {
      handleTabsKeydown({el}, event)
      assert.equal(event.prevented, false, event.key)
    }
    assert.deepEqual(tabs.map((t) => t.focusCalls), [0, 0, 0, 0])
  })
})

describe("LvnTabs", () => {
  test("is exported in Hooks", () => {
    assert.equal(Hooks.LvnTabs, LvnTabs)
  })

  test("mounted listens for keydown and sets one Tab stop; updated re-applies it", () => {
    withDirection("ltr")
    const {el, tabs, listeners} = tablist()
    const hook = {el, ...LvnTabs}
    hook.mounted()
    assert.equal(typeof listeners.keydown, "function")
    assert.deepEqual(tabindexes(tabs), ["0", "-1", null, "-1"])

    // A server patch writes tabindex="0" on every enabled tab again.
    for (const t of [tabs[0], tabs[1], tabs[3]]) t.setAttribute("tabindex", "0")
    hook.updated()
    assert.deepEqual(tabindexes(tabs), ["0", "-1", null, "-1"])

    listeners.keydown(keydown(tabs[0], "End"))
    assert.equal(tabs[3].focusCalls, 1)

    hook.destroyed()
    assert.equal(listeners.keydown, undefined)
  })
})
