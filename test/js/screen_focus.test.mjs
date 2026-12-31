// Tests for the LvnScreen hook in priv/static/live_view_native_ui.js
// (docs/adr/R-063.md). Run with `node --test test/js/screen_focus.test.mjs`
// (Node 18+, no npm). The ExUnit test
// test/live_view_native/ui/hotkeys_js_test.exs runs every test/js/*.test.mjs.

import {test, describe} from "node:test"
import assert from "node:assert/strict"
import {loadHooks} from "./load_module.mjs"

const {Hooks, LvnScreen, focusTarget, prefersReducedMotion, restartTransition} =
  await loadHooks()

// Fakes

// A fake element with attributes, children, a `focus()` call counter and an
// `addEventListener` recorder. `doc` is shared by every element of one tree.
function element(id, attrs = {}, {disabled = false, doc = null} = {}) {
  const attributes = id ? {id, ...attrs} : {...attrs}
  const el = {
    id,
    disabled,
    children: [],
    parent: null,
    focusCalls: 0,
    listeners: [],
    ownerDocument: doc,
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
    contains(other) {
      for (let node = other; node; node = node.parent) if (node === this) return true
      return false
    },
    append(child) {
      child.parent = this
      this.children.push(child)
      return child
    },
    focus() {
      this.focusCalls += 1
    },
    addEventListener(type) {
      this.listeners.push(type)
    }
  }
  return el
}

// A document with `getElementById` over every element created through it.
function documentFake() {
  const byId = new Map()
  const doc = {
    getElementById(id) {
      return byId.get(id) || null
    },
    create(id, attrs = {}, opts = {}) {
      const el = element(id, attrs, {...opts, doc})
      if (id) byId.set(id, el)
      return el
    }
  }
  return doc
}

// A screen container with an "open" button inside, a disabled "off" button
// inside, and an "outside" button that is not in the container.
function screenTree(attrs = {}) {
  const doc = documentFake()
  const container = doc.create("lvn-screen", {
    class: "lvn-screen",
    tabindex: "-1",
    "data-lvn-nav": "0",
    ...attrs
  })
  const column = container.append(doc.create(null))
  const open = column.append(doc.create("open", {type: "button"}))
  const off = column.append(doc.create("off", {type: "button"}, {disabled: true}))
  const offAttr = column.append(doc.create("off-attr", {type: "button", disabled: ""}))
  const outside = doc.create("outside", {type: "button"})
  return {doc, container, open, off, offAttr, outside}
}

function hook(el) {
  const instance = Object.create(LvnScreen)
  instance.el = el
  return instance
}

function totalFocus(...els) {
  return els.reduce((sum, el) => sum + el.focusCalls, 0)
}

// Runs `fun` with `globalThis.window` set to a fake with `matchMedia`.
function withWindow(win, fun) {
  const had = Object.prototype.hasOwnProperty.call(globalThis, "window")
  const old = globalThis.window
  globalThis.window = win
  try {
    return fun()
  } finally {
    if (had) globalThis.window = old
    else delete globalThis.window
  }
}

function matchMediaWindow(matches) {
  const queries = []
  return {
    queries,
    matchMedia(query) {
      queries.push(query)
      return {matches: matches && query === "(prefers-reduced-motion: reduce)", media: query}
    }
  }
}

