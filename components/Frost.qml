import QtQuick
import Quickshell
import Quickshell.Wayland

// Asks the compositor to blur what is behind the panel's card. In a file of its
// own, loaded only when it is wanted: a Quickshell from before BackgroundEffect
// fails to load this, and nothing else.
Item {
  id: root

  required property var window
  required property Item card

  Region {
    id: behind
    item: root.card
    radius: root.card.radius
  }

  Binding {
    target: root.window.BackgroundEffect
    property: "blurRegion"
    value: behind
  }
}
