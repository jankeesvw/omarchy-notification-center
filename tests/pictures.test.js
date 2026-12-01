// node --test
const test = require("node:test")
const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const { createHash } = require("node:crypto")
const { spawnSync } = require("node:child_process")
const { fixture, available } = require("./notification-fixture")
const skip = !available("jq") || !available("file")
const helper = path.resolve(__dirname, "../bin/notification-pictures")
const svg = '<svg xmlns="http://www.w3.org/2000/svg" width="8" height="8"><rect width="8" height="8"/></svg>'
const other = svg.replace("<rect", '<rect fill="red"')

function python(code) {
  return spawnSync("python3", ["-I", "-c", `
import importlib.machinery, importlib.util, sys, zlib
sys.dont_write_bytecode = True
loader = importlib.machinery.SourceFileLoader("pictures", ${JSON.stringify(helper)})
p = importlib.util.module_from_spec(importlib.util.spec_from_loader("pictures", loader)); loader.exec_module(p)
${code}`], { encoding: "utf8" })
}

function aside(f, app, summary, at, files) {
  const caught = path.join(f.store, "caught")
  fs.mkdirSync(caught, { recursive: true })
  const name = createHash("sha256").update(`\n${app}\n${summary}`).digest("hex").slice(0, 32) + `-${at}`
  for (const [kind, data] of Object.entries({ ...files, done: "" }))
    fs.writeFileSync(path.join(caught, `${name}.${kind}`), data)
  return caught
}

test("a caught picture goes with its notification", { skip }, t => {
  const f = fixture(t)
  const caught = aside(f, "Chat", "Anna", 1793000000300, { image: svg })
  aside(f, "Chat", "Anna", 1793000009000, { image: other })
  f.atomic("history.json", [{ key: "a", app: "Chat", appIcon: "chat", summary: "Anna", ts: 1793000000.1, closed_ts: 1793000005 }])
  f.run("sync")
  const [row] = f.run("list")
  assert.equal(row.appIcon, "chat")
  assert.equal(fs.readFileSync(row.image.replace("file://", ""), "utf8"), svg)
  // Only the one that was used is gone.
  assert.equal(fs.readdirSync(caught).length, 2)
})

test("somebody else's picture, or one from another time, is left alone", { skip }, t => {
  const f = fixture(t)
  aside(f, "Chat", "Anna", 1793000010000, { image: svg })
  aside(f, "Mail", "Anna", 1793000000100, { image: svg })
  f.atomic("history.json", [{ key: "a", app: "Chat", summary: "Anna", ts: 1793000000.1, closed_ts: 1793000005 }])
  f.run("sync")
  assert.equal(f.run("list")[0].image, "")
})

test("a file that is not an image is not kept", { skip }, t => {
  const f = fixture(t)
  aside(f, "Chat", "Anna", 1793000000100, { image: "root:x:0:0" })
  f.atomic("history.json", [{ key: "a", app: "Chat", summary: "Anna", ts: 1793000000.1, closed_ts: 1793000005 }])
  f.run("sync")
  assert.equal(f.run("list")[0].image, "")
})

test("pixels become a png and bad ones do not", { skip: !available("python3") }, () => {
  const run = python(`
good = p.png([2, 2, 8, True, 8, 4, [1] * 16])
assert good.startswith(b"\\x89PNG")
# A stride with padding, and a last row without it.
assert p.png([1, 2, 8, False, 8, 3, [1] * 11]).startswith(b"\\x89PNG")
assert p.png([2, 2, 8, True, 8, 4, [1] * 15]) is None
assert p.png([2, 2, 4, True, 8, 4, [1] * 16]) is None
assert p.png([90000, 2, 8, True, 8, 4, [1] * 16]) is None
assert p.png([2, 2, 8, True, 16, 4, [1] * 16]) is None
for path in ("/etc/passwd", "/dev/zero", "/proc/self/environ", "relative.png", "file:///etc/hostname"):
    assert p.read_picture(path) is None, path
`)
  assert.equal(run.status, 0, run.stderr)
})