describe("focusTarget (2.4.3)", () => {
  test("returns the element named by data-lvn-focus when it is inside and enabled", () => {
    const {container, open} = screenTree({"data-lvn-focus": "open"})
    assert.equal(focusTarget(container), open)
  })

  test("returns the container when data-lvn-focus is missing", () => {
    const {container} = screenTree()
    assert.equal(focusTarget(container), container)
  })

  test("returns the container when data-lvn-focus is empty", () => {
    const {container} = screenTree({"data-lvn-focus": ""})
    assert.equal(focusTarget(container), container)
  })

  test("returns the container when the id is unknown", () => {
    const {container} = screenTree({"data-lvn-focus": "nope"})
    assert.equal(focusTarget(container), container)
  })

  test("returns the container when the element is outside it", () => {
    const {container} = screenTree({"data-lvn-focus": "outside"})
    assert.equal(focusTarget(container), container)
  })

  test("returns the container when the element is disabled (property or attribute)", () => {
    for (const id of ["off", "off-attr"]) {
      const {container} = screenTree({"data-lvn-focus": id})
      assert.equal(focusTarget(container), container, id)
    }
  })

  test("returns the container when data-lvn-focus names the container itself", () => {
    const {container} = screenTree({"data-lvn-focus": "lvn-screen"})
    assert.equal(focusTarget(container), container)
  })

  test("falls back to globalThis.document when the element has no ownerDocument", () => {
    const {doc, container, open} = screenTree({"data-lvn-focus": "open"})
    container.ownerDocument = null
    const had = Object.prototype.hasOwnProperty.call(globalThis, "document")
    const old = globalThis.document
    globalThis.document = doc
    try {
      assert.equal(focusTarget(container), open)
    } finally {
      if (had) globalThis.document = old
      else delete globalThis.document
    }
  })
})

describe("LvnScreen (2.4.3)", () => {
  test("mounted() never calls focus()", () => {
    const {container, open, outside} = screenTree({"data-lvn-focus": "open"})
    hook(container).mounted()
    assert.equal(totalFocus(container, open, outside), 0)
  })

  test("updated() with an unchanged data-lvn-nav never calls focus()", () => {
    const {container, open} = screenTree()
    const h = hook(container)
    h.mounted()
    h.updated()
    h.updated()
    assert.equal(totalFocus(container, open), 0)
  })

  test("updated() focuses the container exactly once when data-lvn-nav changed (push)", () => {
    const {container, open} = screenTree()
    const h = hook(container)
    h.mounted()
    container.setAttribute("data-lvn-nav", "1")
    h.updated()
    assert.equal(container.focusCalls, 1)
    assert.equal(open.focusCalls, 0)

    // A later render without a navigation (a counter update) does nothing.
    h.updated()
    assert.equal(container.focusCalls, 1)
  })

  test("updated() focuses the opener exactly once after a pop", () => {
    const {container, open} = screenTree()
    const h = hook(container)
    h.mounted()
    container.setAttribute("data-lvn-nav", "2")
    container.setAttribute("data-lvn-focus", "open")
    h.updated()
    assert.equal(open.focusCalls, 1)
    assert.equal(container.focusCalls, 0)
  })

  test("focus() is synchronous and no transitionend or animationend listener is added, with and without reduced motion (2.3.3)", () => {
    for (const reduce of [true, false]) {
      const win = matchMediaWindow(reduce)
      withWindow(win, () => {
        assert.equal(prefersReducedMotion(win), reduce)
        const {container, open} = screenTree()
        const h = hook(container)
        h.mounted()
        container.setAttribute("data-lvn-nav", "1")
        h.updated()
        // focus() already ran when updated() returned.
        assert.equal(container.focusCalls, 1, `reduce=${reduce}`)
        assert.deepEqual(container.listeners, [])
        assert.deepEqual(open.listeners, [])
      })
    }
  })

  test("the first changed value after disconnected() only resyncs, the next one focuses", () => {
    const {container} = screenTree()
    const h = hook(container)
    h.mounted()
    container.setAttribute("data-lvn-nav", "3")
    h.updated()
    assert.equal(container.focusCalls, 1)

    // A reconnect renders the counter from 0 again.
    h.disconnected()
    container.setAttribute("data-lvn-nav", "0")
    h.updated()
    assert.equal(container.focusCalls, 1)

    container.setAttribute("data-lvn-nav", "1")
    h.updated()
    assert.equal(container.focusCalls, 2)
  })

  test("a reconnect that leaves data-lvn-nav unchanged does not swallow the next navigation", () => {
    const {container} = screenTree()
    const h = hook(container)
    h.mounted()

    // Disconnect on the first screen; the join patch renders "0" again, so
    // updated() is not called or sees no change. LiveView then calls
    // reconnected().
    h.disconnected()
    h.updated()
    h.reconnected()
    assert.equal(container.focusCalls, 0)

    container.setAttribute("data-lvn-nav", "1")
    h.updated()
    assert.equal(container.focusCalls, 1)
  })

  test("reconnected() after a join patch that changed the counter does not focus", () => {
    const {container} = screenTree({"data-lvn-nav": "4"})
    const h = hook(container)
    h.mounted()
    h.disconnected()
    container.setAttribute("data-lvn-nav", "0")
    h.updated()
    h.reconnected()
    assert.equal(container.focusCalls, 0)

    container.setAttribute("data-lvn-nav", "1")
    h.updated()
    assert.equal(container.focusCalls, 1)
  })
})

