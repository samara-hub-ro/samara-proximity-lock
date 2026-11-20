import QtQuick

// The page switcher: a row of pills with a sliding highlight.
Item {
  id: root

  property var th
  property var tabs: []              // [{ id, label }]
  property string current: ""
  signal picked(string id)

  implicitHeight: 38
  height: implicitHeight

  Flow {
    id: flow
    width: parent.width
    spacing: 4
    Repeater {
      model: root.tabs
      delegate: Rectangle {
        readonly property bool sel: modelData.id === root.current
        height: 34
        width: tabText.implicitWidth + 28
        radius: 17
        color: sel ? Qt.rgba(root.th.accent.r, root.th.accent.g, root.th.accent.b, 0.16) : (area.containsMouse ? "#16212F" : "transparent")
        border.width: sel ? 1 : 0
        border.color: Qt.rgba(root.th.accent.r, root.th.accent.g, root.th.accent.b, 0.6)
        Behavior on color { ColorAnimation { duration: 140 } }
        Text {
          id: tabText
          anchors.centerIn: parent
          textFormat: Text.PlainText
          text: modelData.label
          color: parent.sel ? root.th.fg : root.th.dim
          font.family: root.th.font
          font.pixelSize: root.th.body - 1
          font.bold: parent.sel
        }
        MouseArea {
          id: area
          anchors.fill: parent
          hoverEnabled: true
          cursorShape: Qt.PointingHandCursor
          onClicked: root.picked(modelData.id)
        }
      }
    }
  }
}
