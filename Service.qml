import QtQuick
import Quickshell
import Quickshell.Io
import "components/WebApps.js" as WebApps

import "Store.js" as Store

// The archive, mounted once for the shell.
//
// Omarchy builds a bar per monitor. If the watcher and the in-memory list
// lived on the widget, each screen would have its own lastSeen and its own
// entries, and marking read or clearing on one would leave the other as it
// was. The on-disk store is already shared; this is the QML owner of the
// processes that talk to it.
Item {
  id: root
  width: 0
  height: 0
  visible: false

  property var shell: null
  property var manifest: null
  property var pluginRegistry: null
  property var barWidgetRegistry: null
  property string omarchyPath: ""

  property int keepDays: 30
  property int maxItems: 1000
  property bool showPreview: true
  property int pageSize: 500

  property var entries: []
  property double lastSeen: 0
  property double pendingSeen: 0
  property bool loaded: false

  readonly property bool watching: watchProc.running

  // Do Not Disturb, for panels the shell gives no route to
  // omarchy.notifications: a third-party entry is only handed its own service.
  // Asked and set through that service's IPC target, which is whichever service
  // is running. Not read from its state file: a cloned service keeps one of its
  // own, and the other one's goes on saying what was true when it last ran. The
  // files are only watched for when to ask again.
  readonly property QtObject notifications: dndBridge

  QtObject {
    id: dndBridge
    property bool doNotDisturb: false

    function setDoNotDisturb(value) {
      doNotDisturb = !!value
      Quickshell.execDetached(["omarchy-shell", "notifications", "setDnd", value ? "on" : "off"])
    }
  }

  function askDnd() {
    if (!dndProc.running) dndProc.running = true
  }

  Process {
    id: dndProc
    command: ["omarchy-shell", "notifications", "isDnd"]
    stdout: StdioCollector {
      onStreamFinished: {
        var answer = String(text).trim()
        if (answer !== "on" && answer !== "off") return
        dndBridge.doNotDisturb = answer === "on"
        dndRetry.stop()
      }
    }
  }

  // The services come up in no particular order, so the first question may be
  // asked before there is anybody to answer it.
  Timer {
    id: dndRetry
    property int tries: 0
    interval: 1000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: {
      root.askDnd()
      if (++tries >= 15) stop()
    }
  }

  FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/notifications/quiet.json"
    printErrors: false
    watchChanges: true
    onFileChanged: {
      reload()
      root.askDnd()
    }
  }

  FileView {
    path: Quickshell.env("HOME") + "/.local/state/omarchy/notifications.json"
    printErrors: false
    watchChanges: true
    onFileChanged: {
      reload()
      root.askDnd()
    }
  }

  readonly property int unread: {
    var count = 0
    for (var i = 0; i < entries.length; i++) {
      if (entries[i].timestamp > lastSeen) count++
      else break
    }
    return count
  }

  readonly property string script:
    Qt.resolvedUrl("bin/notification-center").toString().replace(/^file:\/\//, "")

  readonly property var storeEnvironment: ({
    "NC_KEEP_DAYS": String(root.keepDays),
    "NC_MAX_ITEMS": String(root.maxItems),
    "NC_PREVIEWS": root.showPreview ? "1" : "0"
  })

  signal entryAdded(var entry)
  signal entriesReset()

  function storeCommand(args) {
    return [root.script].concat(args)
  }

  function differsFrom(data) {
    if (data.length !== entries.length) return true
    if (data.length === 0) return false
    return String(data[0].key) !== String(entries[0].key)
  }

  function load() {
    if (listProc.running) return
    listProc.command = root.storeCommand(["list", String(root.pageSize)])
    listProc.running = true
  }

  function readSeen() {
    if (seenProc.running) return
    seenProc.command = root.storeCommand(["seen"])
    seenProc.running = true
  }

  function markSeen() {
    var stamp = Date.now()
    root.lastSeen = stamp
    // A stamp that arrives while the previous one is still being written is
    // kept and written when that one exits. It used to be dropped here: memory
    // knew the newer time and the disk never did, so after a restart whatever
    // arrived between the two read as unread again.
    if (markProc.running) {
      root.pendingSeen = Math.max(root.pendingSeen, stamp)
      return
    }
    markProc.command = root.storeCommand(["seen", String(stamp)])
    markProc.running = true
  }

  function remove(key) {
    if (!key) return
    var next = []
    for (var i = 0; i < entries.length; i++)
      if (entries[i].key !== key) next.push(entries[i])
    entries = next
    entriesReset()
    Quickshell.execDetached(root.storeCommand(["remove", String(key)]))
  }

  function removeAll(keys) {
    var gone = ({})
    for (var i = 0; i < keys.length; i++) gone[keys[i]] = true
    var next = []
    for (var j = 0; j < entries.length; j++)
      if (!gone[entries[j].key]) next.push(entries[j])
    entries = next
    entriesReset()
    Quickshell.execDetached(root.storeCommand(["remove"].concat(keys)))
  }

  // Detached, like remove and seed above it: a clear that arrives while the
  // previous one is still running used to return early and never happen, so
  // the list came back on the next sync and the button looked broken.
  function clearAll() {
    entries = []
    entriesReset()
    Quickshell.execDetached(root.storeCommand(["clear"]))
  }

  function absorb(line) {
    var entry
    try {
      entry = JSON.parse(line)
    } catch (e) {
      return
    }
    if (!entry || !entry.key) return
    // close_write and moved_to both fire for one popup; the second is dropped
    // by key. One watcher for the shell, so this is no longer a per-screen race.
    for (var i = 0; i < entries.length; i++)
      if (entries[i].key === entry.key) return

    var next = [entry].concat(entries)
    if (next.length > pageSize) next = next.slice(0, pageSize)
    entries = next
    entryAdded(entry)
  }

  // Whether pictures are kept is read by the watcher when it starts.
  property bool watchAgain: false
  onShowPreviewChanged: {
    if (!watchProc.running) return
    watchAgain = true
    watchProc.running = false
  }

  Process {
    id: watchProc
    command: root.storeCommand(["watch"])
    environment: root.storeEnvironment
    running: true
    stdout: SplitParser {
      onRead: function(line) { root.absorb(line) }
    }
    onExited: {
      if (root.watchAgain) {
        root.watchAgain = false
        Qt.callLater(function() { watchProc.running = true })
      } else {
        restartWatch.restart()
      }
    }
  }

  Timer {
    id: restartWatch
    interval: 30000
    onTriggered: if (!watchProc.running) watchProc.running = true
  }

  Timer {
    interval: 10000
    running: true
    repeat: true
    onTriggered: root.load()
  }

  Process {
    id: listProc
    environment: root.storeEnvironment
    stdout: StdioCollector {
      onStreamFinished: {
        var data
        try {
          data = JSON.parse(text)
        } catch (e) {
          return
        }
        if (!Array.isArray(data)) return
        var wasLoaded = root.loaded
        root.loaded = true
        if (wasLoaded && !root.differsFrom(data)) return
        root.entries = data
        root.entriesReset()
      }
    }
  }

  Process {
    id: seenProc
    environment: root.storeEnvironment
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          var data = JSON.parse(text)
          if (data.ok === true) root.lastSeen = Number(data.seen) || 0
        } catch (e) {
        }
      }
    }
  }

  Process {
    id: markProc
    environment: root.storeEnvironment
    onExited: {
      if (root.pendingSeen <= 0) return
      var stamp = root.pendingSeen
      root.pendingSeen = 0
      command = root.storeCommand(["seen", String(stamp)])
      running = true
    }
  }

  Component.onCompleted: {
    Store.set(root)
    readSeen()
    load()
  }

  Component.onDestruction: Store.clear(root)

  IpcHandler {
    target: "jankeesvw.notification-center.test"

    function seed(count: int): string {
      Quickshell.execDetached(root.storeCommand(["seed", String(count > 0 ? count : 25)]))
      reloadAfterSeed.restart()
      return "seeding " + count
    }

    function clear(): string {
      root.clearAll()
      return "cleared"
    }

    function reload(): string {
      root.load()
      return "reloading"
    }

    function state(): string {
      return JSON.stringify({
        entries: root.entries.length,
        newest: root.entries.length > 0 ? root.entries[0].summary : "",
        unread: root.unread,
        watching: watchProc.running,
        loaded: root.loaded,
        lastSeen: root.lastSeen,
        dnd: dndBridge.doNotDisturb
      })
    }
  }

  Timer {
    id: reloadAfterSeed
    interval: 600
    onTriggered: root.load()
  }

  // The origin-to-web-app index a row looks icons up in is a snapshot of the
  // desktop entries, so it is thrown away whenever an app is installed,
  // removed, or edited. Here rather than on the row for the same reason the
  // watcher is: one index for the shell, not one per monitor.
  Connections {
    target: DesktopEntries.applications
    function onValuesChanged() { WebApps.reset() }
  }
}