// Screen transitions (docs/adr/R-016.md)

// A screen container with a `classList`, an `offsetWidth` getter, and a log
// of `focus`, `remove`, `offsetWidth` and `add` in call order.
function transitionTree(classes, attrs = {}) {
  const tree = screenTree(attrs)
  const {container} = tree
  const log = []
  const list = [...classes]
  const originalFocus = container.focus
  container.focus = function () {
    log.push("focus")
    return originalFocus.call(this)
  }
  container.classList = {
    [Symbol.iterator]() {
      return list[Symbol.iterator]()
    },
    contains(name) {
      return list.includes(name)
    },
    add(...names) {
      log.push(["add", ...names])
      for (const n of names) if (!list.includes(n)) list.push(n)
    },
    remove(...names) {
      log.push(["remove", ...names])
      for (const n of names) {
        const i = list.indexOf(n)
        if (i >= 0) list.splice(i, 1)
      }
    }
  }
  Object.defineProperty(container, "offsetWidth", {
    get() {
      log.push("offsetWidth")
      return 100
    }
  })
  return {...tree, log, list}
}

const FADE = ["lvn-screen", "lvn-transition", "lvn-transition--fade"]
const steps = (log) => log.map((entry) => (Array.isArray(entry) ? entry[0] : entry))

describe("restartTransition", () => {
  test("removes the transition classes, forces a style flush and adds them back", () => {
    const {container, log, list} = transitionTree(FADE)
    assert.equal(restartTransition(container), true)
    assert.deepEqual(log, [
      ["remove", "lvn-transition", "lvn-transition--fade"],
      "offsetWidth",
      ["add", "lvn-transition", "lvn-transition--fade"]
    ])
    assert.deepEqual([...list].sort(), [...FADE].sort())
  })

  test("returns false and touches nothing without a transition class", () => {
    const {container, log} = transitionTree(["lvn-screen"])
    assert.equal(restartTransition(container), false)
    assert.deepEqual(log, [])
  })

  test("returns false for an element without classList", () => {
    const {container} = screenTree()
    assert.equal(restartTransition(container), false)
  })
})

