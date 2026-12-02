import QtQuick
import Quickshell
import Quickshell.Wayland

// The right edge of the screen, one pixel of it, which says when a pointer has
// been pushed against it. Beside the bar rather than under it, below whatever
// is fullscreen, and never with the keyboard.
PanelWindow {
  id: edge

  signal reached()

  readonly property bool hovered: area.containsMouse

  color: "transparent"
  implicitWidth: 1
  anchors {
    top: true
    bottom: true
    right: true
  }
  exclusiveZone: 0
  WlrLayershell.namespace: "omarchy-notification-center-edge"
  WlrLayershell.layer: WlrLayer.Top
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

  MouseArea {
    id: area
    anchors.fill: parent
    hoverEnabled: true
    acceptedButtons: Qt.NoButton
  }

  // A second against the edge, so a pointer that ends up there on its way to
  // something else, a scrollbar or the next screen or a corner, does not bring
  // the panel out. Only one that is kept there on purpose does.
  Timer {
    interval: 1000
    running: area.containsMouse
    onTriggered: edge.reached()
  }
}
