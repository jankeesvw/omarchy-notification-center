import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

import "components"
import "Store.js" as Store
import "lib/SlackLink.js" as SlackLink
import "lib/AppEntry.js" as AppEntry

// A notification center for Omarchy: everything you were sent, still there
// when you go back for it.
//
// Omarchy already writes every notification to disk: one JSON file per popup
// under ~/.local/state/omarchy/notifications/, moved into history/ when it
// leaves the screen. That is where these come from, and nothing here writes to
// those directories. What it is not is a history you can read: it holds ten
// files, deletes the eleventh, and deletes the icon it was keeping for it at
// the same time. Ten is the right number for a service whose job is replaying
// the toasts you just missed, and far too few for the question this panel
// exists to answer, which is "what did that say".
//
// So `bin/notification-center` copies each file out of there the moment it
// lands, into an archive kept for as long as you asked for, icon and all. It
// follows the directory with inotify rather than polling it, so a notification
// is in the archive before its toast has finished appearing.
//
// Glyphs are \u escapes rather than literal characters, so the source survives
// editors and patches that mangle private-use codepoints.
Panel {
  id: root

  moduleName: "jankeesvw.notification-center"
  ipcTarget: "jankeesvw.notification-center"

  readonly property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  readonly property string slackLogPath:
    (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config")
    + "/Slack/logs/default/browser.log"

  readonly property color foreground: bar ? bar.foreground : Commons.Color.foreground
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  // ----------------------------------------------------------------- settings

  readonly property int panelWidth: setting("panelWidth", 420)
  readonly property string badge: setting("badge", "Dot")
  readonly property int keepDays: setting("keepDays", 30)
  readonly property int maxItems: setting("maxItems", 1000)
  readonly property string clickAction: setting("clickAction", "Auto")
  readonly property bool showBody: setting("showBody", true)
  readonly property bool showPreview: setting("showPreview", true)

  // Frosted glass, for as long as the compositor blurs. Without the blur it
  // would be one text lying over another, so then it is the plain colour.
  readonly property bool wantsFrost: setting("background", "Frosted glass") === "Frosted glass"
  property bool blurred: false
  property bool canFrost: true
  readonly property bool frosted: wantsFrost && blurred && canFrost

  onWantsFrostChanged: if (wantsFrost) blurProc.running = true
  Process {
    id: blurProc
    command: ["hyprctl", "-j", "getoption", "decoration:blur:enabled"]
    stdout: StdioCollector {
      onStreamFinished: {
        try {
          root.blurred = JSON.parse(text).bool === true
        } catch (e) {
          root.blurred = false
        }
      }
    }
  }

  // Out at the edge of the screen: opened by the pointer held against it, and
  // gone again once the pointer is off the panel. Held there for a second it
  // was meant, so the panel takes the keyboard as it does from the bell, and
  // gives it back when it goes.
  readonly property bool edgeOpens: setting("edge", false)
  property bool peeking: false

  Edge {
    id: edge
    readonly property var barWindow: button.QsWindow.window
    screen: barWindow ? barWindow.screen : null
    visible: root.edgeOpens && barWindow !== null && root.bar !== null && root.bar.position !== "right"
    onReached: if (!root.opened) {
      root.peeking = true
      root.open()
    }
  }

  Timer {
    interval: 350
    running: root.peeking && root.opened && !edge.hovered && !cardHover.hovered && !widgetCenter.carrying
    onTriggered: root.close()
  }

  // What a widget gets to see of the panel, and may ask of it.
  QtObject {
    id: widgetCenter
    readonly property color foreground: root.foreground
    readonly property color accent: Commons.Color.accent
    readonly property string fontFamily: root.fontFamily
    readonly property string textFamily: "Liberation Sans"
    readonly property bool opened: root.opened
    readonly property var translations: root.translations
    // Something is being dragged out of the panel: it steps aside, so what is
    // behind it can be dropped on, and stays until that is done.
    property bool carrying: false

    function close() { root.close() }
    function openUrl(url) {
      if (/^https?:\/\//i.test(String(url))) Qt.openUrlExternally(url)
      root.close()
    }
  }

  // The plugin's own strings, one catalog per Omarchy language under i18n/.
  // Follows Setup > Language live; a missing string falls back to English.
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  readonly property var translations: strings
  readonly property var dateLocale: Qt.locale(Commons.I18n.formatLocale)

  // ------------------------------------------------------------- the service
  //
  // Only for Do Not Disturb, which belongs to whoever is receiving the
  // notifications rather than to whoever is keeping them. A cloned service is
  // enabled under its own id, so the built-in name has to be resolved to
  // whichever copy is actually running, or the toggle silently does nothing on
  // exactly the machines that cared enough to clone it.
  readonly property var notificationService: {
    var host = bar && bar.shell ? bar.shell : null
    if (host && typeof host.serviceFor === "function") {
      var id = "omarchy.notifications"
      if (host.pluginRegistry && typeof host.pluginRegistry.resolveEnabledId === "function")
        id = host.pluginRegistry.resolveEnabledId(id)
      var s = host.serviceFor(id)
      if (s) return s
    }
    // A facade without services, or a third-party entry the shell will not
    // hand the built-in service to: take the bridge the archive holds.
    return store && store.notifications ? store.notifications : null
  }

  readonly property bool dnd: notificationService ? notificationService.doNotDisturb : false

  // The bell in the panel was pressed, and the button that silences is out.
  property bool dndAsked: false
  Timer {
    interval: 5000
    running: root.dndAsked
    onTriggered: root.dndAsked = false
  }

  function setDnd(on) {
    dndAsked = false
    if (notificationService) notificationService.setDoNotDisturb(on)
  }

  // ------------------------------------------------------------- the store
  //
  // The archive is a shell service, not a child of this widget. Omarchy
  // builds a bar per monitor, and a Process in here would be one watcher
  // per screen: unread and clear would stick to whichever copy you clicked.
  property var store: null

  function bindStore() {
    if (store) {
      pushSettings()
      return
    }
    var host = bar && bar.shell ? bar.shell : null
    var s = host && typeof host.serviceFor === "function"
      ? host.serviceFor("jankeesvw.notification-center") : null
    // Replacement bars hand widgets a service-less facade; see Store.js.
    if (!s) s = Store.get()
    if (!s) return
    store = s
    pushSettings()
    rebuild()
  }

  function pushSettings() {
    if (!store) return
    store.keepDays = keepDays
    store.maxItems = maxItems
    store.showPreview = showPreview
  }

  onBarChanged: bindStore()
  onKeepDaysChanged: pushSettings()
  onMaxItemsChanged: pushSettings()
  onShowPreviewChanged: pushSettings()

  Timer {
    interval: 200
    running: root.store === null
    repeat: true
    onTriggered: root.bindStore()
  }

  Connections {
    target: root.store
    function onEntryAdded(entry) { root.handleEntryAdded(entry) }
    function onEntriesReset() { root.rebuild() }
  }

  // -------------------------------------------------------------------- state

  readonly property var entries: store ? store.entries : []
  property string filter: ""
  // What the rows are marked against. Opening the center makes everything in
  // it read, so marking against `lastSeen` would mean the list never once
  // shows you which of these you had not seen, because the marks would be gone by the
  // time it finished drawing. This holds the reading from the moment before
  // you opened it, which is the question you were asking.
  property double readMark: 0
  readonly property bool loaded: store ? store.loaded : false
  property bool searching: false
  property double now: Date.now()

  readonly property int unread: store ? store.unread : 0
  readonly property double lastSeen: store ? store.lastSeen : 0

  Timer {
    interval: 30000
    running: root.opened
    repeat: true
    triggeredOnStart: true
    onTriggered: root.now = Date.now()
  }

  function startSearch() {
    peeking = false
    searching = true
    Qt.callLater(function() { if (root.searching) search.forceActiveFocus() })
  }

  function endSearch() {
    searching = false
    filter = ""
    search.text = ""
    Qt.callLater(function() { if (root.opened) keyCatcher.forceActiveFocus() })
  }

  // An app with no window to focus, closed or hidden in the tray, is launched.
  Process {
    id: focusProc
    property string launchId: ""
    onExited: function(exitCode) {
      if (exitCode !== 0 && launchId !== "")
        Quickshell.execDetached(["uwsm-app", "--", "gtk-launch", "--", launchId + ".desktop"])
    }
  }

  // The cards that were dismissed, by key, until they have slid out. A row can
  // also go because a search no longer matches it, and that one simply goes.
  property var leaving: ({})
  readonly property bool sweeping: Object.keys(leaving).length > 0

  function leave(keys) {
    var next = Object.assign({}, leaving)
    for (var i = 0; i < keys.length; i++) next[keys[i]] = true
    leaving = next
    leaveSettle.restart()
  }

  Timer {
    id: leaveSettle
    interval: 380
    onTriggered: {
      root.leaving = ({})
      list.returnToBounds()
    }
  }

  // Taken out of the list here rather than by the rebuild that follows, which
  // would start the list over from the top. The selection moves to what comes
  // into its place, and a stack that loses a card stays open if it was.
  function remove(key) {
    var index = indexOfKey(key)
    if (index >= 0) {
      var gone = rows.get(index)
      var stackKey = gone.stackKey
      var wasOpen = gone.stackSize > 1 && stackOpen(gone.stackId)
      var wasSelected = key === selectedKey
      var wasHovered = gone.stackSize > 1 && hoverStack === gone.stackId
      leave([key])
      rows.remove(index)
      restack()
      if (wasHovered)
        for (var h = Math.max(0, index - 1); h <= index && h < rows.count; h++)
          if (rows.get(h).stackKey === stackKey) hoverStack = rows.get(h).stackId
      if (wasSelected) select(Math.min(index, rows.count - 1))
      if (wasOpen) {
        // By keyboard it stays open only while the selection is still in it.
        var at = indexOfKey(selectedKey)
        var left = selectionByKey && (at < 0 || rows.get(at).stackKey !== stackKey)
        var next = left ? ({}) : Object.assign({}, openStacks)
        for (var i = Math.max(0, index - 1); !left && i <= index && i < rows.count; i++)
          if (rows.get(i).stackKey === stackKey) next[rows.get(i).stackId] = true
        openStacks = next
      }
      revealSelection()
    }
    if (store) store.remove(key)
  }

  function clearAll() {
    var keys = []
    for (var i = 0; i < rows.count; i++) keys.push(rows.get(i).key)
    leave(keys)
    if (store) store.clearAll()
  }

  function handleEntryAdded(entry) {
    if (!entry || !entry.key) return
    if (root.opened && store) store.markSeen()
    if (!matches(entry)) return
    rows.insert(0, rowFor(entry))
    restack()
    if (!selectionMoved) select(0)
    revealSelection()
    if (root.opened && list.atYBeginning) Qt.callLater(function() {
      if (root.opened) list.positionViewAtBeginning()
    })
  }

  // ----------------------------------------------------------------- the list

  ListModel { id: rows }

  function matches(entry) {
    if (filter === "") return true
    var needle = filter.toLowerCase()
    return String(entry.app || "").toLowerCase().indexOf(needle) >= 0
        || String(entry.summary || "").toLowerCase().indexOf(needle) >= 0
        || String(entry.body || "").toLowerCase().indexOf(needle) >= 0
  }

  function rowFor(entry) {
    return {
      key: String(entry.key || ""),
      app: String(entry.app || ""),
      appIcon: String(entry.appIcon || ""),
      summary: String(entry.summary || ""),
      body: String(entry.body || ""),
      image: String(entry.image || ""),
      preview: String(entry.preview || ""),
      file: String(entry.file || ""),
      link: String(entry.link || ""),
      glyph: String(entry.glyph || ""),
      urgency: Number(entry.urgency || 0),
      timestamp: Number(entry.timestamp || 0),
      day: dayOf(Number(entry.timestamp || 0)),
      stackKey: stackKeyOf(entry),
      // Written by restack(): which stack this is in, how far down, and how
      // many are in it.
      stackId: String(entry.key || ""),
      depth: 0,
      stackSize: 1,
      time: Qt.formatDateTime(new Date(Number(entry.timestamp || 0)), "HH:mm")
    }
  }

  // The day the headings were written on. After midnight they say "Today" about
  // yesterday, and stacks go by them.
  property string builtOn: ""

  function rebuild(force) {
    var wanted = []
    for (var i = 0; i < entries.length; i++)
      if (matches(entries[i])) wanted.push(entries[i])

    // Nothing to do when the list already says this, which is what it does
    // right after a removal.
    var same = force !== true && wanted.length === rows.count
    for (var k = 0; same && k < wanted.length; k++)
      if (rows.get(k).key !== String(wanted[k].key || "")) same = false
    if (same) {
      // Searching takes the stacks apart, also when it finds everything.
      restack()
      return
    }

    // More of the same at the end, which is what a removal past the page size
    // comes to, goes on at the end.
    var prefix = force !== true && rows.count > 0 && rows.count < wanted.length
    for (var p = 0; prefix && p < rows.count; p++)
      if (rows.get(p).key !== String(wanted[p].key || "")) prefix = false

    if (!prefix) {
      rows.clear()
      builtOn = new Date().toDateString()
    }
    for (var j = rows.count; j < wanted.length; j++) rows.append(rowFor(wanted[j]))
    restack()
    if (!selectionMoved || indexOfKey(selectedKey) < 0) select(0)
    revealSelection()
  }

  // ---------------------------------------------------------------- selection
  //
  // One card is always the selected one, and the keyboard and the pointer move
  // the same selection: two highlights in one list is one too many. Kept by key
  // rather than by index, so it stays with its notification as others arrive.

  property string selectedKey: ""
  // Until you move it, the selection stays on the newest.
  property bool selectionMoved: false
  // Whether the keyboard moved it last, in which case the list keeps it in
  // view. Under a pointer it is in view already.
  property bool selectionByKey: false

  // Which card is held where it was on screen while the stacks around it open
  // and close, and by which edge. The selected one when the keyboard moves, by
  // its top going down and its bottom going up, so nothing carries it along.
  // Going up into a closed stack it is the card on top of that stack, so the
  // stack comes out from under it, downwards, whichever way it was reached.
  property bool following: false
  property string followKey: ""
  property bool anchorBottom: false
  property real anchorAt: 0

  // False for the first moment the panel is open. It may have been opened with
  // a shortcut that ends in Delete, or over a window somebody was typing in,
  // and neither of those keys was meant for the card on top.
  property bool settled: false
  Timer {
    interval: 400
    running: root.opened
    onRunningChanged: if (running) root.settled = false
    onTriggered: root.settled = true
  }

  function indexOfKey(key) {
    for (var i = 0; i < rows.count; i++)
      if (rows.get(i).key === key) return i
    return -1
  }

  function select(index) {
    selectedKey = index >= 0 && index < rows.count ? rows.get(index).key : ""
  }

  // `keep` is a stack that stays open, for a page that leaves it.
  function moveSelection(step, keep) {
    if (rows.count === 0) return
    var from = Math.max(indexOfKey(selectedKey), step > 0 ? -1 : 0)
    var to = from < 0 ? 0 : Math.max(0, Math.min(rows.count - 1, from + step))
    var row = rows.get(to)
    var enters = step < 0 && row.depth > 0 && !stackOpen(row.stackId)
                 && list.itemAtIndex(to - row.depth)
    list.cancelFlick()
    if (enters) hold(to - row.depth, false)
    else hold(to, step < 0)
    // A stack comes apart when the selection comes to it, from either end, and
    // closes behind it when it leaves.
    // Up from the top of the list leaves it too, with nowhere further to go.
    var next = ({})
    if (keep) next[keep] = true
    if (row.stackSize > 1 && from + step >= 0) next[row.stackId] = true
    if (Object.keys(next).join() !== Object.keys(openStacks).join()) openStacks = next
    selectionMoved = true
    selectionByKey = true
    select(to)
    follow()
  }

  // Page Up and Page Down: to the last card on screen, and from there a
  // screenful on, with the selected card the first one in view, so no card is
  // passed without having been seen. Mostly for a long stack that is open,
  // where the arrows take one card at a time. Only cards that can be read
  // count, not the ones under a closed stack, and a card taller than the
  // screen is one step.
  function pageSelection(direction) {
    var from = indexOfKey(selectedKey)
    var here = from < 0 ? null : list.itemAtIndex(from)
    if (!here) {
      moveSelection(direction)
      return
    }
    var to = lastInView(from, direction)
    if (to === from) {
      // Only what is on screen has been made yet, so the screen goes first.
      var y = direction > 0 ? here.y - Style.space(8)
                            : here.y + here.height + Style.space(8) - list.height
      list.cancelFlick()
      list.contentY = Math.max(list.originY, Math.min(y, list.originY + list.contentHeight - list.height))
      to = lastInView(from, direction)
    }
    // A page out of an open stack leaves it open: the rest of it came into
    // view on the way, and closing it would take that away unread.
    var row = rows.get(from)
    moveSelection(to !== from ? to - from : direction,
                  row.stackSize > 1 && stackOpen(row.stackId) ? row.stackId : "")
  }

  // The farthest card from the one at `from` that can be read and is wholly on
  // screen, going one way. The gap under a card is in its height, and may hang
  // off the screen.
  function lastInView(from, direction) {
    var to = from
    var top = list.contentY
    var bottom = list.contentY + list.height + Style.space(8)
    for (var i = from + direction; i >= 0 && i < rows.count; i += direction) {
      if (!readable(rows.get(i))) continue
      var item = list.itemAtIndex(i)
      if (!item || item.y < top - 0.5 || item.y + item.height > bottom + 0.5) break
      to = i
    }
    return to
  }

  // Keeps a card where it is on screen while the list changes shape around it.
  function hold(index, byBottom) {
    var item = list.itemAtIndex(index)
    anchorBottom = byBottom
    anchorAt = item ? item.y + (byBottom ? item.height : 0) - list.contentY
                    : byBottom ? 0 : list.height
    followKey = rows.get(index).key
  }

  function follow() {
    following = true
    followSelection()
    stackSettle.restart()
  }

  function followSelection() {
    var index = indexOfKey(followKey)
    if (index < 0) return
    var item = list.itemAtIndex(index)
    if (!item) {
      list.positionViewAtIndex(index, ListView.Contain)
      return
    }
    var y = item.y + (anchorBottom ? item.height : 0) - anchorAt
    // All of the selected card in view when the keyboard went there. Under the
    // pointer it is as much in view as it was, and scrolling would put another
    // card there.
    var chosen = selectionByKey ? indexOfKey(selectedKey) : -1
    var card = chosen < 0 ? null : list.itemAtIndex(chosen)
    if (card) {
      y = Math.max(y, card.y + card.height - list.height)
      y = Math.min(y, card.y - Style.space(8))
    }
    // Never past either end of the list. The end is only known once the last
    // row exists; until then there is more to come.
    var end = list.itemAtIndex(rows.count - 1)
    if (end) y = Math.min(y, end.y + end.height + (list.footerItem ? list.footerItem.height : 0) - list.height)
    y = chosen === 0 ? list.originY : Math.max(y, list.originY)
    if (Math.abs(y - list.contentY) > 0.5) list.contentY = y
  }

  // What goes or arrives can join two stacks into one, or put a card on top of
  // the selected one. A selection nobody can see is one Delete away from
  // removing the wrong thing, so its stack opens.
  function revealSelection() {
    var index = indexOfKey(selectedKey)
    if (index >= 0 && !readable(rows.get(index))) openStackAt(index)
  }

  function activateSelection() {
    var index = indexOfKey(selectedKey)
    if (index >= 0) press(rows.get(index).key)
  }

  // ------------------------------------------------------------------- stacks
  //
  // Notifications that came in one after another from the same app lie on top
  // of each other, newest up, and come apart under the pointer. Only an
  // unbroken run, so the order of the list is still the order things arrived
  // in, and never across a day heading. A critical notification is always a
  // card of its own: being covered is the one thing it must not be.

  property var openStacks: ({})

  function stackOpen(id) {
    return openStacks[id] === true
  }

  // Who a notification is from, as far as stacking goes. A browser sends every
  // site's notifications under its own name, so the site it names counts too.
  // A sender with no name of its own is nobody in particular, and nobody's
  // notifications do not belong together.
  function stackKeyOf(entry) {
    var app = String(entry.app || "").trim()
    if (app === "" || app === "notify-send" || app === "omarchy-action") return ""
    if (Number(entry.urgency || 0) === 2) return ""
    var site = /^\s*<a\s+href\s*=\s*["']https?:\/\/([^\/"'?#]+)/i.exec(String(entry.body || ""))
    return app + "\n" + (site ? site[1].toLowerCase() : "")
  }

  function restack() {
    var start = 0
    while (start < rows.count) {
      var first = rows.get(start)
      var end = start + 1
      while (first.stackKey !== "" && filter === "" && end < rows.count
             && rows.get(end).stackKey === first.stackKey && rows.get(end).day === first.day) end++
      // Named after its oldest, so a stack keeps its name as it grows.
      var id = rows.get(end - 1).key
      for (var i = start; i < end; i++) {
        var row = rows.get(i)
        if (row.stackId !== id) rows.setProperty(i, "stackId", id)
        if (row.depth !== i - start) rows.setProperty(i, "depth", i - start)
        if (row.stackSize !== end - start) rows.setProperty(i, "stackSize", end - start)
      }
      start = end
    }
  }

  // The closed stack under the pointer, which spreads until the titles under
  // the first can be read. It stays that way until the pointer is on another
  // stack or off the list, so what is below it only moves when it has to.
  property string hoverStack: ""

  function hoverOver(index) {
    var row = rows.get(index)
    var id = row.stackSize > 1 && !stackOpen(row.stackId) ? row.stackId : ""
    if (id === "" || id === hoverStack) return
    hold(index - row.depth, false)
    hoverStack = id
    follow()
  }

  function hoverOff() {
    hoverStack = ""
    var index = indexOfKey(selectedKey)
    if (index >= 0 && !readable(rows.get(index))) select(index - rows.get(index).depth)
  }

  // Opens the stack a card is in. The ones above it that were open stay
  // open and the ones below it close, so nothing above it ever changes height
  // and what you are pointing at stays where it is.
  function openStackAt(index) {
    if (index < 0 || index >= rows.count) return
    var next = ({})
    var target = rows.get(index)
    for (var i = 0; i < index; i++) {
      var id = rows.get(i).stackId
      if (openStacks[id] === true) next[id] = true
    }
    if (target.stackSize > 1) next[target.stackId] = true
    if (Object.keys(next).join() !== Object.keys(openStacks).join()) openStacks = next
  }

  onFilterChanged: rebuild()

  // The day headings are written into the rows when they are built, so a
  // language switch has to build them again.
  Connections {
    target: strings
    function onStringsChanged() { root.rebuild(true) }
  }

  // The heading a notification is filed under. Days rather than hours, because
  // what you remember about a notification you are hunting for is which day it
  // was, and because a list broken into hours is a list that is mostly
  // headings.
  function dayOf(timestamp) {
    var when = new Date(timestamp)
    var now = new Date()
    var midnight = new Date(now.getFullYear(), now.getMonth(), now.getDate()).getTime()
    if (timestamp >= midnight) return strings.t("day.today")
    if (timestamp >= midnight - 86400000) return strings.t("day.yesterday")
    // Within the week the weekday is the better handle: "Tuesday" is how you
    // remember it, "17 August" is how you would have to work it out.
    if (timestamp >= midnight - 6 * 86400000) return when.toLocaleDateString(root.dateLocale, "dddd")
    if (when.getFullYear() === now.getFullYear())
      return when.toLocaleDateString(root.dateLocale, strings.t("day.thisYearFormat"))
    return when.toLocaleDateString(root.dateLocale, strings.t("day.otherYearFormat"))
  }

  // --------------------------------------------------------------- activating

  // What a click on an old notification should do.
  //
  // Not what the notification asked for. A notification arrives carrying a
  // shell command, chosen by whoever sent it, and anything on this machine can
  // send one. Keeping that command and running it later is an attacker's
  // command waiting for a click, which is worth nothing next to the one thing
  // people actually want back: the picture, or the page. So what the store
  // keeps is at most an absolute path to an image or an http(s) address, and
  // that is opened by argument rather than through a shell, so a hostile path
  // is a file that fails to open instead of a command that runs.
  function activate(row) {
    if (!row || clickAction === "Nothing") return
    if (clickAction === "Auto" && row.file !== "") {
      Quickshell.execDetached(["xdg-open", row.file])
      root.close()
      return
    }
    // The page the action would have opened, taken out of it the same way.
    // Checked again here: http(s) only, no control characters, one argument,
    // never through a shell.
    if (clickAction === "Auto" && /^https?:\/\/[^\s\x00-\x1f\x7f"'<>]+$/i.test(row.link)) {
      Quickshell.execDetached(["xdg-open", row.link])
      root.close()
      return
    }
    // The app name is on the notification too, so it is the sender's to choose,
    // and the focus helper matches it as a regular expression: an app calling
    // itself ".*" would focus whichever window that hit first. Only something
    // shaped like a name gets through.
    if (!/^[A-Za-z0-9][A-Za-z0-9 ._-]{0,63}$/.test(row.app)) return
    // Slack gets one step more: the conversation the notification was about,
    // looked up in Slack's own log by lib/SlackLink.js. Whatever that cannot
    // place is focused like everything else.
    if (clickAction === "Auto" && row.app.toLowerCase() === "slack") {
      slackLog.app = row.app
      slackLog.stamp = row.timestamp
      slackLog.path = root.slackLogPath
      root.close()
      return
    }
    focusApp(row.app, true)
    root.close()
  }

  // Whether a covered card can be read where it is: its stack is open, or it is
  // one of the first two under the pointer.
  function readable(row) {
    return row.depth === 0 || stackOpen(row.stackId) || (hoverStack === row.stackId && row.depth <= 2)
  }

  // A click on a card that can be read is a click on that card, except that the
  // one on top of a closed stack opens the stack first, when there is more in it
  // than the pointer already shows.
  function press(key) {
    var index = indexOfKey(key)
    if (index < 0) return
    var row = rows.get(index)
    var closed = row.stackSize > 1 && !stackOpen(row.stackId)
    var allShown = hoverStack === row.stackId && row.stackSize <= 3
    if (closed && !allShown && (row.depth === 0 || !readable(row))) {
      // Held where it was clicked, while another one above it closes.
      var top = index - row.depth
      hold(top, false)
      var next = ({})
      next[row.stackId] = true
      openStacks = next
      hoverStack = ""
      select(top)
      selectionMoved = true
      follow()
    } else {
      activate(row)
    }
  }

  // A click anywhere that is not a card puts the stacks back together.
  function closeStacks() {
    hoverStack = ""
    openStacks = ({})
    var index = indexOfKey(selectedKey)
    if (index >= 0) select(index - rows.get(index).depth)
    stackSettle.restart()
  }

  // The dismiss button of the card on top of a closed stack is the stack's.
  function dismiss(key) {
    var index = indexOfKey(key)
    if (index < 0) return
    var row = rows.get(index)
    var closed = row.stackSize > 1 && !stackOpen(row.stackId)
    if (closed && (row.depth === 0 || !readable(row))) removeStack(row.stackId)
    else remove(key)
  }

  function removeStack(id) {
    var keys = []
    var first = -1
    for (var i = rows.count - 1; i >= 0; i--) {
      if (rows.get(i).stackId !== id) continue
      keys.push(rows.get(i).key)
      first = i
    }
    if (keys.length === 0) return
    leave(keys)
    rows.remove(first, keys.length)
    restack()
    if (keys.indexOf(selectedKey) >= 0) select(Math.min(first, rows.count - 1))
    revealSelection()
    if (store) store.removeAll(keys)
  }

  // Chat apps rarely register an action and simply expect a click to bring
  // their window up. This is the helper the notification service uses for the
  // same fallback, so a click here lands where a click on the toast would have.
  //
  // It matches the name against window classes as a regular expression, and an
  // app's name is rarely its class to the letter: "Telegram Desktop" is
  // org.telegram.desktop. So the gaps match any separator, and the classes the
  // app's desktop entry names are tried as well. With `launch`, an app that has
  // no such window is started from that entry.
  function focusApp(app, launch) {
    var escape = function(text) { return String(text).replace(/[.*+?^${}()|[\]\\]/g, "\\$&") }
    var patterns = [app.split(/[ ._-]+/).filter(function(word) { return word !== "" }).join("[ ._-]*")]
    var entry = DesktopEntries.heuristicLookup(app)
      || AppEntry.find(DesktopEntries.applications.values, app)
    var classes = entry ? [entry.startupClass, entry.id] : []
    for (var i = 0; i < classes.length; i++)
      if (/^[A-Za-z0-9][A-Za-z0-9._-]{2,127}$/.test(String(classes[i] || "")))
        patterns.push("^" + escape(classes[i]) + "$")
    focusProc.launchId = launch && entry ? entry.id : ""
    focusProc.command = [root.omarchyPath + "/bin/omarchy-hyprland-focus-app", patterns.join("|")]
    focusProc.running = true
  }

  // Read on click and let go straight after: the log runs to megabytes.
  FileView {
    id: slackLog
    property string app: ""
    property double stamp: 0
    printErrors: false
    onLoaded: root.openSlack(SlackLink.resolve(text(), stamp))
    onLoadFailed: root.openSlack("")
  }

  function openSlack(url) {
    slackLog.path = ""
    focusApp(slackLog.app, url === "")
    if (url !== "") Qt.openUrlExternally(url)
  }

  // ---------------------------------------------------------------- lifecycle

  Component.onCompleted: bindStore()

  // Widgets are made the first time the panel is opened, and kept.
  property bool widgetsWanted: false

  onOpenedChanged: {
    if (opened) {
      widgets.look()
      widgetsWanted = true
    }
    widgetCenter.carrying = false
    if (opened && store && store.askDnd) store.askDnd()
    if (opened && wantsFrost) blurProc.running = true
    if (!opened) {
      peeking = false
      dndAsked = false
      openStacks = ({})
      hoverStack = ""
      selectionMoved = false
      selectionByKey = false
      following = false
      select(0)
      list.positionViewAtBeginning()
      searching = false
      filter = ""
      search.text = ""
      return
    }
    now = Date.now()
    if (builtOn !== "" && builtOn !== new Date().toDateString()) rebuild(true)
    if (store) store.load()
    readMark = lastSeen
    if (store) store.markSeen()
  }

  // --------------------------------------------------------------------- bar

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.left: parent.left
    anchors.top: parent.top
    anchors.bottom: parent.bottom
    bar: root.bar

    // A bell, and a bell with a line through it while notifications are
    // silenced. The second is the same glyph the shell's own DND indicator
    // uses, so the bar never shows two different pictures of one state.
    // U+F009B (bell-off) and U+F009A (bell), written as surrogate pairs so the
    // source survives editors that mangle private-use codepoints. The first is
    // the glyph the shell's own DND indicator uses, so the bar never shows two
    // different pictures of one state.
    text: root.dnd ? "\uDB80\uDC9B" : "\uDB80\uDC9A"
    dimmed: root.dnd

    // The Highlight marker: no shape added beside the bell, the bell itself
    // recoloured. BarIconButton already draws its glyph in activeColor while
    // active, which is the same mechanism the bar's own indicators use to say
    // a thing wants you, so this is that state rather than a second drawing of
    // it. Accent instead of the inherited urgent, because unread mail is not
    // an emergency.
    active: root.badge === "Highlight" && root.unread > 0
    activeColor: Commons.Color.accent
    tooltipText: {
      var count = Commons.I18n.formatNumber(root.unread)
      if (root.dnd) return root.unread > 0
        ? strings.tn("bar.silencedUnread", root.unread).arg(count) : strings.t("bar.silenced")
      if (root.unread > 0) return strings.tn("bar.unread", root.unread).arg(count)
      return strings.t("bar.idle")
    }

    onPressed: function(b) {
      // Right-click is the way to Do Not Disturb, and not the switch itself:
      // silencing everything is not something to do with one stray click.
      if (b === Qt.RightButton && !root.dnd) {
        if (!root.opened) root.open()
        root.dndAsked = true
        return
      }
      root.toggle()
    }
  }

  // Where the panel hangs from: a zero-width point far past the right edge of
  // any screen. Invisible, in the layout for nothing, and read only for its
  // position; see the anchor comment on the panel itself.
  Item {
    id: rightAnchor
    anchors.top: button.top
    anchors.bottom: button.bottom
    x: 1000000
    width: 1
    visible: false
  }

  // The Dot marker, drawn over the bell rather than beside it: a bar that
  // changes width every time a message arrives is a bar that twitches all day.
  Rectangle {
    id: dot
    visible: root.badge === "Dot" && root.unread > 0
    anchors.right: button.right
    anchors.rightMargin: Style.space(3)
    anchors.top: button.top
    anchors.topMargin: Style.space(5)
    width: Style.space(6)
    height: width
    radius: width / 2
    color: Commons.Color.accent
  }

  Rectangle {
    id: countBadge
    visible: root.badge === "Count" && root.unread > 0
    anchors.right: button.right
    anchors.rightMargin: Style.space(1)
    anchors.top: button.top
    anchors.topMargin: Style.space(3)
    width: Math.max(countText.implicitWidth + Style.space(6), Style.space(12))
    height: Style.space(12)
    radius: height / 2
    color: Commons.Color.accent

    Text {
      textFormat: Text.PlainText
      id: countText
      anchors.centerIn: parent
      // Past ninety-nine the number has stopped being information and the
      // badge is only saying "a lot", which it can say in three characters.
      text: root.unread > 99 ? Commons.I18n.formatNumber(99) + "+" : Commons.I18n.formatNumber(root.unread)
      font.family: root.fontFamily
      font.pixelSize: Math.max(8, Style.font.caption - Style.space(3))
      font.bold: true
      color: Commons.Color.background
    }
  }

  // ------------------------------------------------------------------- panel

  KeyboardPanel {
    id: popup
    // Anchored to a point past the right edge of the screen rather than to the
    // bell. KeyboardPanel clamps its card inside the screen, so an anchor out
    // there always resolves to hard against the right edge, whatever the bar
    // has been rearranged into since. This is the one panel in the bar with a
    // fixed home: a notification center that opened in a different place
    // depending on how many widgets were to its left would be a notification
    // center you have to look for.
    anchorItem: rightAnchor
    bar: root.bar
    owner: root
    open: root.opened
    focusTarget: keyCatcher

    // A column down the side of the screen, the way macOS has it: as tall as a
    // window would be whatever it holds, starting and ending where one does, and
    // flush with the right edge.
    // Beside a bar on the left the panel would hang from that bar, so there the
    // gap is the rest of the screen.
    gap: barPos === "left" ? Math.max(0, Math.round(screenW - contentWidth - barDepth))
       : inset
    // Style.gapsOut is half of Hyprland's. Beside a vertical bar KeyboardPanel
    // keeps one margin for both directions, and that one has to be nothing.
    readonly property real inset: barAcross && typeof Style.gapsOut === "number" ? Math.max(0, Style.gapsOut * 2) : 0
    readonly property real columnWidth: Math.round(Math.min(Style.space(root.panelWidth), Math.max(120, screenW)))
    // With widgets there is a second column, as wide as the first, on a screen
    // that has the room.
    readonly property bool withWidgets: widgets.count > 0 && columnWidth * 2 <= screenW
    // How far out that column is. A first widget saved while the panel is out
    // has the card grow to the left for it, and the last one taken away has it
    // close up again, rather than either happening in a single frame. Its
    // right edge is the screen's, so only the left one moves.
    property real widen: withWidgets ? 1 : 0
    Behavior on widen {
      enabled: root.opened && popup.slide === 1
      NumberAnimation {
        duration: typeof Style.duration === "function" ? Style.duration(320) : 320
        easing.type: Easing.OutCubic
      }
    }
    contentWidth: columnWidth + Math.round(columnWidth * widen) + overhang
    contentHeight: Math.round(Math.max(120, screenH - (barAcross ? barDepth : 0) - inset * 2))
    readonly property var edges: Border.surfaceSpec("popups", "border", Commons.Color.popups.border, Math.max(1, Style.space(2)))
    borderSpec: barAcross ? edges
      : { color: edges.color, gradient: edges.gradient,
          widths: { top: Border.top(edges), right: 0, bottom: Border.bottom(edges), left: Border.left(edges) } }

    // The corners are the theme's, and only the left ones are for showing: the
    // card is this much wider than what can be seen of it, and what is over
    // lies past the edge of the screen with its corners and its border.
    readonly property real overhang: barAcross ? Math.ceil(Style.cornerRadius + Border.right(edges)) : 0

    readonly property bool barAcross: barPos === "top" || barPos === "bottom"

    // The stock bar window is only as tall as the bar strip. Shibumi draws its
    // strip inside a screen-sized window instead, so there the strip is what
    // gets measured; both bars expose barSize.
    readonly property real barDepth: {
      if (barH >= screenH && root.bar && Number(root.bar.barSize) > 0) return Number(root.bar.barSize)
      return typeof popup.barThickness === "number" ? popup.barThickness : barH
    }

    // It slides in from the right and back out again. KeyboardPanel keeps its
    // card `margin` inside the screen, so a negative margin is a card that far
    // off the edge. Beside a vertical bar the card has no edge of the screen to
    // come from, so there it fades instead.
    property real slide: root.opened ? 1 : 0
    Behavior on slide {
      NumberAnimation {
        duration: typeof Style.duration === "function" ? Style.duration(root.opened ? 280 : 200) : 240
        easing.type: root.opened ? Easing.OutCubic : Easing.InCubic
      }
    }
    margin: barAcross ? -Math.round(overhang + (contentWidth - overhang) * (1 - slide)) : 0

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      anchors.rightMargin: popup.overhang
      // While the search field has the focus it owns every key, including the
      // ones this would otherwise read as navigation.
      blocked: root.searching
      onCloseRequested: root.close()

      // KeyboardPanel's own card fades and scales in from the bar, and the fade
      // would finish before the slide did.
      readonly property var card: parent ? parent.parent : null
      // The whole card, its padding and the edge of the screen included.
      HoverHandler {
        id: cardHover
        parent: keyCatcher.card
      }

      // What KeyboardPanel calls stepping aside: no keyboard, and only the card
      // takes the pointer. Only while a widget carries something out of the
      // panel, so the window it is dropped on can have it.
      Binding {
        target: popup; property: "yielding"; value: widgetCenter.carrying
        when: popup.yielding !== undefined
      }

      Binding {
        target: keyCatcher.card; property: "radius"; value: 0
        when: keyCatcher.card !== null && keyCatcher.card.radius !== undefined && !popup.barAcross
      }
      Binding {
        target: keyCatcher.card; property: "color"
        value: Qt.alpha(Commons.Color.popups.background, 0.5)
        when: keyCatcher.card !== null && root.frosted
      }
      Loader {
        active: root.frosted && keyCatcher.card !== null
        Component.onCompleted: setSource("components/Frost.qml", { window: popup, card: keyCatcher.card })
        onStatusChanged: if (status === Loader.Error) root.canFrost = false
      }
      Binding {
        target: keyCatcher.card; property: "shown"; value: 1
        when: keyCatcher.card !== null && keyCatcher.card.shown !== undefined
      }
      Binding {
        target: keyCatcher.card; property: "opacity"
        value: popup.barAcross ? (popup.slide > 0 ? 1 : 0) : popup.slide
        when: keyCatcher.card !== null
      }

      onMoveRequested: function(dx, dy) { if (dy !== 0) root.moveSelection(dy) }
      // The catcher has no signal for Page Up and Page Down, and lets them
      // through unclaimed.
      Keys.onPressed: function(event) {
        if (keyCatcher.blocked || event.accepted) return
        if (event.key !== Qt.Key_PageDown && event.key !== Qt.Key_PageUp) return
        root.pageSelection(event.key === Qt.Key_PageDown ? 1 : -1)
        event.accepted = true
      }
      // Enter only. The catcher has Space activate too, and a space typed at a
      // window this just opened over should not open anything.
      onReturnRequested: if (root.settled) root.activateSelection()
      onDeleteRequested: if (root.settled && root.selectedKey !== "") root.remove(root.selectedKey)
      onTabRequested: function(direction) { root.switchPanel(direction) }
      onTextKey: function(text) {
        // "/" is the only key that starts a search, because a panel that
        // started filtering on any keypress would be a panel that swallows
        // whatever you were typing in the window underneath.
        // Ctrl+F arrives here as the control character it types.
        if (text === "/" || text === "\u0006") root.startSearch()
      }

      MouseArea {
        anchors.fill: parent
        anchors.margins: -popup.padding
        onClicked: root.closeStacks()
      }

      // Whatever of the widget column the card has room for while it grows.
      // The widgets keep their width and come in on the card's left edge, the
      // way the whole panel comes in on its own.
      Item {
        id: widgetLane
        anchors.left: parent.left
        anchors.right: content.left
        anchors.top: parent.top
        // Level with the list rather than with the header: the bell and Clear
        // all are the list's, and the widgets start where it does.
        anchors.topMargin: header.height + content.spacing
        anchors.bottom: parent.bottom
        anchors.bottomMargin: -popup.padding
        visible: popup.widen > 0
        clip: popup.widen < 1
        opacity: Math.min(1, popup.widen * 1.4)

        Widgets {
          id: widgets
          anchors.left: parent.left
          anchors.top: parent.top
          anchors.bottom: parent.bottom
          width: popup.columnWidth - popup.padding * 2
          center: widgetCenter
          frosted: root.frosted
          active: root.widgetsWanted && popup.withWidgets
          animate: root.opened && popup.slide === 1
          lane: popup.padding
          bottomPadding: popup.padding
        }
      }

      Column {
        id: content
        anchors.fill: parent
        anchors.leftMargin: Math.round(popup.columnWidth * popup.widen)
        // Past the padding, so the list runs off the bottom of the screen
        // rather than stopping short of it.
        anchors.bottomMargin: -popup.padding
        spacing: Style.space(8)

        // -------------------------------------------------------- header

        Item {
          id: header
          width: parent.width
          height: actions.height

          // Do Not Disturb, on a side of its own and in two steps. Turning it
          // on by accident looks like nothing at all until the thing you were
          // waiting for never shows up, so the bell only brings out the button
          // that does it. Turning it off is one click, and says what it is.
          Row {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            PanelActionButton {
              anchors.verticalCenter: parent.verticalCenter
              iconText: root.dnd ? "\uDB80\uDC9B" : "\uDB80\uDC9A"
              tooltipText: root.dnd ? strings.t("panel.dnd.allow") : strings.t("panel.dnd.silence")
              foreground: root.dnd ? Commons.Color.accent : root.foreground
              fontFamily: root.fontFamily
              enabled: root.notificationService !== null
              onClicked: root.dnd ? root.setDnd(false) : root.dndAsked = !root.dndAsked
            }

            Button {
              anchors.verticalCenter: parent.verticalCenter
              visible: root.dnd || root.dndAsked
              text: root.dnd ? strings.t("panel.dnd.allow.ask") : strings.t("panel.dnd.silence.ask")
              foreground: root.dnd ? Commons.Color.accent : root.foreground
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              onClicked: root.setDnd(!root.dnd)
            }
          }

          Row {
            id: actions
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: Style.space(2)

            // Search is a button rather than a field standing open. An open
            // field takes the keyboard the moment the panel appears, and this
            // panel can be opened from a key binding while you are typing
            // somewhere else, which is exactly how it ends up eating a
            // sentence out of the window underneath.
            PanelActionButton {
              // Anchored rather than left to the Row, which stacks its
              // children from the top: an icon button and a text button are
              // not the same height, and the difference shows as a word
              // sitting above a row of glyphs.
              anchors.verticalCenter: parent.verticalCenter
              // U+F0349, nf-md-magnify.
              iconText: "\uDB80\uDF49"
              tooltipText: strings.t("panel.search.tooltip")
              foreground: root.searching ? Commons.Color.accent : root.foreground
              fontFamily: root.fontFamily
              visible: root.entries.length > 0
              onClicked: root.searching ? root.endSearch() : root.startSearch()
            }

            // A word rather than a glyph: it empties the panel, and a picture
            // of a broom is not the place to find that out.
            Button {
              anchors.verticalCenter: parent.verticalCenter
              text: strings.t("panel.clear")
              tooltipText: strings.t("panel.clear.tooltip")
              foreground: root.foreground
              fontFamily: root.fontFamily
              fontSize: Style.font.caption
              enabled: root.entries.length > 0
              onClicked: root.clearAll()
            }
          }
        }

        // -------------------------------------------------------- search

        TextField {
          id: search
          width: parent.width
          visible: root.searching
          placeholderText: strings.t("panel.search.placeholder")
          foreground: root.foreground
          onTextChanged: root.filter = text
          Keys.onEscapePressed: root.endSearch()
          Keys.onDownPressed: root.moveSelection(1)
          Keys.onUpPressed: root.moveSelection(-1)
          Keys.onPressed: function(event) {
            if (event.key !== Qt.Key_PageDown && event.key !== Qt.Key_PageUp) return
            root.pageSelection(event.key === Qt.Key_PageDown ? 1 : -1)
            event.accepted = true
          }
          Keys.onReturnPressed: root.activateSelection()
          Keys.onEnterPressed: root.activateSelection()
        }

        // ---------------------------------------------------------- list

        ListView {
          id: list
          // Into the padding on the right, which is the scrollbar's lane.
          width: parent.width + lane
          height: Math.max(0, content.height - y)
          visible: rows.count > 0 || root.sweeping
          clip: true
          model: rows
          // The gaps are in the delegates, because a stack has none inside it.
          spacing: 0
          boundsBehavior: Flickable.StopAtBounds
          flickableDirection: Flickable.VerticalFlick
          interactive: contentHeight > height
          ScrollBar.vertical: ScrollBar { id: listScroll; policy: ScrollBar.AsNeeded }

          // The scrollbar gets a lane of its own on the right, which is the
          // panel's padding. Sharing one with the cards puts it on top of the
          // dismiss button in the corner of every one of them, and the button
          // you are aiming at is the one you miss.
          readonly property real lane: popup.padding

          // A day's label and the room around it, measured once.
          readonly property real sectionHeight: dayMeasure.implicitHeight + Style.space(14)
          PanelSectionHeader {
            id: dayMeasure
            visible: false
            text: strings.t("day.today").toLocaleUpperCase()
            fontFamily: root.fontFamily
          }

          // Room under the last card, which is also somewhere to click the
          // stacks closed.
          footer: Item {
            width: list.width - list.lane
            height: popup.padding

            MouseArea { anchors.fill: parent; onClicked: root.closeStacks() }
          }

          section.property: "day"
          section.criteria: ViewSection.FullString
          section.delegate: Item {
            id: daySection
            required property string section
            // Today goes without saying: what has no heading over it is from
            // today, and the first heading is where yesterday begins.
            readonly property bool today: section === strings.t("day.today")
            width: list.width - list.lane
            height: today ? 0 : list.sectionHeight
            visible: !today

            MouseArea { anchors.fill: parent; onClicked: root.closeStacks() }

            PanelSectionHeader {
              id: dayLabel
              anchors.left: parent.left
              anchors.leftMargin: Style.space(2)
              anchors.bottom: parent.bottom
              anchors.bottomMargin: Style.space(4)
              text: daySection.section.toLocaleUpperCase()
              foreground: root.foreground
              // Straight on the glass, so as bright as the rest of the text.
              Binding on color { when: root.frosted; value: root.foreground }
              fontFamily: root.fontFamily
            }
          }

          HoverHandler {
            id: listHover
            onHoveredChanged: {
              if (hovered) return
              last = Qt.point(-1, -1)
              root.hoverOff()
            }
            // Only a pointer that moved. One lying still while the list moves
            // under it, or the panel opens under it, selects nothing.
            property point last: Qt.point(-1, -1)
            onPointChanged: {
              if (!hovered) return
              // From the scene, because a handler in a ListView sits in its
              // scrolled contents and its own position has that in it.
              var at = point.scenePosition
              var moved = last.x >= 0 && (at.x !== last.x || at.y !== last.y)
              last = Qt.point(at.x, at.y)
              if (moved) selectHere()
            }

            function selectHere() {
              var at = point.scenePosition
              var index = list.indexAt(list.width / 2, list.contentItem.mapFromItem(null, at.x, at.y).y)
              if (index < 0) return
              root.selectionByKey = false
              root.selectionMoved = true
              root.hoverOver(index)
              // An edge too thin to read belongs to the card on top.
              var row = rows.get(index)
              root.select(root.readable(row) ? index : index - row.depth)
            }
          }

          // Scrolled by wheel or by hand, the selection goes with the pointer: a
          // selected card that has left the screen is one Delete away from
          // being removed unseen.
          onMovementEnded: if (listHover.hovered) listHover.selectHere()

          // After this frame's animation and layout and before it is drawn,
          // which is the only moment the list's new shape is known and can
          // still be answered without being seen a frame late.
          Connections {
            target: list.Window.window
            enabled: root.following
            ignoreUnknownSignals: true
            function onAfterAnimating() { root.followSelection() }
          }

          // Once a stack has finished opening or closing, which can leave the
          // list scrolled past what is left of it.
          Timer {
            id: stackSettle
            interval: 260
            onTriggered: {
              if (root.following) root.followSelection()
              root.following = false
              list.returnToBounds()
            }
          }

          delegate: Item {
            id: slot
            required property var model

            readonly property real gap: Style.space(8)
            readonly property string key: model.key
            readonly property int depth: model.depth
            readonly property bool last: depth === model.stackSize - 1
            // How far it is out from under the card on top of it: all of them
            // in an open stack, the first two under the pointer.
            property real fan: root.hoverStack !== "" && root.hoverStack === model.stackId ? 1 : 0
            Behavior on fan {
              NumberAnimation {
                duration: typeof Style.duration === "function" ? Style.duration(180) : 180
                easing.type: Easing.OutCubic
              }
            }

            property real spread: model.stackSize > 1 && root.stackOpen(model.stackId) ? 1 : 0
            Behavior on spread {
              NumberAnimation {
                duration: typeof Style.duration === "function" ? Style.duration(220) : 220
                easing.type: Easing.OutCubic
              }
            }

            readonly property real reveal: depth <= 2 ? Math.max(spread, fan) : spread
            // What shows of it: all of the newest, and of the others an edge or
            // a strip. Under the pointer the third one is an edge, if it is
            // there, to say there are more.
            readonly property real closedEdge: depth <= 2 ? Style.space(8)
                                             : depth === 3 ? Style.space(8) * fan : 0
            readonly property real shown: depth === 0 ? face.tall
              : closedEdge * (1 - reveal) + face.strip * reveal

            // Cards that can be seen through are drawn no further than they show.
            clip: root.frosted && depth > 0
            width: list.width - list.lane
            height: (shown + (last ? gap : 0)) * (1 - shut)
            z: -depth

            // Dismissed: out to the right, the way the panel came in, and then
            // what is below it closes the gap. As it was when it was dismissed,
            // whatever happens to the stack it was in.
            property real slide: 0
            property real shut: 0
            ListView.onRemove: if (root.leaving[key] === true) {
              ListView.delayRemove = true
              fan = fan
              spread = spread
              going.start()
            }
            SequentialAnimation {
              id: going
              NumberAnimation {
                target: slot; property: "slide"; to: 1
                duration: typeof Style.duration === "function" ? Style.duration(170) : 170
                easing.type: Easing.InQuad
              }
              NumberAnimation {
                target: slot; property: "shut"; to: 1
                duration: typeof Style.duration === "function" ? Style.duration(160) : 160
                easing.type: Easing.OutCubic
              }
              ScriptAction { script: slot.ListView.delayRemove = false }
            }

            // The gap between the cards.
            MouseArea { anchors.fill: parent; onClicked: root.closeStacks() }

            // Only what can be seen. A closed stack of hundreds is hundreds of
            // rows of no height, which the list would all make at once.
            Loader {
              id: face
              active: slot.depth <= 3 || slot.spread > 0
              width: parent.width
              opacity: 1 - slot.slide * 0.7
              transform: Translate { x: slot.slide * list.width }
              readonly property real tall: item ? item.implicitHeight : 0
              readonly property real strip: item ? item.stripHeight : 0
              sourceComponent: NotificationRow {
                id: row
                width: face.width
                // A covered card hangs from its bottom edge behind the one on
                // top, as tall as the shortest card there is so it never sticks
                // out above it.
                height: slot.depth === 0 ? implicitHeight : minimumHeight
                y: slot.depth === 0 ? 0 : slot.shown - height
                visible: slot.shown > 0.5
                depth: slot.depth
                reveal: slot.reveal
                edge: slot.shown
                stacked: slot.model.stackSize > 1
                selected: root.selectedKey !== "" && slot.model.key === root.selectedKey

                app: slot.model.app
                appIcon: slot.model.appIcon
                summary: slot.model.summary
                body: slot.model.body
                image: slot.model.image
                preview: slot.model.preview
                glyph: slot.model.glyph
                timestamp: slot.model.timestamp
                now: root.now
                urgency: slot.model.urgency
                unread: slot.model.timestamp > root.readMark
                showBody: root.showBody
                showPreview: root.showPreview
                frosted: root.frosted
                foreground: root.foreground
                fontFamily: root.fontFamily
                strings: root.translations

                onClicked: root.press(slot.model.key)
                onRemoveRequested: root.dismiss(slot.model.key)
              }
            }

            // On its way out it takes no clicks, and lets none through either.
            MouseArea { anchors.fill: parent; visible: going.running }
          }
        }

        // --------------------------------------------------------- empty

        Text {
          textFormat: Text.PlainText
          width: parent.width
          visible: rows.count === 0 && !root.sweeping
          height: Math.max(0, content.height - y)
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
          text: !root.loaded ? strings.t("panel.loading")
              : root.filter !== "" ? strings.t("panel.noMatches").arg(root.filter)
              : strings.t("panel.empty")
          wrapMode: Text.WordWrap
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          color: root.foreground
          opacity: 0.55
        }
      }
    }
  }
}
