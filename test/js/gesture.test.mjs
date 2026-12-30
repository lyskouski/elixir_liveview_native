// Tests for the LvnGesture hook in priv/static/live_view_native_ui.js
// (docs/adr/R-034.md, D7). Run with `node --test test/js/gesture.test.mjs`
// (Node 18+, no npm). The ExUnit test
// test/live_view_native/ui/hotkeys_js_test.exs runs every test/js/*.test.mjs.

import {test, describe} from "node:test"
import assert from "node:assert/strict"
import {loadHooks} from "./load_module.mjs"

const {
  Hooks,
  handleKeydown,
  LvnGesture,
  gestureRecognizer,
  gestureMessage,
  gestureEnabled,
  LONG_PRESS_MS,
  DOUBLE_TAP_MS,
  SWIPE_MIN_PX,
  SWIPE_MAX_MS,
  TAP_SLOP_PX
} = await loadHooks()

// Fakes

function clockFake() {
  let now = 0
  let next = 1
  const pending = new Map()
  return {
    pending,
    now: () => now,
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
  const listeners = new Map()
  return {
    attributes,
    listeners,
    captured: [],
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
      if (!listeners.has(type)) listeners.set(type, new Set())
      listeners.get(type).add(fn)
    },
    removeEventListener(type, fn) {
      const set = listeners.get(type)
      if (set) set.delete(fn)
      if (set && set.size === 0) listeners.delete(type)
    },
    setPointerCapture(id) {
      this.captured.push(id)
    },
    dispatch(type, event) {
      for (const fn of listeners.get(type) || []) fn(event)
    }
  }
}

const ALL = [
  "on_tap",
  "on_double_tap",
  "on_long_press",
  "on_swipe_down",
  "on_swipe_left",
  "on_swipe_right",
  "on_swipe_up"
]

// A rendered GestureDetector `row` binding `events` (all by default), with
// the handler of each event equal to its name without `on_`.
function detector({
  events = ALL,
  disabled = false,
  partDisabled = [],
  inert = false,
  modal = null,
  role
} = {}) {
  const attrs = {
    id: "row",
    class: "lvn-gesture-detector" + (disabled ? " lvn-gesture-detector--disabled" : ""),
    "phx-hook": "LvnGesture",
    "data-lvn-gestures": disabled ? "" : events.filter((e) => !partDisabled.includes(e)).join(" ")
  }
  for (const event of events) {
    if (disabled || partDisabled.includes(event)) continue
    attrs["data-lvn-" + event.replace(/_/g, "-")] = event.replace(/^on_/, "")
  }
  const surfaceRole = role || (events.includes("on_tap") ? "button" : "group")
  const surface = node({class: "lvn-gesture-detector__surface", role: surfaceRole})
  const buttons = {}
  for (const event of events) {
    if (event === "on_tap") continue
    const button = node({class: "lvn-gesture-detector__action", type: "button", "data-lvn-gesture": event})
    if (disabled || partDisabled.includes(event)) button.setAttribute("disabled", "")
    buttons[event] = button
  }
  const doc = {querySelector: (selector) => (selector.includes("dialog") ? modal : null)}
  const el = {
    ...node(attrs),
    ownerDocument: doc,
    querySelector(selector) {
      if (selector === ".lvn-gesture-detector__surface") return surface
      const match = selector.match(/data-lvn-gesture="([a-z_]+)"/)
      return match ? buttons[match[1]] || null : null
    },
    closest: (selector) => (selector === "[inert]" && inert ? {} : null)
  }
  return {el, surface, buttons}
}

function hookFake() {
  const pushes = []
  return {pushes, pushEvent: (event, payload) => pushes.push({event, payload})}
}

function setup(options = {}) {
  const {el, surface, buttons} = detector(options)
  const clock = clockFake()
  const hook = hookFake()
  const r = gestureRecognizer(el, clock, hook)
  return {el, surface, buttons, clock, hook, r}
}

let pointerId = 1

function pointer(x, y, extra = {}) {
  return {clientX: x, clientY: y, pointerId: extra.pointerId ?? pointerId, pointerType: "touch", isPrimary: true, button: 0, ...extra}
}

// A press at (x, y), held for `ms`, released at (x + dx, y + dy).
function press(env, {x = 100, y = 100, dx = 0, dy = 0, ms = 50} = {}) {
  env.r.pointerDown(pointer(x, y))
  env.clock.tick(ms)
  env.r.pointerMove(pointer(x + dx, y + dy))
  env.r.pointerUp(pointer(x + dx, y + dy))
}

