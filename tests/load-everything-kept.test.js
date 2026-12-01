// node --test
const test = require("node:test")
const assert = require("node:assert/strict")
const fs = require("node:fs")
const os = require("node:os")
const path = require("node:path")
const { spawnSync } = require("node:child_process")
const { available } = require("./notification-fixture")

const root = path.resolve(__dirname, "..")
const skip = !available("quickshell") && "quickshell is not installed"
const skipJq = !available("jq") && "jq is not installed"

// Service.qml runs alone, next to a stand-in for bin/notification-center that
// holds 1000 notifications, which is what "Keep at most" is set to out of the
// box, and answers `list LIMIT` with the newest LIMIT of them.
test("the service loads as many as are kept, not a page of 500", { skip: skip || skipJq, timeout: 30000 }, t => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "nc-page-"))
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }))
  fs.mkdirSync(path.join(dir, "bin"))
  fs.mkdirSync(path.join(dir, "components"))
  fs.mkdirSync(path.join(dir, "stubs"))
  for (const file of ["Service.qml", "Store.js", "components/WebApps.js"])
    fs.copyFileSync(path.join(root, file), path.join(dir, file))
  fs.copyFileSync(path.join(__dirname, "harness/Page.qml"), path.join(dir, "Page.qml"))

  fs.writeFileSync(path.join(dir, "bin/notification-center"), `#!/bin/bash
case \${1:-} in
  watch) sleep 5 ;;
  seen) printf '{"ok":true,"seen":0}\\n' ;;
  list)
    jq -nc --argjson limit "\${2:-200}" '[range(0; ([$limit, 1000] | min))
      | {key: "k\\(.)", app: "App", appIcon: "", summary: "n \\(.)", body: "", image: "", preview: "",
         file: "", link: "", glyph: "", urgency: 1, timestamp: (1800000000000 - . * 1000)}]'
    ;;
esac
`, { mode: 0o755 })
  fs.writeFileSync(path.join(dir, "stubs/omarchy-shell"), "#!/bin/sh\nexit 1\n", { mode: 0o755 })

  const run = spawnSync("quickshell", ["--no-color", "-p", path.join(dir, "Page.qml")], {
    encoding: "utf8",
    timeout: 20000,
    env: {
      ...process.env,
      HOME: dir,
      PATH: `${path.join(dir, "stubs")}:${process.env.PATH}`,
      QT_QPA_PLATFORM: "offscreen",
      QT_QUICK_BACKEND: "software"
    }
  })
  assert.equal(run.status, 0, `quickshell did not run the harness:\n${run.stdout}\n${run.stderr}`)
  const said = /ENTRIES (\d+) LOADED (\w+) PAGE (\d+)/.exec(`${run.stdout}\n${run.stderr}`)
  assert.ok(said, `the harness said nothing:\n${run.stdout}\n${run.stderr}`)
  assert.equal(said[2], "true")
  assert.equal(Number(said[1]), 1000, `the service holds ${said[1]} of the 1000 kept`)
})
