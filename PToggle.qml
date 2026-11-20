import QtQuick

// One on/off setting: label, optional explanation, and a switch.
Item {
  id: root

  property var th
  property string label: ""
  property string hint: ""
  property bool checked: false
  property bool interactive: true
  property real leftPad: 0
  signal toggled(bool value)

  width: parent ? parent.width : 300
  implicitHeight: Math.max(40, textCol.implicitHeight + 10)
  height: implicitHeight
  opacity: interactive ? 1.0 : 0.45

  Column {
    id: textCol
    anchors.left: parent.left
    anchors.leftMargin: root.leftPad
    anchors.right: sw.left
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

  Rectangle {
    id: sw
    width: 42
    height: 24
    radius: 12
    anchors.right: parent.right
    anchors.verticalCenter: parent.verticalCenter
    color: root.checked ? Qt.rgba(root.th.accent.r, root.th.accent.g, root.th.accent.b, 0.85) : "#1E2B3B"
    border.width: 1
    border.color: root.checked ? root.th.accent : "#2C4157"
    Behavior on color { ColorAnimation { duration: 160 } }

    Rectangle {
      width: 18
      height: 18
      radius: 9
      y: 3
      x: root.checked ? parent.width - width - 3 : 3
      color: root.checked ? "#06201A" : "#8696AA"
      Behavior on x { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
    }
  }

  MouseArea {
    anchors.fill: parent
    enabled: root.interactive
    cursorShape: Qt.PointingHandCursor
    onClicked: root.toggled(!root.checked)
  }
}
