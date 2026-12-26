import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons

// One widget, on the same card a notification is on. The file is somebody's
// own, so it can be broken, and then the card says where; and it is read again
// when it is saved, so writing one is saving it and looking.
Rectangle {
  id: root

  required property string path
  required property QtObject center
  property bool frosted: false

  property Item widget: null
  property string error: ""

  readonly property string name: path.split("/").pop()
  readonly property string title: error !== "" ? name : widget && widget.title !== undefined ? String(widget.title) : ""
  readonly property string detail: error !== "" ? center.translations.t("widget.loadError") : widget && widget.detail !== undefined ? String(widget.detail) : ""
  readonly property bool opens: widget !== null && error === "" && typeof widget.titleClicked === "function"

  readonly property color base: Commons.Color.popups.background
  readonly property real lift: 0.085
  color: Qt.rgba(base.r + (center.foreground.r - base.r) * lift,
                 base.g + (center.foreground.g - base.g) * lift,
                 base.b + (center.foreground.b - base.b) * lift, frosted ? 0.86 : 1)
  radius: Style.cornerRadius
  implicitHeight: inside.height + Style.space(22)
  clip: true

  // From the text rather than by name: the engine remembers what it has read and
  // what was in the folder, so it would miss an edit, and a new file altogether.
  // A widget made here can say `center` without declaring it.
  function load() {
    var old = widget
    widget = null
    error = ""
    if (old) old.destroy()
    if (file.text() === "") return
    try {
      var made = Qt.createQmlObject(file.text(), slot, Util.fileUrl(path))
      if (made instanceof Item) widget = made
      else error = "a widget has to be an Item"
    } catch (failure) {
      var all = failure.qmlErrors || []
      error = all.length === 0 ? String(failure) : all.map(function(one) {
        return "line " + one.lineNumber + ": " + one.message
      }).join("\n")
    }
    if (error !== "") console.warn("notification-center widget", path, error)
  }

  Component.onCompleted: load()

  Binding { target: root.widget; property: "width"; value: slot.width; when: root.widget !== null }

  FileView {
    id: file
    path: root.path
    watchChanges: true
    blockAllReads: true
    printErrors: false
    onFileChanged: settle.restart()
  }
  // An editor writes a file in more than one go.
  Timer {
    id: settle
    interval: 150
    onTriggered: {
      file.reload()
      root.load()
    }
  }

  Column {
    id: inside
    x: Style.space(14)
    y: Style.space(11)
    width: parent.width - x * 2
    spacing: Style.space(8)

    Item {
      width: parent.width
      height: label.implicitHeight
      visible: root.title !== ""

      Text {
        id: label
        textFormat: Text.PlainText
        text: root.title
        width: parent.width - more.implicitWidth - Style.space(10)
        elide: Text.ElideRight
        font.family: root.center.textFamily
        font.pixelSize: Style.font.body
        font.bold: true
        font.underline: root.opens && titleMouse.containsMouse
        color: root.center.foreground
      }

      Text {
        id: more
        textFormat: Text.PlainText
        anchors.right: parent.right
        anchors.baseline: label.baseline
        text: root.detail
        font.family: root.center.textFamily
        font.pixelSize: Style.font.caption
        color: root.center.foreground
        opacity: 0.5
      }

      MouseArea {
        id: titleMouse
        anchors.fill: parent
        enabled: root.opens
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.widget.titleClicked()
      }
    }

    Item {
      id: slot
      width: parent.width
      height: root.widget ? root.widget.implicitHeight : 0
      visible: root.error === ""
    }

    Text {
      textFormat: Text.PlainText
      width: parent.width
      visible: root.error !== ""
      text: root.error
      wrapMode: Text.WrapAtWordBoundaryOrAnywhere
      font.family: root.center.fontFamily
      font.pixelSize: Style.font.caption
      color: Commons.Color.urgent
    }
  }
}
