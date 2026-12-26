import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons

// Share prices, with the day so far as a line. From Yahoo Finance, which asks
// for no key; it knows a share by the symbol in its address there.
Item {
  id: root

  // ---- yours to change
  readonly property var symbols: ["AAPL", "NVDA", "ASML.AS", "^GSPC", "BTC-USD"]

  readonly property string title: center.translations.t("widget.stocks.title")
  readonly property string detail: failed ? center.translations.t("widget.stocks.offline")
    : updated > 0 ? Qt.formatDateTime(new Date(updated), "HH:mm") : ""

  implicitHeight: list.height - Style.space(6)

  property var quotes: ({})
  property double updated: 0
  property bool failed: false

  readonly property bool dark: Commons.Color.popups.background.hslLightness < 0.5
  readonly property color up: dark ? "#4cc38a" : "#18794e"
  readonly property color down: dark ? "#f2686b" : "#c62a2f"

  function money(value) {
    var digits = value >= 10000 ? 0 : 2
    return Number(value).toLocaleString(Qt.locale(Commons.I18n.formatLocale), "f", digits)
  }

  function refresh() {
    var request = new XMLHttpRequest()
    request.onreadystatechange = function() {
      if (request.readyState !== XMLHttpRequest.DONE) return
      try {
        var next = ({})
        JSON.parse(request.responseText).spark.result.forEach(function(result) {
          var day = result.response[0]
          next[result.symbol] = {
            name: day.meta.shortName || result.symbol,
            price: day.meta.regularMarketPrice,
            before: day.meta.previousClose || day.meta.chartPreviousClose,
            line: day.indicators.quote[0].close.filter(function(price) { return price !== null })
          }
        })
        root.quotes = next
        root.updated = Date.now()
        root.failed = false
      } catch (error) {
        root.failed = true
      }
    }
    request.open("GET", "https://query1.finance.yahoo.com/v7/finance/spark?range=1d&interval=5m&symbols="
      + root.symbols.map(encodeURIComponent).join(","))
    request.send()
  }

  // Once a minute, and only while somebody is looking.
  Timer {
    interval: 60000
    running: center.opened
    repeat: true
    triggeredOnStart: true
    onTriggered: if (Date.now() - root.updated > 30000) root.refresh()
  }

  Column {
    id: list
    width: parent.width

    Repeater {
      model: root.symbols

      Item {
        id: row
        required property string modelData
        required property int index
        readonly property var quote: root.quotes[modelData] || null
        readonly property real change: quote ? (quote.price / quote.before - 1) * 100 : 0
        readonly property color tint: change >= 0 ? root.up : root.down

        width: list.width
        height: Style.space(46)

        Rectangle {
          visible: row.index > 0
          width: parent.width
          height: 1
          color: center.foreground
          opacity: 0.08
        }

        MouseArea {
          anchors.fill: parent
          cursorShape: Qt.PointingHandCursor
          onClicked: center.openUrl("https://finance.yahoo.com/quote/" + encodeURIComponent(row.modelData))
        }

        Column {
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          width: parent.width * 0.4
          spacing: Style.space(1)

          Text {
            textFormat: Text.PlainText
            text: row.modelData.replace(/^\^/, "")
            font.family: center.textFamily
            font.pixelSize: Style.font.title
            font.bold: true
            color: center.foreground
          }
          Text {
            textFormat: Text.PlainText
            width: parent.width
            elide: Text.ElideRight
            text: row.quote ? row.quote.name : "…"
            font.family: center.textFamily
            font.pixelSize: Style.font.bodySmall
            color: center.foreground
            opacity: 0.6
          }
        }

        // The day so far, around what it stood at when the day began.
        Item {
          id: graph
          x: parent.width * 0.43
          width: parent.width * 0.29
          height: Style.space(26)
          anchors.verticalCenter: parent.verticalCenter

          readonly property var line: row.quote ? row.quote.line : []
          readonly property real before: row.quote ? row.quote.before : 0
          readonly property real low: Math.min.apply(null, line.concat([before]))
          readonly property real high: Math.max.apply(null, line.concat([before]))
          function level(price) { return high > low ? height * (high - price) / (high - low) : height / 2 }
          readonly property var points: line.map(function(price, at) {
            return Qt.point(line.length > 1 ? width * at / (line.length - 1) : 0, level(price))
          })

          Shape {
            anchors.fill: parent
            visible: graph.points.length > 1
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
              strokeWidth: -1
              fillGradient: LinearGradient {
                x1: 0; x2: 0; y1: 0; y2: graph.height
                GradientStop { position: 0; color: Qt.alpha(row.tint, 0.28) }
                GradientStop { position: 1; color: Qt.alpha(row.tint, 0) }
              }
              PathPolyline {
                path: graph.points.length > 1
                  ? [Qt.point(0, graph.height)].concat(graph.points, [Qt.point(graph.width, graph.height)]) : []
              }
            }
            ShapePath {
              strokeColor: Qt.alpha(center.foreground, 0.3)
              strokeWidth: 1
              strokeStyle: ShapePath.DashLine
              dashPattern: [2, 3]
              fillColor: "transparent"
              startX: 0
              startY: graph.level(graph.before)
              PathLine { x: graph.width; y: graph.level(graph.before) }
            }
            ShapePath {
              strokeColor: row.tint
              strokeWidth: Math.max(1.2, Style.space(1.5))
              fillColor: "transparent"
              joinStyle: ShapePath.RoundJoin
              capStyle: ShapePath.RoundCap
              PathPolyline { path: graph.points }
            }
          }
        }

        Column {
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          visible: row.quote !== null
          spacing: Style.space(2)

          Text {
            textFormat: Text.PlainText
            anchors.right: parent.right
            text: row.quote ? root.money(row.quote.price) : ""
            font.family: center.textFamily
            font.pixelSize: Style.font.title
            color: center.foreground
          }
          Text {
            textFormat: Text.PlainText
            anchors.right: parent.right
            text: (row.change >= 0 ? "+" : "−") + root.money(Math.abs(row.change)) + "%"
            font.family: center.textFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: true
            color: row.tint
          }
        }
      }
    }
  }
}
