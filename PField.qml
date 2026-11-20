import QtQuick

// A short text setting. The value is committed when the user presses Enter or leaves the field.
Item {
  id: root

  property var th
  property string label: ""
  property string hint: ""
  property string text: ""
  property string placeholder: ""
  signal accepted(string value)

  width: parent ? parent.width : 300
  implicitHeight: col.implicitHeight + 8
  height: implicitHeight

  Column {
    id: col
    width: parent.width
    anchors.verticalCenter: parent.verticalCenter
    spacing: 6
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
    Rectangle {
      width: parent.width
      height: 36
      radius: 10
      color: "#0A1018"
      border.width: 1
      border.color: input.activeFocus ? root.th.accent : "#2C4157"
      TextInput {
        id: input
        anchors.fill: parent
        anchors.leftMargin: 12
        anchors.rightMargin: 12
        verticalAlignment: TextInput.AlignVCenter
        clip: true
        text: root.text
        color: root.th.fg
        selectionColor: root.th.accent
        selectedTextColor: "#06201A"
        font.family: root.th.font
        font.pixelSize: root.th.body
        onEditingFinished: if (text !== root.text) root.accepted(text)
      }
      Text {
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        visible: input.text === "" && !input.activeFocus
        textFormat: Text.PlainText
        text: root.placeholder
        color: root.th.faint
        font.family: root.th.font
        font.pixelSize: root.th.body
      }
    }
  }
}
