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

// Service.qml is the only thing under test, so it runs alone: a copy of it and
// of what it imports, next to a stand-in for bin/notification-center whose
// `seen STAMP` takes long enough for the second stamp to arrive mid-write.
test("a seen stamp that arrives while one is being written is written too", { skip, timeout: 30000 }, t => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "nc-seen-"))
  t.after(() => fs.rmSync(dir, { recursive: true, force: true }))
  fs.mkdirSync(path.join(dir, "bin"))
  fs.mkdirSync(path.join(dir, "components"))
  fs.mkdirSync(path.join(dir, "stubs"))
  for (const file of ["Service.qml", "Store.js", "components/WebApps.js"])
    fs.copyFileSync(path.join(root, file), path.join(dir, file))
  fs.copyFileSync(path.join(__dirname, "harness/SeenRace.qml"), path.join(dir, "SeenRace.qml"))

  const log = path.join(dir, "seen.log")
  fs.writeFileSync(path.join(dir, "bin/notification-center"), `#!/bin/bash
case \${1:-} in
  watch) sleep 5 ;;
  list) printf '[]\\n' ;;
  seen)
    if [[ $# -eq 1 ]]; then
      printf '{"ok":true,"seen":0}\\n'
    else
      sleep 0.2
      printf '%s\\n' "$2" >> "$NC_TEST_LOG"
      printf '{"ok":true,"seen":%s}\\n' "$2"
    fi
    ;;
esac
`, { mode: 0o755 })
  // The service asks omarchy-shell about Do Not Disturb; nobody is there to answer.
  fs.writeFileSync(path.join(dir, "stubs/omarchy-shell"), "#!/bin/sh\nexit 1\n", { mode: 0o755 })

  const run = spawnSync("quickshell", ["--no-color", "-p", path.join(dir, "SeenRace.qml")], {
    encoding: "utf8",
    timeout: 20000,
    env: {
      ...process.env,
      HOME: dir,
      PATH: `${path.join(dir, "stubs")}:${process.env.PATH}`,
      NC_TEST_LOG: log,
      QT_QPA_PLATFORM: "offscreen",
      QT_QUICK_BACKEND: "software"
    }
  })
  assert.equal(run.status, 0, `quickshell did not run the harness:\n${run.stdout}\n${run.stderr}`)

  const stamps = fs.readFileSync(log, "utf8").split("\n").filter(Boolean).map(Number)
  assert.equal(stamps.length, 2, `both stamps should reach the store, got ${JSON.stringify(stamps)}`)
  assert.ok(stamps[1] >= stamps[0], `stamps went backwards: ${JSON.stringify(stamps)}`)
})
