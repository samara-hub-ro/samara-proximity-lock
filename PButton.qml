import QtQuick

// A pill button. kind: "normal", "accent" or "danger".
Rectangle {
  id: root

  property var th
  property string text: ""
  property string kind: "normal"
  signal clicked()

  readonly property color tone: kind === "danger" ? th.urgent : (kind === "accent" ? th.accent : th.dim)

  implicitHeight: 32
  implicitWidth: label.implicitWidth + 28
  radius: height / 2
  color: area.containsMouse ? Qt.rgba(tone.r, tone.g, tone.b, 0.2) : Qt.rgba(tone.r, tone.g, tone.b, kind === "normal" ? 0.0 : 0.1)
  border.width: 1
  border.color: Qt.rgba(tone.r, tone.g, tone.b, area.containsMouse ? 0.9 : 0.55)
  Behavior on color { ColorAnimation { duration: 120 } }

  Text {
    id: label
    anchors.centerIn: parent
    textFormat: Text.PlainText
    text: root.text
    color: root.kind === "normal" ? root.th.fg : root.tone
    font.family: root.th.font
    font.pixelSize: root.th.caption + 1
    font.bold: true
  }
  MouseArea {
    id: area
    anchors.fill: parent
    hoverEnabled: true
    cursorShape: Qt.PointingHandCursor
    onClicked: root.clicked()
  }
}
