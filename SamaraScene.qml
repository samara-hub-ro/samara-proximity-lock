import QtQuick

// SAMARA. A samara is the winged seed of the maple. It spins down like a tiny helicopter, lands in a puff of
// dust, is covered by soil, sprouts two seed leaves, grows into a maple, hangs out pairs of new samaras, lets
// them go, and one of them falls to start the cycle again.
//
// Drawn procedurally on a Canvas (no images): bark and soil grain, curved branches, individual lobed maple
// leaves swaying in a breeze, veined wings with motion blur. Pure QtQuick, no shell imports.
// It only redraws while `running` and visible, so it costs nothing when hidden.
Item {
  id: root

  property bool running: true
  property real periodSec: 22            // one full cycle
  property real fixedTime: -1            // >= 0 freezes the scene at that second (tests, screenshots)
  property bool reduced: false           // reduced motion: one calm frame of the grown tree
  property int frameMs: 33               // 33 = ~30 fps; use ~66 for a small ambient corner

  implicitWidth: 240
  implicitHeight: 150

  property real clock: 0
  property double lastTick: 0

  Timer {
    interval: root.frameMs
    repeat: true
    running: root.running && root.visible && !root.reduced && root.fixedTime < 0
    onTriggered: {
      var now = Date.now()
      if (root.lastTick > 0) root.clock = (root.clock + (now - root.lastTick) / 1000) % root.periodSec
      root.lastTick = now
      cv.requestPaint()
    }
    onRunningChanged: if (!running) root.lastTick = 0
  }

  onFixedTimeChanged: cv.requestPaint()
  onReducedChanged: cv.requestPaint()
  onWidthChanged: cv.requestPaint()
  onHeightChanged: cv.requestPaint()

  Canvas {
    id: cv
    anchors.fill: parent
    renderTarget: Canvas.Image
    onAvailableChanged: if (available) requestPaint()

    // ---- scene constants (logical 240 x 150) --------------------------------
    readonly property real groundY: 124
    readonly property real trunkX: 112

    // natural palette, as [r, g, b]
    readonly property var cWing: [222, 190, 128]
    readonly property var cWingVein: [150, 112, 62]
    readonly property var cNut: [112, 84, 44]
    readonly property var cBark: [104, 78, 56]
    readonly property var cBarkLight: [158, 124, 92]
    readonly property var cBarkDark: [58, 42, 32]
    readonly property var cSoil: [66, 49, 38]
    readonly property var cSoilLight: [112, 86, 64]
    readonly property var cLeaves: [[62, 130, 56], [86, 156, 62], [120, 184, 74], [46, 104, 52], [150, 200, 90]]

    function clamp(v, a, b) { return Math.max(a, Math.min(b, v)) }
    function ease(p) { p = clamp(p, 0, 1); return p * p * (3 - 2 * p) }
    function rnd(i) { var x = Math.sin(i * 127.1 + 311.7) * 43758.5453; return x - Math.floor(x) }   // stable, 0..1
    function col(c, a) { return "rgba(" + c[0] + "," + c[1] + "," + c[2] + "," + a + ")" }
    function mix(a, b, k) { return [Math.round(a[0] + (b[0] - a[0]) * k), Math.round(a[1] + (b[1] - a[1]) * k), Math.round(a[2] + (b[2] - a[2]) * k)] }

    function ell(ctx, cx, cy, rx, ry, rot) {       // Qt's ellipse() takes a box, so use a transform
      ctx.save()
      ctx.translate(cx, cy)
      ctx.rotate(rot)
      ctx.scale(rx, ry)
      ctx.beginPath()
      ctx.arc(0, 0, 1, 0, Math.PI * 2)
      ctx.restore()
    }

    // ---- one maple leaf: five lobes, a midrib, lit from above ---------------
    readonly property var leafPts: [[0, 0.55], [-0.2, 0.28], [-0.75, 0.22], [-0.42, -0.02], [-0.85, -0.45], [-0.3, -0.42], [0, -1.0],
                                    [0.3, -0.42], [0.85, -0.45], [0.42, -0.02], [0.75, 0.22], [0.2, 0.28]]
    function leaf(ctx, x, y, size, rot, rgb, alpha) {
      if (size < 0.4 || alpha <= 0.02) return
      ctx.save()
      ctx.translate(x, y)
      ctx.rotate(rot)
      ctx.scale(size, size)
      ctx.beginPath()
      ctx.moveTo(leafPts[0][0], leafPts[0][1])
      for (var i = 1; i < leafPts.length; i++) ctx.lineTo(leafPts[i][0], leafPts[i][1])
      ctx.closePath()
      var g = ctx.createLinearGradient(0, -1, 0, 0.55)
      g.addColorStop(0, col(mix(rgb, [255, 255, 210], 0.28), alpha))
      g.addColorStop(1, col(mix(rgb, [10, 30, 10], 0.25), alpha))
      ctx.fillStyle = g
      ctx.fill()
      ctx.beginPath()
      ctx.moveTo(0, 0.55)
      ctx.lineTo(0, -0.85)
      ctx.lineWidth = 0.07
      ctx.strokeStyle = col(mix(rgb, [255, 255, 220], 0.55), 0.55 * alpha)
      ctx.stroke()
      ctx.restore()
    }

    // ---- one samara: veined wing + nut; `spin` turns it like a helicopter blade ----
    function wing(ctx, alpha, k) {
      ctx.beginPath()
      ctx.moveTo(0, -1.7)
      ctx.bezierCurveTo(5, -9.2, 15, -8.2, 21, -3.2)       // thick leading edge, rounded tip
      ctx.bezierCurveTo(16, -0.2, 8, 1.8, 0, 1.6)         // thin trailing edge
      ctx.closePath()
      var g = ctx.createLinearGradient(0, -8, 21, 1)
      g.addColorStop(0, col(mix(cWing, [255, 240, 190], 0.25), 0.9 * alpha * k))
      g.addColorStop(1, col(mix(cWing, cWingVein, 0.35), 0.72 * alpha * k))
      ctx.fillStyle = g
      ctx.fill()
      ctx.lineWidth = 0.45
      ctx.strokeStyle = col(cWingVein, 0.65 * alpha * k)
      for (var v = 0; v < 4; v++) {                          // veins fan out along the wing
        ctx.beginPath()
        ctx.moveTo(1.2, -0.6 + v * 0.55)
        ctx.quadraticCurveTo(8, -5.2 + v * 2.4, 17.5 - v * 1.2, -3.4 + v * 1.9)
        ctx.stroke()
      }
      ctx.beginPath()                                         // darker leading edge
      ctx.moveTo(0.5, -1.6)
      ctx.bezierCurveTo(5, -8.8, 14.5, -7.9, 20.2, -3.2)
      ctx.lineWidth = 0.9
      ctx.strokeStyle = col(cWingVein, 0.8 * alpha * k)
      ctx.stroke()
    }

    function samara(ctx, x, y, spin, tilt, scale, alpha, blur) {
      if (alpha <= 0.01 || scale <= 0.01) return
      var ghosts = blur ? 3 : 0
      for (var gi = ghosts; gi >= 0; gi--) {                  // motion blur: faint copies at earlier angles
        var s = spin - gi * 0.34
        var k = gi === 0 ? 1 : 0.2 / gi
        ctx.save()
        ctx.translate(x, y)
        ctx.rotate(tilt)
        ctx.scale(scale, scale)
        var sx = Math.cos(s)
        ctx.scale(Math.abs(sx) < 0.1 ? 0.1 : sx, 1)
        wing(ctx, alpha, k)
        if (gi === 0) {
          ell(ctx, -1.4, 0, 2.8, 3.4, 0)                      // the nut, ridged
          var ng = ctx.createRadialGradient(-2.2, -1.2, 0.3, -1.4, 0, 3.8)
          ng.addColorStop(0, col(mix(cNut, [200, 160, 100], 0.4), alpha))
          ng.addColorStop(1, col(mix(cNut, [30, 20, 10], 0.3), alpha))
          ctx.fillStyle = ng
          ctx.fill()
          ctx.beginPath()
          ctx.moveTo(-3.2, -0.6)
          ctx.quadraticCurveTo(-1.4, -2, 0.4, -0.6)
          ctx.lineWidth = 0.35
          ctx.strokeStyle = col(cWingVein, 0.7 * alpha)
          ctx.stroke()
        }
        ctx.restore()
      }
    }

    // a pair of samaras joined at the nuts, the way they hang on a maple
    function samaraPair(ctx, x, y, sway, scale, alpha) {
      if (alpha <= 0.02) return
      ctx.save()
      ctx.translate(x, y)
      ctx.rotate(sway)
      ctx.beginPath()
      ctx.moveTo(0, -4)
      ctx.lineTo(0, 0)
      ctx.lineWidth = 0.6
      ctx.strokeStyle = col(cBark, 0.9 * alpha)
      ctx.stroke()
      samara(ctx, 0, 1, 0.15, Math.PI / 2 + 0.45, scale, alpha, false)
      samara(ctx, 0, 1, 0.15, Math.PI / 2 - 0.45, scale * 0.95, alpha, false)
      ctx.restore()
    }

    // ---- ground: soil with grain, pebbles, grass ----------------------------
    function ground(ctx, mound, grass, t) {
      var gy = groundY
      var grd = ctx.createLinearGradient(0, gy - 1, 0, gy + 24)
      grd.addColorStop(0, col(mix(cSoil, cSoilLight, 0.35), 0.95))
      grd.addColorStop(0.5, col(cSoil, 0.8))
      grd.addColorStop(1, col(cSoil, 0))
      ctx.fillStyle = grd
      ctx.fillRect(6, gy, 228, 26)
      for (var i = 0; i < 170; i++) {                          // grain
        var gx = 8 + rnd(i * 3.1) * 224, gyy = gy + 1 + Math.pow(rnd(i * 5.7), 1.4) * 22
        var shade = rnd(i * 9.3)
        ctx.fillStyle = col(mix(cSoil, shade > 0.5 ? cSoilLight : cBarkDark, 0.5 + 0.4 * rnd(i)), 0.5 * (1 - (gyy - gy) / 24))
        ctx.fillRect(gx, gyy, 0.9 + rnd(i * 2.2) * 0.9, 0.7 + rnd(i * 4.4) * 0.6)
      }
      for (var p = 0; p < 7; p++) {                            // pebbles
        var px = 14 + rnd(p * 11.3) * 212, py = gy + 4 + rnd(p * 7.7) * 11
        ell(ctx, px, py, 1.5 + rnd(p) * 1.4, 0.9 + rnd(p * 2) * 0.7, 0)
        ctx.fillStyle = col(mix([108, 100, 92], cSoil, 0.25), 0.7)
        ctx.fill()
        ell(ctx, px - 0.4, py - 0.4, 0.7, 0.3, 0)
        ctx.fillStyle = col([190, 180, 168], 0.35)
        ctx.fill()
      }
      var line = ctx.createLinearGradient(6, 0, 234, 0)         // the surface line, brighter in the middle
      line.addColorStop(0, col(cSoil, 0))
      line.addColorStop(0.5, col(cSoilLight, 0.9))
      line.addColorStop(1, col(cSoil, 0))
      ctx.strokeStyle = line
      ctx.lineWidth = 1
      ctx.beginPath()
      ctx.moveTo(6, gy + 0.5)
      ctx.lineTo(234, gy + 0.5)
      ctx.stroke()
      for (var b = 0; b < 34; b++) {                           // grass, swaying
        var bx = 12 + rnd(b * 6.1) * 216
        if (Math.abs(bx - trunkX) < 7 && mound > 0.1) continue
        var h = (3.5 + rnd(b * 2.9) * 6) * grass
        var lean = Math.sin(t * 1.4 + b * 0.7) * 1.6 + (rnd(b) - 0.5) * 2
        ctx.beginPath()
        ctx.moveTo(bx, gy + 0.5)
        ctx.quadraticCurveTo(bx + lean * 0.4, gy - h * 0.6, bx + lean, gy - h)
        ctx.lineWidth = 0.7
        ctx.strokeStyle = col(mix(cLeaves[0], cLeaves[2], rnd(b * 3)), 0.55 * grass)
        ctx.stroke()
      }
      if (mound > 0) {                                         // the soil heaps over the seed, with grain
        var mh = 8 * mound
        ctx.beginPath()
        ctx.moveTo(trunkX - 15, gy + 0.5)
        ctx.bezierCurveTo(trunkX - 8, gy - mh, trunkX + 8, gy - mh, trunkX + 15, gy + 0.5)
        ctx.closePath()
        var mg = ctx.createLinearGradient(0, gy - mh, 0, gy)
        mg.addColorStop(0, col(mix(cSoil, cSoilLight, 0.45), 1))
        mg.addColorStop(1, col(cSoil, 1))
        ctx.fillStyle = mg
        ctx.fill()
        for (var m = 0; m < 22; m++) {
          var mx = trunkX - 12 + rnd(m * 4.3) * 24, my = gy - rnd(m * 8.1) * mh * 0.8
          ctx.fillStyle = col(rnd(m) > 0.5 ? cSoilLight : cBarkDark, 0.55)
          ctx.fillRect(mx, my, 1, 0.8)
        }
      }
    }

    // ---- the tree ------------------------------------------------------------
    readonly property var lens: [34, 24, 18, 13]
    readonly property var spread: [0, 28, 26, 24]
    readonly property var widths: [5.2, 3.2, 2.0, 1.2]

    function branch(g, x, y, ang, depth, idx, tips, ctx, sway) {
      var start = depth * 0.19, dur = 0.42
      var p = clamp((g - start) / dur, 0, 1)
      if (p <= 0) return
      var len = lens[depth] * (1 + (rnd(idx * 2.3) - 0.5) * 0.3)
      var e = ease(p)
      var a = ang + (depth > 0 ? sway * 0.012 * depth : 0)
      var tx = x + Math.sin(a) * len * e
      var ty = y - Math.cos(a) * len * e
      if (ctx) {
        var bend = (rnd(idx * 5.1) - 0.5) * len * 0.34 * e          // a gentle curve, like a real limb
        var cx = (x + tx) / 2 + Math.cos(a) * bend, cy = (y + ty) / 2 + Math.sin(a) * bend
        var w = widths[depth] * (0.55 + 0.45 * e)
        ctx.beginPath()
        ctx.moveTo(x, y)
        ctx.quadraticCurveTo(cx, cy, tx, ty)
        ctx.lineCap = "round"
        ctx.lineWidth = w
        ctx.strokeStyle = col(cBark, 1)
        ctx.stroke()
        ctx.beginPath()                                                // light edge on the sunny side
        ctx.moveTo(x - w * 0.18, y)
        ctx.quadraticCurveTo(cx - w * 0.18, cy, tx - w * 0.12, ty)
        ctx.lineWidth = Math.max(0.5, w * 0.28)
        ctx.strokeStyle = col(cBarkLight, 0.55)
        ctx.stroke()
        if (depth === 0) {                                             // bark furrows on the trunk
          for (var f = 0; f < 4; f++) {
            ctx.beginPath()
            ctx.moveTo(x + (f - 1.5) * 1.05, y - 1)
            ctx.quadraticCurveTo(cx + (f - 1.5) * 0.7 + (rnd(f * 3) - 0.5), cy, tx + (f - 1.5) * 0.5, ty + 3)
            ctx.lineWidth = 0.4
            ctx.strokeStyle = col(cBarkDark, 0.5)
            ctx.stroke()
          }
        }
      }
      if (depth >= 3) {
        if (tips && p > 0.3) tips.push({ x: tx, y: ty, ang: a, idx: idx, p: p })
        return
      }
      if (p < 0.55) return
      var a1 = a - (spread[depth + 1] + (rnd(idx * 3 + 1) - 0.5) * 12) * Math.PI / 180
      var a2 = a + (spread[depth + 1] + (rnd(idx * 3 + 2) - 0.5) * 12) * Math.PI / 180
      branch(g, tx, ty, a1, depth + 1, idx * 2 + 1, tips, ctx, sway)
      branch(g, tx, ty, a2, depth + 1, idx * 2 + 2, tips, ctx, sway)
      if (depth === 1) branch(g, tx, ty, a + (rnd(idx + 9) - 0.5) * 0.4, depth + 1, idx * 2 + 7, tips, ctx, sway)
    }

    function roots(ctx, g) {
      var k = ease((g - 0.18) / 0.4)
      if (k <= 0) return
      ctx.lineCap = "round"
      for (var i = -2; i <= 2; i++) {
        if (i === 0) continue
        ctx.beginPath()
        ctx.moveTo(trunkX + i * 0.7, groundY - 2)
        ctx.quadraticCurveTo(trunkX + i * 4.5, groundY + 1, trunkX + i * 8.5 * k, groundY + 3.2)
        ctx.lineWidth = 2.2 - Math.abs(i) * 0.5
        ctx.strokeStyle = col(cBark, 0.9)
        ctx.stroke()
      }
    }

    function canopy(ctx, tips, lp, t) {
      var k = ease(lp)
      if (k <= 0 || tips.length === 0) return
      var cx = 0, cy = 0
      for (var q = 0; q < tips.length; q++) { cx += tips[q].x; cy += tips[q].y }
      if (tips.length) { cx /= tips.length; cy /= tips.length }
      var gl = ctx.createRadialGradient(cx, cy, 2, cx, cy, 54)             // soft light behind the crown
      gl.addColorStop(0, col([190, 230, 140], 0.13 * k))
      gl.addColorStop(1, col([190, 230, 140], 0))
      ctx.fillStyle = gl
      ctx.beginPath()
      ctx.arc(cx, cy, 54, 0, Math.PI * 2)
      ctx.fill()
      var n = 0
      for (var i = 0; i < tips.length; i++) {
        var tk = k * ease((tips[i].p - 0.3) / 0.7)                          // leaves follow the twig as it finishes growing
        for (var j = 0; j < 9; j++) {                                      // nine leaves around each twig tip
          var r = (1.5 + rnd(i * 17 + j * 3.3) * 9.5) * tk
          var th = rnd(i * 5 + j * 1.9) * Math.PI * 2
          var lx = tips[i].x + Math.cos(th) * r, ly = tips[i].y + Math.sin(th) * r * 0.8 - 2
          var flutter = Math.sin(t * 1.7 + n * 0.9) * 0.22 + Math.sin(t * 0.8 + i) * 0.1
          var rgb = cLeaves[Math.floor(rnd(n * 2.7) * cLeaves.length)]
          leaf(ctx, lx, ly, (5.4 + rnd(n * 6.1) * 3.4) * tk, (th - Math.PI / 2) * 0.5 + flutter + (rnd(n) - 0.5) * 0.8, rgb, 0.93)
          n++
        }
      }
    }

    // where the seed that starts each cycle lets go of the tree
    function releasePoint() {
      var tips = []
      branch(1, trunkX, groundY, 0, 0, 0, tips, null, 0)
      tips.sort(function(a, b) { return a.x - b.x })
      return tips.length > 0 ? tips[Math.floor(tips.length * 0.75)] : { x: trunkX + 30, y: 50, ang: 0, idx: 0 }
    }

    function sprout(ctx, g, t) {
      var h = 16 * ease(clamp(g / 0.42, 0, 1))
      if (h <= 0.5) return
      var sway = Math.sin(t * 1.9) * 0.8
      ctx.beginPath()
      ctx.moveTo(trunkX, groundY)
      ctx.quadraticCurveTo(trunkX + 2 + sway, groundY - h * 0.55, trunkX + sway * 1.4, groundY - h)
      ctx.lineWidth = 2
      ctx.lineCap = "round"
      ctx.strokeStyle = col(mix(cLeaves[1], cBarkLight, 0.35), 1)
      ctx.stroke()
      var open = ease(clamp((g - 0.04) / 0.14, 0, 1)) * (1 - ease(clamp((g - 0.22) / 0.16, 0, 1)))
      for (var s = -1; s <= 1; s += 2) {                       // two seed leaves unfolding
        ctx.save()
        ctx.translate(trunkX + sway * 1.4, groundY - h)
        ctx.rotate(s * (1.45 - 0.95 * open))
        ell(ctx, 0, -4.2 * open, 1.6 * open, 4.6 * open, 0)
        ctx.fillStyle = col(cLeaves[2], 0.95 * open)
        ctx.fill()
        ctx.restore()
      }
    }

    onPaint: {
      var ctx = getContext("2d")
      ctx.reset()
      ctx.clearRect(0, 0, width, height)
      var S = Math.min(width / 240, height / 150)
      ctx.translate((width - 240 * S) / 2, (height - 150 * S) / 2)
      ctx.scale(S, S)

      var T = root.periodSec
      var t = root.fixedTime >= 0 ? root.fixedTime : root.clock
      if (root.reduced && root.fixedTime < 0) t = T * 0.7
      var k = T / 22
      t = t / k                                  // all timings below are for a 22 s cycle
      var wind = t                               // time for the breeze

      var R = releasePoint()
      var land = { x: trunkX - 2, y: groundY - 2 }
      var FALL = 5.0, SETTLE = 6.2, GROW0 = 6.6, GROW1 = 15.5, SEEDS = 16.0

      var oldAlpha = t < 1.8 ? 1 - ease(t / 1.8) : 0
      var g = t >= GROW0 ? clamp((t - GROW0) / (GROW1 - GROW0), 0, 1) : 0
      var mound = 0
      if (t >= FALL && t < GROW1) mound = ease((t - FALL) / 1.0) * (t < GROW0 + 2.2 ? 1 : 1 - ease((t - GROW0 - 2.2) / 3))
      var grass = 0.55 + 0.45 * ease((t - GROW0) / 4)
      ground(ctx, mound, t < GROW0 ? 0.55 : grass, wind)

      // the tree of the previous cycle fades while the new seed starts to fall
      if (oldAlpha > 0 || g > 0) {
        ctx.save()
        ctx.globalAlpha = oldAlpha > 0 ? oldAlpha : 1
        var gg = oldAlpha > 0 ? 1 : g
        var gust = Math.sin(wind * 0.9) * 2.2
        var tips = []
        roots(ctx, gg)
        branch(gg, trunkX, groundY, 0, 0, 0, tips, ctx, gust)
        if (gg < 0.4) sprout(ctx, gg, wind)
        canopy(ctx, tips, clamp((gg - 0.45) / 0.45, 0, 1), wind)
        ctx.restore()

        if (oldAlpha <= 0 && t >= SEEDS - 0.6) {                // pairs of samaras ripen, then let go
          var sorted = tips.slice().sort(function(a, b) { return a.x - b.x })
          var mainIdx = Math.floor(sorted.length * 0.75)
          for (var q = 0; q < sorted.length; q++) {
            var tp = sorted[q]
            if (q % 2 === 1 && q !== mainIdx) continue
            var isMain = (q === mainIdx)
            var grow = ease((t - (SEEDS - 0.6) - q * 0.12) / 1.3)
            var rel = isMain ? 999 : 17.4 + (q % 5) * 0.6
            if (t < rel) {
              samaraPair(ctx, tp.x, tp.y + 2, Math.sin(wind * 1.6 + q) * 0.12, 0.62 * grow, grow)
            } else {
              var tau = (t - rel) / 3.6
              var fy = tp.y + 2 + (groundY - tp.y) * Math.pow(clamp(tau, 0, 1.3), 1.25)
              var fx = tp.x - 24 * tau + Math.sin(tau * 9 + q) * 7 * (1 - Math.min(1, tau))
              var a = tau < 0.75 ? 1 : 1 - clamp((tau - 0.75) / 0.25, 0, 1)
              if (fy < groundY + 2) samara(ctx, fx, fy, tau * 40 + q, -0.55 + Math.sin(tau * 6 + q) * 0.3, 0.74, a, true)
            }
          }
        }
      }

      // the falling seed, spinning like a helicopter blade, then landing in a puff of dust
      if (t < FALL) {
        var f = clamp(t / FALL, 0, 1)
        var fall = Math.pow(f, 1.12)
        var sy = R.y + 2 + (land.y - R.y - 2) * fall
        var sx0 = R.x + (land.x - R.x) * f + Math.sin(f * 17) * 13 * (1 - f) * (1 - f * 0.4)
        var spinSlow = 1 - ease((f - 0.84) / 0.16)
        var sa = clamp(t / 0.5, 0, 1)
        var low = clamp((sy - (groundY - 30)) / 30, 0, 1)               // a soft shadow grows as it nears the ground
        ell(ctx, sx0, groundY + 1, 6 * low, 1.6 * low, 0)
        ctx.fillStyle = col([10, 8, 6], 0.35 * low)
        ctx.fill()
        samara(ctx, sx0, sy, f * 165 * (0.3 + 0.7 * spinSlow), -0.9 + Math.sin(f * 14) * 0.3 * spinSlow + (1 - spinSlow) * 0.9, 0.85 + 0.4 * f, sa, spinSlow > 0.4)
      } else if (t < GROW0 + 1.6) {
        var cover = 1 - ease((t - SETTLE) / 1.6)
        samara(ctx, land.x, land.y, 0.4, 0.05, 1.25, clamp(cover, 0, 1), false)
        var dustT = (t - FALL) / 1.1                                    // dust grains kicked up on landing
        if (dustT > 0 && dustT < 1) {
          for (var d = 0; d < 9; d++) {
            var dx = land.x + (rnd(d * 4.1) - 0.5) * 22 * dustT, dy = groundY - 1 - Math.sin(dustT * Math.PI) * (3 + rnd(d * 2.6) * 7)
            ctx.fillStyle = col(cSoilLight, 0.6 * (1 - dustT))
            ctx.fillRect(dx, dy, 1.1, 1.1)
          }
        }
      }
    }
  }
}
