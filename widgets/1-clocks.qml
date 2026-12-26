import QtQuick
import Quickshell.Io
import qs.Commons

// What time it is elsewhere.
Item {
  id: root

  // ---- yours to change: a name and a time zone each, four in a row
  readonly property var places: [
    { city: "San Francisco", zone: "America/Los_Angeles" },
    { city: "New York", zone: "America/New_York" },
    { city: "Delhi", zone: "Asia/Kolkata" },
    { city: "Tokyo", zone: "Asia/Tokyo" }
  ]

  readonly property string title: center.translations.t("widget.clocks.title")
  readonly property string detail: Qt.formatDateTime(new Date(now), "HH:mm")

  function timeLabel(hours, minutes, dayOffset) {
    var time = Qt.formatTime(new Date(2000, 0, 1, hours, minutes), "HH:mm")
    if (dayOffset > 0) return center.translations.t("widget.clocks.tomorrow").arg(time)
    if (dayOffset < 0) return center.translations.t("widget.clocks.yesterday").arg(time)
    return time
  }

  implicitHeight: clocks.height

  property double now: Date.now()
  // Minutes ahead of UTC, for every place.
  property var offsets: []

  Timer {
    interval: 1000
    running: center.opened
    repeat: true
    triggeredOnStart: true
    onTriggered: root.now = Date.now()
  }

  // QML knows no time zones but your own, and `date` knows them all.
  Process {
    id: zones
    command: ["sh", "-c", "for zone; do TZ=\"$zone\" date +%z; done", "sh"]
      .concat(root.places.map(function(place) { return place.zone }))
    stdout: StdioCollector {
      onStreamFinished: root.offsets = text.trim().split("\n").map(function(line) {
        return (line.charAt(0) === "-" ? -1 : 1) * (Number(line.slice(1, 3)) * 60 + Number(line.slice(3, 5)))
      })
    }
  }
  Timer {
    interval: 900000
    running: center.opened
    repeat: true
    triggeredOnStart: true
    onTriggered: zones.running = true
  }

  Grid {
    id: clocks
    width: parent.width
    columns: 4
    rowSpacing: Style.space(14)

    Repeater {
      model: root.places

      Column {
        id: place
        required property var modelData
        required property int index

        readonly property bool known: root.offsets.length > index
        // Read with the UTC getters, this is the time over there.
        readonly property date there: new Date(root.now + (known ? root.offsets[index] : 0) * 60000)
        readonly property int hours: there.getUTCHours()
        readonly property int minutes: there.getUTCMinutes()
        readonly property bool night: hours < 7 || hours >= 19
        readonly property real ahead: ((known ? root.offsets[index] : 0) + new Date(root.now).getTimezoneOffset()) / 60
        readonly property int days: {
          var here = new Date(root.now)
          return Math.round((Date.UTC(there.getUTCFullYear(), there.getUTCMonth(), there.getUTCDate())
                           - Date.UTC(here.getFullYear(), here.getMonth(), here.getDate())) / 86400000)
        }

        width: clocks.width / clocks.columns
        spacing: Style.space(2)
        opacity: known ? 1 : 0

        Rectangle {
          id: face
          anchors.horizontalCenter: parent.horizontalCenter
          width: Math.min(Style.space(68), parent.width - Style.space(14))
          height: width
          radius: width / 2
          // White by day and black by night, whatever the theme.
          color: place.night ? "#1c1c1e" : "#fafafa"
          readonly property color ink: place.night ? "#f5f5f7" : "#1c1c1e"
          border.width: 1
          border.color: Qt.alpha(center.foreground, 0.15)

          Repeater {
            model: 12
            Item {
              required property int index
              anchors.fill: parent
              rotation: index * 30
              Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: face.width * 0.06
                width: Math.max(1, face.width * (parent.index % 3 === 0 ? 0.03 : 0.018))
                height: face.width * (parent.index % 3 === 0 ? 0.1 : 0.07)
                radius: width / 2
                color: face.ink
                opacity: parent.index % 3 === 0 ? 0.9 : 0.35
                antialiasing: true
              }
            }
          }

          component Hand: Item {
            property real length: 0.3
            property real thickness: 0.04
            property real tail: 0
            property color tint: face.ink
            anchors.fill: parent
            Rectangle {
              anchors.horizontalCenter: parent.horizontalCenter
              y: face.width * (0.5 - parent.length)
              width: face.width * parent.thickness
              height: face.width * (parent.length + parent.tail)
              radius: width / 2
              color: parent.tint
              antialiasing: true
            }
          }

          Hand { length: 0.25; thickness: 0.05; rotation: (place.hours % 12 + place.minutes / 60) * 30 }
          Hand { length: 0.37; thickness: 0.04; rotation: place.minutes * 6 + place.there.getUTCSeconds() / 10 }
          Hand { length: 0.4; tail: 0.08; thickness: 0.018; tint: "#ff9500"; rotation: place.there.getUTCSeconds() * 6 }
          Rectangle {
            anchors.centerIn: parent
            width: face.width * 0.08
            height: width
            radius: width / 2
            color: "#ff9500"
          }
        }

        Item { width: 1; height: Style.space(4) }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          elide: Text.ElideRight
          text: place.modelData.city
          font.family: center.textFamily
          font.pixelSize: Style.font.body
          color: center.foreground
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          text: root.timeLabel(place.hours, place.minutes, place.days)
          font.family: center.textFamily
          font.pixelSize: Style.font.caption
          color: center.foreground
          opacity: 0.6
        }

        Text {
          textFormat: Text.PlainText
          width: parent.width
          horizontalAlignment: Text.AlignHCenter
          text: (place.ahead >= 0 ? "+" : "−") + I18n.formatNumber(Math.abs(place.ahead)) + " h"
          font.family: center.textFamily
          font.pixelSize: Style.font.caption
          color: center.foreground
          opacity: 0.6
        }
      }
    }
  }
}
