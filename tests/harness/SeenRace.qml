import QtQuick
import Quickshell

// Two seen stamps 10 ms apart, with the first still being written when the
// second arrives. Driven by tests/seen-race.test.js.
ShellRoot {
  Service { id: service }

  Timer {
    interval: 50
    running: true
    onTriggered: {
      service.markSeen()
      second.restart()
    }
  }

  Timer {
    id: second
    interval: 10
    onTriggered: service.markSeen()
  }

  Timer {
    interval: 900
    running: true
    onTriggered: Qt.quit()
  }
}
