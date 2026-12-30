// Tests for the LvnTooltip hook in priv/static/live_view_native_ui.js
// (docs/adr/R-031.md, D8). Run with `node --test test/js/tooltip.test.mjs`
// (Node 18+, no npm). The ExUnit test
// test/live_view_native/ui/hotkeys_js_test.exs runs every test/js/*.test.mjs.

import {test, describe} from "node:test"
import assert from "node:assert/strict"
import {loadHooks} from "./load_module.mjs"

const {Hooks, LvnTooltip, tooltipController} = await loadHooks()

// Fakes

function clockFake() {
  let now = 0
  let next = 1
  const pending = new Map()
  return {
    pending,
    setTimeout(fn, ms) {
      const id = next++
      pending.set(id, {fn, at: now + ms})
      return id
    },
    clearTimeout(id) {
      pending.delete(id)
    },
    tick(ms) {
      now += ms
      for (const [id, {fn, at}] of [...pending]) {
        if (at <= now) {
          pending.delete(id)
          fn()
        }
      }
    }
  }
}

function node(attrs = {}) {
  const attributes = {...attrs}
  const listeners = {}
  return {
    attributes,
    listeners,
    focusCalls: 0,
    getAttribute(name) {
      return Object.prototype.hasOwnProperty.call(attributes, name) ? attributes[name] : null
    },
    hasAttribute(name) {
      return Object.prototype.hasOwnProperty.call(attributes, name)
    },
    setAttribute(name, value) {
      attributes[name] = String(value)
    },
    removeAttribute(name) {
      delete attributes[name]
    },
    addEventListener(type, fn) {
      listeners[type] = fn
    },
    removeEventListener(type, fn) {
      if (listeners[type] === fn) delete listeners[type]
    },
    focus() {
      this.focusCalls += 1
    }
  }
}

// A tooltip "tip" around a button, in automatic mode unless `server`.
function tooltip({server = false, shown = false} = {}) {
  const bubble = node({id: "tip-text", role: "tooltip", class: "lvn-tooltip__bubble"})
  if (!shown) bubble.setAttribute("hidden", "")
  const child = node({id: "delete"})
  const attrs = {id: "tip", class: "lvn-tooltip", "data-lvn-mode": server ? "server" : "auto"}
  if (server) attrs["data-lvn-dismiss"] = "hide_hint"
  const el = {
    ...node(attrs),
    firstElementChild: child,
    querySelector(selector) {
      assert.equal(selector, ".lvn-tooltip__bubble")
      return bubble
    },
    contains: (other) => other === child || other === bubble
  }
  return {el, bubble, child}
}