test("what the helper writes is what the store looks for", { skip: skip || !available("python3") }, t => {
  const f = fixture(t)
  fs.mkdirSync(path.join(f.store, "caught"), { recursive: true })
  fs.writeFileSync(path.join(f.store, "salt"), "0123abcd")
  const run = python(`
import json
pixels = [200, 30, 30, 255] * 16
message = {"member": "Notify", "payload": {"data": ["Chat", 0, "", "Anna\\n", "hello", [], {"image-data": {"data": [4, 4, 16, True, 8, 4, pixels]}}, -1]}}
assert p.handle(json.dumps(message), ${JSON.stringify(path.join(f.store, "caught"))}, "0123abcd") > 0
assert p.handle('"odd"', ".") == 0
assert p.handle('{"member": "Other"}', ".") == 0
`)
  assert.equal(run.status, 0, run.stderr)
  f.atomic("history.json", [{ key: "a", app: "Chat", summary: "Anna", ts: Date.now() / 1000, closed_ts: Date.now() / 1000 }])
  f.run("sync")
  assert.match(f.run("list")[0].image, /^file:.*a-image$/)
})

test("tidying touches nothing it did not write", { skip: !available("python3") }, t => {
  const f = fixture(t)
  const dir = path.join(f.root, "caught")
  fs.mkdirSync(dir)
  const old = new Date(Date.now() - 3 * 86400000)
  for (const name of ["notes.txt", "0".repeat(32) + "-1.done"]) {
    fs.writeFileSync(path.join(dir, name), "")
    fs.utimesSync(path.join(dir, name), old, old)
  }
  assert.equal(python(`p.tidy(${JSON.stringify(dir)})`).status, 0)
  assert.deepEqual(fs.readdirSync(dir), ["notes.txt"])
  // Nor anything through a link.
  fs.symlinkSync(dir, path.join(f.root, "link"))
  assert.notEqual(spawnSync("python3", ["-I", helper, path.join(f.root, "link")], { timeout: 5000 }).status, 0)
})

test("a line that is too long is skipped and the next one read", { skip: !available("python3") }, () => {
  const run = python(`
import io
p.MAX_LINE = 8
assert list(p.lines(io.BytesIO(b"one\\n" + b"x" * 50 + b"\\ntwo\\n"))) == [b"one\\n", b"two\\n"]
`)
  assert.equal(run.status, 0, run.stderr)
})

test("one picture under both names is kept once", { skip }, t => {
  const f = fixture(t)
  const file = path.join(f.root, "mark.svg")
  fs.writeFileSync(file, svg)
  f.atomic("history.json", [{ key: "a", app: "Car", appIcon: file, image: file, summary: "Moving", ts: 1793000000, closed_ts: 1793000005 }])
  f.run("sync")
  const [row] = f.run("list")
  assert.match(row.appIcon, /a-appIcon$/)
  assert.equal(row.image, "")
})

test("pictures off means none are kept", { skip }, t => {
  const f = fixture(t, { NC_PREVIEWS: "0" })
  aside(f, "Chat", "Anna", 1793000000100, { image: svg })
  f.atomic("history.json", [{ key: "a", app: "Chat", summary: "Anna", ts: 1793000000.1, closed_ts: 1793000005 }])
  f.run("sync")
  assert.equal(f.run("list")[0].image, "")
})

test("several are removed at once, and the rest stay", { skip }, t => {
  const f = fixture(t)
  f.atomic("history.json", ["a", "b", "c", "ab"].map((key, i) => ({ key, app: "Chat", summary: key, ts: 1793000000 + i, closed_ts: 1793000005 })))
  f.run("sync")
  f.run("remove", "a", "c")
  assert.deepEqual(f.run("list").map(r => r.key), ["ab", "b"])
  f.run("remove", "ab", "b")
  assert.deepEqual(f.run("list"), [])
  f.run("sync")
  assert.deepEqual(f.run("list"), [])
})
