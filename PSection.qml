import QtQuick

// A titled card that groups related rows. Children go inside the card, below the title.
Rectangle {
  id: root

  property var th
  property string title: ""
  property string hint: ""
  default property alias content: body.data

  width: parent ? parent.width : 400
  implicitHeight: inner.implicitHeight + 32
  height: implicitHeight
  radius: 16
  color: th.card
  border.width: 1
  border.color: th.border

  Column {
    id: inner
    x: 18
    y: 16
    width: root.width - 36
    spacing: 12

    Column {
      width: parent.width
      spacing: 3
      visible: root.title !== ""
      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: root.title.toUpperCase()
        color: root.th.dim
        font.family: root.th.font
        font.pixelSize: root.th.caption - 1
        font.bold: true
        font.letterSpacing: 1.6
      }
      Text {
        visible: root.hint !== ""
        width: parent.width
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        text: root.hint
        color: root.th.faint
        font.family: root.th.font
        font.pixelSize: root.th.caption
      }
    }

    Column {
      id: body
      width: parent.width
      spacing: 6
    }
  }
}