function events(env) {
  return env.hook.pushes.map((p) => p.payload.lvn_event)
}

function keyEvent(key, target, extra = {}) {
  return {
    key,
    target,
    repeat: false,
    prevented: false,
    defaultPrevented: false,
    preventDefault() {
      this.prevented = true
      this.defaultPrevented = true
    },
    ...extra
  }
}

function clickEvent(detail = 1) {
  return {
    detail,
    prevented: false,
    stopped: false,
    preventDefault() {
      this.prevented = true
    },
    stopPropagation() {
      this.stopped = true
    }
  }
}

describe("registration", () => {
  test("Hooks exports LvnGesture", () => {
    assert.equal(Hooks.LvnGesture, LvnGesture)
    assert.equal(typeof LvnGesture.mounted, "function")
    assert.equal(typeof LvnGesture.destroyed, "function")
  })

  test("the thresholds are the ADR's", () => {
    assert.equal(LONG_PRESS_MS, 500)
    assert.equal(DOUBLE_TAP_MS, 300)
    assert.equal(SWIPE_MIN_PX, 48)
    assert.equal(SWIPE_MAX_MS, 1000)
    assert.equal(TAP_SLOP_PX, 10)
  })
})

describe("tap", () => {
  test("a short press pushes one on_tap when on_double_tap is not bound, at once", () => {
    const env = setup({events: ["on_tap", "on_swipe_left"]})
    press(env, {dx: 3, dy: -2})
    assert.deepEqual(env.hook.pushes, [{event: "tap", payload: {lvn_widget: "row", lvn_event: "on_tap"}}])
    env.clock.tick(5000)
    assert.equal(env.hook.pushes.length, 1)
  })

  test("with on_double_tap bound, one tap is sent after the double tap window", () => {
    const env = setup()
    press(env)
    assert.deepEqual(events(env), [])
    env.clock.tick(DOUBLE_TAP_MS - 1)
    assert.deepEqual(events(env), [])
    env.clock.tick(1)
    assert.deepEqual(events(env), ["on_tap"])
  })

  test("nothing is pushed on pointerdown alone (2.5.2)", () => {
    const env = setup({events: ["on_tap"]})
    env.r.pointerDown(pointer(10, 10))
    env.clock.tick(100)
    assert.deepEqual(events(env), [])
  })

  test("moving away before release cancels the tap (2.5.2)", () => {
    const env = setup({events: ["on_tap"]})
    press(env, {dx: TAP_SLOP_PX + 5})
    env.clock.tick(1000)
    assert.deepEqual(events(env), [])
  })

  test("a press held longer than a tap is no tap", () => {
    const env = setup({events: ["on_tap"]})
    press(env, {ms: 600})
    assert.deepEqual(events(env), [])
  })

  test("a second pointer cancels the sequence", () => {
    const env = setup({events: ["on_tap"]})
    env.r.pointerDown(pointer(10, 10, {pointerId: 1}))
    env.r.pointerDown(pointer(50, 50, {pointerId: 2, isPrimary: false}))
    env.r.pointerUp(pointer(10, 10, {pointerId: 1}))
    assert.deepEqual(events(env), [])
  })

  test("a lost pointerup does not swallow the next tap of the same pointer", () => {
    const env = setup({events: ["on_tap", "on_long_press"]})
    env.r.pointerDown(pointer(10, 10, {pointerId: 1}))
    // The pointerup never arrives; the same pointer presses again.
    env.clock.tick(100)
    env.r.pointerDown(pointer(10, 10, {pointerId: 1}))
    env.clock.tick(50)
    env.r.pointerUp(pointer(10, 10, {pointerId: 1}))
    assert.deepEqual(events(env), ["on_tap"])
    assert.equal(env.r.pending(), 0, "the stale long press timer is cleared")
  })
})

describe("double tap", () => {
  test("two quick taps push one on_double_tap and no on_tap", () => {
    const env = setup()
    press(env, {x: 100, y: 100})
    env.clock.tick(100)
    press(env, {x: 110, y: 105})
    env.clock.tick(5000)
    assert.deepEqual(env.hook.pushes, [
      {event: "double_tap", payload: {lvn_widget: "row", lvn_event: "on_double_tap"}}
    ])
  })

  test("a second tap after the window is a second tap", () => {
    const env = setup()
    press(env)
    env.clock.tick(DOUBLE_TAP_MS + 10)
    press(env)
    env.clock.tick(DOUBLE_TAP_MS)
    assert.deepEqual(events(env), ["on_tap", "on_tap"])
  })

  test("a second tap too far away is not a double tap", () => {
    const env = setup()
    press(env, {x: 0, y: 0})
    env.clock.tick(50)
    press(env, {x: 200, y: 0})
    env.clock.tick(DOUBLE_TAP_MS)
    assert.deepEqual(events(env), ["on_tap", "on_tap"])
  })
})

