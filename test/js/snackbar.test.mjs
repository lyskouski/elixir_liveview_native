// Tests for the LvnSnackbar hook in priv/static/live_view_native_ui.js
// (docs/adr/R-031.md, D8). Run with `node --test test/js/snackbar.test.mjs`
// (Node 18+, no npm). The ExUnit test
// test/live_view_native/ui/hotkeys_js_test.exs runs every test/js/*.test.mjs.

import {test, describe} from "node:test"
import assert from "node:assert/strict"
import {loadHooks} from "./load_module.mjs"

const {
  Hooks,
  LvnSnackbar,
  snackbarTimer,
  snackbarTimeUp,
  snackbarDismissMessage,
  handleSnackbarKeydown
} = await loadHooks()

// Fakes

// A clock whose timeouts run only when the test calls `tick(ms)`.
function clockFake() {
  let now = 0
  let next = 1
  const pending = new Map()
  return {
    pending,
    setTimeout(fn, ms) {
      const id = next++
      pending.set(id, {fn, at: now + ms, ms})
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

// A snackbar region: open unless `open` is false, with a duration unless
// `duration` is null, and a close button bound to "close_snackbar". `modal`
// is the open modal the document reports, if any.
function snackbar({open = true, duration = "6000", message = "Saved", modal = null} = {}) {
  const focusCalls = []
  const attrs = {
    id: "saved",
    class: open ? "lvn-snackbar lvn-snackbar--open" : "lvn-snackbar",
    role: "status"
  }
  if (duration !== null) attrs["data-lvn-duration"] = duration
  const close = {
    getAttribute(name) {
      return {
        "phx-click": "close_snackbar",
        "phx-value-lvn_widget": "saved",
        "phx-value-lvn_event": "on_dismiss"
      }[name] ?? null
    },
    focus: () => focusCalls.push("close")
  }
  const text = {textContent: message}
  const doc = {querySelector: () => modal}
  const listeners = {}
  const el = {
    ownerDocument: doc,
    getAttribute(name) {
      return Object.prototype.hasOwnProperty.call(attrs, name) ? attrs[name] : null
    },
    setAttribute(name, value) {
      attrs[name] = value
    },
    querySelector(selector) {
      if (selector === ".lvn-snackbar__close") return open ? close : null
      if (selector === ".lvn-snackbar__message") return open ? text : null
      throw new Error(`unexpected selector ${selector}`)
    },
    contains: () => false,
    addEventListener(type, fn) {
      listeners[type] = fn
    },
    focus: () => focusCalls.push("region")
  }
  return {el, attrs, text, listeners, focusCalls, doc}
}

function escape(key = "Escape") {
  return {
    key,
    prevented: false,
    defaultPrevented: false,
    isComposing: false,
    preventDefault() {
      this.prevented = true
      this.defaultPrevented = true
    }
  }
}

describe("snackbarTimer (2.2.1)", () => {
  test("fires once after the duration", () => {
    const clock = clockFake()
    const {el} = snackbar()
    let ends = 0
    const timer = snackbarTimer(el, clock)
    timer.start(() => ends++)
    assert.equal(timer.running(), true)
    clock.tick(5999)
    assert.equal(ends, 0)
    clock.tick(1)
    assert.equal(ends, 1)
    assert.equal(timer.running(), false)
  })

  test("pauses while pointer or focus is inside and restarts from the full duration", () => {
    const clock = clockFake()
    const {el} = snackbar()
    let ends = 0
    const timer = snackbarTimer(el, clock)
    timer.start(() => ends++)
    clock.tick(5000)

    timer.pointer(true)
    assert.equal(timer.running(), false)
    timer.focus(true)
    timer.pointer(false)
    assert.equal(timer.running(), false, "focus is still inside")
    clock.tick(60000)
    assert.equal(ends, 0)

    timer.focus(false)
    assert.equal(timer.running(), true)
    clock.tick(5999)
    assert.equal(ends, 0)
    clock.tick(1)
    assert.equal(ends, 1)
  })

  test("never starts without a duration (an action, or :infinity) or while closed", () => {
    const clock = clockFake()
    for (const options of [{duration: null}, {open: false}, {duration: "nope"}, {duration: "0"}]) {
      const timer = snackbarTimer(snackbar(options).el, clock)
      timer.start(() => assert.fail("fired"))
      assert.equal(timer.running(), false, JSON.stringify(options))
    }
    clock.tick(100000)
  })

  test("stop clears it", () => {
    const clock = clockFake()
    const timer = snackbarTimer(snackbar().el, clock)
    timer.start(() => assert.fail("fired"))
    timer.stop()
    clock.tick(10000)
    assert.equal(clock.pending.size, 0)
  })
})

describe("snackbarTimeUp", () => {
  test("pushes the close button's on_dismiss", () => {
    const {el} = snackbar()
    const pushes = []
    const hook = {el, pushEvent: (...args) => pushes.push(args), timer: {start: () => assert.fail()}}
    assert.equal(snackbarTimeUp(hook), true)
    assert.deepEqual(pushes, [["close_snackbar", {lvn_widget: "saved", lvn_event: "on_dismiss"}]])
    assert.deepEqual(snackbarDismissMessage(el), {
      event: "close_snackbar",
      payload: {lvn_widget: "saved", lvn_event: "on_dismiss"}
    })
  })

  test("starts again instead while a modal dialog is open", () => {
    const modal = {contains: () => false}
    const {el} = snackbar({modal})
    let restarts = 0
    const hook = {el, pushEvent: () => assert.fail("pushed"), timer: {start: () => restarts++}}
    assert.equal(snackbarTimeUp(hook), false)
    assert.equal(restarts, 1)
  })
})

describe("Escape", () => {
  test("pushes on_dismiss and calls preventDefault", () => {
    const {el} = snackbar()
    const pushes = []
    const event = escape()
    handleSnackbarKeydown({el, pushEvent: (...args) => pushes.push(args)}, event)
    assert.equal(event.prevented, true)
    assert.equal(pushes.length, 1)
  })

  test("other keys and a closed snackbar are left alone", () => {
    const pushes = []
    for (const key of ["Enter", "Tab", " "]) {
      const event = escape(key)
      handleSnackbarKeydown({el: snackbar().el, pushEvent: (...a) => pushes.push(a)}, event)
      assert.equal(event.prevented, false, key)
    }
    const event = escape()
    handleSnackbarKeydown({el: snackbar({open: false}).el, pushEvent: (...a) => pushes.push(a)}, event)
    assert.equal(event.prevented, false)
    assert.deepEqual(pushes, [])
  })
})

describe("LvnSnackbar", () => {
  test("is exported in Hooks", () => {
    assert.equal(Hooks.LvnSnackbar, LvnSnackbar)
  })

  test("never moves focus, listens for pointer, focus and keys, and restarts on a new message", () => {
    const clock = clockFake()
    const savedSet = globalThis.setTimeout
    const savedClear = globalThis.clearTimeout
    globalThis.setTimeout = clock.setTimeout
    globalThis.clearTimeout = clock.clearTimeout

    try {
      const {el, text, listeners, focusCalls, attrs} = snackbar({open: false})
      const pushes = []
      const hook = {el, pushEvent: (...args) => pushes.push(args), ...LvnSnackbar}
      hook.mounted()

      for (const type of ["pointerenter", "pointerleave", "focusin", "focusout", "keydown"]) {
        assert.equal(typeof listeners[type], "function", type)
      }
      assert.equal(clock.pending.size, 0, "closed: no timer")

      // The server opened it.
      attrs.class = "lvn-snackbar lvn-snackbar--open"
      hook.el.querySelector = (selector) =>
        selector === ".lvn-snackbar__message"
          ? text
          : {
              getAttribute: (name) =>
                ({
                  "phx-click": "close_snackbar",
                  "phx-value-lvn_widget": "saved",
                  "phx-value-lvn_event": "on_dismiss"
                })[name] ?? null
            }
      hook.updated()
      assert.equal(clock.pending.size, 1)

      listeners.pointerenter()
      assert.equal(clock.pending.size, 0)
      listeners.pointerleave()
      clock.tick(6000)
      assert.equal(pushes.length, 1)

      hook.destroyed()
      assert.deepEqual(focusCalls, [])
    } finally {
      globalThis.setTimeout = savedSet
      globalThis.clearTimeout = savedClear
    }
  })
})
