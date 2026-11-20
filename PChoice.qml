import QtQuick

// A setting with a few mutually exclusive values, shown as pills.
Item {
  id: root

  property var th
  property string label: ""
  property string hint: ""
  property var options: []          // [{ value, label }]
  property var current: ""
  signal picked(var value)

  width: parent ? parent.width : 300
  implicitHeight: col.implicitHeight + 8
  height: implicitHeight

  Column {
    id: col
    width: parent.width
    anchors.verticalCenter: parent.verticalCenter
    spacing: 7
    Column {
      width: parent.width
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
    Flow {
      width: parent.width
      spacing: 6
      Repeater {
        model: root.options
        delegate: Rectangle {
          readonly property bool sel: String(modelData.value) === String(root.current)
          height: 30
          width: pillText.implicitWidth + 26
          radius: 15
          color: sel ? Qt.rgba(root.th.accent.r, root.th.accent.g, root.th.accent.b, 0.18) : (area.containsMouse ? "#16212F" : "transparent")
          border.width: 1
          border.color: sel ? root.th.accent : "#2C4157"
          Behavior on color { ColorAnimation { duration: 120 } }
          Text {
            id: pillText
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: modelData.label
            color: parent.sel ? root.th.fg : root.th.dim
            font.family: root.th.font
            font.pixelSize: root.th.caption + 1
            font.bold: parent.sel
          }
          MouseArea {
            id: area
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: root.picked(modelData.value)
          }
        }
      }
    }
  }
}