describe("long press", () => {
  test("held 500 ms pushes on_long_press and no tap follows", () => {
    const env = setup()
    env.r.pointerDown(pointer(10, 10))
    env.clock.tick(LONG_PRESS_MS - 1)
    assert.deepEqual(events(env), [])
    env.clock.tick(1)
    assert.deepEqual(events(env), ["on_long_press"])
    env.r.pointerUp(pointer(10, 10))
    env.clock.tick(5000)
    assert.deepEqual(events(env), ["on_long_press"])
  })

  test("moving more than the slop cancels it", () => {
    const env = setup()
    env.r.pointerDown(pointer(10, 10))
    env.r.pointerMove(pointer(30, 10))
    env.clock.tick(LONG_PRESS_MS)
    assert.deepEqual(events(env), [])
  })

  test("the touch context menu is prevented only while a long press is pending", () => {
    const env = setup()
    env.r.pointerDown(pointer(10, 10))
    const menu = clickEvent()
    env.r.contextMenu(menu)
    assert.equal(menu.prevented, true)

    const late = clickEvent()
    env.clock.tick(LONG_PRESS_MS)
    env.r.contextMenu(late)
    assert.equal(late.prevented, false)
  })
})

describe("swipe", () => {
  for (const [name, dx, dy] of [
    ["on_swipe_left", -SWIPE_MIN_PX, 0],
    ["on_swipe_right", SWIPE_MIN_PX, 0],
    ["on_swipe_up", 0, -SWIPE_MIN_PX],
    ["on_swipe_down", 0, SWIPE_MIN_PX]
  ]) {
    test(`a ${SWIPE_MIN_PX} px move pushes ${name}`, () => {
      const env = setup()
      press(env, {dx, dy, ms: 200})
      env.clock.tick(5000)
      assert.deepEqual(env.hook.pushes, [
        {event: name.replace(/^on_/, ""), payload: {lvn_widget: "row", lvn_event: name}}
      ])
    })
  }

  test("the dominant axis wins", () => {
    const env = setup()
    press(env, {dx: 60, dy: -40, ms: 200})
    assert.deepEqual(events(env), ["on_swipe_right"])
  })

  test("an unbound direction pushes nothing and is no tap", () => {
    const env = setup({events: ["on_tap", "on_swipe_left"]})
    press(env, {dy: -80, ms: 200})
    env.clock.tick(5000)
    assert.deepEqual(events(env), [])
  })

  test("a move under the threshold pushes nothing", () => {
    const env = setup()
    press(env, {dx: -(SWIPE_MIN_PX - 1), ms: 200})
    env.clock.tick(5000)
    assert.deepEqual(events(env), [])
  })

  test("a move slower than 1000 ms pushes nothing", () => {
    const env = setup()
    env.r.pointerDown(pointer(100, 100))
    // Moving at once cancels the long press; the release comes too late.
    env.r.pointerMove(pointer(50, 100))
    env.clock.tick(SWIPE_MAX_MS + 1)
    env.r.pointerUp(pointer(0, 100))
    env.clock.tick(5000)
    assert.deepEqual(events(env), [])
  })

  test("pointercancel aborts every gesture", () => {
    const env = setup()
    env.r.pointerDown(pointer(10, 10))
    env.r.pointerMove(pointer(-80, 10))
    env.r.pointerCancel()
    env.r.pointerUp(pointer(-80, 10))
    env.clock.tick(5000)
    assert.deepEqual(events(env), [])

    // A pending tap and a pending long press are dropped too.
    press(env)
    env.r.pointerDown(pointer(10, 10))
    env.r.pointerCancel()
    env.clock.tick(5000)
    assert.deepEqual(events(env), [])
    assert.equal(env.r.pending(), 0)
  })
})

