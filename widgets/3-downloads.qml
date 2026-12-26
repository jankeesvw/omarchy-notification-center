import QtQuick
import QtQuick.Effects
import QtCore
import Qt.labs.folderlistmodel
import Quickshell
import qs.Commons

// What came in last. Click a file to open it, or drag it to where it has to go.
Item {
  id: root

  // ---- yours to change
  readonly property int shown: 5
  readonly property url folder: StandardPaths.writableLocation(StandardPaths.DownloadLocation)

  readonly property string title: center.translations.t("widget.downloads.title")
  readonly property string detail: center.translations.t("widget.downloads.open")
  readonly property var dateLocale: Qt.locale(I18n.formatLocale)
  function titleClicked() { open(local(folder)) }

  implicitHeight: newest.length > 0 ? list.height : empty.implicitHeight

  property double now: Date.now()
  Timer {
    interval: 30000
    running: center.opened
    repeat: true
    triggeredOnStart: true
    onTriggered: root.now = Date.now()
  }

  function local(url) {
    return decodeURIComponent(String(url).replace(/^file:\/\//, ""))
  }

  function open(path) {
    if (path.charAt(0) !== "/") return
    Quickshell.execDetached(["xdg-open", path])
    center.close()
  }

  function size(bytes) {
    var units = ["B", "kB", "MB", "GB", "TB"]
    var step = 0
    while (bytes >= 1000 && step < units.length - 1) {
      bytes /= 1000
      step++
    }
    return I18n.formatNumber(bytes, step > 1 && bytes < 100 ? 1 : 0) + " " + units[step]
  }

  function age(date) {
    var minutes = Math.floor((now - date.getTime()) / 60000)
    if (minutes < 1) return center.translations.t("row.now")
    if (minutes < 60) return center.translations.tn("row.minutesAgo", minutes).arg(I18n.formatNumber(minutes))
    if (minutes < 60 * 24) {
      var hours = Math.floor(minutes / 60)
      return center.translations.tn("widget.downloads.hoursAgo", hours).arg(I18n.formatNumber(hours))
    }
    return date.toLocaleDateString(root.dateLocale, center.translations.t("widget.downloads.dateFormat"))
  }

  // What kind of file it is, as a colour; the letters on it say the rest.
  function tint(name, isDir) {
    if (isDir) return "#5b9bd5"
    if (/\.(pdf)$/i.test(name)) return "#e5484d"
    if (/\.(zip|gz|xz|zst|tar|tgz|7z|rar|iso|deb|rpm)$/i.test(name)) return "#b08c5a"
    if (/\.(mp4|mkv|mov|webm|avi)$/i.test(name)) return "#8e5bd0"
    if (/\.(mp3|flac|wav|ogg|m4a)$/i.test(name)) return "#d6569b"
    if (/\.(xlsx?|ods|csv)$/i.test(name)) return "#30a46c"
    if (/\.(docx?|odt|rtf|txt|md)$/i.test(name)) return "#3e7bd6"
    if (/\.(pptx?|odp)$/i.test(name)) return "#e2762b"
    return "#7d8590"
  }

  function letters(name, isDir) {
    var ending = /\.([a-z0-9]{1,4})$/i.exec(name)
    return isDir ? center.translations.t("widget.downloads.folderBadge")
      : ending ? ending[1].toUpperCase() : center.translations.t("widget.downloads.fileBadge")
  }

  // The first few only: a download folder can hold thousands.
  property var newest: []

  function collect() {
    var next = []
    for (var i = 0; i < files.count && next.length < shown; i++) {
      var name = String(files.get(i, "fileName"))
      if (/\.(crdownload|part|partial)$/i.test(name)) continue
      next.push({
        name: name,
        path: String(files.get(i, "filePath")),
        url: String(files.get(i, "fileUrl")),
        isDir: files.get(i, "fileIsDir"),
        bytes: files.get(i, "fileSize"),
        modified: files.get(i, "fileModified")
      })
    }
    newest = next
  }

  FolderListModel {
    id: files
    folder: root.folder
    showDirsFirst: false
    sortField: FolderListModel.Time
    onStatusChanged: if (status === FolderListModel.Ready) root.collect()
    onModelReset: root.collect()
    onDataChanged: root.collect()
    onRowsInserted: root.collect()
    onRowsRemoved: root.collect()
  }

  Text {
    id: empty
    textFormat: Text.PlainText
    visible: root.newest.length === 0
    text: center.translations.t("widget.downloads.empty")
    font.family: center.textFamily
    font.pixelSize: Style.font.body
    color: center.foreground
    opacity: 0.5
  }

  Column {
    id: list
    // Into the card's padding, so the names line up with the title.
    x: -Style.space(8)
    width: parent.width - x * 2

    Repeater {
      model: root.newest

      Rectangle {
        id: row
        required property var modelData
        readonly property bool picture: /\.(png|jpe?g|gif|webp|svg|avif)$/i.test(modelData.name)

        width: list.width
        height: Style.space(48)
        radius: Style.cornerRadius
        color: Qt.alpha(center.foreground, mouse.containsMouse ? 0.08 : 0)

        Drag.active: carry.active
        Drag.dragType: Drag.Automatic
        Drag.supportedActions: Qt.CopyAction
        Drag.mimeData: ({ "text/uri-list": row.modelData.url + "\r\n", "text/plain": row.modelData.path })
        Drag.onDragStarted: center.carrying = true
        Drag.onDragFinished: {
          center.carrying = false
          center.close()
        }
        DragHandler { id: carry; target: null; dragThreshold: Style.space(6) }

        MouseArea {
          id: mouse
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onPressed: thumb.grabToImage(function(result) { if (result) row.Drag.imageSource = result.url })
          onClicked: root.open(row.modelData.path)
        }

        Item {
          id: thumb
          anchors.left: parent.left
          anchors.leftMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          width: Style.space(36)
          height: width

          Rectangle {
            anchors.fill: parent
            visible: preview.status !== Image.Ready
            radius: shape.radius
            color: root.tint(row.modelData.name, row.modelData.isDir)

            Text {
              textFormat: Text.PlainText
              anchors.centerIn: parent
              text: root.letters(row.modelData.name, row.modelData.isDir)
              font.family: center.textFamily
              font.pixelSize: Math.round(parent.width * (text.length > 3 ? 0.27 : 0.32))
              font.bold: true
              color: "white"
            }
          }

          Image {
            id: preview
            anchors.fill: parent
            visible: status === Image.Ready
            source: row.picture ? row.modelData.url : ""
            sourceSize.height: height * 2
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
            layer.enabled: visible
            layer.effect: MultiEffect {
              maskEnabled: true
              maskSource: shape
              maskThresholdMin: 0.5
              maskSpreadAtMin: 1.0
            }
          }
          Rectangle {
            id: shape
            anchors.fill: parent
            radius: Math.min(Style.cornerRadius, Style.space(6))
            visible: false
            layer.enabled: true
          }
        }

        Column {
          anchors.left: thumb.right
          anchors.leftMargin: Style.space(10)
          anchors.right: parent.right
          anchors.rightMargin: Style.space(8)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(1)

          Text {
            textFormat: Text.PlainText
            width: parent.width
            elide: Text.ElideMiddle
            text: row.modelData.name
            font.family: center.textFamily
            font.pixelSize: Style.font.title
            color: center.foreground
          }
          Text {
            textFormat: Text.PlainText
            text: (row.modelData.isDir ? center.translations.t("widget.downloads.folder") : root.size(row.modelData.bytes))
              + "  ·  " + root.age(row.modelData.modified)
            font.family: center.textFamily
            font.pixelSize: Style.font.bodySmall
            color: center.foreground
            opacity: 0.6
          }
        }
      }
    }
  }
}