describe("LvnScreen transitions (2.4.3, 2.3.3)", () => {
  test("on a data-lvn-nav change, focus() runs once and first, then the animation restarts", () => {
    const win = matchMediaWindow(false)
    withWindow(win, () => {
      const {container, log} = transitionTree(FADE)
      const h = hook(container)
      h.mounted()
      container.setAttribute("data-lvn-nav", "1")
      h.updated()
      assert.deepEqual(steps(log), ["focus", "remove", "offsetWidth", "add"])
      assert.equal(container.focusCalls, 1)
      assert.deepEqual(container.listeners, [])
    })
  })

  test("with reduced motion, focus() runs once and the animation is not restarted", () => {
    const win = matchMediaWindow(true)
    withWindow(win, () => {
      const {container, log} = transitionTree(FADE)
      const h = hook(container)
      h.mounted()
      container.setAttribute("data-lvn-nav", "1")
      h.updated()
      assert.deepEqual(steps(log), ["focus"])
      assert.equal(container.focusCalls, 1)
      assert.deepEqual(container.listeners, [])
    })
  })

  test("no animationend or transitionend listener is added, with and without reduced motion", () => {
    for (const reduce of [true, false]) {
      withWindow(matchMediaWindow(reduce), () => {
        const {container, open} = transitionTree(FADE, {"data-lvn-focus": "open"})
        const h = hook(container)
        h.mounted()
        container.setAttribute("data-lvn-nav", "1")
        h.updated()
        assert.equal(open.focusCalls, 1, `reduce=${reduce}`)
        assert.deepEqual(container.listeners, [], `reduce=${reduce}`)
        assert.deepEqual(open.listeners, [], `reduce=${reduce}`)
      })
    }
  })

  test("mounted(), reconnected() and an unchanged data-lvn-nav never restart the animation", () => {
    withWindow(matchMediaWindow(false), () => {
      const {container, log} = transitionTree(FADE, {"data-lvn-nav": "2"})
      const h = hook(container)
      h.mounted()
      h.updated()
      h.disconnected()
      h.reconnected()
      h.updated()
      assert.deepEqual(log, [])
    })
  })

  test("the first update after disconnected() does not restart the animation", () => {
    withWindow(matchMediaWindow(false), () => {
      const {container, log} = transitionTree(FADE, {"data-lvn-nav": "3"})
      const h = hook(container)
      h.mounted()
      h.disconnected()
      container.setAttribute("data-lvn-nav", "0")
      h.updated()
      assert.deepEqual(log, [])

      container.setAttribute("data-lvn-nav", "1")
      h.updated()
      assert.deepEqual(steps(log), ["focus", "remove", "offsetWidth", "add"])
    })
  })

  test("two navigations in a row with the same transition restart it each time", () => {
    withWindow(matchMediaWindow(false), () => {
      const {container, log} = transitionTree(FADE)
      const h = hook(container)
      h.mounted()
      container.setAttribute("data-lvn-nav", "1")
      h.updated()
      container.setAttribute("data-lvn-nav", "2")
      h.updated()
      assert.deepEqual(steps(log), [
        "focus",
        "remove",
        "offsetWidth",
        "add",
        "focus",
        "remove",
        "offsetWidth",
        "add"
      ])
    })
  })
})

describe("prefersReducedMotion", () => {
  test("true when matchMedia matches (prefers-reduced-motion: reduce)", () => {
    const win = matchMediaWindow(true)
    assert.equal(prefersReducedMotion(win), true)
    assert.deepEqual(win.queries, ["(prefers-reduced-motion: reduce)"])
  })

  test("false when it does not match", () => {
    assert.equal(prefersReducedMotion(matchMediaWindow(false)), false)
  })

  test("false when matchMedia is missing, and for undefined", () => {
    assert.equal(prefersReducedMotion({}), false)
    assert.equal(prefersReducedMotion(undefined), false)
    assert.equal(prefersReducedMotion(null), false)
  })
})

describe("Hooks", () => {
  test("exports LvnHotkeys and LvnScreen (and LvnEnvironment since R-093, LvnTabs and LvnDrawer since R-030, LvnDialog, LvnSnackbar and LvnTooltip since R-031, LvnSwitcher since R-033, LvnGesture since R-034)", () => {
    assert.deepEqual(Object.keys(Hooks).sort(), [
      "LvnDialog",
      "LvnDrawer",
      "LvnEnvironment",
      "LvnGesture",
      "LvnHotkeys",
      "LvnScreen",
      "LvnSnackbar",
      "LvnSwitcher",
      "LvnTabs",
      "LvnTooltip"
    ])
    assert.equal(Hooks.LvnScreen, LvnScreen)
    assert.equal(typeof Hooks.LvnHotkeys.mounted, "function")
    assert.equal(typeof Hooks.LvnScreen.mounted, "function")
    assert.equal(typeof Hooks.LvnScreen.updated, "function")
    assert.equal(typeof Hooks.LvnScreen.disconnected, "function")
    assert.equal(typeof Hooks.LvnScreen.reconnected, "function")
  })
})
