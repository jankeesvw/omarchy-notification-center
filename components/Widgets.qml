import QtQuick
import QtQuick.Controls
import Qt.labs.folderlistmodel
import Quickshell
import qs.Commons

// The column of widgets beside the notifications. Every QML file in the folder
// is one, in the order of their names. A file that starts with a capital is a
// part the others can use, the way QML has it, and not a widget itself.
Item {
  id: root

  // Handed to every widget: the colours, whether the panel is out, and what a
  // widget can ask of the panel.
  required property QtObject center
  property bool frosted: false
  // Nothing in a widget runs until the panel has been opened once.
  property bool active: false
  property real lane: 0
  property real bottomPadding: 0

  readonly property string folder: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config")
    + "/omarchy/notification-center/widgets"
  readonly property int count: files.count

  ListModel { id: files }

  // A folder that is not there yet is not watched, so look again.
  function look() {
    if (files.count > 0) return
    found.folder = ""
    found.folder = Util.fileUrl(root.folder)
  }

  FolderListModel {
    id: found
    folder: Util.fileUrl(root.folder)
    nameFilters: ["*.qml"]
    showDirs: false
    sortField: FolderListModel.Name
    caseSensitive: false
    onStatusChanged: if (status === FolderListModel.Ready) root.sync()
    onModelReset: root.sync()
    onRowsInserted: root.sync()
    onRowsRemoved: root.sync()
  }

  // Row by row, so a file that comes or goes leaves the other widgets running.
  function sync() {
    var wanted = []
    // Without its folder the model reads the directory the shell runs in.
    if (String(found.folder) === String(Util.fileUrl(root.folder)))
      for (var i = 0; i < found.count; i++) {
        var name = String(found.get(i, "fileName"))
        if (!/^[A-Z.]/.test(name)) wanted.push(name)
      }
    for (var j = files.count - 1; j >= 0; j--)
      if (wanted.indexOf(files.get(j).name) < 0) files.remove(j)
    for (var k = 0; k < wanted.length; k++)
      if (k >= files.count || files.get(k).name !== wanted[k]) files.insert(k, { name: wanted[k] })
  }

  Flickable {
    id: scroll
    anchors.fill: parent
    anchors.rightMargin: -root.lane
    contentHeight: cards.height + root.bottomPadding
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    flickableDirection: Flickable.VerticalFlick
    interactive: contentHeight > height
    ScrollBar.vertical: ScrollBar { policy: ScrollBar.AsNeeded }

    Column {
      id: cards
      width: scroll.width - root.lane
      spacing: Style.space(8)

      Repeater {
        model: root.active ? files : null
        delegate: WidgetCard {
          required property string name
          width: cards.width
          path: root.folder + "/" + name
          center: root.center
          frosted: root.frosted
        }
      }
    }
  }
}
