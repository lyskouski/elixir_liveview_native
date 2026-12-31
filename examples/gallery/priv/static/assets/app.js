// The gallery example's browser entry point. A plain ES module: no bundler.
// The three imports are served by Plug.Static in GalleryWeb.Endpoint.
// `Hooks` holds every hook of the widget library (LvnHotkeys, LvnScreen,
// LvnGesture, LvnTooltip, ...), so every gallery screen works.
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
