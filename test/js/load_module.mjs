// Loads priv/static/live_view_native_ui.js as an ES module without a
// package.json: Node 18 treats a plain `.js` file as CommonJS, so the source
// is imported through a `data:` URL instead (docs/adr/R-061.md, sub-choice 4).

import {readFileSync} from "node:fs"
import {fileURLToPath} from "node:url"
import {dirname, join} from "node:path"

const here = dirname(fileURLToPath(import.meta.url))
export const modulePath = join(here, "..", "..", "priv", "static", "live_view_native_ui.js")

export async function loadHooks() {
  const source = readFileSync(modulePath, "utf8")
  const url = "data:text/javascript;base64," + Buffer.from(source).toString("base64")
  return import(url)
}
