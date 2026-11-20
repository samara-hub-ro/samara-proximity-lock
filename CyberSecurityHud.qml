import QtQuick
import qs.Commons
import qs.Commons as Commons

Item {
  id: root

  property bool active: true
  property bool btEnrolled: false
  property bool btConnected: false
  property bool btCryptoVerified: false
  property int btSignalPercent: 0
  property string btDeviceName: ""
  property string btDeviceMac: ""
  property int failedAttempts: 0
  property bool fidoPresent: false
  property bool fidoCanUnlock: false
  property bool fidoUnlockAnimating: false
  property real fidoInsertedFlash: 0.0
  property real fidoUnlockBurst: 0.0

  property real phase: 0.0

  readonly property color primaryColor: {
    if (root.failedAttempts > 0) return "#EF4444"
    if (root.fidoUnlockAnimating || root.fidoCanUnlock || root.btCryptoVerified) return "#10B981"
    return "#06B6D4"
  }

  readonly property color secondaryColor: {
    if (root.failedAttempts > 0) return "#F97316"
    if (root.fidoUnlockAnimating || root.fidoCanUnlock || root.btCryptoVerified) return "#06B6D4"
    return "#3B82F6"
  }

  Timer {
    id: animTimer
    interval: 36
    repeat: true
    running: root.visible && root.active
    onTriggered: {
      var speed = root.fidoUnlockAnimating ? 0.072 : (root.failedAttempts > 0 ? 0.042 : (root.fidoCanUnlock ? 0.028 : 0.022))
      root.phase = (root.phase + speed) % (Math.PI * 200)
      hudCanvas.requestPaint()
    }
  }

  onVisibleChanged: if (visible) hudCanvas.requestPaint()
  onFailedAttemptsChanged: hudCanvas.requestPaint()
  onBtCryptoVerifiedChanged: hudCanvas.requestPaint()
  onFidoCanUnlockChanged: hudCanvas.requestPaint()
  onFidoUnlockAnimatingChanged: hudCanvas.requestPaint()
  onFidoInsertedFlashChanged: hudCanvas.requestPaint()
  onFidoUnlockBurstChanged: hudCanvas.requestPaint()

  Canvas {
    id: hudCanvas
    anchors.fill: parent
    antialiasing: true
    renderStrategy: Canvas.Cooperative

    onPaint: {
      var ctx = getContext("2d")
      if (!ctx) return
      ctx.reset()
      ctx.clearRect(0, 0, width, height)

      var w = width
      var h = height
      if (w < 100 || h < 100) return

      var cx = w * 0.5
      var cy = h * 0.5
      var minDim = Math.min(w, h)
      var baseR = Math.min(360, minDim * 0.36)
      var p = root.phase

      var cMain = root.failedAttempts > 0
        ? [239, 68, 68]
        : ((root.fidoUnlockAnimating || root.fidoCanUnlock || root.btCryptoVerified) ? [16, 185, 129] : [6, 182, 212])
      var cSec = root.failedAttempts > 0 ? [249, 115, 22] : [6, 182, 212]

      function rgba(rgb, a) {
        return "rgba(" + rgb[0] + "," + rgb[1] + "," + rgb[2] + "," + a.toFixed(3) + ")"
      }

      // ---- 1. Subtle Radial Cyber Vignette Glow ----------------------------
      var grad = ctx.createRadialGradient(cx, cy, baseR * 0.15, cx, cy, baseR * 1.45)
      grad.addColorStop(0.0, rgba(cMain, 0.11))
      grad.addColorStop(0.55, rgba(cSec, 0.05))
      grad.addColorStop(1.0, "rgba(0,0,0,0)")
      ctx.fillStyle = grad
      ctx.beginPath()
      ctx.arc(cx, cy, baseR * 1.45, 0, Math.PI * 2)
      ctx.fill()

      // ---- 2. Outer Segmented Telemetry Ring (72 ticks) --------------------
      var rOuter = baseR * 1.12
      ctx.save()
      ctx.translate(cx, cy)
      ctx.rotate(p * 0.18)
      for (var i = 0; i < 72; i++) {
        var ang = (i / 72) * Math.PI * 2
        var isMajor = (i % 6 === 0)
        var len = isMajor ? 10 : 5
        ctx.strokeStyle = rgba(cMain, isMajor ? 0.42 : 0.18)
        ctx.lineWidth = isMajor ? 1.8 : 1.0
        ctx.beginPath()
        ctx.moveTo(Math.cos(ang) * (rOuter - len), Math.sin(ang) * (rOuter - len))
        ctx.lineTo(Math.cos(ang) * rOuter, Math.sin(ang) * rOuter)
        ctx.stroke()
      }
      ctx.restore()

      // ---- 3. Counter-Rotating Cryptographic Arcs --------------------------
      var rMid = baseR * 0.96
      ctx.save()
      ctx.translate(cx, cy)
      ctx.rotate(-p * 0.32)
      ctx.strokeStyle = rgba(cSec, 0.32)
      ctx.lineWidth = 1.6
      for (var a = 0; a < 4; a++) {
        var startA = a * (Math.PI * 0.5) + 0.12
        var endA = startA + Math.PI * 0.34
        ctx.beginPath()
        ctx.arc(0, 0, rMid, startA, endA)
        ctx.stroke()
      }
      ctx.restore()

      // ---- 4. Hexagonal Cyber Shield Frame ---------------------------------
      var rHex = baseR * 0.82
      ctx.save()
      ctx.translate(cx, cy)
      ctx.rotate(p * 0.12)
      ctx.strokeStyle = rgba(cMain, 0.22)
      ctx.lineWidth = 1.2
      ctx.beginPath()
      for (var hIdx = 0; hIdx < 6; hIdx++) {
        var hAng = (hIdx / 6) * Math.PI * 2 - Math.PI / 6
        var hx = Math.cos(hAng) * rHex
        var hy = Math.sin(hAng) * rHex
        if (hIdx === 0) ctx.moveTo(hx, hy)
        else ctx.lineTo(hx, hy)
      }
      ctx.closePath()
      ctx.stroke()
      ctx.restore()

      // ---- 5. Rotating Radar Sweep Sector ----------------------------------
      var sweepAngle = p * 1.15
      var rSweep = baseR * 1.05
      var slices = 18
      var sectorSpan = 0.68
      for (var s = 0; s < slices; s++) {
        var frac = (s + 1) / slices
        var a0 = sweepAngle - sectorSpan * (1 - s / slices)
        var a1 = sweepAngle - sectorSpan * (1 - (s + 1) / slices)
        ctx.fillStyle = rgba(cMain, frac * 0.14)
        ctx.beginPath()
        ctx.moveTo(cx, cy)
        ctx.arc(cx, cy, rSweep, a0, a1)
        ctx.closePath()
        ctx.fill()
      }

      // Leading laser line of the radar sweep
      ctx.strokeStyle = rgba(cMain, 0.65)
      ctx.lineWidth = 1.8
      ctx.beginPath()
      ctx.moveTo(cx + Math.cos(sweepAngle) * (baseR * 0.32), cy + Math.sin(sweepAngle) * (baseR * 0.32))
      ctx.lineTo(cx + Math.cos(sweepAngle) * rSweep, cy + Math.sin(sweepAngle) * rSweep)
      ctx.stroke()

      // ---- 6. Constellation Security Nodes & Mesh Links --------------------
      var nodeCount = 12
      var nodes = []
      for (var n = 0; n < nodeCount; n++) {
        var baseAng = (n / nodeCount) * Math.PI * 2 + p * 0.15 * (n % 2 === 0 ? 1 : -0.7)
        var rad = baseR * (0.68 + 0.24 * Math.sin(p * 0.4 + n * 1.7))
        var nx = cx + Math.cos(baseAng) * rad
        var ny = cy + Math.sin(baseAng) * rad
        var diff = Math.abs(Math.atan2(Math.sin(sweepAngle - baseAng), Math.cos(sweepAngle - baseAng)))
        var glow = Math.max(0, 1.0 - diff / 0.85)
        nodes.push({ x: nx, y: ny, glow: glow })
      }

      // Connect nearby orbital nodes
      for (var i1 = 0; i1 < nodes.length; i1++) {
        var n1 = nodes[i1]
        var n2 = nodes[(i1 + 1) % nodes.length]
        var n3 = nodes[(i1 + 2) % nodes.length]
        ctx.strokeStyle = rgba(cSec, 0.12 + 0.18 * Math.max(n1.glow, n2.glow))
        ctx.lineWidth = 1.0
        ctx.beginPath()
        ctx.moveTo(n1.x, n1.y)
        ctx.lineTo(n2.x, n2.y)
        ctx.stroke()

        if (i1 % 2 === 0) {
          ctx.strokeStyle = rgba(cMain, 0.08 + 0.12 * Math.max(n1.glow, n3.glow))
          ctx.beginPath()
          ctx.moveTo(n1.x, n1.y)
          ctx.lineTo(n3.x, n3.y)
          ctx.stroke()
        }
      }

      // Draw each orbital node
      for (var k = 0; k < nodes.length; k++) {
        var nd = nodes[k]
        var nr = 2.6 + nd.glow * 2.8
        ctx.fillStyle = rgba(cMain, 0.35 + nd.glow * 0.65)
        ctx.beginPath()
        ctx.arc(nd.x, nd.y, nr, 0, Math.PI * 2)
        ctx.fill()

        if (nd.glow > 0.25) {
          ctx.strokeStyle = rgba(cMain, nd.glow * 0.5)
          ctx.lineWidth = 1.2
          ctx.beginPath()
          ctx.arc(nd.x, nd.y, nr + 4.5, 0, Math.PI * 2)
          ctx.stroke()
        }
      }

      // ---- 7. Inner Core Protection Ring & Crosshairs ----------------------
      var rInner = baseR * 0.58 + Math.sin(p * 1.4) * 3
      ctx.strokeStyle = rgba(cMain, 0.28)
      ctx.lineWidth = 1.4
      ctx.beginPath()
      ctx.arc(cx, cy, rInner, 0, Math.PI * 2)
      ctx.stroke()

      // Subtle corner brackets around the center authentication zone
      var bw = Math.min(260, w * 0.22)
      var bh = 95
      var bl = 18
      ctx.strokeStyle = rgba(cMain, 0.45)
      ctx.lineWidth = 2.0
      var corners = [
        [cx - bw, cy - bh, 1, 1],
        [cx + bw, cy - bh, -1, 1],
        [cx - bw, cy + bh, 1, -1],
        [cx + bw, cy + bh, -1, -1]
      ]
      for (var cIdx = 0; cIdx < corners.length; cIdx++) {
        var corner = corners[cIdx]
        var bx = corner[0]
        var by = corner[1]
        var dx = corner[2]
        var dy = corner[3]
        ctx.beginPath()
        ctx.moveTo(bx + dx * bl, by)
        ctx.lineTo(bx, by)
        ctx.lineTo(bx, by + dy * bl)
        ctx.stroke()
      }

      // ---- 8. FIDO2 Hardware Key Insertion & Touch-Unlock Shockwave Rings --
      if (root.fidoPresent && root.fidoCanUnlock) {
        var fidoBreath = 0.5 + 0.5 * Math.sin(p * 2.4)
        var rFidoRing = baseR * (0.44 + fidoBreath * 0.04)
        ctx.strokeStyle = rgba([16, 185, 129], 0.22 + fidoBreath * 0.28)
        ctx.lineWidth = 1.8
        ctx.beginPath()
        ctx.arc(cx, cy, rFidoRing, 0, Math.PI * 2)
        ctx.stroke()
      }

      if (root.fidoInsertedFlash > 0.01) {
        var fProg = 1.0 - root.fidoInsertedFlash
        var rWave1 = baseR * (0.35 + fProg * 0.85)
        var rWave2 = baseR * (0.20 + fProg * 0.62)
        ctx.strokeStyle = rgba([16, 185, 129], root.fidoInsertedFlash * 0.85)
        ctx.lineWidth = 2.6
        ctx.beginPath()
        ctx.arc(cx, cy, rWave1, 0, Math.PI * 2)
        ctx.stroke()

        ctx.strokeStyle = rgba([34, 211, 238], root.fidoInsertedFlash * 0.65)
        ctx.lineWidth = 1.8
        ctx.beginPath()
        ctx.arc(cx, cy, rWave2, 0, Math.PI * 2)
        ctx.stroke()
      }

      if (root.fidoUnlockBurst > 0.01) {
        var uProg = root.fidoUnlockBurst
        var rBurst1 = baseR * (0.28 + uProg * 1.15)
        var rBurst2 = baseR * (0.18 + uProg * 0.85)
        var burstAlpha = Math.max(0, 1.0 - uProg * 0.75)

        var burstGrad = ctx.createRadialGradient(cx, cy, baseR * 0.05, cx, cy, rBurst1)
        burstGrad.addColorStop(0.0, rgba([16, 185, 129], 0.28 * burstAlpha))
        burstGrad.addColorStop(0.5, rgba([6, 182, 212], 0.14 * burstAlpha))
        burstGrad.addColorStop(1.0, "rgba(0,0,0,0)")
        ctx.fillStyle = burstGrad
        ctx.beginPath()
        ctx.arc(cx, cy, rBurst1, 0, Math.PI * 2)
        ctx.fill()

        ctx.strokeStyle = rgba([16, 185, 129], 0.92 * burstAlpha)
        ctx.lineWidth = 3.2
        ctx.beginPath()
        ctx.arc(cx, cy, rBurst1, 0, Math.PI * 2)
        ctx.stroke()

        ctx.strokeStyle = rgba([167, 243, 208], 0.78 * burstAlpha)
        ctx.lineWidth = 2.2
        ctx.beginPath()
        ctx.arc(cx, cy, rBurst2, 0, Math.PI * 2)
        ctx.stroke()
      }
    }
  }

  // ---- Left & Right Telemetry Readouts (PlainText) -------------------------
  Column {
    anchors.left: parent.left
    anchors.leftMargin: 36
    anchors.bottom: parent.bottom
    anchors.bottomMargin: 32
    spacing: 4
    opacity: 0.78

    Text {
      textFormat: Text.PlainText
      text: "PROXIMITY LOCK // CYBER SHIELD v1.1"
      color: root.primaryColor
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.bold: true
    }

    Text {
      textFormat: Text.PlainText
      text: root.btCryptoVerified
        ? ("HCI LINK: AUTH+ENCRYPT (0x0006) • SIGNAL " + root.btSignalPercent + "%")
        : (root.btEnrolled ? "HCI LINK: SCANNING BLUETOOTH PERIMETER..." : "HCI LINK: STANDBY")
      color: Commons.Color.lock.text
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
  }

  Column {
    anchors.right: parent.right
    anchors.rightMargin: 36
    anchors.bottom: parent.bottom
    anchors.bottomMargin: 32
    spacing: 4
    opacity: 0.78

    Text {
      anchors.right: parent.right
      textFormat: Text.PlainText
      text: root.failedAttempts > 0
        ? ("INTRUSION MONITOR // " + root.failedAttempts + " FAILED ATTEMPT(S) LOGGED")
        : "INTRUSION MONITOR // ARMED & LOGGING"
      color: root.failedAttempts > 0 ? "#EF4444" : root.primaryColor
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      font.bold: true
    }

    Text {
      anchors.right: parent.right
      textFormat: Text.PlainText
      text: "SHA-256 DEVICE GUARD • AUDIT LOG ACTIVE"
      color: Commons.Color.lock.text
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
    }
  }
}