describe("guards", () => {
  test("a disabled detector pushes nothing", () => {
    const env = setup({disabled: true})
    press(env)
    press(env, {dx: -80})
    env.r.pointerDown(pointer(0, 0))
    env.clock.tick(5000)
    env.r.keyDown(keyEvent("Enter", env.surface))
    assert.deepEqual(events(env), [])
  })

  test("a disabled gesture pushes nothing, the others still work", () => {
    const env = setup({partDisabled: ["on_swipe_left"]})
    press(env, {dx: -80})
    assert.deepEqual(events(env), [])
    press(env, {dx: 80})
    assert.deepEqual(events(env), ["on_swipe_right"])
  })

  test("a disabled part button wins over a stale data-lvn-gestures", () => {
    const env = setup()
    env.buttons.on_swipe_up.setAttribute("disabled", "")
    assert.equal(gestureEnabled(env.el, "on_swipe_up"), false)
    press(env, {dy: -80})
    assert.deepEqual(events(env), [])
  })

  test("inside an inert subtree nothing is pushed", () => {
    const env = setup({inert: true})
    press(env, {dx: -80})
    env.r.keyDown(keyEvent("Enter", env.surface))
    env.clock.tick(5000)
    assert.deepEqual(events(env), [])
  })

  test("behind an open modal nothing is pushed", () => {
    const modal = {contains: () => false}
    const env = setup({modal})
    press(env, {dx: -80})
    env.r.keyDown(keyEvent("Enter", env.surface))
    assert.deepEqual(events(env), [])
  })

  test("gestureMessage reads the handler from the data attribute", () => {
    const {el} = detector()
    assert.deepEqual(gestureMessage(el, "on_swipe_up"), {
      event: "swipe_up",
      payload: {lvn_widget: "row", lvn_event: "on_swipe_up"}
    })
    assert.equal(gestureMessage(el, "on_nothing"), null)
  })
})

describe("keyboard (2.1.1, 2.1.2)", () => {
  test("Enter on the focused surface pushes on_tap at once", () => {
    const env = setup()
    const event = keyEvent("Enter", env.surface)
    env.r.keyDown(event)
    assert.equal(event.prevented, true)
    assert.deepEqual(env.hook.pushes, [{event: "tap", payload: {lvn_widget: "row", lvn_event: "on_tap"}}])
  })

  test("Space pushes on_tap on key up, as a native button", () => {
    const env = setup()
    const down = keyEvent(" ", env.surface)
    env.r.keyDown(down)
    assert.equal(down.prevented, true)
    assert.deepEqual(events(env), [])
    env.r.keyUp(keyEvent(" ", env.surface))
    assert.deepEqual(events(env), ["on_tap"])
  })

  test("other keys, modifiers, repeats and other targets push nothing", () => {
    const env = setup()
    const tab = keyEvent("Tab", env.surface)
    env.r.keyDown(tab)
    assert.equal(tab.prevented, false, "Tab is never prevented")
    const shiftTab = keyEvent("Tab", env.surface, {shiftKey: true})
    env.r.keyDown(shiftTab)
    assert.equal(shiftTab.prevented, false)

    env.r.keyDown(keyEvent("a", env.surface))
    env.r.keyDown(keyEvent("Escape", env.surface))
    env.r.keyDown(keyEvent("Enter", env.surface, {ctrlKey: true}))
    env.r.keyDown(keyEvent("Enter", env.surface, {repeat: true}))
    env.r.keyDown(keyEvent("Enter", env.buttons.on_double_tap))
    env.r.keyUp(keyEvent(" ", env.surface))
    assert.deepEqual(events(env), [])
  })

  test("a group surface (no on_tap) handles no key", () => {
    const env = setup({events: ["on_swipe_left"]})
    const enter = keyEvent("Enter", env.surface)
    env.r.keyDown(enter)
    assert.equal(enter.prevented, false)
    assert.deepEqual(events(env), [])
  })
})

describe("click (D7, option 2A)", () => {
  test("the click that ends a watched pointer sequence is stopped", () => {
    const env = setup({events: ["on_tap"]})
    press(env)
    const click = clickEvent(1)
    env.r.click(click)
    assert.equal(click.stopped, true)
    assert.equal(click.prevented, true)
    assert.deepEqual(events(env), ["on_tap"], "on_tap is sent once, by the hook")
  })

  test("a click after a swipe is stopped, so no on_tap follows the swipe", () => {
    const env = setup()
    press(env, {dx: -80})
    const click = clickEvent(1)
    env.r.click(click)
    assert.equal(click.stopped, true)
    assert.deepEqual(events(env), ["on_swipe_left"])
  })

  test("a click with no pointer sequence or a synthetic one passes to phx-click", () => {
    const env = setup({events: ["on_tap"]})
    const plain = clickEvent(1)
    env.r.click(plain)
    assert.equal(plain.stopped, false)

    press(env)
    const synthetic = clickEvent(0)
    env.r.click(synthetic)
    assert.equal(synthetic.stopped, false)
  })
})

