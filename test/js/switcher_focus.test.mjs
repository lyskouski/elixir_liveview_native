// Tests for the LvnSwitcher hook in priv/static/live_view_native_ui.js
// (docs/adr/R-033.md, D6). Run with `node --test test/js/switcher_focus.test.mjs`
// (Node 18+, no npm). The ExUnit test
// test/live_view_native/ui/hotkeys_js_test.exs runs every test/js/*.test.mjs.
//
// The fakes follow test/js/screen_focus.test.mjs. A swap is simulated the
// way LiveView patches the page: `beforeUpdate()`, then the old wrapper is
// removed (a browser then moves focus to <body>), the new wrapper is
// inserted and `data-lvn-child` changes, then `updated()`.

import {test, describe} from "node:test"
import assert from "node:assert/strict"
import {loadHooks} from "./load_module.mjs"

const {Hooks, LvnSwitcher, switcherFocusTarget, insideInert} = await loadHooks()

// Fakes

function documentFake() {
  const byId = new Map()
  const doc = {
    activeElement: null,
    body: null,
    getElementById(id) {
      const el = byId.get(id)
      // Only elements still attached to the document are found.
      return el && doc.attached(el) ? el : null
    },
    attached(el) {
      for (let node = el; node; node = node.parent) if (node === doc.body) return true
      return false
    },
    create(id, attrs = {}, {disabled = false, focusable = false} = {}) {
      const el = element(doc, id, attrs, {disabled, focusable})
      if (id) byId.set(id, el)
      return el
    }
  }
  doc.body = element(doc, null, {}, {})
  doc.activeElement = doc.body
  return doc
}

// A fake element. `focusable` marks what FOCUSABLE would match; the fake
// `querySelector` returns the first such enabled descendant and `matches`
// answers for the element itself.
function element(doc, id, attrs, {disabled, focusable}) {
  const attributes = id ? {id, ...attrs} : {...attrs}
  return {
    id,
    disabled,
    focusable,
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
    contains(other) {
      for (let node = other; node; node = node.parent) if (node === this) return true
      return false
    },
    matches() {
      return this.focusable && !this.disabled
    },
    querySelector() {
      const walk = (el) => {
        for (const child of el.children) {
          if (child.focusable && !child.disabled) return child
          const found = walk(child)
          if (found) return found
        }
        return null
      }
      return walk(this)
    },
    append(child) {
      child.parent = this
      this.children.push(child)
      return child
    },
    remove() {
      if (this.parent) this.parent.children = this.parent.children.filter((c) => c !== this)
      // A browser moves focus to <body> when the focused element leaves.
      if (this.contains(doc.activeElement)) doc.activeElement = doc.body
      this.parent = null
    },
    focus() {
      this.focusCalls += 1
      doc.activeElement = this
    },
    addEventListener(type) {
      this.listeners.push(type)
    }
  }
}

// `AnimatedSwitcher#panel` with the child `key`: a wrapper `panel--<key>`
// holding a button `<key>` (or, with `focusable: false`, a text node).
function switcherTree(key = "a", {focusable = true} = {}) {
  const doc = documentFake()
  const switcher = doc.body.append(
    doc.create("panel", {class: "lvn-animated-switcher", tabindex: "-1", "data-lvn-child": key})
  )
  const outside = doc.body.append(doc.create("outside", {type: "button"}, {focusable: true}))
  const {wrapper, child} = addChild(doc, switcher, key, {focusable})
  return {doc, switcher, outside, wrapper, child}
}

function addChild(doc, switcher, key, {focusable = true} = {}) {
  const wrapper = switcher.append(doc.create(`panel--${key}`, {class: "lvn-animated-switcher__child"}))
  const child = wrapper.append(
    focusable ? doc.create(key, {type: "button"}, {focusable: true}) : doc.create(key, {})
  )
  return {wrapper, child}
}

function hook(el) {
  const instance = Object.create(LvnSwitcher)
  instance.el = el
  return instance
}

// Replaces the child the way LiveView does, between the two hook calls.
function swap(h, doc, switcher, oldWrapper, key, opts = {}) {
  h.beforeUpdate()
  oldWrapper.remove()
  const added = addChild(doc, switcher, key, opts)
  switcher.setAttribute("data-lvn-child", key)
  noTimers(() => h.updated())
  return added
}

// Runs `fun` and fails when it schedules anything: focus never waits for
// the animation (R-016, R-033).
function noTimers(fun) {
  const saved = {
    setTimeout: globalThis.setTimeout,
    requestAnimationFrame: globalThis.requestAnimationFrame,
    queueMicrotask: globalThis.queueMicrotask
  }
  const fail = (name) => () => assert.fail(`${name} was called`)
  globalThis.setTimeout = fail("setTimeout")
  globalThis.requestAnimationFrame = fail("requestAnimationFrame")
  globalThis.queueMicrotask = fail("queueMicrotask")
  try {
    return fun()
  } finally {
    globalThis.setTimeout = saved.setTimeout
    if (saved.requestAnimationFrame === undefined) delete globalThis.requestAnimationFrame
    else globalThis.requestAnimationFrame = saved.requestAnimationFrame
    globalThis.queueMicrotask = saved.queueMicrotask
  }
}

