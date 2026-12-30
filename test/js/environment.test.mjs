// Tests for the LvnEnvironment hook in priv/static/live_view_native_ui.js
// (docs/adr/R-093.md). Run with `node --test test/js/environment.test.mjs`
// (Node 18+, no npm). The ExUnit test
// test/live_view_native/ui/hotkeys_js_test.exs runs every test/js/*.test.mjs.

import {test, describe} from "node:test"
import assert from "node:assert/strict"
import {loadHooks} from "./load_module.mjs"

const {
  Hooks,
  LvnEnvironment,
  ENVIRONMENT_QUERIES,
  readEnvironment,
  environmentKey,
  savedFocus,
  restoreFocus
} = await loadHooks()

// Fakes

// A window with `innerWidth`, a `matchMedia` that answers from the width and
// a coarse flag, change listeners per query, and a record of every
// `addEventListener` call on the window itself.
function fakeWindow({width = 360, coarse = true, legacy = false} = {}) {
  const lists = new Map()
  const win = {
    innerWidth: width,
    coarse,
    windowListeners: [],
    addEventListener(type) {
      this.windowListeners.push(type)
    },
    matchMedia(query) {
      if (!lists.has(query)) {
        const list = {
          media: query,
          listeners: [],
          get matches() {
            return evaluate(win, query)
          }
        }
        if (legacy) {
          list.addListener = (fn) => list.listeners.push(fn)
          list.removeListener = (fn) => (list.listeners = list.listeners.filter((f) => f !== fn))
        } else {
          list.addEventListener = (type, fn) => {
            assert.equal(type, "change")
            list.listeners.push(fn)
          }
          list.removeEventListener = (type, fn) => {
            assert.equal(type, "change")
            list.listeners = list.listeners.filter((f) => f !== fn)
          }
        }
        lists.set(query, list)
      }
      return lists.get(query)
    },
    lists,
    // Changes the window and fires `change` on every query whose answer
    // changed, as a browser does.
    resize(width, coarse = win.coarse) {
      const before = new Map([...lists].map(([q, l]) => [q, l.matches]))
      win.innerWidth = width
      win.coarse = coarse
      for (const [query, list] of lists) {
        if (list.matches !== before.get(query)) for (const fn of list.listeners) fn({matches: list.matches})
      }
    },
    listenerCount() {
      return [...lists.values()].reduce((sum, l) => sum + l.listeners.length, 0)
    }
  }
  return win
}

function evaluate(win, query) {
  if (query === "(min-width: 600px)") return win.innerWidth >= 600
  if (query === "(min-width: 840px)") return win.innerWidth >= 840
  if (query === "(pointer: coarse)") return win.coarse
  return false
}

// Runs `fun` with `globalThis.window` and `globalThis.document` replaced.
function withGlobals({window: win, document: doc}, fun) {
  const saved = {}
  for (const [name, value] of [["window", win], ["document", doc]]) {
    saved[name] = [Object.prototype.hasOwnProperty.call(globalThis, name), globalThis[name]]
    globalThis[name] = value
  }
  try {
    return fun()
  } finally {
    for (const [name, [had, old]] of Object.entries(saved)) {
      if (had) globalThis[name] = old
      else delete globalThis[name]
    }
  }
}

function hook() {
  const instance = Object.create(LvnEnvironment)
  instance.el = {id: "lvn-environment"}
  instance.pushes = []
  instance.pushEvent = function (event, payload, onReply) {
    this.pushes.push({event, payload, onReply})
  }
  return instance
}