describe("hotkeys through LvnHotkeys (2.1.4)", () => {
  // The rendered surface and a part button, as HTMLRenderer writes them.
  function control(tag, attrs) {
    return {
      ...node(attrs),
      tagName: tag.toUpperCase(),
      disabled: Object.prototype.hasOwnProperty.call(attrs, "disabled"),
      isContentEditable: false,
      closest: () => null
    }
  }

  const surface = control("div", {
    class: "lvn-gesture-detector__surface",
    role: "button",
    tabindex: "0",
    "aria-keyshortcuts": "Alt+O",
    "phx-click": "open",
    "phx-value-lvn_widget": "row",
    "phx-value-lvn_event": "on_tap"
  })

  const like = control("button", {
    class: "lvn-gesture-detector__action",
    type: "button",
    "aria-keyshortcuts": "Alt+L",
    "phx-click": "like",
    "phx-value-lvn_widget": "row",
    "phx-value-lvn_event": "on_double_tap"
  })

  const off = control("button", {
    class: "lvn-gesture-detector__action",
    type: "button",
    disabled: "",
    "aria-keyshortcuts": "Alt+A"
  })

  const app = {querySelectorAll: () => [surface, like, off]}

  function keydown(key, code) {
    return {
      key,
      code,
      altKey: true,
      ctrlKey: false,
      metaKey: false,
      shiftKey: false,
      repeat: false,
      isComposing: false,
      defaultPrevented: false,
      target: control("body", {}),
      preventDefault() {
        this.defaultPrevented = true
      }
    }
  }

  test("the action hotkey sends on_tap and a part hotkey sends its gesture", () => {
    const hook = {el: app, ...hookFake()}
    handleKeydown(hook, keydown("o", "KeyO"))
    handleKeydown(hook, keydown("l", "KeyL"))
    assert.deepEqual(hook.pushes, [
      {event: "open", payload: {lvn_widget: "row", lvn_event: "on_tap", lvn_hotkey: "Alt+O"}},
      {event: "like", payload: {lvn_widget: "row", lvn_event: "on_double_tap", lvn_hotkey: "Alt+L"}}
    ])
  })

  test("the hotkey of a disabled part button sends nothing", () => {
    const hook = {el: app, ...hookFake()}
    const event = keydown("a", "KeyA")
    handleKeydown(hook, event)
    assert.deepEqual(hook.pushes, [])
    assert.equal(event.defaultPrevented, false)
  })
})

describe("hook lifecycle", () => {
  test("mounted listens on the surface; destroyed removes every listener and timer", () => {
    const {el, surface} = detector()
    const clock = clockFake()
    const hook = {el, clock, ...hookFake()}
    LvnGesture.mounted.call(hook)

    const types = [...surface.listeners.keys()].sort()
    assert.deepEqual(types, [
      "click",
      "contextmenu",
      "keydown",
      "keyup",
      "pointercancel",
      "pointerdown",
      "pointermove",
      "pointerup"
    ])

    surface.dispatch("pointerdown", pointer(10, 10))
    assert.deepEqual(surface.captured, [pointerId])
    surface.dispatch("pointerup", pointer(10, 10))
    surface.dispatch("pointerdown", pointer(10, 10))
    assert.ok(clock.pending.size > 0, "a tap and a long press are pending")

    LvnGesture.destroyed.call(hook)
    assert.equal(surface.listeners.size, 0)
    assert.equal(clock.pending.size, 0)
    clock.tick(5000)
    assert.deepEqual(hook.pushes, [])
  })

  test("the hook pushes through its own pushEvent with the R-009 wire format", () => {
    const {el, surface} = detector({events: ["on_tap", "on_swipe_right"]})
    const clock = clockFake()
    const hook = {el, clock, ...hookFake()}
    LvnGesture.mounted.call(hook)

    surface.dispatch("pointerdown", pointer(0, 0))
    clock.tick(100)
    surface.dispatch("pointerup", pointer(90, 0))
    surface.dispatch("keydown", keyEvent("Enter", surface))

    assert.deepEqual(hook.pushes, [
      {event: "swipe_right", payload: {lvn_widget: "row", lvn_event: "on_swipe_right"}},
      {event: "tap", payload: {lvn_widget: "row", lvn_event: "on_tap"}}
    ])
    for (const {payload} of hook.pushes) assert.deepEqual(Object.keys(payload).sort(), ["lvn_event", "lvn_widget"])
    LvnGesture.destroyed.call(hook)
  })
})
