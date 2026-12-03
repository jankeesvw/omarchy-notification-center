// node --test
const test = require("node:test")
const assert = require("node:assert")
const fs = require("node:fs")
const path = require("node:path")

// A theme icon has to load on the GUI thread. Quickshell draws image://icon/
// through QIcon, the GUI thread is in QIcon's icon cache all the time, and an
// icon loading on Qt's loader thread at the same moment can crash the shell
// (omacom/omarchy#16176). A file can still load off it.
//
// There is nothing here to run QML in, so this reads the row: every Image
// whose source went through resolve(), which turns an icon name into
// image://icon/, must not load asynchronously when that is what it got.

const row = fs.readFileSync(path.join(__dirname, "../components/NotificationRow.qml"), "utf8")

// Each `Image { ... }` in the file, as the properties set on it directly: what
// is inside a block nested in it (a layer.effect) is left out.
function images(qml) {
  const found = []
  const opener = /\bImage\s*\{/g
  let match
  while ((match = opener.exec(qml))) {
    let depth = 0
    let own = ""
    for (let i = match.index + match[0].length - 1; i < qml.length; i++) {
      const c = qml[i]
      if (c === "{") depth++
      else if (c === "}" && --depth === 0) break
      else if (depth === 1) own += c
    }
    const property = name => {
      const line = own.split("\n").find(l => new RegExp(`^\\s*${name}\\s*:`).test(l))
      return line === undefined ? undefined : line.replace(/^[^:]*:\s*/, "").trim()
    }
    found.push({ source: property("source"), asynchronous: property("asynchronous") })
  }
  return found
}

// What resolve() made, and so what can be a theme icon: the app_icon name, the
// app's name looked up in the theme, a desktop entry's Icon=, an image hint
// that names an icon.
const themed = /\broot\.(iconSource|badgeSource|picture|ownIcon)\b/

// Off the GUI thread only when the source, this Image's own, is not image://.
// Bound to anything else, the flag can still say "asynchronous" when the new
// source starts to load.
const split = '!String(source).startsWith("image://")'

test("an Image that can be handed a theme icon does not load it off the GUI thread", () => {
  const all = images(row)
  assert.ok(all.length >= 4, `read ${all.length} Images out of NotificationRow.qml, expected the icon, the badge, the strip's picture and the preview`)
  const candidates = all.filter(image => themed.test(image.source || ""))
  assert.ok(candidates.length >= 3, `${candidates.length} Images show what resolve() made, expected at least the icon, the badge and the strip's picture`)
  for (const image of candidates) {
    const flag = image.asynchronous
    assert.ok(flag === undefined || flag === "false" || flag === split,
      `source: ${image.source} loads with asynchronous: ${flag}; a theme icon must load on the GUI thread (asynchronous: ${split})`)
  }
})
