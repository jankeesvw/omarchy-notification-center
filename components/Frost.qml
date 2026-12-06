import QtQuick
import Quickshell
import Quickshell.Wayland

// Blur behind the card, on a window the size of the card.
//
// In a file of its own, loaded only when it is wanted: a Quickshell from
// before BackgroundEffect fails to load this, and nothing else.
//
// KeyboardPanel is a full-screen overlay. Putting the blur region on that
// window makes Hyprland redraw the whole monitor on every update, and the
// slide moves the region the whole time the panel comes in. This window's
// box is the card, so that redraw stays on the card. It sits under the
// overlay: the card is see-through, and this is what shows through it.
PanelWindow {
  id: root

  required property var popup
  required property Item card

  screen: popup.screen
  color: "transparent"
  exclusionMode: ExclusionMode.Ignore
  exclusiveZone: 0
  focusable: false

  // Under the overlay. Same namespace as KeyboardPanel: Omarchy turns layer
  // animation off for that name. A name of our own would be eased for a third
  // of a second on every move, and the blur would trail the card.
  WlrLayershell.layer: WlrLayer.Top
  WlrLayershell.namespace: "omarchy-keyboard-panel"
  WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

  // Click-through. The overlay above owns the pointer.
  mask: Region {}

  readonly property int screenW: screen ? screen.width : 0
  readonly property int screenH: screen ? screen.height : 0
  readonly property int cardX: Math.round(card.x)
  readonly property int cardY: Math.round(card.y)
  readonly property int cardW: Math.max(1, Math.round(card.width))
  readonly property int cardH: Math.max(1, Math.round(card.height))

  // Off the right edge while the slide has not started, and again once it
  // has gone. Mapped only while some of the card is actually on screen.
  visible: card.opacity > 0 && cardX < screenW && cardX + cardW > 0 && cardY < screenH && cardY + cardH > 0

  // The card hangs past the right edge by its overhang. A negative right
  // margin is that same hang, so the rounded corners stay the card's and
  // not a rectangle clipped to the screen.
  anchors.top: true
  anchors.right: true
  margins.top: cardY
  margins.right: screenW - (cardX + cardW)
  implicitWidth: cardW
  implicitHeight: cardH

  BackgroundEffect.blurRegion: Region {
    item: root.contentItem
    radius: root.card.radius
  }
}