function escape(key = "Escape") {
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

const noPush = {pushEvent: () => assert.fail("pushed")}

describe("automatic mode (1.4.13)", () => {
  test("shows on focus and on hover, hides when both left", () => {
    const {el, bubble} = tooltip()
    const tip = tooltipController(el, clockFake())
    assert.equal(tip.visible(), false)

    tip.focus(true)
    assert.equal(bubble.hasAttribute("hidden"), false)
    tip.focus(false)
    assert.equal(bubble.hasAttribute("hidden"), true)

    tip.hover("child", true)
    assert.equal(tip.visible(), true)
    tip.hover("child", false)
    assert.equal(tip.visible(), false)
  })

  test("stays while the pointer moves from the child onto the bubble (hoverable)", () => {
    const {el} = tooltip()
    const tip = tooltipController(el, clockFake())
    tip.hover("child", true)
    tip.hover("bubble", true)
    tip.hover("child", false)
    assert.equal(tip.visible(), true)
    tip.hover("bubble", false)
    assert.equal(tip.visible(), false)
  })

  test("Escape hides it without moving focus and calls preventDefault only when shown", () => {
    const {el, child} = tooltip()
    const tip = tooltipController(el, clockFake())

    const idle = escape()
    assert.equal(tip.escape(idle, noPush), false)
    assert.equal(idle.prevented, false)

    tip.focus(true)
    const event = escape()
    assert.equal(tip.escape(event, noPush), true)
    assert.equal(event.prevented, true)
    assert.equal(tip.visible(), false)
    assert.equal(child.focusCalls, 0)

    // It stays dismissed while focus stays, and shows again on a new hover.
    tip.hover("child", true)
    assert.equal(tip.visible(), true)

    assert.equal(tip.escape(escape("Enter"), noPush), false)
  })

  test("Escape is left to an open modal when the tooltip is behind it", () => {
    const {el} = tooltip()
    const modal = {contains: () => false}
    el.ownerDocument = {
      querySelector(selector) {
        assert.match(selector, /dialog\.lvn-dialog\[open\]/)
        return modal
      }
    }
    const tip = tooltipController(el, clockFake())
    tip.hover("child", true)
    assert.equal(tip.visible(), true)

    const event = escape()
    assert.equal(tip.escape(event, noPush), false)
    assert.equal(event.prevented, false, "the dialog's cancel still fires")

    // Inside the open modal, Escape hides the tooltip first.
    modal.contains = (other) => other === el
    const inside = escape()
    assert.equal(tip.escape(inside, noPush), true)
    assert.equal(inside.prevented, true)
  })

  test("a long press (500 ms touch) shows it; a short one or a mouse press does not", () => {
    const clock = clockFake()
    const {el} = tooltip()
    const tip = tooltipController(el, clock)

    tip.pointerDown({pointerType: "mouse"})
    clock.tick(1000)
    assert.equal(tip.visible(), false)

    tip.pointerDown({pointerType: "touch"})
    clock.tick(400)
    tip.pointerUp()
    clock.tick(1000)
    assert.equal(tip.visible(), false)

    tip.pointerDown({pointerType: "touch"})
    clock.tick(500)
    assert.equal(tip.visible(), true)
    tip.pointerUp()
    assert.equal(tip.visible(), true, "persistent after the finger lifts")

    tip.pointerDown({pointerType: "touch"})
    assert.equal(tip.visible(), false, "a second press closes it")
  })
})

describe("server mode", () => {
  test("never toggles hidden", () => {
    const {el, bubble} = tooltip({server: true})
    const tip = tooltipController(el, clockFake())
    tip.focus(true)
    tip.hover("child", true)
    assert.equal(bubble.hasAttribute("hidden"), true)

    const shown = tooltip({server: true, shown: true})
    const shownTip = tooltipController(shown.el, clockFake())
    shownTip.focus(false)
    shownTip.hover("child", false)
    assert.equal(shown.bubble.hasAttribute("hidden"), false)
  })

  test("Escape pushes on_dismiss while it is shown and engaged", () => {
    const {el, bubble} = tooltip({server: true, shown: true})
    const tip = tooltipController(el, clockFake())
    const pushes = []
    const hook = {pushEvent: (...args) => pushes.push(args)}

    assert.equal(tip.escape(escape(), hook), false, "not engaged yet")
    tip.focus(true)
    const event = escape()
    assert.equal(tip.escape(event, hook), true)
    assert.equal(event.prevented, true)
    assert.deepEqual(pushes, [["hide_hint", {lvn_widget: "tip", lvn_event: "on_dismiss"}]])
    assert.equal(bubble.hasAttribute("hidden"), false, "the server hides it")
  })

  test("Escape does nothing while the bubble is hidden", () => {
    const {el} = tooltip({server: true})
    const tip = tooltipController(el, clockFake())
    tip.focus(true)
    const event = escape()
    assert.equal(tip.escape(event, noPush), false)
    assert.equal(event.prevented, false)
  })
})

describe("LvnTooltip", () => {
  test("is exported in Hooks", () => {
    assert.equal(Hooks.LvnTooltip, LvnTooltip)
  })

  test("mounted wires child, bubble, focus and Escape; destroyed removes them", () => {
    const savedWindow = globalThis.window
    const win = node()
    globalThis.window = win
    try {
      const {el, bubble, child} = tooltip()
      const hook = {el, pushEvent: () => assert.fail("pushed"), ...LvnTooltip}
      hook.mounted()

      for (const type of ["pointerenter", "pointerleave", "pointerdown", "pointerup", "pointercancel"]) {
        assert.equal(typeof child.listeners[type], "function", type)
      }
      assert.equal(typeof bubble.listeners.pointerenter, "function")
      assert.equal(typeof el.listeners.focusin, "function")
      assert.equal(typeof win.listeners.keydown, "function")

      el.listeners.focusin()
      assert.equal(bubble.hasAttribute("hidden"), false)
      const event = escape()
      win.listeners.keydown(event)
      assert.equal(event.prevented, true)
      assert.equal(bubble.hasAttribute("hidden"), true)

      hook.destroyed()
      assert.equal(win.listeners.keydown, undefined)
      assert.equal(child.listeners.pointerenter, undefined)
    } finally {
      globalThis.window = savedWindow
    }
  })
})
