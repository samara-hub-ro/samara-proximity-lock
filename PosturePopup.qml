import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import "PostureModel.js" as PM

// Popup with every check of one sector. Shown only to the verified owner; anyone else gets a short notice.
// Pure QtQuick on purpose (no shell imports), so it renders in the standalone test harness.
Item {
  id: root

  property var posture: null
  property var strings: null
  property string fontFamily: "sans-serif"
  property bool detailsVisible: false     // verified owner
  property int index: -1                  // slot index of the open sector, -1 = closed

  signal closeRequested()
  signal ackRequested(string rowId, string label)

  property var seen: ({})
  onIndexChanged: if (index < 0) seen = ({})

  readonly property bool open: index >= 0
  readonly property var slots: PM.slotIds(posture)
  readonly property string cid: index >= 0 && index < slots.length ? slots[index] : ""
  readonly property var cat: {
    var list = PM.categories(posture)
    for (var i = 0; i < list.length; i++) if (list[i].id === cid) return list[i]
    return null
  }
  readonly property var rows: (detailsVisible && cat) ? PM.flatRows(strings, cat, seen) : []
  readonly property int ackable: (detailsVisible && cat) ? PM.flatRows(strings, cat, seen).filter(function (x) { return x.type === "row" && x.canAck }).length : 0
  function markSeen(rowId) { var s = {}; for (var k in seen) s[k] = true; s[rowId] = true; seen = s }
  function markAllSeen() {
    var s = {}
    for (var k in seen) s[k] = true
    var list = PM.flatRows(strings, cat, seen)
    for (var i = 0; i < list.length; i++) if (list[i].type === "row" && list[i].canAck) s[list[i].id] = true
    seen = s
  }
  readonly property var cnt: cat ? PM.counts(cat) : ({ ok: 0, info: 0, warn: 0, bad: 0, total: 0 })
  readonly property string status: (detailsVisible && cat) ? PM.categoryStatus(cat) : "na"
  readonly property color tone: PM.tone(status)

  function t(key, fallback) { return PM.t(strings, key, fallback) }

  visible: opacity > 0.001
  opacity: open ? 1.0 : 0.0
  Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

  Rectangle {
    anchors.fill: parent
    color: "#B8030609"
    MouseArea { anchors.fill: parent; onClicked: root.closeRequested() }
  }

  Rectangle {
    id: card
    anchors.centerIn: parent
    width: Math.min(root.width * 0.92, Math.max(440, root.width * 0.40))
    // head (+18 top, +12 bottom margin) + separator + body + foot (+6 top, +14 bottom margin)
    height: Math.min(root.height * 0.82, head.implicitHeight + 30 + 1 + (root.detailsVisible ? list.contentHeight + 12 : lockedNote.implicitHeight + 56) + foot.implicitHeight + 20)
    radius: 20
    color: "#F20A111B"
    border.width: 1
    border.color: "#1B2A3B"
    scale: root.open ? 1.0 : 0.96
    Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

    MouseArea { anchors.fill: parent }   // clicks inside the card never reach the scrim

    ColumnLayout {
      anchors.fill: parent
      spacing: 0

      RowLayout {
        id: head
        Layout.fillWidth: true
        Layout.leftMargin: 22
        Layout.rightMargin: 18
        Layout.topMargin: 18
        Layout.bottomMargin: 12
        spacing: 14

        Item {
          Layout.preferredWidth: 30
          Layout.preferredHeight: 30
          Layout.alignment: Qt.AlignTop
          Shape {
            anchors.centerIn: parent
            width: 24
            height: 24
            scale: 30 / 24
            preferredRendererType: Shape.CurveRenderer
            ShapePath {
              strokeColor: root.tone
              strokeWidth: 1.5
              fillColor: "transparent"
              capStyle: ShapePath.RoundCap
              joinStyle: ShapePath.RoundJoin
              PathSvg { path: PM.ICONS[root.cid] || "" }
            }
          }
        }

        ColumnLayout {
          Layout.fillWidth: true
          spacing: 3
          Text {
            Layout.fillWidth: true
            textFormat: Text.PlainText
            text: PM.catLabel(root.strings, root.cid)
            color: "#E8EEF6"
            font.family: root.fontFamily
            font.pixelSize: 20
            font.bold: true
            elide: Text.ElideRight
          }
          Flow {
            Layout.fillWidth: true
            spacing: 10
            visible: root.detailsVisible
            Text {
              textFormat: Text.PlainText
              text: root.t("posture.popup.summary").arg(root.cnt.total).arg(root.cnt.ok + root.cnt.info)
              color: "#8696AA"
              font.family: root.fontFamily
              font.pixelSize: 12
            }
            Text {
              visible: root.cnt.warn > 0
              textFormat: Text.PlainText
              text: root.t("posture.popup.warn").arg(root.cnt.warn)
              color: PM.tone("warn")
              font.family: root.fontFamily
              font.pixelSize: 12
              font.bold: true
            }
            Text {
              visible: root.cnt.bad > 0
              textFormat: Text.PlainText
              text: root.t("posture.popup.bad").arg(root.cnt.bad)
              color: PM.tone("bad")
              font.family: root.fontFamily
              font.pixelSize: 12
              font.bold: true
            }
          }
        }

        Rectangle {
          Layout.alignment: Qt.AlignTop
          visible: root.detailsVisible && root.ackable > 1
          implicitWidth: allText.implicitWidth + 22
          implicitHeight: allText.implicitHeight + 12
          radius: height / 2
          color: allArea.containsMouse ? Qt.rgba(0.37, 0.9, 0.72, 0.22) : Qt.rgba(0.37, 0.9, 0.72, 0.1)
          border.width: 1
          border.color: Qt.rgba(0.37, 0.9, 0.72, 0.6)
          Text {
            id: allText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.t("posture.popup.seenAll").arg(root.ackable)
            color: "#5EE6B8"
            font.family: root.fontFamily
            font.pixelSize: 11
            font.bold: true
          }
          MouseArea {
            id: allArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: {
              root.ackRequested("sector:" + root.cid, PM.catLabel(root.strings, root.cid))
              root.markAllSeen()
            }
          }
        }

        Rectangle {
          Layout.alignment: Qt.AlignTop
          implicitWidth: closeText.implicitWidth + 22
          implicitHeight: closeText.implicitHeight + 12
          radius: height / 2
          color: closeArea.containsMouse ? "#14FFFFFF" : "transparent"
          border.width: 1
          border.color: "#2C4157"
          Text {
            id: closeText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.t("posture.popup.close")
            color: "#8696AA"
            font.family: root.fontFamily
            font.pixelSize: 11
          }
          MouseArea {
            id: closeArea
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.closeRequested()
          }
        }
      }

      Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: "#1B2A3B" }

      Text {
        id: lockedNote
        visible: !root.detailsVisible
        Layout.fillWidth: true
        Layout.margins: 28
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        horizontalAlignment: Text.AlignHCenter
        text: root.t("posture.popup.lockedTitle") + "\n\n" + root.t("posture.popup.lockedBody")
        color: "#8696AA"
        font.family: root.fontFamily
        font.pixelSize: 14
        lineHeight: 1.3
      }

      ListView {
        id: list
        visible: root.detailsVisible
        Layout.fillWidth: true
        Layout.fillHeight: true
        Layout.leftMargin: 22
        Layout.rightMargin: 22
        clip: true
        interactive: contentHeight > height
        model: root.rows
        boundsBehavior: Flickable.StopAtBounds

        delegate: Item {
          width: ListView.view.width
          implicitHeight: modelData.type === "group" ? groupText.implicitHeight + 22 : rowLayout.implicitHeight + 14
          height: implicitHeight

          Text {
            id: groupText
            visible: modelData.type === "group"
            anchors.left: parent.left
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 4
            textFormat: Text.PlainText
            text: modelData.type === "group" ? String(modelData.text).toUpperCase() : ""
            color: "#8696AA"
            font.family: root.fontFamily
            font.pixelSize: 10
            font.letterSpacing: 1.6
          }

          Rectangle {
            visible: modelData.type === "row"
            anchors.top: parent.top
            width: parent.width
            height: 1
            color: "#1B2A3B"
          }

          RowLayout {
            id: rowLayout
            visible: modelData.type === "row"
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            spacing: 12

            Rectangle {
              Layout.alignment: Qt.AlignVCenter
              implicitWidth: 8
              implicitHeight: 8
              radius: 4
              color: modelData.type === "row" ? PM.tone(modelData.status) : "transparent"
            }
            Text {
              Layout.fillWidth: true
              textFormat: Text.PlainText
              wrapMode: Text.Wrap
              text: modelData.type === "row" ? modelData.label : ""
              color: "#E8EEF6"
              font.family: root.fontFamily
              font.pixelSize: 14
            }
            Rectangle {
              visible: modelData.type === "row" && modelData.canAck
              Layout.alignment: Qt.AlignVCenter
              implicitWidth: seenText.implicitWidth + 20
              implicitHeight: 24
              radius: 12
              color: seenArea.containsMouse ? Qt.rgba(0.37, 0.9, 0.72, 0.22) : "transparent"
              border.width: 1
              border.color: Qt.rgba(0.37, 0.9, 0.72, 0.6)
              Text {
                id: seenText
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.t("posture.popup.seen")
                color: "#5EE6B8"
                font.family: root.fontFamily
                font.pixelSize: 11
                font.bold: true
              }
              MouseArea {
                id: seenArea
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: {
                  var rid = modelData.id, lbl = modelData.label
                  root.ackRequested(rid, lbl)
                  root.markSeen(rid)
                }
              }
            }
            Text {
              Layout.maximumWidth: card.width * 0.42
              textFormat: Text.PlainText
              wrapMode: Text.WrapAnywhere
              horizontalAlignment: Text.AlignRight
              text: modelData.type === "row" ? modelData.value : ""
              color: modelData.type === "row" && (modelData.status === "warn" || modelData.status === "bad") ? PM.tone(modelData.status) : "#8696AA"
              font.family: root.fontFamily
              font.pixelSize: 12
            }
          }
        }
      }

      Text {
        id: foot
        Layout.fillWidth: true
        Layout.leftMargin: 22
        Layout.rightMargin: 22
        Layout.topMargin: 6
        Layout.bottomMargin: 14
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: root.t("posture.popup.foot")
        color: "#5D6F84"
        font.family: root.fontFamily
        font.pixelSize: 11
      }
    }
  }

  Shortcut {
    sequence: "Escape"
    enabled: root.open
    onActivated: root.closeRequested()
  }
}
