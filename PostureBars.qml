import QtQuick
import "PostureModel.js" as PM

// The quiet text layers around the Halo: the hardware line (top), one sentence of spotlight and the
// "while you were away" report (bottom). Never intercepts the mouse. Pure QtQuick, no shell imports.
Item {
  id: root

  property var posture: null
  property var telemetry: null
  property var strings: null
  property string fontFamily: "sans-serif"
  property bool detailsVisible: false
  property int focusIndex: 0
  property int failedAttempts: 0
  property real awayMs: 0                 // how long the screen has been locked
  property bool reportEnabled: true
  property bool publicContext: false
  property bool showSpotlight: true
  property bool showVitals: true
  property real reportMinAwayMs: 60000     // 0 turns the report off
  property real haloX: 0                  // geometry of the Halo, so the report can sit beside it
  property real haloY: 0
  property real haloSize: 0

  function t(key, fallback) { return PM.t(strings, key, fallback) }

  readonly property var vitalParts: PM.vitals(strings, posture, telemetry)
  readonly property var spot: PM.spotlight(posture, focusIndex)
  readonly property var away: PM.absence(posture, failedAttempts)
  readonly property bool reportVisible: detailsVisible && reportEnabled && reportMinAwayMs > 0 && awayMs >= reportMinAwayMs && posture !== null
  readonly property color spotTone: PM.tone(spot.status)

  // ---- hardware line ------------------------------------------------------
  Row {
    id: vitalsRow
    anchors.top: parent.top
    anchors.topMargin: Math.max(14, Math.round(root.height * 0.02))
    anchors.horizontalCenter: parent.horizontalCenter
    spacing: 14
    opacity: root.detailsVisible && root.showVitals && root.vitalParts.length > 0 ? 1.0 : 0.0
    visible: opacity > 0.001
    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    Repeater {
      model: root.vitalParts
      delegate: Row {
        spacing: 6
        Text {
          visible: index > 0
          text: "·"
          color: "#3A4A5D"
          font.family: root.fontFamily
          font.pixelSize: 12
        }
        Text {
          textFormat: Text.PlainText
          text: modelData.label
          color: "#8696AA"
          font.family: root.fontFamily
          font.pixelSize: 12
        }
        Text {
          textFormat: Text.PlainText
          text: modelData.value
          color: "#E8EEF6"
          font.family: root.fontFamily
          font.pixelSize: 12
          font.bold: true
        }
      }
    }
  }

  // ---- spotlight: the one sentence ---------------------------------------
  Item {
    id: spotBox
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    anchors.bottomMargin: Math.max(28, Math.round(root.height * 0.045))
    width: Math.min(root.width * 0.8, 900)
    height: spotRow.implicitHeight
    opacity: root.detailsVisible && root.showSpotlight && root.spot.catId !== "" ? 1.0 : 0.0
    visible: opacity > 0.001
    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    Row {
      id: spotRow
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: 12

      Text {
        anchors.verticalCenter: parent.verticalCenter
        textFormat: Text.PlainText
        text: PM.catLabel(root.strings, root.spot.catId).toUpperCase()
        color: root.spotTone
        font.family: root.fontFamily
        font.pixelSize: 12
        font.bold: true
        font.letterSpacing: 1.8
      }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        width: Math.min(implicitWidth, spotBox.width - 220)
        textFormat: Text.PlainText
        elide: Text.ElideRight
        text: {
          if (!root.spot.calm && root.spot.row) {
            var v = PM.rowValue(root.strings, root.spot.row)
            return PM.rowLabel(root.strings, root.spot.row) + (v ? " · " + v : "")
          }
          return root.spot.counts ? root.t("posture.spot.allClear").arg(root.spot.counts.ok + root.spot.counts.info) : ""
        }
        color: root.spot.calm ? "#8696AA" : "#FFFFFF"
        font.family: root.fontFamily
        font.pixelSize: 14
      }
      Text {
        anchors.verticalCenter: parent.verticalCenter
        visible: !root.spot.calm && root.spot.more > 0
        textFormat: Text.PlainText
        text: root.t("posture.spot.more").arg(root.spot.more)
        color: "#5D6F84"
        font.family: root.fontFamily
        font.pixelSize: 12
      }
    }
  }

  // ---- note shown instead of the details to anyone who is not the verified owner ----
  Text {
    anchors.horizontalCenter: parent.horizontalCenter
    anchors.bottom: parent.bottom
    anchors.bottomMargin: Math.max(18, Math.round(root.height * 0.025))
    width: Math.min(root.width * 0.9, 900)
    horizontalAlignment: Text.AlignHCenter
    textFormat: Text.PlainText
    elide: Text.ElideRight
    opacity: root.detailsVisible ? 0.0 : 1.0
    visible: opacity > 0.001
    Behavior on opacity { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }
    text: root.t(root.publicContext ? "posture.discreet.public" : "posture.discreet.note")
    color: "#5D6F84"
    font.family: root.fontFamily
    font.pixelSize: 11
    font.letterSpacing: 1.4
  }

  // ---- absence report: a quiet column to the left of the Halo --------------
  Column {
    id: report
    readonly property real railWidth: Math.min(330, root.haloX - 56)
    width: Math.max(0, railWidth)
    x: root.haloX - width - 40
    y: root.haloY + root.haloSize / 2 - height / 2
    spacing: 7
    opacity: root.reportVisible && railWidth >= 170 ? 1.0 : 0.0
    visible: opacity > 0.001
    Behavior on opacity { NumberAnimation { duration: 240; easing.type: Easing.OutCubic } }
    Behavior on y { NumberAnimation { duration: 220; easing.type: Easing.OutCubic } }

    Text {
      width: parent.width
      horizontalAlignment: Text.AlignRight
      wrapMode: Text.WordWrap
      textFormat: Text.PlainText
      text: root.t("posture.report.title").arg(PM.formatMinutes(root.awayMs)).toUpperCase()
      color: root.away.any ? PM.tone("warn") : PM.tone("ok")
      font.family: root.fontFamily
      font.pixelSize: 11
      font.bold: true
      font.letterSpacing: 1.6
    }
    Text {
      visible: !root.away.any
      width: parent.width
      horizontalAlignment: Text.AlignRight
      textFormat: Text.PlainText
      text: root.t("posture.report.clear")
      color: "#8696AA"
      font.family: root.fontFamily
      font.pixelSize: 13
    }
    Repeater {
      model: [
        { key: "posture.report.attempts", n: root.away.attempts },
        { key: "posture.report.usb", n: root.away.usb },
        { key: "posture.report.ports", n: root.away.ports },
        { key: "posture.report.apps", n: root.away.apps },
        { key: "posture.report.config", n: root.away.config }
      ]
      delegate: Text {
        visible: modelData.n > 0
        width: report.width
        horizontalAlignment: Text.AlignRight
        wrapMode: Text.WordWrap
        textFormat: Text.PlainText
        text: root.t(modelData.key).arg(modelData.n)
        color: "#E8EEF6"
        font.family: root.fontFamily
        font.pixelSize: 13
      }
    }
  }
}