// A small DOM: elements with ids, a `closest(".lvn-adaptive")`, a
// `querySelector` for the first focusable descendant, `matches` for the
// focusable selector and a `focus()` that moves `doc.activeElement`.
function fakeDocument() {
  const byId = new Map()
  const doc = {
    body: {tag: "body"},
    activeElement: null,
    getElementById(id) {
      return byId.get(id) || null
    },
    create(tag, {id = null, className = "", disabled = false, focusable = true, parent = null} = {}) {
      const el = {
        tag,
        className,
        disabled,
        children: [],
        parent,
        focusCalls: 0,
        getAttribute(name) {
          return name === "id" ? id : null
        },
        hasAttribute(name) {
          return name === "disabled" && disabled
        },
        matches() {
          return focusable && !disabled
        },
        closest(selector) {
          assert.equal(selector, ".lvn-adaptive")
          for (let node = this; node; node = node.parent) {
            if (String(node.className).split(" ").includes("lvn-adaptive")) return node
          }
          return null
        },
        querySelector() {
          const stack = [...this.children]
          while (stack.length) {
            const node = stack.shift()
            if (node.matches()) return node
            stack.unshift(...node.children)
          }
          return null
        },
        focus() {
          this.focusCalls += 1
          doc.activeElement = this
        }
      }
      if (parent) parent.children.push(el)
      if (id) byId.set(id, el)
      return el
    },
    remove(id) {
      const el = byId.get(id)
      byId.delete(id)
      if (el && el.parent) el.parent.children = el.parent.children.filter((c) => c !== el)
    }
  }
  doc.activeElement = doc.body
  return doc
}

// `<div class="lvn-adaptive" id="main">` with a layout holding a "title"
// span (not focusable), a disabled "off" button, a "first" button and a
// "save" button.
function adaptiveDocument() {
  const doc = fakeDocument()
  const main = doc.create("div", {id: "main", className: "lvn-adaptive", focusable: false})
  const layout = doc.create("div", {className: "lvn-adaptive-layout", parent: main, focusable: false})
  doc.create("span", {id: "title", parent: layout, focusable: false})
  doc.create("button", {id: "off", parent: layout, disabled: true})
  const first = doc.create("button", {id: "first", parent: layout})
  const save = doc.create("button", {id: "save", parent: layout})
  return {doc, main, first, save}
}

describe("readEnvironment and environmentKey", () => {
  test("report innerWidth and touch for a coarse pointer, pointer otherwise", () => {
    assert.deepEqual(readEnvironment(fakeWindow({width: 360, coarse: true})), {
      width: 360,
      input: "touch"
    })

    assert.deepEqual(readEnvironment(fakeWindow({width: 1280, coarse: false})), {
      width: 1280,
      input: "pointer"
    })
  })

  test("the key follows the 600 and 840 breakpoints", () => {
    const cases = [
      [320, "compact"],
      [599, "compact"],
      [600, "medium"],
      [839, "medium"],
      [840, "expanded"],
      [1280, "expanded"]
    ]

    for (const [width, cls] of cases) {
      assert.equal(environmentKey(fakeWindow({width, coarse: false})), `${cls}|pointer`, `${width}`)
    }
  })

  test("a window without matchMedia counts as compact pointer", () => {
    assert.equal(environmentKey({innerWidth: 1000}), "compact|pointer")
  })

  test("listens to exactly the three documented queries", () => {
    assert.deepEqual(ENVIRONMENT_QUERIES, [
      "(min-width: 600px)",
      "(min-width: 840px)",
      "(pointer: coarse)"
    ])
  })
})

