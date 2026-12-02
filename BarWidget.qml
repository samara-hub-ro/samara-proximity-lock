import QtQuick
import qs.Ui
import qs.Commons as Commons
import "Bridge.js" as Bridge
import "ProximityModel.js" as ProximityModel

BarWidget {
  id: root
  moduleName: "samara-hub-ro.proximity-lock"

  PluginTranslations {
    id: strings
    overrideLanguage: root.lockSettings && root.lockSettings.language ? String(root.lockSettings.language) : "ro"
  }

  property var api: Bridge.current()
  property var unsubscribe: null

  Component.onCompleted: {
    api = Bridge.current()
    unsubscribe = Bridge.subscribe(function(nextApi) {
      root.api = nextApi
    })
  }

  Component.onDestruction: {
    if (typeof unsubscribe === "function") unsubscribe()
  }

  readonly property var enrolled: api && api.enrolled ? api.enrolled : null
  readonly property var lockSettings: api && api.settings ? api.settings : ({})
  readonly property bool pluginEnabled: !lockSettings || lockSettings.enabled !== false
  readonly property bool hasEnrolled: !!(enrolled && enrolled.address)
  readonly property bool adapterPowered: !api || api.adapterPowered !== false
  readonly property bool cryptoVerified: !!(enrolled && enrolled.cryptoVerified)
  readonly property bool smartPaused: !!(api && api.smartPaused)
  readonly property int graceSec: api && typeof api.graceRemainingSec === "number" ? api.graceRemainingSec : 0
  readonly property int signalPct: api && typeof api.smoothedSignal === "number" ? api.smoothedSignal : 0
  readonly property string proxZone: api && api.proximityZone ? String(api.proximityZone) : "disconnected"
  readonly property bool autoLockOn: !lockSettings || lockSettings.autoLock !== false
  readonly property bool fidoPresent: !!(api && api.fidoPresent)
  readonly property string fidoDeviceName: ProximityModel.safeText((api && api.fidoDeviceName) || "FIDO2", 28)

  // Green = enabled, amber = about to lock, red = disabled. The state itself is told by the animation.
  readonly property color padlockColor: !pluginEnabled ? "#EF4444" : (graceSec > 0 ? "#FFB454" : "#22C55E")
  readonly property string markMode: {
    if (!pluginEnabled) return "off"
    if (graceSec > 0) return "countdown"
    if (cryptoVerified && !smartPaused) return "verified"
    if (hasEnrolled && adapterPowered) return "searching"
    return "static"
  }

  readonly property bool isDimmed: false

  readonly property string statusLine: {
    if (!pluginEnabled) return strings.t("status.disabled")
    if (!adapterPowered) return strings.t("status.btOff")
    if (!hasEnrolled) return strings.t("status.unconfigured")
    if (graceSec > 0) return strings.t("status.countdown").arg(graceSec)
    if (smartPaused) return strings.t("status.smartPause")
    if (!autoLockOn) return strings.t("status.autoLockOff")
    if (cryptoVerified) return strings.t("status.secured") + " (" + signalPct + "%)"
    return strings.t("status.disconnected")
  }

  readonly property string fidoLine: {
    return "FIDO2: " + (fidoPresent ? (strings.t("fido.inserted") + " (" + fidoDeviceName + ")") : strings.t("fido.notInserted"))
  }

  readonly property string fullTooltip: {
    var hint = strings.t("tooltip.toggleHint")
    if (!hasEnrolled) return "Proximity Lock — " + statusLine + "\n" + fidoLine + "\n" + hint
    var devName = ProximityModel.safeText(enrolled.name || enrolled.address, 32)
    return "Proximity Lock — " + devName + "\n" + statusLine + "\n" + fidoLine + "\n" + hint
  }

  Component {
    id: padlockMark

    BrandMark {
      color: root.padlockColor
      shackleOpen: !root.pluginEnabled || !root.cryptoVerified || root.smartPaused || root.graceSec > 0
      mode: root.markMode
      animated: !(root.lockSettings && root.lockSettings.reduceMotion === true)
    }
  }

  implicitWidth: btn.implicitWidth
  implicitHeight: btn.implicitHeight

  BarIconButton {
    id: btn
    anchors.fill: parent
    bar: root.bar
    iconComponent: padlockMark
    labelText: (root.pluginEnabled && root.graceSec > 0) ? (root.graceSec + "s") : ""
    foreground: root.padlockColor
    dimmed: root.isDimmed
    tooltipText: root.fullTooltip
    onPressed: function(pressedButton) {
      if (pressedButton === Qt.RightButton || pressedButton === Qt.MiddleButton) {
        if (root.api && typeof root.api.toggleEnabled === "function") {
          root.api.toggleEnabled()
        } else if (root.api && typeof root.api.setSetting === "function") {
          root.api.setSetting("enabled", String(!root.pluginEnabled))
        }
        return
      }
      if (root.bar) root.bar.run("omarchy-shell shell toggle samara-hub-ro.proximity-lock '{}'")
    }
  }
}
