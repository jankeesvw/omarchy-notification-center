import QtQuick
import QtQuick.Effects
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "WebApps.js" as WebApps

// One notification, as it reads after the fact.
//
// Drawn as a card rather than a line in a list, which is the shape macOS
// settled on and the right one for a reason: a notification is a thing that
// arrived, with edges, and a run of them stacked down a panel reads as a pile
// of arrivals. The same content as a row in a table reads as a spreadsheet of
// them.
//
// It is deliberately drawn as the toast this notification was: the theme's
// corner, the same icon, the same type in the same sizes. Coming here should
// feel like finding the toast you missed, still sitting where it landed. The
// time is the one thing a toast has no need of and this does.
Item {
  id: root

  property string app: ""
  property string appIcon: ""
  property string summary: ""
  property string body: ""
  property string image: ""
  // The picture the notification is about, as opposed to the icon of whatever
  // sent it: the frame a camera caught, the screenshot that was just taken.
  property string preview: ""
  property string glyph: ""
  property double timestamp: 0
  // Ticked by the panel so "3m" ages on screen instead of freezing at whatever
  // it said when the panel opened.
  property double now: 0
  property int urgency: 1
  property bool showBody: true
  property bool showPreview: true
  // On frosted glass, where the panel's own colour is see-through.
  property bool frosted: false
  property bool unread: false
  // The panel's Commons.Translations, handed down rather than built per row.
  property var strings: null

  property color foreground: Commons.Color.foreground
  property string fontFamily: Style.font.family
  // What the toast sets its words in, whatever the bar's font is.
  readonly property string textFamily: "Liberation Sans"

  // Where it lies in a stack: how many are on top of it, and how far it has come
  // out from under them, from 0 to 1. Out all the way it is a strip: its title
  // and a line of its message. A stack never comes apart further than that, so
  // reading one does not push everything else off the panel.
  property int depth: 0
  property real reveal: 1
  // How much of it shows below the one on top of it.
  property real edge: 0
  property bool stacked: false
  property bool selected: false
  // An icon and its padding, which no card is shorter than.
  readonly property real minimumHeight: Style.space(60)
  readonly property real stripHeight: Math.min(minimumHeight,
    title.implicitHeight + (hasMessage ? texts.spacing + message.implicitHeight : 0) + Style.space(13))
  readonly property bool covered: depth > 0
  readonly property bool hasMessage: showBody && cleanBody !== ""

  signal clicked()
  signal removeRequested()

  // Set for a second after the copy button is pressed, so the icon can show a
  // tick and you know the click landed.
  property bool copied: false

  // Plain text only: the same tag-stripped strings the card shows, never the
  // raw markup the sender supplied.
  function copyText() {
    var text = cleanSummary
    if (cleanBody !== "") text = text === "" ? cleanBody : text + "\n" + cleanBody
    if (text === "") return
    Quickshell.execDetached(["wl-copy", "--", text])
    copied = true
    copiedTimer.restart()
  }

  Timer {
    id: copiedTimer
    interval: 1000
    onTriggered: root.copied = false
  }

  // A covered card reaches up behind the one on top of it, and the pointer up
  // there is on that one.
  readonly property bool hovered: hover.hovered && (!covered || hover.point.position.y >= height - edge)
  // Two pictures, and which is which matters in a stack. The large one is whose
  // notification it is, the same on every card from that app: the web app it
  // came from, the app's icon, or the icon of the app by that name. The web app
  // goes ahead of app_icon because a browser fills that in with its own logo
  // for every site. The small one is what this notification brought along, an
  // avatar or album art, beside it. A sender with no icon of its own has only
  // that to be recognised by, so there it is the large one.
  readonly property string ownIcon: {
    var applications = DesktopEntries.applications ? DesktopEntries.applications.values : []
    var webApp = resolve(WebApps.lookup(body, applications))
    if (webApp !== "") return webApp
    var sent = resolve(appIcon)
    if (sent !== "") return sent
    if (app === "" || app === "notify-send" || app === "omarchy-action") return ""
    var names = [app, app.toLowerCase().replace(/[^a-z0-9._-]+/g, "-")]
    for (var i = 0; i < names.length; i++) {
      if (!/^[A-Za-z0-9_][A-Za-z0-9_.-]{0,127}$/.test(names[i])) continue
      var themed = Quickshell.iconPath(names[i], true)
      if (themed !== "") return themed
    }
    var entry = applications.length > 0 ? DesktopEntries.heuristicLookup(app) : null
    return entry ? resolve(entry.icon) : ""
  }
  readonly property string picture: resolve(image)
  readonly property string iconSource: ownIcon !== "" ? ownIcon : picture
  readonly property string badgeSource: ownIcon !== "" && picture !== "" && picture !== ownIcon ? picture : ""
  readonly property bool hasIcon: iconSource !== "" && icon.status !== Image.Error
  readonly property string initial: app === "" ? "?" : app.charAt(0).toUpperCase()
  readonly property bool hasPreview: showPreview && preview !== "" && previewImage.status !== Image.Error

  // The body arrives as notification markup: a subset of HTML, plus whatever
  // the sender felt like putting in. Images are stripped rather than rendered,
  // because one <img> would set the height of the card to the height of the
  // image.
  // Line breaks survive, as they do in the toast; blank lines do not.
  readonly property string cleanBody: String(body || "")
    .replace(/<img[^>]*>/gi, "")
    .replace(/<br\s*\/?>/gi, "\n")
    .replace(/<[^>]+>/g, " ")
    .replace(/[^\S\n]+/g, " ")
    .replace(/ ?\n\s*/g, "\n")
    .trim()

  // The summary gets the same treatment as the body, and for a sharper reason:
  // a notification's text is chosen by whoever sent it, and anything on this
  // machine can send one. Qt reads a string that looks like markup as rich
  // text unless told otherwise, and rich text fetches `<img src="http://...">`
  // for real — a request out of the shell process, to a host of the sender's
  // choosing, the moment the row is drawn. Every Text below is pinned to
  // PlainText; stripping the tags as well is what keeps `<b>` from showing up
  // as four visible characters.
  readonly property string cleanSummary: String(summary || "")
    .replace(/<img[^>]*>/gi, "")
    .replace(/<[^>]+>/g, " ")
    .replace(/\s+/g, " ")
    .trim()

  // Recent things get a duration, older things get a clock. "4m ago" is how
  // you think about something that just happened; "16:04" is how you think
  // about something from this morning, and the day it happened on is already
  // written above the card.
  readonly property string when: {
    var age = Math.max(0, now - timestamp)
    if (age < 60000) return strings ? strings.t("row.now") : "now"
    var minutes = Math.round(age / 60000)
    if (age < 3600000) return strings
      ? strings.tn("row.minutesAgo", minutes).arg(Commons.I18n.formatNumber(minutes))
      : minutes + "m ago"
    return Qt.formatDateTime(new Date(timestamp), "HH:mm")
  }

  function resolve(icon) {
    var value = String(icon || "")
    if (value === "") return ""
    if (value.indexOf("file://") === 0 || value.indexOf("image://") === 0) return value
    if (value.charAt(0) === "/") return Util.fileUrl(value)
    // check=true, so an icon name the theme doesn't have comes back empty
    // instead of as Qt's broken-image placeholder.
    return Quickshell.iconPath(value, true)
  }

  implicitHeight: card.implicitHeight
  clip: covered
  // Each one further back is a little narrower. Scaled rather than resized,
  // which would wrap its text anew on every frame.
  transform: Scale {
    origin.x: root.width / 2
    xScale: root.width > 0
      ? 1 - Math.min(root.depth, 3) * Style.space(20) * (1 - root.reveal) / root.width : 1
  }

  HoverHandler { id: hover }

  // Everything the toast has but its border. The panel around these is already
  // drawn with one, and a border inside a border reads as a form rather than as
  // a pile of arrivals.
  Rectangle {
    id: card
    anchors.left: parent.left
    anchors.right: parent.right
    implicitHeight: head.height + previewSlot.height + Style.space(20)

    height: root.height

    // The theme has no colour for "slightly raised", so the card is the panel
    // with a little of the foreground mixed in. That works in a light theme as
    // well as a dark one. Mixed rather than laid over at low opacity, because
    // a card in a stack has others behind it that must not show through; the
    // ones behind get less of it, so they recede.
    readonly property real lift: root.selected ? 0.16
      : 0.085 - Math.min(root.depth, 2) * 0.012 * (1 - root.reveal)
    readonly property color base: Commons.Color.popups.background
    readonly property color tint: root.selected ? Commons.Color.accent : root.foreground
    // On frosted glass a breath of it comes through, and no more than that: what
    // is behind the panel is for around the words, not for under them.
    color: Qt.rgba(base.r + (tint.r - base.r) * lift,
                   base.g + (tint.g - base.g) * lift,
                   base.b + (tint.b - base.b) * lift, root.frosted ? 0.86 : 1)
    // The panel's own colour, which is what separates a card from the one
    // behind it without drawing a line.
    border.color: Qt.rgba(base.r, base.g, base.b, root.frosted ? 0.35 : 1)
    border.width: root.stacked ? Math.max(1, Math.round(Style.space(1.5))) : 0
    radius: Style.cornerRadius

    Behavior on color { ColorAnimation { duration: 90 } }

    // Critical notifications keep the one piece of colour on the card: a bar
    // down the leading edge. Everything else on it is grey, so this reads from
    // across the room, which is the entire point of an urgent notification
    // still being urgent an hour later.
    Rectangle {
      visible: root.urgency === 2
      anchors.left: parent.left
      anchors.top: parent.top
      anchors.bottom: parent.bottom
      anchors.margins: Style.space(6)
      anchors.leftMargin: Style.space(4)
      width: Style.space(3)
      radius: width / 2
      color: Commons.Color.urgent
    }

    MouseArea {
      anchors.fill: parent
      cursorShape: Qt.PointingHandCursor
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: function(mouse) {
        if (mouse.button === Qt.RightButton) root.removeRequested()
        else root.clicked()
      }
    }

    Item {
      id: head
      anchors.left: parent.left
      anchors.right: parent.right
      anchors.top: parent.top
      anchors.leftMargin: Style.space(12)
      anchors.rightMargin: Style.space(12)
      anchors.topMargin: Style.space(10)
      height: Math.max(avatar.height, texts.implicitHeight)
      opacity: root.covered ? root.reveal : 1
      // Brings the words down into the part that shows.
      transform: Translate {
        y: root.covered ? root.height - root.edge + Style.space(6) - Style.space(10) - texts.y : 0
      }

      // The icon slot is always the same size, filled or not. A list whose
      // left edge moves depending on whether an app shipped an icon is a list
      // you cannot scan down.
      Item {
        id: avatar
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        width: Style.space(40)
        height: Style.space(40)
        visible: !root.covered

        Rectangle {
          anchors.fill: parent
          radius: Style.cornerRadius
          visible: !root.hasIcon && root.glyph === ""
          color: Style.normalFillFor(root.foreground, Commons.Color.accent, Commons.Color.urgent)
        }

        // The sender's initial, for the apps that send notifications without
        // ever saying what they are. Still tells two senders apart at a
        // glance, which is all the icon was doing.
        Text {
          textFormat: Text.PlainText
          anchors.centerIn: parent
          visible: !root.hasIcon && root.glyph === ""
          text: root.initial
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          font.weight: Font.DemiBold
          color: root.foreground
          opacity: 0.7
        }

        Text {
          textFormat: Text.PlainText
          anchors.centerIn: parent
          visible: !root.hasIcon && root.glyph !== ""
          text: root.glyph
          // Omarchy's own marks sit where the Nerd Font has devicons, so they
          // are drawn in the icon font by name, as the toast does.
          font.family: {
            var code = root.glyph.charCodeAt(0)
            return code >= 0xe900 && code <= 0xe9ff ? "omarchy" : root.fontFamily
          }
          font.pixelSize: Style.font.displayLarge
          color: root.foreground
        }

        Image {
          id: icon
          anchors.fill: parent
          visible: root.hasIcon
          source: root.iconSource
          sourceSize.width: width * 2
          sourceSize.height: height * 2
          fillMode: Image.PreserveAspectFit
          // A file is read on the loader thread, a theme icon on this one.
          // Quickshell draws image://icon/ through QIcon, and QIcon's icon
          // cache is not safe to use from two threads at once. The GUI thread
          // is in it all the time: every iconPath() above looks a name up
          // there, and so does the rest of the shell. An icon loading on the
          // loader thread at the same moment can crash the whole shell, bar
          // and all (omacom/omarchy#16176). Tied to the source itself rather
          // than to what it is worked out from, so it has already changed by
          // the time the new picture starts to load.
          asynchronous: !String(source).startsWith("image://")
          smooth: true
        }

        // Out over the corner, so the words keep their left edge whether there
        // is one or not. The ring is the card's own colour, which cuts it out
        // of the icon behind it.
        Rectangle {
          visible: root.badgeSource !== "" && badge.status !== Image.Error
          anchors.right: parent.right
          anchors.bottom: parent.bottom
          anchors.rightMargin: -Style.space(6)
          anchors.bottomMargin: -Style.space(4)
          width: Style.space(24)
          height: width
          radius: Math.min(Style.space(7), Math.max(Style.space(3), Style.cornerRadius))
          color: card.color

          Image {
            id: badge
            anchors.fill: parent
            anchors.margins: Style.space(2)
            source: root.badgeSource
            sourceSize.width: width * 2
            sourceSize.height: height * 2
            fillMode: Image.PreserveAspectFit
            // A theme icon on this thread, as for the icon above.
            asynchronous: !String(source).startsWith("image://")
            smooth: true
          }
        }
      }

      // A strip has no room for whose it is, and needs none: the card on top
      // says so. What it brought along is what sets it apart from the others.
      Image {
        visible: root.covered && root.picture !== "" && status !== Image.Error
        anchors.horizontalCenter: avatar.horizontalCenter
        anchors.verticalCenter: texts.verticalCenter
        width: Style.space(28)
        height: width
        source: root.covered ? root.picture : ""
        sourceSize.width: width * 2
        sourceSize.height: height * 2
        fillMode: Image.PreserveAspectFit
        // A theme icon on this thread, as for the icon above.
        asynchronous: !String(source).startsWith("image://")
        smooth: true
      }

      Column {
        id: texts
        anchors.left: avatar.right
        anchors.leftMargin: Style.space(12)
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: Style.space(3)

        Item {
          width: parent.width
          height: Math.max(title.implicitHeight, whenLabel.implicitHeight)

          Text {
            textFormat: Text.PlainText
            id: title
            anchors.left: parent.left
            // Leaves room for whichever is wider, the time or the two buttons
            // that replace it, so the title never rewraps under the pointer.
            width: parent.width - Math.max(whenLabel.implicitWidth,
              copyButton.implicitWidth + copyButton.anchors.rightMargin + dismiss.implicitWidth) - Style.space(10)
            // A toast with no summary still has a first line here, because the
            // time needs something to sit beside.
            text: root.cleanSummary !== "" ? root.cleanSummary : root.app
            wrapMode: Text.WrapAtWordBoundaryOrAnywhere
            elide: Text.ElideRight
            maximumLineCount: root.covered ? 1 : 2
            font.family: root.textFamily
            font.pixelSize: Style.font.title
            font.bold: true
            font.underline: root.covered && root.hovered
            color: root.foreground
          }

          // Swapped for the copy and dismiss buttons while the pointer is over
          // the card. They never coexist, and the corner stays quiet until you
          // reach for it.
          Text {
            textFormat: Text.PlainText
            id: whenLabel
            anchors.right: parent.right
            anchors.baseline: title.baseline
            visible: !root.hovered
            text: root.when
            font.family: root.textFamily
            font.pixelSize: Style.font.caption
            color: root.foreground
            opacity: 0.5
          }

          // Copy sits just left of dismiss and is drawn the same way, so the
          // corner still reads as one quiet pair of controls.
          Text {
            id: copyButton
            textFormat: Text.PlainText
            anchors.right: dismiss.left
            // Wider than the two click areas reach past their glyphs (5 + 5),
            // so a click between them never lands on dismiss.
            anchors.rightMargin: Style.space(12)
            anchors.verticalCenter: whenLabel.verticalCenter
            visible: root.hovered
            // Nerd Font content-copy, swapped for a check mark once copied.
            text: root.copied ? "\udb80\udd2c" : "\udb80\udd8f"
            font.family: root.fontFamily
            font.pixelSize: Math.round(Style.font.caption * 1.44)
            color: root.foreground
            opacity: copyMouse.containsMouse || root.copied ? 1 : 0.6

            MouseArea {
              id: copyMouse
              anchors.fill: parent
              anchors.margins: -Style.space(5)
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.copyText()
            }
          }

          Text {
            id: dismiss
            textFormat: Text.PlainText
            anchors.right: parent.right
            anchors.verticalCenter: whenLabel.verticalCenter
            visible: root.hovered
            text: "\u2715"
            font.pixelSize: Math.round(Style.font.caption * 1.44)
            color: root.foreground
            opacity: dismissMouse.containsMouse ? 1 : 0.6

            MouseArea {
              id: dismissMouse
              anchors.fill: parent
              anchors.margins: -Style.space(5)
              hoverEnabled: true
              cursorShape: Qt.PointingHandCursor
              onClicked: root.removeRequested()
            }
          }
        }

        // Three lines of message and no more, which is what a toast shows
        // before it is opened. Long enough to tell you whether you need to go
        // and open the thing, short enough that one chatty app cannot push a
        // day of notifications off the bottom of the panel. A line of JSON can
        // go wider than the card without one place to break, and word wrap
        // alone lets it run straight out of it, so it breaks mid-word when it
        // must.
        Text {
          id: message
          textFormat: Text.PlainText
          width: parent.width
          visible: root.hasMessage
          text: root.cleanBody
          wrapMode: Text.WrapAtWordBoundaryOrAnywhere
          elide: Text.ElideRight
          maximumLineCount: root.covered ? 1 : 3
          font.family: root.textFamily
          font.pixelSize: Style.font.title
          color: Qt.darker(root.foreground, 1.15)
        }
      }
    }

    // The picture, when the notification came with one. Wide rather than a
    // thumbnail in the corner: a motion alert is entirely about what is in
    // the frame, and at thumbnail size the answer to "what set it off" is
    // still "go and open it". Cropped to a letterbox so a run of them keeps
    // the list scannable however tall the originals were.
    // At its own proportions, in a row as high as any other card's picture. No
    // two pictures are the same shape, a screenshot, a cover, a camera frame,
    // and cut to one shape they are all a slice of something.
    Item {
      id: previewSlot
      anchors.left: head.left
      anchors.leftMargin: avatar.width + Style.space(12)
      anchors.right: head.right
      anchors.top: head.bottom

      readonly property bool shown: root.hasPreview && !root.covered
      // From the width of the card alone, so it is known before the picture is
      // and nothing moves once it has loaded.
      readonly property real frameHeight: Math.round(Math.min(Style.space(132), width * 9 / 16))
      readonly property real natural: previewImage.status === Image.Ready && previewImage.implicitHeight > 0
        ? previewImage.implicitWidth / previewImage.implicitHeight : 0
      // A strip wider than the column loses its ends, and one taller than 3:4
      // loses its foot.
      readonly property real ratio: natural > 0 && frameHeight > 0
        ? Math.max(3 / 4, Math.min(width / frameHeight, natural)) : 0

      // The sliver under it brings the space below to the space beside it. Kept
      // in the height rather than as spacer items, so a card without a picture
      // collapses to nothing at all.
      height: shown ? Style.space(8) + frameHeight + Style.space(2) : 0
      visible: shown

      Item {
        id: previewFrame
        y: Style.space(8)
        width: Math.round(previewSlot.frameHeight * previewSlot.ratio)
        height: previewSlot.frameHeight
        opacity: previewSlot.ratio > 0 ? 1 : 0
        Behavior on opacity {
          NumberAnimation { duration: typeof Style.duration === "function" ? Style.duration(120) : 120 }
        }

        Image {
          id: previewImage
          anchors.fill: parent
          source: root.showPreview ? root.preview : ""
          // Decoded at the height it is drawn at, twice over for a HiDPI
          // screen. A list of camera frames decoded at their original size is a
          // list that costs tens of megabytes to scroll. The width follows, so
          // what comes out still has the picture's own proportions.
          sourceSize.height: Math.round(previewSlot.frameHeight * 2)
          fillMode: Image.PreserveAspectCrop
          verticalAlignment: previewSlot.natural < 3 / 4 ? Image.AlignTop : Image.AlignVCenter
          asynchronous: true
          smooth: true

          // Square corners inside a rounded card look like a mistake, and
          // clipping does not round: an Item clips to its bounding box and
          // ignores the radius. So the picture is drawn through a mask shaped
          // like the corner it should have. The threshold and spread are what
          // give that edge its antialiasing; without them the curve comes out
          // as a staircase.
          layer.enabled: true
          layer.effect: MultiEffect {
            maskEnabled: true
            maskSource: previewMask
            maskThresholdMin: 0.5
            maskSpreadAtMin: 1.0
          }
        }

        // The shape, never drawn itself: MultiEffect reads its alpha and
        // nothing else.
        Rectangle {
          id: previewMask
          anchors.fill: parent
          radius: Math.min(Style.cornerRadius, Style.space(8))
          color: "black"
          visible: false
          layer.enabled: true
          layer.smooth: true
        }

        // Where a dark picture ends on a dark card, or a light one on a light.
        Rectangle {
          anchors.fill: parent
          radius: previewMask.radius
          color: "transparent"
          border.width: 1
          border.color: Qt.alpha(root.foreground, 0.1)
        }
      }
    }

    // Unread marker: a dot in the accent colour on the leading edge, where an
    // unread mail sits in every mail client. Cleared the moment you open the
    // center, which is what makes it worth having.
    Rectangle {
      visible: root.unread && root.urgency !== 2 && !root.covered
      anchors.left: parent.left
      anchors.leftMargin: Style.space(3)
      anchors.verticalCenter: head.verticalCenter
      width: Style.space(5)
      height: width
      radius: width / 2
      color: Commons.Color.accent
    }
  }
}
