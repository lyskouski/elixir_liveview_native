// Tests for the client behaviour hot reload relies on (docs/adr/R-095.md):
// a reload re-renders the screen with the same `data-lvn-nav`, so the
// LvnScreen hook must not move focus or scroll, and the "Hide" button of the
// compile error panel is pressed by Escape through LvnHotkeys. No new hook
// exists for hot reload. Run with `node --test test/js/hot_reload_focus.test.mjs`
// (Node 18+, no npm); test/live_view_native/ui/hotkeys_js_test.exs runs it
// too.

import {test, describe} from "node:test"
import assert from "node:assert/strict"
import {loadHooks} from "./load_module.mjs"

const {LvnScreen, handleKeydown} = await loadHooks()

// Fakes

// An element with attributes, children, a focus counter and a scrollTop.
function element(tag, id, attrs = {}, props = {}) {
  const attributes = id ? {id, ...attrs} : {...attrs}
  return {
    tagName: tag.toUpperCase(),
    id,
    disabled: false,
    isContentEditable: false,
    children: [],
    parent: null,
    focusCalls: 0,
    scrollTop: 0,
    ownerDocument: null,
    classList: {add() {}, remove() {}, [Symbol.iterator]: function* () {}},
    ...props,
    getAttribute(name) {
      return Object.prototype.hasOwnProperty.call(attributes, name) ? attributes[name] : null
    },
    hasAttribute(name) {
      return Object.prototype.hasOwnProperty.call(attributes, name)
    },
    setAttribute(name, value) {
      attributes[name] = String(value)
    },
    append(child) {
      child.parent = this
      this.children.push(child)
      return child
    },
    contains(other) {
      for (let node = other; node; node = node.parent) if (node === this) return true
      return false
    },
    closest() {
      return null
    },
    focus() {
      this.focusCalls += 1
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

function documentFake(modal = null) {
  const byId = new Map()
  return {
    byId,
    getElementById(id) {
      return byId.get(id) || null
    },
    querySelector() {
      return modal
    }
  }
}

// The fixture's second screen after a reload: the screen container, a
// focused button and a ScrollView, both scrolled.
function screen(nav) {
  const doc = documentFake()
  const container = element("div", "lvn-screen", {
    class: "lvn-screen",
    tabindex: "-1",
    "data-lvn-nav": nav
  })
  const scroll = container.append(element("div", "scroll", {class: "lvn-scroll-view", tabindex: "0"}))
  const button = container.append(element("button", "item-back", {type: "button"}))
  for (const el of [container, scroll, button]) {
    el.ownerDocument = doc
    doc.byId.set(el.id, el)
  }
  container.scrollTop = 40
  scroll.scrollTop = 120
  return {container, scroll, button}
}

function screenHook(el) {
  const instance = Object.create(LvnScreen)
  instance.el = el
  return instance
}

function withWindow(fun) {
  const had = Object.prototype.hasOwnProperty.call(globalThis, "window")
  const old = globalThis.window
  globalThis.window = {matchMedia: () => ({matches: true})}
  try {
    return fun()
  } finally {
    if (had) globalThis.window = old
    else delete globalThis.window
  }
}

function hideButton() {
  return element("button", "lvn-hot-reload-hide", {
    type: "button",
    "phx-click": "lvn:hot_reload_hide",
    "phx-value-lvn_widget": "lvn-hot-reload-hide",
    "aria-label": "Hide compile error",
    "aria-keyshortcuts": "Escape"
  })
}

function app(...children) {
  const root = element("div", "lvn-app", {class: "lvn-app", "phx-hook": "LvnHotkeys"})
  for (const child of children) root.append(child)
  return root
}

function hotkeysHook(el) {
  const pushed = []
  return {el, pushed, pushEvent: (event, payload) => pushed.push([event, payload])}
}

function escape(fields = {}) {
  return {
    key: "Escape",
    code: "Escape",
    ctrlKey: false,
    altKey: false,
    metaKey: false,
    shiftKey: false,
    isComposing: false,
    repeat: false,
    defaultPrevented: false,
    target: element("body", null),
    prevented: 0,
    ...fields,
    preventDefault() {
      this.prevented += 1
    }
  }
}

describe("a reload keeps focus and scroll (2.4.3)", () => {
  test("an update with the same data-lvn-nav calls no focus() and keeps every scrollTop", () => {
    withWindow(() => {
      const {container, scroll, button} = screen("3")
      const hook = screenHook(container)
      hook.mounted()

      // LiveView patched the screen in place: same element, same counter.
      hook.updated()
      hook.updated()

      assert.equal(container.focusCalls + scroll.focusCalls + button.focusCalls, 0)
      assert.equal(container.scrollTop, 40)
      assert.equal(scroll.scrollTop, 120)
    })
  })

  test("a navigation (a new data-lvn-nav) still moves focus, so the fake is live", () => {
    withWindow(() => {
      const {container} = screen("3")
      const hook = screenHook(container)
      hook.mounted()
      container.setAttribute("data-lvn-nav", "4")
      hook.updated()
      assert.equal(container.focusCalls, 1)
    })
  })
})

describe("the Hide hotkey of the compile error panel (2.1.1, 2.1.4)", () => {
  test("Escape pushes lvn:hot_reload_hide with the claimed hotkey", () => {
    const hook = hotkeysHook(app(hideButton(), element("button", "inc", {type: "button"})))
    const event = escape()
    handleKeydown(hook, event)

    assert.deepEqual(hook.pushed, [
      [
        "lvn:hot_reload_hide",
        {lvn_widget: "lvn-hot-reload-hide", lvn_event: "on_press", lvn_hotkey: "Escape"}
      ]
    ])
    assert.equal(event.prevented, 1)
  })

  test("does nothing when a dialog already handled Escape", () => {
    const hook = hotkeysHook(app(hideButton()))
    const event = escape({defaultPrevented: true})
    handleKeydown(hook, event)
    assert.deepEqual(hook.pushed, [])
    assert.equal(event.prevented, 0)
  })

  test("does nothing while a modal is open, so Escape closes the modal first", () => {
    const modal = element("dialog", "dialog", {open: ""})
    const button = hideButton()
    button.ownerDocument = documentFake(modal)
    const hook = hotkeysHook(app(button))
    handleKeydown(hook, escape())
    assert.deepEqual(hook.pushed, [])
  })

  test("other keys, such as Tab, are left alone", () => {
    const hook = hotkeysHook(app(hideButton()))
    const event = escape({key: "Tab", code: "Tab"})
    handleKeydown(hook, event)
    assert.deepEqual(hook.pushed, [])
    assert.equal(event.prevented, 0)
  })
})
