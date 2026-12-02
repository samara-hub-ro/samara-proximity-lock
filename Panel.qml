import QtQuick
import QtQuick.Controls
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Ui
import qs.Commons
import qs.Commons as Commons
import "Bridge.js" as Bridge
import "ProximityModel.js" as ProximityModel

Item {
  id: root

  PluginTranslations {
    id: strings
    overrideLanguage: root.settings && root.settings.language ? String(root.settings.language) : "ro"
  }

  property var shell: null
  property var manifest: null
  property var service: null

  property var api: Bridge.current()
  property var unsubscribe: null
  property var fallbackState: null

  readonly property string pluginDir: {
    var dir = manifest && manifest.__sourceDir ? String(manifest.__sourceDir) : ""
    if (dir === "") dir = String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "")
    return dir.replace(/\/$/, "")
  }
  readonly property string btHelperBin: pluginDir + "/bin/proximity-lock-bt"

  Component.onCompleted: {
    api = Bridge.current()
    unsubscribe = Bridge.subscribe(function(nextApi) {
      root.api = nextApi
    })
  }

  Component.onDestruction: {
    if (typeof unsubscribe === "function") unsubscribe()
  }

  function open(payloadJson) {
    window.visible = true
    panelTab = "presence"
    journalCheck = null
    triggerRefresh()
    Qt.callLater(function() {
      if (keyCatcher) keyCatcher.forceActiveFocus()
    })
  }

  function close() {
    window.visible = false
  }

  function requestClose() {
    if (shell && typeof shell.hide === "function") shell.hide("samara-hub-ro.proximity-lock")
    else window.visible = false
  }

  function triggerRefresh() {
    if (api && typeof api.refresh === "function") {
      api.refresh()
    } else if (!fallbackProc.running) {
      fallbackProc.command = [root.btHelperBin, "status"]
      fallbackProc.running = true
    }
  }

  function invokeEnroll(mac) {
    var cleanMac = String(mac || "")
    if (api && typeof api.enrollDevice === "function") {
      api.enrollDevice(cleanMac)
    } else if (!fallbackProc.running) {
      fallbackProc.command = [root.btHelperBin, "enroll", cleanMac]
      fallbackProc.running = true
    }
  }

  function invokeUnenroll() {
    if (api && typeof api.unenrollDevice === "function") {
      api.unenrollDevice()
    } else if (!fallbackProc.running) {
      fallbackProc.command = [root.btHelperBin, "unenroll"]
      fallbackProc.running = true
    }
  }

  function invokeSetSetting(key, val) {
    if (api && typeof api.setSetting === "function") {
      api.setSetting(String(key), String(val))
    } else if (!fallbackProc.running) {
      fallbackProc.command = [root.btHelperBin, "set", String(key), String(val)]
      fallbackProc.running = true
    }
  }

  function invokeToggleEnabled() {
    if (api && typeof api.toggleEnabled === "function") {
      api.toggleEnabled()
    } else if (!fallbackProc.running) {
      fallbackProc.command = [root.btHelperBin, "toggle"]
      fallbackProc.running = true
    }
  }

  function invokeReconnect() {
    if (api && typeof api.reconnectNow === "function") {
      api.reconnectNow()
    } else if (!fallbackProc.running) {
      fallbackProc.command = [root.btHelperBin, "reconnect"]
      fallbackProc.running = true
    }
  }

  function invokeLockNow() {
    requestClose()
    if (api && typeof api.lockNow === "function") {
      api.lockNow()
    } else {
      Quickshell.execDetached(["omarchy", "system", "lock"])
    }
  }

  function invokeOpenBluetooth() {
    requestClose()
    if (api && typeof api.openBluetoothPanel === "function") {
      api.openBluetoothPanel()
    } else {
      Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omarchy.bluetooth", "{}"])
    }
  }

  function invokeResumeSmartPause() {
    if (api && typeof api.resumeSmartPause === "function") {
      api.resumeSmartPause()
    }
  }

  function invokeClearIntruders() {
    if (api && typeof api.clearIntruders === "function") {
      api.clearIntruders()
    } else if (!fallbackProc.running) {
      fallbackProc.command = [root.btHelperBin, "clear-intruders"]
      fallbackProc.running = true
    }
  }

  Process {
    id: fallbackProc
    command: [root.btHelperBin, "status"]
    stdout: StdioCollector { id: fallbackStdout; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        try {
          root.fallbackState = JSON.parse(String(fallbackStdout.text || ""))
        } catch (e) {}
      }
    }
  }

  // ---- Effective State Properties -----------------------------------------
  readonly property var activeSource: api ? api : fallbackState
  readonly property bool adapterPowered: !activeSource || (activeSource.adapter ? activeSource.adapter.powered !== false : activeSource.adapterPowered !== false)
  readonly property var enrolled: activeSource && activeSource.enrolled ? activeSource.enrolled : null
  readonly property bool hasEnrolled: !!(enrolled && enrolled.address)
  readonly property bool isConnected: !!(enrolled && enrolled.connected)
  readonly property bool isCryptoVerified: !!(enrolled && enrolled.cryptoVerified)
  readonly property var pairedList: activeSource && Array.isArray(activeSource.pairedDevices) ? activeSource.pairedDevices.slice(0, 16) : []
  readonly property var settings: activeSource && activeSource.settings ? activeSource.settings : ({
    enabled: true,
    autoLock: true,
    autoUnlock: false,
    distanceLock: true,
    graceSeconds: 5,
    distancePreset: "far",
    notifications: true,
    cyberHud: true,
    lockScreenTimeoutSec: 3600,
    weatherCity: "București",
    language: "ro",
    fidoEnabled: true,
    fidoLockOnUnplug: true,
    fidoRequirePhone: false
  })
  readonly property bool pluginEnabled: !settings || settings.enabled !== false
  readonly property var fido2: activeSource && activeSource.fido2 ? activeSource.fido2 : null
  readonly property bool fidoPresent: api && typeof api.fidoPresent === "boolean" ? api.fidoPresent : !!(fido2 && fido2.present)
  readonly property string fidoDeviceName: ProximityModel.safeText((api && api.fidoDeviceName) || (fido2 && fido2.deviceName) || "YubiKey FIDO2", 36)
  readonly property string fidoVendorProduct: ProximityModel.safeText((api && api.fidoVendorProduct) || (fido2 && fido2.vendorProduct) || "", 16)
  readonly property string fidoDevicePath: ProximityModel.safeText((api && api.fidoDevicePath) || (fido2 && fido2.devicePath) || "", 24)
  readonly property bool fidoConfigured: api && typeof api.fidoConfigured === "boolean" ? api.fidoConfigured : !!(fido2 && fido2.configured)
  readonly property bool fidoBlockedByPhone: api && typeof api.fidoBlockedByPhone === "boolean"
    ? api.fidoBlockedByPhone
    : (fidoPresent && settings.fidoRequirePhone === true && !isCryptoVerified)
  readonly property string fidoHardwareMeta: {
    var parts = []
    if (fidoVendorProduct !== "") parts.push(fidoVendorProduct)
    if (fidoDevicePath !== "") parts.push(fidoDevicePath)
    return parts.length > 0 ? parts.join(" • ") : "USB HID FIDO2"
  }
  readonly property var intruders: activeSource && Array.isArray(activeSource.intruders) ? activeSource.intruders.slice(0, 20) : []
  readonly property int signalPct: {
    if (api && typeof api.smoothedSignal === "number") return api.smoothedSignal
    if (enrolled && typeof enrolled.signalPercent === "number") return enrolled.signalPercent
    return 0
  }
  readonly property string proxZone: {
    if (api && api.proximityZone) return String(api.proximityZone)
    if (enrolled && enrolled.proximityZone) return String(enrolled.proximityZone)
    return "disconnected"
  }
  readonly property int graceSec: api && typeof api.graceRemainingSec === "number" ? api.graceRemainingSec : 0
  readonly property bool smartPaused: !!(api && api.smartPaused)
  readonly property var logs: api && Array.isArray(api.activityLog) ? api.activityLog.slice(0, 6) : []

  readonly property string zoneLabel: {
    if (!isConnected) return strings.t("zone.disconnected")
    if (proxZone === "near") return strings.t("zone.near")
    if (proxZone === "medium") return strings.t("zone.medium")
    if (proxZone === "far") return strings.t("zone.far")
    return strings.t("zone.very_far")
  }

  readonly property string statusBadgeText: {
    if (!pluginEnabled) return strings.t("status.disabled")
    if (!adapterPowered) return strings.t("status.btOff")
    if (!hasEnrolled) return strings.t("status.unconfigured")
    if (graceSec > 0) return strings.t("status.countdown").arg(graceSec)
    if (smartPaused) return strings.t("status.smartPause")
    if (settings.autoLock === false) return strings.t("status.autoLockOff")
    if (isCryptoVerified) return strings.t("status.secured")
    return strings.t("status.disconnected")
  }

  readonly property color statusBadgeColor: {
    if (!pluginEnabled) return Qt.darker(Commons.Color.foreground, 1.4)
    if (!adapterPowered || graceSec > 0) return Commons.Color.urgent
    if (isCryptoVerified && !smartPaused) return Commons.Color.accent
    return Qt.darker(Commons.Color.foreground, 1.4)
  }

  function formatLogEntry(item) {
    if (!item || !item.key) return ""
    var k = String(item.key)
    var a1 = ProximityModel.safeText(item.arg1, 32)
    var a2 = ProximityModel.safeText(item.arg2, 32)
    var tpl = String(strings.t(k) || "")
    if (tpl.indexOf("%1") !== -1) tpl = tpl.arg(a1)
    if (tpl.indexOf("%2") !== -1) tpl = tpl.arg(a2)
    return tpl
  }

  // ---- Theme Shortcuts ----------------------------------------------------
  readonly property color foreground: Commons.Color.foreground
  readonly property color background: Commons.Color.background
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: Commons.Color.urgent
  readonly property color dim: Qt.darker(Commons.Color.foreground, 1.45)
  readonly property color cardSurface: Qt.rgba(Commons.Color.foreground.r, Commons.Color.foreground.g, Commons.Color.foreground.b, 0.06)
  readonly property color cardBorder: Qt.rgba(Commons.Color.foreground.r, Commons.Color.foreground.g, Commons.Color.foreground.b, 0.14)
  readonly property string fontFamily: Style.font.family

  Timer {
    interval: 2500
    repeat: true
    running: window.visible
    onTriggered: root.triggerRefresh()
  }

  // ---- Panel v2: pages, extra data, theme --------------------------------------
  property string panelTab: "presence"
  property var postureData: null
  property var journalEvents: []
  property var journalCheck: null
  property var evidenceInfo: ({ tool: "", cameras: 0, device: "" })
  property bool baselineAccepted: false

  // Our own dark surface and brand accent, so the panel looks the same on every Omarchy theme.
  readonly property var th: ({
    fg: "#E8EEF6", dim: "#8696AA", faint: "#5D6F84", card: "#101824", border: "#1B2A3B",
    accent: Qt.color("#5EE6B8"), urgent: Qt.color("#FF6B6B"), warn: Qt.color("#FFB454"),
    font: Style.font.family, caption: Style.font.caption, body: Style.font.body, heading: Style.font.heading
  })
  readonly property color markStatusColor: {
    if (!pluginEnabled) return Qt.color("#FF6B6B")
    if (!adapterPowered || graceSec > 0) return Qt.color("#FFB454")
    if (isCryptoVerified && !smartPaused) return Qt.color("#5EE6B8")
    return Qt.color("#8696AA")
  }
  readonly property string markMode: {
    if (!pluginEnabled) return "off"
    if (graceSec > 0) return "countdown"
    if (isCryptoVerified && !smartPaused) return "verified"
    if (hasEnrolled && adapterPowered) return "searching"
    return "static"
  }

  function selectTab(id) {
    panelTab = String(id)
    if (panelTab === "security") refreshPosture()
    if (panelTab === "journal") { refreshJournal(); refreshEvidenceInfo() }
  }
  function refreshPosture() { if (!postureProc.running) postureProc.running = true }
  function refreshJournal() { if (!journalProc.running) journalProc.running = true }
  function refreshEvidenceInfo() { if (!evidenceProc.running) evidenceProc.running = true }
  function invokeVerifyJournal() { if (!verifyProc.running) verifyProc.running = true }
  function invokeAcceptBaseline() { if (!acceptProc.running) acceptProc.running = true }

  Process {
    id: postureProc
    command: [root.btHelperBin, "posture"]
    stdout: StdioCollector { id: postureOut; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) return
      try { root.postureData = JSON.parse(String(postureOut.text || "")) } catch (e) {}
    }
  }
  Process {
    id: journalProc
    command: [root.btHelperBin, "journal", "12"]
    stdout: StdioCollector { id: journalOut; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) return
      try { var d = JSON.parse(String(journalOut.text || "")); root.journalEvents = Array.isArray(d.events) ? d.events : [] } catch (e) {}
    }
  }
  Process {
    id: verifyProc
    command: [root.btHelperBin, "journal-verify"]
    stdout: StdioCollector { id: verifyOut; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) return
      try { root.journalCheck = JSON.parse(String(verifyOut.text || "")) } catch (e) {}
    }
  }
  Process {
    id: evidenceProc
    command: [root.btHelperBin, "evidence-info"]
    stdout: StdioCollector { id: evidenceOut; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) return
      try { root.evidenceInfo = JSON.parse(String(evidenceOut.text || "")) } catch (e) {}
    }
  }
  Process {
    id: acceptProc
    command: [root.btHelperBin, "posture-accept"]
    stdout: StdioCollector { id: acceptOut; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0) return
      root.baselineAccepted = true
      acceptedFlashTimer.restart()
      root.refreshPosture()
    }
  }
  Timer { id: acceptedFlashTimer; interval: 4000; onTriggered: root.baselineAccepted = false }
  Timer {
    interval: 10000
    repeat: true
    running: window.visible && root.panelTab === "security"
    onTriggered: root.refreshPosture()
  }

  PanelWindow {
    id: window
    visible: false
    color: "transparent"
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omarchy-omalock-panel"
    WlrLayershell.layer: WlrLayer.Overlay

    property bool focusPrimed: false
    WlrLayershell.keyboardFocus: focusPrimed ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive

    onVisibleChanged: {
      focusPrimed = false
      if (visible) focusPrimeTimer.restart()
      else focusPrimeTimer.stop()
    }

    Timer {
      id: focusPrimeTimer
      interval: 75
      onTriggered: window.focusPrimed = true
    }

    Rectangle {
      anchors.fill: parent
      color: Commons.Color.menu.scrim
    }

    MouseArea {
      anchors.fill: parent
      onClicked: root.requestClose()
    }

    BorderSurface {
      id: card
      anchors.centerIn: parent
      width: Math.min(Style.space(760), window.width - Style.space(48))
      height: Math.min(Style.space(700), window.height - Style.space(48))
      color: "#0C121B"
      borderSpec: Border.surfaceSpec("popups", "border", Qt.color("#1B2A3B"), Math.max(1, Style.space(2)))
      radius: Style.cornerRadius
      padding: Style.spacing.popupPadding

      MouseArea {
        anchors.fill: parent
      }

      PanelKeyCatcher {
        id: keyCatcher
        anchors.fill: parent
        onCloseRequested: root.requestClose()
        onTextKey: function(text) {
          if (text === "r" || text === "R") root.triggerRefresh()
        }

        PanelContent {
          id: content
          anchors.fill: parent
          anchors.topMargin: card.contentTopInset
          anchors.rightMargin: card.contentRightInset
          anchors.bottomMargin: card.contentBottomInset
          anchors.leftMargin: card.contentLeftInset

          th: root.th
          tr: strings
          active: window.visible
          tab: root.panelTab
          version: root.manifest && root.manifest.version ? String(root.manifest.version) : ""

          pluginEnabled: root.pluginEnabled
          statusText: root.statusBadgeText
          statusColor: root.markStatusColor
          markMode: root.markMode
          markShackleOpen: !root.pluginEnabled || !root.isCryptoVerified || root.smartPaused || root.graceSec > 0
          hasEnrolled: root.hasEnrolled
          enrolled: root.enrolled
          pairedList: root.pairedList
          isVerified: root.isCryptoVerified
          signalPct: root.signalPct
          zoneLabel: root.zoneLabel
          smartPaused: root.smartPaused
          settings: root.settings
          fido: ({ present: root.fidoPresent, name: root.fidoDeviceName, meta: root.fidoHardwareMeta, configured: root.fidoConfigured, blockedByPhone: root.fidoBlockedByPhone })
          intruders: root.intruders
          posture: root.postureData
          journalEvents: root.journalEvents
          journalCheck: root.journalCheck
          evidenceInfo: root.evidenceInfo
          baselineAccepted: root.baselineAccepted

          onToggleEnabled: root.invokeToggleEnabled()
          onLockNow: root.invokeLockNow()
          onCloseRequested: root.requestClose()
          onSetSetting: function(key, value) { root.invokeSetSetting(key, value) }
          onEnroll: function(mac) { root.invokeEnroll(mac) }
          onUnenroll: root.invokeUnenroll()
          onReconnect: root.invokeReconnect()
          onOpenBluetooth: root.invokeOpenBluetooth()
          onResumeSmartPause: root.invokeResumeSmartPause()
          onClearIntruders: { root.invokeClearIntruders(); root.refreshJournal() }
          onAcceptBaseline: root.invokeAcceptBaseline()
          onRefreshPosture: root.refreshPosture()
          onVerifyJournal: root.invokeVerifyJournal()
          onTabPicked: function(id) { root.selectTab(id) }
        }
      }
    }
  }
}
