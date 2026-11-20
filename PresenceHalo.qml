import QtQuick
import QtQuick.Shapes
import "PostureModel.js" as PM

// Presence Halo: the phone-proximity ring (radius = distance, shape = the last minute of signal) surrounded by
// one arc per system sector (Defense, Configuration, Devices, Exposure, Traffic, AI agents, Privacy).
// Pure QtQuick + Shapes on purpose: no shell imports, so it can be rendered and tested on its own.
Item {
  id: root

  // ---- inputs -------------------------------------------------------------
  property var posture: null              // parsed payload of `proximity-lock-bt posture`
  property var strings: null              // object with t(key, fallback)
  property string fontFamily: "sans-serif"
  property bool detailsVisible: false     // verified owner (or discreet mode off): sector colours and icons are shown
  property string haloState: "searching"  // trusted | searching | alert | nophone
  property real signalPercent: 0
  property bool rssiKnown: true
  property int failedAttempts: 0
  property bool running: true             // false while the screen is blanked: no timers, 0% CPU
  property bool reduced: false            // reduced motion: the Halo redraws once a second instead of 25 times
  property string highlightId: ""         // sector named by the spotlight sentence, drawn brighter
  property int openIndex: -1              // sector whose popup is open

  signal sectorClicked(int index)

  // ---- derived ------------------------------------------------------------
  readonly property var slots: PM.slotIds(posture)
  readonly property var cats: PM.categories(posture)
  readonly property var statusById: {
    var m = ({})
    var list = PM.categories(posture)
    for (var i = 0; i < list.length; i++) m[list[i].id] = PM.categoryStatus(list[i])
    return m
  }
  readonly property color haloColor: PM.haloTone(haloState)
  readonly property real half: Math.min(width, height) / 2
  property int hoverIndex: -1
  property var hist: []
  property real shock: 0
  readonly property int historySize: 120
  readonly property string zoneKey: PM.zoneFromPercent(signalPercent, rssiKnown)

  function slotAngle(k) { return -Math.PI / 2 + k * (Math.PI * 2 / Math.max(1, slots.length)) }
  function t(key, fallback) { return PM.t(strings, key, fallback) }
  function sample() { return (haloState === "trusted" && rssiKnown) ? Math.max(0, Math.min(100, signalPercent)) : 0 }
  function seed() {
    var h = []
    for (var i = 0; i < historySize; i++) h.push(sample())
    hist = h
  }
  function rgba(color, a) { return Qt.rgba(color.r, color.g, color.b, a) }

  Component.onCompleted: seed()
  onHaloStateChanged: seed()
  onFailedAttemptsChanged: {
    if (failedAttempts > 0 && !reduced) { shock = 1; recoil.restart() }
  }

  Timer {
    interval: 500
    running: root.running && root.visible
    repeat: true
    onTriggered: {
      var h = root.hist.slice(1)
      h.push(root.sample())
      root.hist = h
    }
  }

  Timer {
    interval: root.reduced ? 1000 : 40
    running: root.running && root.visible
    repeat: true
    onTriggered: { if (root.shock > 0) root.shock = Math.max(0, root.shock - 0.025); cv.requestPaint() }
  }

  // ---- drawing ------------------------------------------------------------
  Canvas {
    id: cv
    anchors.fill: parent
    renderTarget: Canvas.Image
    onWidthChanged: requestPaint()
    onHeightChanged: requestPaint()

    function dashedCircle(g, cx, cy, r, alpha) {
      var seg = 2.2, gap = 5.5, circ = Math.PI * 2 * r
      var n = Math.max(8, Math.floor(circ / (seg + gap)))
      g.strokeStyle = "rgba(134,150,170," + alpha + ")"
      g.lineWidth = 1
      for (var i = 0; i < n; i++) {
        var a0 = i * (Math.PI * 2 / n), a1 = a0 + (seg / circ) * Math.PI * 2
        g.beginPath(); g.arc(cx, cy, r, a0, a1); g.stroke()
      }
    }

    function paintOrbit(g, cx, cy, h, now) {
      var n = root.slots.length, span = Math.PI * 2 / n, gapA = 0.11
      for (var k = 0; k < n; k++) {
        var st = root.statusById[root.slots[k]] || "na"
        var color = "#8696AA", alpha = 0.22, w = 3
        if (root.detailsVisible) {
          color = PM.tone(st)
          alpha = (st === "na") ? 0.18 : ((root.slots[k] === root.highlightId || k === root.openIndex) ? 0.95 : 0.42)
          if (st === "bad" || st === "warn") { alpha = 0.72 + 0.28 * Math.sin(now / 280); w = 4.5 }
        }
        if (k === root.hoverIndex) { w += 1.8; alpha = Math.min(1, alpha + 0.35) }
        g.beginPath()
        g.lineCap = "round"
        g.lineWidth = w
        g.strokeStyle = String(Qt.rgba(Qt.color(color).r, Qt.color(color).g, Qt.color(color).b, alpha))
        var a = root.slotAngle(k)
        g.arc(cx, cy, h * 0.86, a - span / 2 + gapA / 2, a + span / 2 - gapA / 2)
        g.stroke()
      }
    }

    onPaint: {
      var g = getContext("2d")
      g.reset()
      g.clearRect(0, 0, width, height)
      var cx = width / 2, cy = height / 2, h = Math.min(width, height) / 2, R = h * 0.74
      var now = Date.now(), tone = root.haloColor

      paintOrbit(g, cx, cy, h, now)
      var zones = [0.44, 0.58, 0.72, 0.86]
      for (var z = 0; z < zones.length; z++) dashedCircle(g, cx, cy, R * zones[z], z === 3 ? 0.30 : 0.16)

      var N = root.historySize, step = Math.PI * 2 / N
      var A0 = (now / 60000) * Math.PI * 2 - Math.PI / 2
      var live = root.haloState === "trusted" && root.rssiKnown
      if (!live) {
        // sonar: looking for a signal
        for (var k = 0; k < 3; k++) {
          var p = ((now / 2600) + k / 3) % 1
          g.beginPath(); g.lineWidth = 1.2
          g.strokeStyle = String(Qt.rgba(tone.r, tone.g, tone.b, (1 - p) * 0.35))
          g.arc(cx, cy, R * (0.2 + p * 0.68), 0, Math.PI * 2); g.stroke()
        }
      } else {
        var prev = null
        for (var i = 0; i < N; i++) {
          var an = A0 - i * step
          var r = R * (0.90 - 0.50 * Math.max(0, Math.min(100, root.hist[N - 1 - i])) / 100)
          var px = cx + Math.cos(an) * r, py = cy + Math.sin(an) * r
          if (prev) {
            var age = i / N
            g.beginPath(); g.moveTo(prev[0], prev[1]); g.lineTo(px, py)
            g.strokeStyle = String(Qt.rgba(tone.r, tone.g, tone.b, Math.max(0.04, 1 - age * 1.05)))
            g.lineWidth = 2.4 - age * 1.6; g.lineCap = "round"; g.stroke()
          }
          prev = [px, py]
        }
        var hr = R * (0.90 - 0.50 * Math.max(0, Math.min(100, root.hist[N - 1])) / 100)
        var hx = cx + Math.cos(A0) * hr, hy = cy + Math.sin(A0) * hr
        var grd = g.createRadialGradient(hx, hy, 0, hx, hy, 14)
        grd.addColorStop(0, String(Qt.rgba(tone.r, tone.g, tone.b, 0.9)))
        grd.addColorStop(1, String(Qt.rgba(tone.r, tone.g, tone.b, 0)))
        g.fillStyle = grd; g.beginPath(); g.arc(hx, hy, 14, 0, Math.PI * 2); g.fill()
        g.fillStyle = "#FFFFFF"; g.beginPath(); g.arc(hx, hy, 2.6, 0, Math.PI * 2); g.fill()
      }
      if (root.shock > 0) {
        g.beginPath(); g.lineWidth = 1 + root.shock * 2
        g.strokeStyle = String(Qt.rgba(1, 0.42, 0.42, root.shock * 0.6))
        g.arc(cx, cy, R * (0.3 + (1 - root.shock) * 0.7), 0, Math.PI * 2); g.stroke()
      }
    }
  }

  // ---- sector icons -------------------------------------------------------
  Repeater {
    model: root.slots.length
    delegate: Item {
      id: node
      readonly property string cid: root.slots[index]
      readonly property string st: root.statusById[cid] || "na"
      readonly property bool emphasised: index === root.hoverIndex || index === root.openIndex
        || (root.detailsVisible && (st === "bad" || st === "warn" || cid === root.highlightId))
      readonly property real iconSize: root.half * 0.17
      width: iconSize
      height: iconSize
      x: root.width / 2 + Math.cos(root.slotAngle(index)) * root.half * 0.94 - width / 2
      y: root.height / 2 + Math.sin(root.slotAngle(index)) * root.half * 0.94 - height / 2
      opacity: emphasised ? 1.0 : (root.detailsVisible ? 0.6 : 0.4)
      scale: emphasised ? 1.18 : 1.0
      Behavior on opacity { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
      Behavior on scale { NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }

      Shape {
        anchors.centerIn: parent
        width: 24
        height: 24
        scale: node.iconSize / 24
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
          strokeColor: root.detailsVisible ? PM.tone(node.st) : "#8696AA"
          strokeWidth: 1.6
          fillColor: "transparent"
          capStyle: ShapePath.RoundCap
          joinStyle: ShapePath.RoundJoin
          PathSvg { path: PM.ICONS[node.cid] || "" }
        }
      }
    }
  }

  // ---- centre: padlock and status ----------------------------------------
  Item {
    id: core
    anchors.fill: parent

    SequentialAnimation {
      id: recoil
      NumberAnimation { target: core; property: "x"; to: -root.half * 0.06; duration: 70; easing.type: Easing.OutCubic }
      NumberAnimation { target: core; property: "x"; to: root.half * 0.05; duration: 90; easing.type: Easing.OutCubic }
      NumberAnimation { target: core; property: "x"; to: -root.half * 0.025; duration: 90; easing.type: Easing.OutCubic }
      NumberAnimation { target: core; property: "x"; to: 0; duration: 100; easing.type: Easing.OutCubic }
    }

    Column {
      anchors.centerIn: parent
      spacing: root.half * 0.05

      Shape {
        anchors.horizontalCenter: parent.horizontalCenter
        width: 24
        height: 24
        scale: (root.half * 0.2) / 24
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
          strokeColor: root.haloColor
          strokeWidth: 1.5
          fillColor: "transparent"
          capStyle: ShapePath.RoundCap
          joinStyle: ShapePath.RoundJoin
          PathSvg { path: "M7 11h10a2 2 0 0 1 2 2v5a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2v-5a2 2 0 0 1 2-2z" }
          PathSvg { path: root.haloState === "trusted" ? "M8 11V8a4 4 0 0 1 8 0" : "M8 11V8a4 4 0 0 1 8 0v3" }
          PathSvg { path: "M12 15.2v1.4" }
        }
      }

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: root.t("posture.halo." + (root.haloState === "alert" ? "denied" : root.haloState))
        width: root.half * 1.15
        color: root.haloColor
        font.family: root.fontFamily
        font.pixelSize: Math.max(9, root.half * 0.062)
        font.bold: true
        font.letterSpacing: Math.max(1, root.half * 0.009)
        fontSizeMode: Text.Fit
        minimumPixelSize: 7
        wrapMode: Text.WordWrap
        maximumLineCount: 2
        horizontalAlignment: Text.AlignHCenter
      }

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        visible: root.haloState !== "nophone"
        text: root.t("posture.zone." + root.zoneKey)
        width: root.half * 1.15
        color: "#8696AA"
        font.family: root.fontFamily
        font.pixelSize: Math.max(8, root.half * 0.05)
        font.letterSpacing: Math.max(1, root.half * 0.006)
        fontSizeMode: Text.Fit
        minimumPixelSize: 6
        elide: Text.ElideRight
        horizontalAlignment: Text.AlignHCenter
      }
    }
  }

  // ---- pointer ------------------------------------------------------------
  MouseArea {
    anchors.fill: parent
    hoverEnabled: true
    propagateComposedEvents: true
    cursorShape: root.hoverIndex >= 0 ? Qt.PointingHandCursor : Qt.ArrowCursor
    function hit(mouse) { return PM.hitSector(mouse.x, mouse.y, root.width, root.height, root.slots.length, 0.74, 1.1) }
    onPositionChanged: function(mouse) { root.hoverIndex = hit(mouse) }
    onExited: root.hoverIndex = -1
    onClicked: function(mouse) {
      var k = hit(mouse)
      if (k >= 0) root.sectorClicked(k)
      else mouse.accepted = false
    }
  }
}
