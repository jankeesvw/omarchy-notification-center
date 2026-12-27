import QtQuick
import Quickshell
import Quickshell.Wayland

// Asks the compositor to blur what is behind the panel's card. In a file of its
// own, loaded only when it is wanted: a Quickshell from before BackgroundEffect
// fails to load this, and nothing else.
//
// Intersected with the window bounds and gated on card visibility so an
// off-screen card at slide = 0 never sends a non-empty blur region outside the
// surface (Hyprland clips that to empty and falls back to blurring the whole
// layer surface for a frame).
Item {
  id: root

  required property var window
  required property Item card

  readonly property bool active: root.card.opacity > 0
    && root.window.width > 0 && root.window.height > 0

  Region {
    id: behind
    intersection: Intersection.Intersect
    item: root.card
    radius: root.card.radius
  }

  Binding {
    target: root.window.BackgroundEffect
    property: "blurRegion"
    value: root.active ? behind : null
  }
}
