// Tests for the LvnDialog hook and the modal check of LvnHotkeys in
// priv/static/live_view_native_ui.js (docs/adr/R-031.md, D8). Run with
// `node --test test/js/dialog.test.mjs` (Node 18+, no npm). The ExUnit test
// test/live_view_native/ui/hotkeys_js_test.exs runs every test/js/*.test.mjs.

import {test, describe, afterEach} from "node:test"
import assert from "node:assert/strict"
import {loadHooks} from "./load_module.mjs"

const {
  Hooks,
  LvnDialog,
  dialogFocusTarget,
  dismissMessage,
  handleDialogCancel,
  handleDialogClose,
  openModal,
  restoreDialogFocus,
  outsideOpenModal,
  handleKeydown
} = await loadHooks()

// Fakes

function documentFake() {
  const byId = new Map()
  const body = {tag: "body"}
  return {
    body,
    activeElement: body,
    modal: null,
    getElementById(id) {
      return byId.get(id) || null
    },
    querySelector(selector) {
      assert.equal(selector, "dialog.lvn-dialog[open], dialog.lvn-sheet[open]")
      return this.modal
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
    ownerDocument: doc,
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
    focus() {
      this.focusCalls += 1
      doc.activeElement = this
    }
  }
}

// An open dialog "confirm" opened by "delete", with a close button (unless
// `close` is false) and the given actions.
function dialog({
  dismissible = true,
  close = true,
  actions = [{value: "cancel"}, {value: "delete"}],
  serverOpen = true,
  showModal = true
} = {}) {
  const doc = documentFake()
  const calls = []
  const closeButton = close
    ? element(doc, {
        class: "lvn-dialog__close",
        "phx-click": "close_confirm",
        "phx-value-lvn_widget": "confirm",
        "phx-value-lvn_event": "on_dismiss"
      })
    : null
  const actionEls = actions.map(({value, disabled}) =>
    element(doc, {class: "lvn-dialog__action", value}, {disabled: !!disabled})
  )
  const listeners = {}
  const el = {
    ...element(doc, {
      id: "confirm",
      class: "lvn-dialog",
      "data-lvn-opener": "delete",
      "data-lvn-dismissible": String(dismissible)
    }),
    open: serverOpen,
    children: [closeButton, ...actionEls].filter(Boolean),
    querySelector(selector) {
      if (selector === ".lvn-dialog__close") return closeButton
      throw new Error(`unexpected selector ${selector}`)
    },
    querySelectorAll(selector) {
      if (selector === ".lvn-dialog__action") return actionEls
      throw new Error(`unexpected selector ${selector}`)
    },
    contains(other) {
      return other === this || this.children.includes(other)
    },
    close() {
      calls.push("close")
      this.open = false
      if (listeners.close) listeners.close()
    },
    addEventListener(type, fn) {
      listeners[type] = fn
    }
  }
  if (showModal) {
    el.showModal = function () {
      calls.push("showModal")
      this.open = true
      doc.modal = this
    }
  }
  const opener = doc.add("delete", element(doc, {id: "delete"}))
  return {doc, el, calls, closeButton, actions: actionEls, opener, listeners}
}

function event(type, key) {
  return {
    type,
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

describe("dialogFocusTarget (2.4.3)", () => {
  test("is the first enabled action", () => {
    const {el, actions} = dialog()
    assert.equal(dialogFocusTarget(el), actions[0])
    const skip = dialog({actions: [{value: "a", disabled: true}, {value: "b"}]})
    assert.equal(dialogFocusTarget(skip.el), skip.actions[1])
  })

  test("is the close button when every action is disabled", () => {
    const {el, closeButton} = dialog({actions: [{value: "a", disabled: true}]})
    assert.equal(dialogFocusTarget(el), closeButton)
  })

  test("is the dialog itself when nothing else can take focus", () => {
    const {el} = dialog({close: false, actions: [{value: "a", disabled: true}]})
    assert.equal(dialogFocusTarget(el), el)
  })
})

describe("cancel (Escape)", () => {
  test("pushes on_dismiss and calls preventDefault when dismissible", () => {
    const {el} = dialog()
    const pushes = []
    const cancel = event("cancel", "Escape")
    assert.equal(handleDialogCancel({el, pushEvent: (...args) => pushes.push(args)}, cancel), true)
    assert.equal(cancel.prevented, true)
    assert.deepEqual(pushes, [["close_confirm", {lvn_widget: "confirm", lvn_event: "on_dismiss"}]])
    assert.deepEqual(dismissMessage(el), {
      event: "close_confirm",
      payload: {lvn_widget: "confirm", lvn_event: "on_dismiss"}
    })
  })

  test("does nothing but preventDefault when the dialog can't be dismissed", () => {
    const {el} = dialog({dismissible: false})
    const pushes = []
    const cancel = event("cancel", "Escape")
    assert.equal(handleDialogCancel({el, pushEvent: (...args) => pushes.push(args)}, cancel), false)
    assert.equal(cancel.prevented, true)
    assert.deepEqual(pushes, [])
    assert.equal(dismissMessage(el), null)
  })

  test("sends nothing when the close button has no phx-click", () => {
    const {el} = dialog({close: false})
    assert.equal(dismissMessage(el), null)
  })
})

describe("openModal and the close event", () => {
  test("closes the server-rendered open dialog, then calls showModal", () => {
    const {el, calls} = dialog()
    assert.equal(openModal(el), true)
    assert.deepEqual(calls, ["close", "showModal"])
    assert.equal(el.open, true)
  })

  test("only calls showModal when the dialog was not open", () => {
    const {el, calls} = dialog({serverOpen: false})
    openModal(el)
    assert.deepEqual(calls, ["showModal"])
  })

  test("leaves the dialog shown in place without showModal", () => {
    const {el, calls} = dialog({showModal: false})
    assert.equal(openModal(el), false)
    assert.deepEqual(calls, [])
    assert.equal(el.open, true)
  })

  test("a close the server did not ask for reopens and sends on_dismiss", () => {
    const {el, calls} = dialog({serverOpen: false})
    const pushes = []
    const hook = {el, pushEvent: (...args) => pushes.push(args)}
    assert.equal(handleDialogClose(hook), true)
    assert.deepEqual(calls, ["showModal"])
    assert.deepEqual(pushes, [["close_confirm", {lvn_widget: "confirm", lvn_event: "on_dismiss"}]])
  })

  test("a forced close of a dialog that can't be dismissed only reopens it", () => {
    const {el, calls} = dialog({serverOpen: false, dismissible: false})
    const pushes = []
    assert.equal(handleDialogClose({el, pushEvent: (...args) => pushes.push(args)}), true)
    assert.deepEqual(calls, ["showModal"])
    assert.deepEqual(pushes, [])
  })

  test("the close fired by the hook's own close() and a removed dialog are ignored", () => {
    const {el} = dialog()
    assert.equal(handleDialogClose({el, pushEvent: () => assert.fail("pushed")}), false)
    el.open = false
    el.isConnected = false
    assert.equal(handleDialogClose({el, pushEvent: () => assert.fail("pushed")}), false)
  })
})

describe("restoreDialogFocus", () => {
  test("focuses the opener when focus was lost", () => {
    const {doc, opener} = dialog()
    assert.equal(restoreDialogFocus(doc, "delete", null), opener)
    assert.equal(opener.focusCalls, 1)
  })

  test("else the element focused before the dialog opened", () => {
    const {doc} = dialog()
    const saved = element(doc, {id: "field"})
    assert.equal(restoreDialogFocus(doc, "missing", saved), saved)
    assert.equal(saved.focusCalls, 1)
  })

  test("else nothing: a gone or disabled saved element, or focus that is elsewhere", () => {
    const {doc} = dialog()
    const gone = element(doc, {id: "gone"})
    gone.isConnected = false
    assert.equal(restoreDialogFocus(doc, "missing", gone), null)
    assert.equal(restoreDialogFocus(doc, "missing", element(doc, {}, {disabled: true})), null)
    assert.equal(restoreDialogFocus(doc, "missing", null), null)

    const other = element(doc, {id: "other"})
    other.focus()
    assert.equal(restoreDialogFocus(doc, "delete", element(doc, {id: "x"})), null)
    assert.equal(doc.activeElement, other)
  })
})

describe("outsideOpenModal and hotkeys", () => {
  test("is true only for an element outside the open modal", () => {
    const {doc, el, actions, opener} = dialog()
    assert.equal(outsideOpenModal(opener), false)
    doc.modal = el
    assert.equal(outsideOpenModal(opener), true)
    assert.equal(outsideOpenModal(actions[1]), false)
    assert.equal(outsideOpenModal(el), false)
    assert.equal(outsideOpenModal(null), false)
  })

  test("a hotkey does not reach a button behind the open modal", () => {
    const doc = documentFake()
    const inside = element(doc, {"aria-keyshortcuts": "Alt+D", "phx-click": "answer"})
    const behind = element(doc, {"aria-keyshortcuts": "Alt+S", "phx-click": "save"})
    doc.modal = {contains: (other) => other === inside}
    const root = {querySelectorAll: () => [inside, behind]}
    const pushes = []
    const hook = {el: root, pushEvent: (...args) => pushes.push(args)}
    const press = (key) => ({
      key,
      code: `Key${key.toUpperCase()}`,
      altKey: true,
      ctrlKey: false,
      metaKey: false,
      shiftKey: false,
      repeat: false,
      isComposing: false,
      defaultPrevented: false,
      preventDefault() {
        this.defaultPrevented = true
      }
    })

    const blocked = press("s")
    handleKeydown(hook, blocked)
    assert.equal(blocked.defaultPrevented, false)
    assert.deepEqual(pushes, [])

    handleKeydown(hook, press("d"))
    assert.equal(pushes.length, 1)
    assert.equal(pushes[0][0], "answer")
  })
})

describe("LvnDialog", () => {
  test("is exported in Hooks", () => {
    assert.equal(Hooks.LvnDialog, LvnDialog)
  })

  test("mounted opens it modally, focuses the first action and listens for cancel and close", () => {
    const {doc, el, calls, actions, listeners} = dialog()
    globalThis.document = doc
    const pushes = []
    const hook = {el, pushEvent: (...args) => pushes.push(args), ...LvnDialog}
    hook.mounted()

    assert.deepEqual(calls, ["close", "showModal"])
    assert.equal(actions[0].focusCalls, 1)
    assert.equal(typeof listeners.cancel, "function")
    assert.equal(typeof listeners.close, "function")
    assert.equal(listeners.keydown, undefined)
    assert.equal(pushes.length, 0)

    listeners.cancel(event("cancel", "Escape"))
    assert.equal(pushes.length, 1)
  })

  test("the dialog itself gets tabindex=-1 only when it takes focus", () => {
    const {doc, el} = dialog({close: false, actions: [{value: "a", disabled: true}]})
    globalThis.document = doc
    const hook = {el, pushEvent: () => {}, ...LvnDialog}
    hook.mounted()
    assert.equal(el.getAttribute("tabindex"), "-1")
    assert.equal(el.focusCalls, 1)

    const other = dialog()
    globalThis.document = other.doc
    const second = {el: other.el, pushEvent: () => {}, ...LvnDialog}
    second.mounted()
    assert.equal(other.el.getAttribute("tabindex"), null)
  })

  test("updated reopens a dialog a patch closed; destroyed restores focus", () => {
    const {doc, el, calls, actions, opener} = dialog()
    globalThis.document = doc
    const hook = {el, pushEvent: () => {}, ...LvnDialog}
    hook.mounted()

    el.open = false
    hook.updated()
    assert.deepEqual(calls, ["close", "showModal", "showModal"])

    hook.updated()
    assert.equal(calls.length, 3)

    // The server removed the dialog: the focused action is gone.
    actions[0].isConnected = false
    hook.destroyed()
    assert.equal(opener.focusCalls, 1)
  })
})
