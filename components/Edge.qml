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

  // Long enough that a pointer thrown at a corner, or on its way to the next
  // screen, does not bring the panel out.
  Timer {
    interval: 140
    running: area.containsMouse
    onTriggered: edge.reached()
  }
}