describe("LvnEnvironment pushes", () => {
  test('pushes "lvn:environment" once on mount, with width and input', () => {
    const win = fakeWindow({width: 360, coarse: true})
    const h = hook()

    withGlobals({window: win, document: fakeDocument()}, () => h.mounted())

    assert.equal(h.pushes.length, 1)
    assert.equal(h.pushes[0].event, "lvn:environment")
    assert.deepEqual(h.pushes[0].payload, {width: 360, input: "touch"})
    assert.equal(typeof h.pushes[0].onReply, "function")
    assert.equal(win.listenerCount(), 3)
  })

  test("pushes again when a watched media query changes the key", () => {
    const win = fakeWindow({width: 360, coarse: true})
    const h = hook()

    withGlobals({window: win, document: fakeDocument()}, () => {
      h.mounted()
      win.resize(1280, false)
      win.resize(1280, true)
    })

    // The width change fires two queries but pushes once per key change.
    assert.deepEqual(
      h.pushes.map((p) => p.payload),
      [
        {width: 360, input: "touch"},
        {width: 1280, input: "pointer"},
        {width: 1280, input: "touch"}
      ]
    )
  })

  test("does not push when a resize keeps the class and input (700 to 800)", () => {
    const win = fakeWindow({width: 700, coarse: false})
    const h = hook()

    withGlobals({window: win, document: fakeDocument()}, () => {
      h.mounted()
      win.resize(800)
      // Even a stray change event with the same key does not push.
      for (const list of win.lists.values()) for (const fn of list.listeners) fn({})
    })

    assert.equal(h.pushes.length, 1)
  })

  test("adds no resize listener and does not poll", () => {
    const win = fakeWindow()
    const h = hook()
    const realSetInterval = globalThis.setInterval
    let intervals = 0
    globalThis.setInterval = () => {
      intervals += 1
    }

    try {
      withGlobals({window: win, document: fakeDocument()}, () => h.mounted())
    } finally {
      globalThis.setInterval = realSetInterval
    }

    assert.deepEqual(win.windowListeners, [])
    assert.equal(intervals, 0)
  })

  test("pushes once on reconnected()", () => {
    const win = fakeWindow({width: 1280, coarse: false})
    const h = hook()

    withGlobals({window: win, document: fakeDocument()}, () => {
      h.mounted()
      h.reconnected()
    })

    assert.equal(h.pushes.length, 2)
    assert.deepEqual(h.pushes[1].payload, {width: 1280, input: "pointer"})
  })

  test("destroyed() removes the listeners, with addEventListener and with addListener", () => {
    for (const legacy of [false, true]) {
      const win = fakeWindow({legacy})
      const h = hook()

      withGlobals({window: win, document: fakeDocument()}, () => {
        h.mounted()
        assert.equal(win.listenerCount(), 3, `legacy=${legacy}`)
        h.destroyed()
        win.resize(1280, false)
      })

      assert.equal(win.listenerCount(), 0, `legacy=${legacy}`)
      assert.equal(h.pushes.length, 1, `legacy=${legacy}`)
    }
  })
})

describe("focus after a layout switch (2.4.3)", () => {
  test("with focus on body, the element with the previously focused id gets focus", () => {
    const {doc, save} = adaptiveDocument()
    save.focus()
    const saved = savedFocus(doc)
    assert.deepEqual(saved, {id: "save", adaptiveId: "main"})

    // The patch replaced the layout; focus fell to <body>.
    doc.activeElement = doc.body
    assert.equal(restoreFocus(doc, saved), save)
    assert.equal(doc.activeElement, save)
  })

  test("when that element is gone, the first focusable element in the same .lvn-adaptive gets focus", () => {
    const {doc, save, first} = adaptiveDocument()
    save.focus()
    const saved = savedFocus(doc)

    doc.remove("save")
    doc.activeElement = doc.body

    assert.equal(restoreFocus(doc, saved), first)
    assert.equal(first.focusCalls, 1)
  })

  test("the reply callback of the push restores focus", () => {
    const {doc, save} = adaptiveDocument()
    const win = fakeWindow({width: 360})
    const h = hook()

    withGlobals({window: win, document: doc}, () => {
      h.mounted()
      save.focus()
      win.resize(1280, false)
      doc.activeElement = doc.body
      h.pushes[1].onReply({})
    })

    assert.equal(doc.activeElement, save)
  })

  test("when focus is not on body, nothing changes", () => {
    const {doc, save, first} = adaptiveDocument()
    save.focus()
    const saved = savedFocus(doc)

    first.focus()
    const before = save.focusCalls
    assert.equal(restoreFocus(doc, saved), null)
    assert.equal(doc.activeElement, first)
    assert.equal(save.focusCalls, before)
  })

  test("a disabled element is skipped", () => {
    const {doc, first} = adaptiveDocument()
    const off = doc.getElementById("off")

    assert.equal(restoreFocus(doc, {id: "off", adaptiveId: "main"}), first)
    assert.equal(off.focusCalls, 0)
  })

  test("with nothing saved, or no adaptive, nothing is focused", () => {
    const {doc} = adaptiveDocument()
    assert.equal(restoreFocus(doc, {id: null, adaptiveId: null}), null)
    assert.equal(restoreFocus(doc, {id: "gone", adaptiveId: null}), null)
    assert.deepEqual(savedFocus(doc), {id: null, adaptiveId: null})
  })
})

describe("Hooks", () => {
  test("has LvnEnvironment with mounted, reconnected and destroyed", () => {
    assert.equal(Hooks.LvnEnvironment, LvnEnvironment)
    for (const name of ["mounted", "reconnected", "destroyed"]) {
      assert.equal(typeof Hooks.LvnEnvironment[name], "function", name)
    }
  })
})
