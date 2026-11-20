import QtQuick
import QtQuick.Shapes

// The Proximity Lock mark: a shield (protection) with a symbol inside it, inside a three-arc ring that echoes
// the Presence Halo. No moving shackle, so nothing can deform: the symbol is a keyhole while the phone is not
// verified and a check mark once it is, and it pops when it changes.
// Vector Shapes (no Canvas): crisp at 12..110 px and animated on the GPU at almost no cost.
//
//   mode "static"    ring and shield, no animation (lock screen pill, panel header)
//   mode "verified"  the ring breathes and one bright dot orbits it
//   mode "searching" a short arc sweeps around the ring
//   mode "countdown" about to lock: fast amber pulse
//   mode "off"       plugin disabled: dimmed, with a slash across the shield
//
// `shackleOpen` is kept for compatibility: true = keyhole (not verified), false = check mark (verified).
Item {
  id: root

  property color color: "#22C55E"
  property bool shackleOpen: false
  property string mode: "static"
  property bool animated: true

  implicitWidth: 24
  implicitHeight: 24

  // Under 28 px the ring would shrink the shield to a dot: it is dropped, the shield is drawn larger, and the
  // state is told by a pulse instead.
  readonly property bool compact: Math.min(width, height) < 28
  readonly property bool running: animated && visible && width > 4 && (mode === "verified" || mode === "searching" || mode === "countdown")
  readonly property bool verifiedGlyph: !shackleOpen && mode !== "off"
  readonly property real ringOpacity: mode === "off" ? 0.25 : (mode === "static" ? 0.6 : 1.0)

  property real breathe: 1.0
  SequentialAnimation on breathe {
    running: root.running && (root.mode === "verified" || root.mode === "countdown")
    loops: Animation.Infinite
    NumberAnimation { to: 0.45; duration: root.mode === "countdown" ? 380 : 1700; easing.type: Easing.InOutSine }
    NumberAnimation { to: 1.0; duration: root.mode === "countdown" ? 380 : 1700; easing.type: Easing.InOutSine }
    onRunningChanged: if (!running) root.breathe = 1.0
  }

  // The symbol pops whenever it changes between keyhole and check mark.
  property real pop: 1.0
  onVerifiedGlyphChanged: if (animated) popAnim.restart()
  SequentialAnimation {
    id: popAnim
    NumberAnimation { target: root; property: "pop"; to: 0.35; duration: 90; easing.type: Easing.InCubic }
    NumberAnimation { target: root; property: "pop"; to: 1.0; duration: 320; easing.type: Easing.OutBack; easing.overshoot: 2.2 }
  }

  readonly property real compactPulse: (compact && (mode === "verified" || mode === "countdown" || mode === "searching")) ? (0.62 + 0.38 * breathe) : 1.0

  Item {
    id: art
    width: 24
    height: 24
    anchors.centerIn: parent
    scale: (Math.min(root.width, root.height) / 24) * (root.compact ? 1.32 : 1.0)
    opacity: root.compactPulse

    // ---- ring: three arcs --------------------------------------------------
    Shape {
      anchors.fill: parent
      visible: !root.compact
      opacity: root.ringOpacity * (root.mode === "verified" || root.mode === "countdown" ? (0.35 + 0.65 * root.breathe) : 1.0)
      preferredRendererType: Shape.CurveRenderer
      ShapePath { strokeColor: root.color; strokeWidth: 1.3; fillColor: "transparent"; capStyle: ShapePath.RoundCap; PathAngleArc { centerX: 12; centerY: 12; radiusX: 10.6; radiusY: 10.6; startAngle: -78; sweepAngle: 96 } }
      ShapePath { strokeColor: root.color; strokeWidth: 1.3; fillColor: "transparent"; capStyle: ShapePath.RoundCap; PathAngleArc { centerX: 12; centerY: 12; radiusX: 10.6; radiusY: 10.6; startAngle: 42; sweepAngle: 96 } }
      ShapePath { strokeColor: root.color; strokeWidth: 1.3; fillColor: "transparent"; capStyle: ShapePath.RoundCap; PathAngleArc { centerX: 12; centerY: 12; radiusX: 10.6; radiusY: 10.6; startAngle: 162; sweepAngle: 96 } }
    }

    // ---- verified: one bright dot orbits the ring ---------------------------
    Item {
      anchors.fill: parent
      visible: root.mode === "verified" && !root.compact
      RotationAnimation on rotation { running: root.running && root.mode === "verified"; loops: Animation.Infinite; from: 0; to: 360; duration: 7000 }
      Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath { strokeColor: "transparent"; fillColor: Qt.rgba(root.color.r, root.color.g, root.color.b, 0.3); PathAngleArc { centerX: 12; centerY: 1.4; radiusX: 3.2; radiusY: 3.2; startAngle: 0; sweepAngle: 360 } }
        ShapePath { strokeColor: "transparent"; fillColor: "#FFFFFF"; PathAngleArc { centerX: 12; centerY: 1.4; radiusX: 1.3; radiusY: 1.3; startAngle: 0; sweepAngle: 360 } }
      }
    }

    // ---- searching: a short arc sweeps around ------------------------------
    Item {
      anchors.fill: parent
      visible: root.mode === "searching" && !root.compact
      RotationAnimation on rotation { running: root.running && root.mode === "searching"; loops: Animation.Infinite; from: 0; to: 360; duration: 1500 }
      Shape {
        anchors.fill: parent
        preferredRendererType: Shape.CurveRenderer
        ShapePath { strokeColor: "#FFFFFF"; strokeWidth: 1.9; fillColor: "transparent"; capStyle: ShapePath.RoundCap; PathAngleArc { centerX: 12; centerY: 12; radiusX: 10.6; radiusY: 10.6; startAngle: -100; sweepAngle: 38 } }
      }
    }

    // ---- the shield ---------------------------------------------------------
    Shape {
      anchors.fill: parent
      opacity: root.mode === "off" ? 0.55 : 1.0
      preferredRendererType: Shape.CurveRenderer
      ShapePath {
        strokeColor: root.color
        strokeWidth: root.compact ? 1.9 : 1.7
        fillColor: Qt.rgba(root.color.r, root.color.g, root.color.b, 0.16)
        joinStyle: ShapePath.RoundJoin
        PathSvg { path: "M12 4.4l6 2.1v4.9c0 3.9-2.5 6.6-6 8.3-3.5-1.7-6-4.4-6-8.3V6.5z" }
      }
    }

    // ---- the symbol: keyhole (not verified) or check mark (verified) --------
    Item {
      anchors.fill: parent
      visible: root.mode !== "off"
      scale: root.pop
      transformOrigin: Item.Center
      Shape {
        anchors.fill: parent
        visible: !root.verifiedGlyph
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
          strokeColor: "transparent"
          fillColor: root.color
          PathSvg { path: "M12 9.2a2 2 0 1 0 0 4 2 2 0 0 0 0-4z M11.2 12.6h1.6l.5 3.4h-2.6z" }
        }
      }
      Shape {
        anchors.fill: parent
        visible: root.verifiedGlyph
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
          strokeColor: root.color
          strokeWidth: root.compact ? 2.1 : 1.9
          fillColor: "transparent"
          capStyle: ShapePath.RoundCap
          joinStyle: ShapePath.RoundJoin
          PathSvg { path: "M8.8 12.2l2.4 2.4 4.2-4.6" }
        }
      }
    }

    // ---- off: a slash across the shield -------------------------------------
    Shape {
      anchors.fill: parent
      visible: root.mode === "off"
      preferredRendererType: Shape.CurveRenderer
      ShapePath {
        strokeColor: root.color
        strokeWidth: root.compact ? 2.0 : 1.8
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        PathSvg { path: "M7.4 7.4l9.2 9.2" }
      }
    }
  }
}