describe("switcherFocusTarget (2.4.3)", () => {
  test("returns the first focusable element of the new child's wrapper", () => {
    const {switcher, child} = switcherTree("a")
    assert.equal(switcherFocusTarget(switcher, "a"), child)
  })

  test("returns the switcher when the child has nothing focusable", () => {
    const {switcher} = switcherTree("a", {focusable: false})
    assert.equal(switcherFocusTarget(switcher, "a"), switcher)
  })

  test("returns the switcher for an unknown or empty key", () => {
    const {switcher} = switcherTree("a")
    assert.equal(switcherFocusTarget(switcher, "zzz"), switcher)
    assert.equal(switcherFocusTarget(switcher, ""), switcher)
    assert.equal(switcherFocusTarget(switcher, null), switcher)
  })

  test("skips a disabled element", () => {
    const {doc, switcher, wrapper, child} = switcherTree("a")
    child.disabled = true
    const next = wrapper.append(doc.create("next", {type: "button"}, {focusable: true}))
    assert.equal(switcherFocusTarget(switcher, "a"), next)
  })
})

describe("LvnSwitcher (2.4.3, 2.4.7)", () => {
  test("is registered in Hooks", () => {
    assert.equal(Hooks.LvnSwitcher, LvnSwitcher)
    for (const name of ["mounted", "beforeUpdate", "updated", "reconnected"]) {
      assert.equal(typeof LvnSwitcher[name], "function", name)
    }
  })

  test("when the focused child is replaced, focus moves at once to the new child", () => {
    const {doc, switcher, wrapper, child} = switcherTree("a")
    const h = hook(switcher)
    h.mounted()
    child.focus()

    const {child: next} = swap(h, doc, switcher, wrapper, "b")

    assert.equal(next.focusCalls, 1)
    assert.equal(doc.activeElement, next)
    assert.notEqual(doc.activeElement, doc.body)
    assert.equal(switcher.focusCalls, 0)
  })

  test("with nothing focusable in the new child, focus moves to the switcher", () => {
    const {doc, switcher, wrapper, child} = switcherTree("a")
    const h = hook(switcher)
    h.mounted()
    child.focus()

    swap(h, doc, switcher, wrapper, "b", {focusable: false})

    assert.equal(switcher.focusCalls, 1)
    assert.equal(doc.activeElement, switcher)
    assert.notEqual(doc.activeElement, doc.body)
  })

  test("focus elsewhere on the page is left alone", () => {
    const {doc, switcher, outside, wrapper} = switcherTree("a")
    const h = hook(switcher)
    h.mounted()
    outside.focus()

    const {child: next} = swap(h, doc, switcher, wrapper, "b")

    assert.equal(next.focusCalls, 0)
    assert.equal(switcher.focusCalls, 0)
    assert.equal(doc.activeElement, outside)
  })

  test("nothing focused (body) is left alone", () => {
    const {doc, switcher, wrapper} = switcherTree("a")
    const h = hook(switcher)
    h.mounted()

    const {child: next} = swap(h, doc, switcher, wrapper, "b")

    assert.equal(next.focusCalls, 0)
    assert.equal(switcher.focusCalls, 0)
  })

  test("an update that keeps the child id moves nothing", () => {
    const {switcher, child} = switcherTree("a")
    const h = hook(switcher)
    h.mounted()
    child.focus()

    h.beforeUpdate()
    noTimers(() => h.updated())

    assert.equal(child.focusCalls, 1)
    assert.equal(switcher.focusCalls, 0)
  })

  test("focus on the switcher itself survives a swap and is left there", () => {
    const {doc, switcher, wrapper} = switcherTree("a")
    const h = hook(switcher)
    h.mounted()
    switcher.focus()

    const {child: next} = swap(h, doc, switcher, wrapper, "b")

    assert.equal(next.focusCalls, 0)
    assert.equal(switcher.focusCalls, 1)
    assert.equal(doc.activeElement, switcher)
  })

  test("after reconnected() the same child is not a switch", () => {
    const {doc, switcher, wrapper, child} = switcherTree("a")
    const h = hook(switcher)
    h.mounted()
    // The page was re-joined with child "b" already rendered.
    wrapper.remove()
    const added = addChild(doc, switcher, "b")
    switcher.setAttribute("data-lvn-child", "b")
    h.reconnected()
    added.child.focus()

    h.beforeUpdate()
    noTimers(() => h.updated())

    assert.equal(added.child.focusCalls, 1)
    assert.equal(child.focusCalls, 0)
  })

  test("the hook adds no event listener", () => {
    const {doc, switcher, wrapper, child} = switcherTree("a")
    const h = hook(switcher)
    h.mounted()
    child.focus()
    swap(h, doc, switcher, wrapper, "b")
    assert.deepEqual(switcher.listeners, [])
  })

  test("two swaps in a row each move focus once", () => {
    const {doc, switcher, wrapper, child} = switcherTree("a")
    const h = hook(switcher)
    h.mounted()
    child.focus()

    const b = swap(h, doc, switcher, wrapper, "b")
    assert.equal(doc.activeElement, b.child)

    const c = swap(h, doc, switcher, b.wrapper, "c")
    assert.equal(doc.activeElement, c.child)
    assert.equal(c.child.focusCalls, 1)
  })
})

describe("insideInert (2.1.4, docs/adr/R-033.md D7)", () => {
  test("is true inside an [inert] ancestor and false otherwise", () => {
    const inertParent = {matches: () => true}
    const el = {closest: (selector) => (selector === "[inert]" ? inertParent : null)}
    assert.equal(insideInert(el), true)
    assert.equal(insideInert({closest: () => null}), false)
    assert.equal(insideInert({}), false)
    assert.equal(insideInert(null), false)
  })
})
