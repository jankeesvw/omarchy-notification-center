const test = require("node:test")
const assert = require("node:assert")
const fs = require("node:fs")
const path = require("node:path")

const source = fs.readFileSync(path.join(__dirname, "..", "lib", "AppEntry.js"), "utf8")
const find = new Function(source.replace(".pragma library", "") + "\nreturn find")()

const telegram = { id: "org.telegram.desktop", name: "Telegram", startupClass: "TelegramDesktop" }

test("finds an entry by its window class when the name differs", () => {
  assert.strictEqual(find([telegram], "Telegram Desktop"), telegram)
})

test("finds an entry by id or by name", () => {
  assert.strictEqual(find([telegram], "org.telegram.desktop"), telegram)
  assert.strictEqual(find([telegram], "telegram"), telegram)
})

test("does not match part of a name", () => {
  assert.strictEqual(find([telegram], "Tele"), null)
  assert.strictEqual(find([telegram], ""), null)
})

test("skips entries hidden from the launcher", () => {
  assert.strictEqual(find([{ ...telegram, noDisplay: true }], "Telegram"), null)
})

// "Claude" is only the Name= of com.anthropic.Claude, which heuristicLookup
// misses. There is nothing here to run QML in, so this reads the row.
test("a row falls back to this for its app's icon", () => {
  const row = fs.readFileSync(path.join(__dirname, "..", "components", "NotificationRow.qml"), "utf8")
  assert.match(row, /^import "\.\.\/lib\/AppEntry\.js" as AppEntry$/m)
  assert.match(row, /DesktopEntries\.heuristicLookup\(app\)\s*\|\|\s*AppEntry\.find\(applications, app\)/)
})
