import QtQuick

// A number setting with minus and plus buttons.
Item {
  id: root

  property var th
  property string label: ""
  property string hint: ""
  property int value: 0
  property int from: 0
  property int to: 100
  property int step: 1
  property string suffix: ""
  signal changed(int value)

  width: parent ? parent.width : 300
  implicitHeight: Math.max(44, textCol.implicitHeight + 10)
  height: implicitHeight

  Column {
    id: textCol
    anchors.left: parent.left
    anchors.right: ctl.left
    anchors.rightMargin: 16
    anchors.verticalCenter: parent.verticalCenter
    spacing: 2
    Text {
      width: parent.width
      textFormat: Text.PlainText
      wrapMode: Text.WordWrap
      text: root.label
      color: root.th.fg
      font.family: root.th.font
      font.pixelSize: root.th.body
    }
    Text {
      visible: root.hint !== ""
      width: parent.width
      textFormat: Text.PlainText
      wrapMode: Text.WordWrap
      text: root.hint
      color: root.th.dim
      font.family: root.th.font
      font.pixelSize: root.th.caption
    }
  }

  Row {
    id: ctl
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    spacing: 8

    Rectangle {
      width: 28
      height: 28
      radius: 14
      color: minus.containsMouse ? "#16212F" : "transparent"
      border.width: 1
      border.color: "#2C4157"
      opacity: root.value > root.from ? 1 : 0.4
      Text { anchors.centerIn: parent; text: "−"; color: root.th.fg; font.pixelSize: 16; font.family: root.th.font }
      MouseArea {
        id: minus
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.changed(Math.max(root.from, root.value - root.step))
      }
    }
    Text {
      width: 54
      anchors.verticalCenter: parent.verticalCenter
      horizontalAlignment: Text.AlignHCenter
      textFormat: Text.PlainText
      text: root.value + root.suffix
      color: root.th.fg
      font.family: root.th.font
      font.pixelSize: root.th.body
      font.bold: true
    }
    Rectangle {
      width: 28
      height: 28
      radius: 14
      color: plus.containsMouse ? "#16212F" : "transparent"
      border.width: 1
      border.color: "#2C4157"
      opacity: root.value < root.to ? 1 : 0.4
      Text { anchors.centerIn: parent; text: "+"; color: root.th.fg; font.pixelSize: 16; font.family: root.th.font }
      MouseArea {
        id: plus
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: root.changed(Math.min(root.to, root.value + root.step))
      }
    }
  }
}
