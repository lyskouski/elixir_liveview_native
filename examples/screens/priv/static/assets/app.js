// The screens example's browser entry point. A plain ES module: no bundler.
// The three imports are served by Plug.Static in ScreensWeb.Endpoint.
// `Hooks` holds both LvnHotkeys and LvnScreen (focus and transitions).
import {Socket} from "/vendor/phoenix.mjs"
import {LiveSocket} from "/vendor/phoenix_live_view.esm.js"
import {Hooks} from "/live_view_native_ui/live_view_native_ui.js"

const csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content")

const liveSocket = new LiveSocket("/live", Socket, {
  hooks: {...Hooks},
  params: {_csrf_token: csrfToken}
})

liveSocket.connect()

window.liveSocket = liveSocket
