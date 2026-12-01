import QtQuick
import Quickshell

// Loads the archive once, with the settings a fresh install has, and says how
// many entries the service ended up holding. Driven by
// tests/load-everything-kept.test.js.
ShellRoot {
  Service { id: service }

  Timer {
    interval: 1200
    running: true
    onTriggered: {
      console.log("ENTRIES " + service.entries.length + " LOADED " + service.loaded + " PAGE " + service.pageSize)
      Qt.quit()
    }
  }
}
