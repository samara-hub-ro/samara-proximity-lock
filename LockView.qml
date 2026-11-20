import QtQuick
import QtQuick.Effects
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "ProximityModel.js" as ProximityModel
import "PostureModel.js" as PostureModel

Item {
  id: root

  LayoutMirroring.enabled: Commons.I18n.rightToLeft
  LayoutMirroring.childrenInherit: true

  property string pluginLanguage: "ro"

  PluginTranslations {
    id: strings
    overrideLanguage: root.pluginLanguage
  }

  property string backgroundPath: ""
  property string videoPosterPath: ""
  property int backgroundVersion: 0
  property bool fingerprintConfigured: false
  property bool fingerprintUnavailable: false
  property bool authenticatingPassword: false
  property string failureMessage: ""
  property int failedAttempts: 0
  property bool inputEnabled: true
  property bool loadBackground: true
  property string passwordText: ""
  property bool syncingPasswordText: false

  // Omalock Bluetooth status properties passed from Service.qml
  property bool btEnrolled: false
  property string btDeviceName: ""
  property string btDeviceMac: ""
  property bool btAdapterPowered: true
  property bool btAutoUnlockEnabled: true
  property bool btConnected: false
  property bool btCryptoVerified: false
  property int btSignalPercent: 0
  property bool btReconnecting: false
  property bool cyberHudEnabled: true
  property bool screenBlanked: false
  property var weatherData: null
  property var threatIntelData: null
  property var systemTelemetryData: null
  property var postureData: null
  property var uiSettings: null
  property double lockStartedAtMs: 0
  property bool btRssiKnown: true
  property var sessionIntruders: []

  // FIDO2 Physical Security Key status properties passed from Service.qml
  property bool fidoEnabled: true
  property bool fidoConfigured: false
  property bool fidoPresent: false
  property string fidoDeviceName: ""
  property string fidoVendorProduct: ""
  property bool fidoCanUnlock: false
  property bool fidoBlockedByPhone: false
  property bool fidoAuthenticating: false
  property bool fidoUnlockAnimating: false
  property int fidoInsertedPulseToken: 0

  property real fidoInsertedFlash: 0.0
  property real fidoUnlockBurst: 0.0
  property real fidoPillPulseScale: 1.0

  onFidoInsertedPulseTokenChanged: {
    if (fidoInsertedPulseToken > 0) {
      fidoInsertedAnim.restart()
    }
  }

  onFidoPresentChanged: {
    if (fidoPresent) {
      fidoInsertedAnim.restart()
    }
  }

  onFidoUnlockAnimatingChanged: {
    if (fidoUnlockAnimating) {
      fidoUnlockAnim.restart()
    } else {
      fidoUnlockBurst = 0.0
    }
  }

  ParallelAnimation {
    id: fidoInsertedAnim

    NumberAnimation {
      target: root
      property: "fidoInsertedFlash"
      from: 1.0
      to: 0.0
      duration: Style.duration(300)
      easing.type: Easing.OutCubic
    }

    SequentialAnimation {
      NumberAnimation {
        target: root
        property: "fidoPillPulseScale"
        from: 0.96
        to: 1.045
        duration: Style.duration(130)
        easing.type: Easing.OutCubic
      }
      NumberAnimation {
        target: root
        property: "fidoPillPulseScale"
        to: 1.0
        duration: Style.duration(160)
        easing.type: Easing.OutCubic
      }
    }
  }

  NumberAnimation {
    id: fidoUnlockAnim
    target: root
    property: "fidoUnlockBurst"
    from: 0.0
    to: 1.0
    duration: Style.duration(290)
    easing.type: Easing.OutCubic
  }

  property var nowDate: new Date()
  property int activeCveIndex: 0

  Timer {
    id: clockTimer
    interval: 1000
    repeat: true
    running: root.visible && root.cyberHudEnabled && !root.screenBlanked
    onTriggered: {
      root.nowDate = new Date()
      if (root.nowDate.getSeconds() % 4 === 0) {
        var advList = root.threatAdvisories
        if (advList.length > 0) {
          root.activeCveIndex = (root.activeCveIndex + 1) % advList.length
        }
      }
    }
  }

  onFailedAttemptsChanged: {
    if (root.failedAttempts > 0) {
      intruderCard.triggerIntruderAnimation()
    }
  }

  readonly property var threatAdvisories: {
    if (!root.threatIntelData || typeof root.threatIntelData !== "object") return []
    if (!Array.isArray(root.threatIntelData.advisories)) return []
    return root.threatIntelData.advisories.slice(0, 6)
  }

  readonly property var threatTopPorts: {
    if (!root.threatIntelData || typeof root.threatIntelData !== "object") return []
    if (!Array.isArray(root.threatIntelData.topPorts)) return []
    return root.threatIntelData.topPorts.slice(0, 6)
  }

  readonly property var threatSocketSamples: {
    if (!root.threatIntelData || typeof root.threatIntelData !== "object") return []
    if (!Array.isArray(root.threatIntelData.socketSamples)) return []
    return root.threatIntelData.socketSamples.slice(0, 6)
  }

  readonly property int threatActiveSockets: {
    if (!root.threatIntelData || typeof root.threatIntelData !== "object") return 0
    return Number(root.threatIntelData.activeSockets || 0)
  }

  readonly property int threatC2Matches: {
    if (!root.threatIntelData || typeof root.threatIntelData !== "object") return 0
    return Number(root.threatIntelData.c2Matches || 0)
  }

  readonly property string threatC2Sample: {
    if (!root.threatIntelData || typeof root.threatIntelData !== "object") return "Feodo C2 Blocklist"
    return ProximityModel.safeText(root.threatIntelData.c2Sample || "Feodo C2 Blocklist", 48)
  }

  readonly property string threatInfoconStatus: {
    if (!root.threatIntelData || typeof root.threatIntelData !== "object") return "UNKNOWN"
    return ProximityModel.safeText(root.threatIntelData.infocon || "unknown", 12).toUpperCase()
  }

  readonly property color threatInfoconColor: {
    var st = root.threatInfoconStatus
    if (st === "RED" || st === "ORANGE") return "#EF4444"
    if (st === "YELLOW") return "#F59E0B"
    if (st === "UNKNOWN") return "#94A3B8"   // feed indisponibil: neutru, nu "verde" fals
    return "#10B981"
  }

  readonly property bool threatC2Alert: {
    if (!root.threatIntelData || typeof root.threatIntelData !== "object") return false
    return Number(root.threatIntelData.c2Matches || 0) > 0
  }

  readonly property string threatC2Line: {
    if (!root.threatIntelData || typeof root.threatIntelData !== "object") return ""
    var matches = Number(root.threatIntelData.c2Matches || 0)
    var sockets = Number(root.threatIntelData.activeSockets || 0)
    var sample = ProximityModel.safeText(root.threatIntelData.c2Sample || "Feodo C2", 48)
    var feeds = root.threatIntelData.feeds
    // Fără lista Feodo nu putem verifica nimic: nu afișăm "0 suspicioase" ca asigurare falsă.
    if (matches === 0 && (!feeds || feeds.feodo !== true)) {
      return strings.t("threat.c2Offline")
    }
    if (matches > 0) {
      return strings.t("threat.c2Alert").arg(matches).arg(sample)
    }
    return strings.t("threat.c2Clean").arg(sockets).arg(sample)
  }

  readonly property string sysCpuModel: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return "CPU"
    return ProximityModel.safeText(root.systemTelemetryData.cpuModel || "CPU", 28)
  }

  readonly property int sysCpuCores: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return 8
    return Number(root.systemTelemetryData.cpuCores || 8)
  }

  readonly property int sysCpuPercent: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return 0
    return Math.max(0, Math.min(100, Number(root.systemTelemetryData.cpuPercent || 0)))
  }

  readonly property string sysCpuFreq: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return "0.0"
    return Number(root.systemTelemetryData.cpuFreqGhz || 0).toFixed(2)
  }

  readonly property int sysCpuTemp: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return 0
    return Number(root.systemTelemetryData.cpuTempC || 0)
  }

  readonly property int sysRamPercent: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return 0
    return Math.max(0, Math.min(100, Number(root.systemTelemetryData.ramPercent || 0)))
  }

  readonly property string sysRamUsed: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return "0.0"
    return Number(root.systemTelemetryData.ramUsedGb || 0).toFixed(1)
  }

  readonly property string sysRamTotal: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return "0.0"
    return Number(root.systemTelemetryData.ramTotalGb || 0).toFixed(1)
  }

  readonly property int sysRamTemp: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return 0
    return Number(root.systemTelemetryData.ramTempC || root.systemTelemetryData.cpuTempC || 0)
  }

  readonly property string sysSwapUsed: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return "0.0"
    return Number(root.systemTelemetryData.swapUsedGb || 0).toFixed(1)
  }

  readonly property int sysGpuPercent: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return 0
    return Math.max(0, Math.min(100, Number(root.systemTelemetryData.gpuPercent || 0)))
  }

  readonly property int sysGpuTemp: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return 0
    return Number(root.systemTelemetryData.gpuTempC || 0)
  }

  readonly property int sysDiskPercent: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return 0
    return Math.max(0, Math.min(100, Number(root.systemTelemetryData.diskPercent || 0)))
  }

  readonly property int sysDiskUsed: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return 0
    return Number(root.systemTelemetryData.diskUsedGb || 0)
  }

  readonly property int sysDiskTotal: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return 0
    return Number(root.systemTelemetryData.diskTotalGb || 0)
  }

  readonly property int sysNvmeTemp: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return 0
    return Number(root.systemTelemetryData.nvmeTempC || 0)
  }

  readonly property int sysFanRpm: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return 0
    return Number(root.systemTelemetryData.fanRpm || 0)
  }

  readonly property int sysBatteryPercent: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return 100
    var b = Number(root.systemTelemetryData.batteryPercent)
    return (isNaN(b) || b < 0) ? 100 : Math.min(100, b)
  }

  readonly property string sysBatteryStatus: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return "AC"
    return ProximityModel.safeText(root.systemTelemetryData.batteryStatus || "AC", 16)
  }

  readonly property string sysUptime: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return "0h 0m"
    return ProximityModel.safeText(root.systemTelemetryData.uptime || "0h 0m", 20)
  }

  readonly property string sysLoadAvg: {
    if (!root.systemTelemetryData || typeof root.systemTelemetryData !== "object") return "0.00"
    return Number(root.systemTelemetryData.loadAvg || 0).toFixed(2)
  }

  readonly property var sysMetricRows: [
    {
      left: strings.t("sys.cpuRow").arg(root.sysCpuFreq).arg(root.sysCpuTemp),
      right: strings.t("sys.cpuStats").arg(root.sysCpuPercent).arg(root.sysCpuCores),
      pct: root.sysCpuPercent,
      barColor: root.sysCpuPercent > 80 || root.sysCpuTemp > 82 ? "#EF4444" : (root.sysCpuPercent > 50 ? "#F97316" : "#22D3EE")
    },
    {
      left: strings.t("sys.ramRow").arg(root.sysRamTemp),
      right: strings.t("sys.ramStats").arg(root.sysRamUsed).arg(root.sysRamTotal).arg(root.sysRamPercent),
      pct: root.sysRamPercent,
      barColor: root.sysRamPercent > 85 ? "#EF4444" : (root.sysRamPercent > 65 ? "#F59E0B" : "#10B981")
    },
    {
      left: strings.t("sys.gpuRow").arg(root.sysGpuTemp),
      right: strings.t("sys.gpuStats").arg(root.sysGpuPercent),
      pct: root.sysGpuPercent,
      barColor: root.sysGpuPercent > 80 ? "#EF4444" : "#06B6D4"
    },
    {
      left: strings.t("sys.diskRow").arg(root.sysNvmeTemp),
      right: strings.t("sys.diskStats").arg(root.sysDiskUsed).arg(root.sysDiskTotal).arg(root.sysDiskPercent),
      pct: root.sysDiskPercent,
      barColor: root.sysDiskPercent > 88 ? "#EF4444" : (root.sysDiskPercent > 75 ? "#F97316" : "#38BDF8")
    }
  ]

  readonly property string clockHHMM: ProximityModel.formatClockHHMM(root.nowDate)
  readonly property string clockSS: ":" + ProximityModel.formatClockSS(root.nowDate)
  readonly property string formattedDateLine: {
    var loc = Qt.locale(strings.formatLocale)
    var s = loc.toString(root.nowDate, "dddd, d MMMM yyyy")
    return s.length > 0 ? (s.charAt(0).toUpperCase() + s.slice(1)) : ProximityModel.formatDateShort(root.nowDate)
  }

  readonly property string weatherMainLine: {
    if (!root.weatherData || typeof root.weatherData !== "object") return ""
    var icon = ProximityModel.safeText(root.weatherData.icon || "", 4)
    var temp = String(root.weatherData.tempC !== undefined ? root.weatherData.tempC : 15) + "°C"
    var condKey = String(root.weatherData.conditionKey || "weather.cloudy")
    var cond = strings.t(condKey)
    var city = ProximityModel.safeText(root.weatherData.city || "București", 32)
    return icon + "  " + temp + "  •  " + cond + (city !== "" ? ("  •  " + city) : "")
  }

  readonly property string weatherSubLine: {
    if (!root.weatherData || typeof root.weatherData !== "object") return ""
    var feels = String(root.weatherData.feelsLikeC !== undefined ? root.weatherData.feelsLikeC : 15)
    var wind = String(root.weatherData.windKmh !== undefined ? root.weatherData.windKmh : 0)
    var hum = String(root.weatherData.humidity !== undefined ? root.weatherData.humidity : 50)
    return strings.t("weather.details").arg(feels).arg(wind).arg(hum)
  }

  readonly property string placeholderText: Commons.I18n.t("lock.enterPassword")
  readonly property int fieldWidth: 381
  readonly property int fieldHeight: 67
  readonly property int outlineThickness: 3
  readonly property int fieldFontSize: Math.round(Style.font.heading * 1.125)
  readonly property int passwordDotFontSize: Math.round(Style.font.heading * 1.33)
  readonly property int passwordDotLetterSpacing: Math.round(Style.font.heading * 0.19)
  readonly property real fingerprintReserve: fingerprintConfigured ? Math.round(fingerprintIcon.implicitWidth + 12) : 0
  readonly property real passwordDotScale: dotMetrics.advanceWidth > 0
    ? Math.min(1, (passwordInput.width - 4) / dotMetrics.advanceWidth)
    : 1
  readonly property bool showPasswordCursor: inputEnabled && !authenticatingPassword && failureMessage.length === 0
  readonly property bool errorState: failureMessage.length > 0
  // In the Halo design the field border takes the colour of the Halo state (green verified, blue searching,
  // coral denied) instead of the theme accent, so the whole screen speaks one visual language.
  readonly property color fieldAccent: root.uiHalo ? Qt.color(PostureModel.haloTone(root.errorState ? "alert" : root.haloState)) : Commons.Color.lock.borderActive
  readonly property color fieldErrorAccent: root.uiHalo ? Qt.color(PostureModel.haloTone("alert")) : Commons.Color.lock.borderError
  readonly property int fieldBorderWidth: root.uiHalo ? 2 : root.outlineThickness
  readonly property var inputBorderSpec: errorState
    ? Border.surfaceSpec("lock", "border-error", root.fieldErrorAccent, root.fieldBorderWidth, "border-alpha")
    : Border.surfaceSpec("lock", "border-active", root.fieldAccent, root.fieldBorderWidth, "border-alpha")

  readonly property bool video: Util.isVideoPath(root.backgroundPath)

  readonly property string safeDeviceLabel: {
    var cleanName = ProximityModel.safeText(root.btDeviceName, 32)
    return cleanName !== "" ? cleanName : ProximityModel.safeText(root.btDeviceMac, 20)
  }

  readonly property string safeFidoLabel: {
    var raw = ProximityModel.safeText(root.fidoDeviceName, 28)
    if (raw !== "") return raw
    return "YubiKey FIDO2"
  }

  readonly property bool btInPerimeter: root.btConnected && root.btCryptoVerified && !root.fidoBlockedByPhone

  // ---- Presence Halo: phone proximity + 7 system sectors ------------------
  // uiDesign = "classic" restores the previous screen without touching any code.
  readonly property var tr: strings
  readonly property bool uiHalo: !(root.uiSettings && root.uiSettings.uiDesign === "classic")
  readonly property bool postureDetails: PostureModel.detailsAllowed(
    root.btInPerimeter,
    !(root.uiSettings && root.uiSettings.discreetMode === false),
    PostureModel.effectiveContext(root.uiSettings ? root.uiSettings.context : "auto"))
  readonly property string haloState: root.failedAttempts > 0 ? "alert" : (root.btInPerimeter ? "trusted" : (root.btEnrolled ? "searching" : "nophone"))
  // While a wrong password is on screen the Halo shrinks and moves up, so the attempt card always fits.
  readonly property bool compactLayout: root.uiHalo && intruderCard.shown
  property real haloSize: Math.round(Math.min(root.height * (root.compactLayout ? 0.30 : 0.40), root.width * 0.34))
  property real haloY: Math.round(root.height * (root.compactLayout ? 0.40 : 0.47) - root.haloSize / 2)
  Behavior on haloSize { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
  Behavior on haloY { NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
  readonly property real fieldY: root.uiHalo ? root.haloY + root.haloSize + Math.round(root.height * 0.02) : Math.round((root.height - root.fieldHeight) / 2)
  property int posFocus: 0
  property int posOpen: -1

  // A failed attempt is shown as its number and time only: the typed password is never read or kept.
  function attemptLabel(item) {
    return item && item.attempt > 0 ? strings.t("lock.intruderAttemptNo").arg(item.attempt) : "—"
  }

  readonly property string btStatusText: {
    if (!root.btEnrolled) return ""
    if (!root.btAdapterPowered) return strings.t("lock.btAdapterOff")
    if (!root.btAutoUnlockEnabled && !root.fidoEnabled) return strings.t("lock.btDisabled")
    if (root.btConnected && !root.btCryptoVerified) return strings.t("lock.btVerifying").arg(root.safeDeviceLabel)
    if (root.btConnected && root.btCryptoVerified) {
      if (root.fidoEnabled && !root.fidoBlockedByPhone) {
        return "Proximity Lock: " + root.safeDeviceLabel + " • " + strings.t("status.secured") + " (" + root.btSignalPercent + "%)"
      }
      return strings.t("lock.btSignalWeak").arg(root.safeDeviceLabel).arg(root.btSignalPercent)
    }
    return strings.t("lock.btScanning").arg(root.safeDeviceLabel)
  }

  readonly property string fidoStatusText: {
    if (root.fidoPresent) {
      if (root.fidoBlockedByPhone) {
        return strings.t("lock.fidoBlockedNoPhone")
      }
      return strings.t("lock.fidoTouchReady").arg(root.safeFidoLabel)
    }
    return strings.t("lock.fidoNotInserted")
  }

  readonly property string fidoCardTitleText: {
    if (root.fidoPresent) {
      if (root.fidoBlockedByPhone) {
        return strings.t("lock.fidoCardTitleBlocked").arg(root.safeFidoLabel)
      }
      return strings.t("lock.fidoCardTitleReady").arg(root.safeFidoLabel)
    }
    return strings.t("lock.fidoCardTitleMissing")
  }

  readonly property string fidoCardBadgeText: {
    if (root.fidoPresent) {
      if (root.fidoBlockedByPhone) return strings.t("lock.fidoBadgeBlocked")
      return strings.t("lock.fidoBadgeReady")
    }
    return strings.t("lock.fidoBadgeMissing")
  }

  readonly property string fidoCardHintText: {
    if (root.fidoPresent) {
      if (root.fidoBlockedByPhone) return strings.t("lock.fidoHintBlocked")
      return strings.t("lock.fidoHintReady")
    }
    return strings.t("lock.fidoHintMissing")
  }

  readonly property color fidoPillAccent: {
    if (!root.fidoPresent) return "#F59E0B"
    if (root.fidoBlockedByPhone) return "#EF4444"
    return "#10B981"
  }

  signal submitPassword(string password)
  signal passwordTextEdited(string password)
  signal clearFailureRequested()
  signal wakeRequested()
  signal postureAckRequested(string rowId, string label)
  signal btReconnectRequested()
  signal fidoRetryRequested()

  function forcePasswordFocus() {
    passwordInput.forceActiveFocus()
  }

  function clearPassword() {
    passwordTextEdited("")
  }

  function dropsAutoRepeat(key) {
    return key !== Qt.Key_Backspace && key !== Qt.Key_Delete
  }

  function syncPasswordText() {
    if (passwordInput.text === passwordText) return
    syncingPasswordText = true
    passwordInput.text = passwordText
    syncingPasswordText = false
  }

  function restorePasswordFocus() {
    if (inputEnabled && passwordInput.enabled && !passwordInput.activeFocus) forcePasswordFocus()
  }

  onPasswordTextChanged: syncPasswordText()
  onInputEnabledChanged: {
    if (inputEnabled) Qt.callLater(forcePasswordFocus)
  }

  Window.onActiveFocusItemChanged: Qt.callLater(restorePasswordFocus)
  Component.onCompleted: {
    syncPasswordText()
    if (inputEnabled) Qt.callLater(forcePasswordFocus)
  }

  Timer {
    id: sectorFocusTimer
    interval: 5000
    running: root.uiHalo && root.postureDetails && root.posOpen < 0 && !root.screenBlanked
    repeat: true
    onTriggered: root.posFocus += 1
  }

  TextMetrics {
    id: dotMetrics
    font.family: Style.font.family
    font.pixelSize: root.passwordDotFontSize
    font.letterSpacing: root.passwordDotLetterSpacing
    text: "●".repeat(passwordInput.text.length)
  }

  Rectangle {
    anchors.fill: parent
    color: Commons.Color.background

    BackgroundMedia {
      id: wallpaper
      objectName: "lockWallpaper"
      anchors.fill: parent
      path: root.loadBackground ? (root.video ? root.videoPosterPath : root.backgroundPath) : ""
      version: root.backgroundVersion
      cached: true
      constrainDecode: true
      decodeSize: Qt.size(width, height)
    }

    MultiEffect {
      anchors.fill: wallpaper
      source: wallpaper
      autoPaddingEnabled: false
      blurEnabled: root.loadBackground && wallpaper.ready
      blur: 1.0
      blurMax: 128
      blurMultiplier: 1.25
      contrast: -0.08
    }

    MouseArea {
      anchors.fill: parent
      hoverEnabled: true
      onClicked: { root.wakeRequested(); root.forcePasswordFocus() }
      onPositionChanged: root.wakeRequested()
    }

    // ---- Animated Cybersecurity Radar & Shield HUD -------------------------
    CyberSecurityHud {
      id: cyberHud
      anchors.fill: parent
      visible: root.cyberHudEnabled && !root.uiHalo
      active: root.cyberHudEnabled && !root.screenBlanked && !root.uiHalo
      btEnrolled: root.btEnrolled
      btConnected: root.btConnected
      btCryptoVerified: root.btCryptoVerified
      btSignalPercent: root.btSignalPercent
      btDeviceName: root.btDeviceName
      btDeviceMac: root.btDeviceMac
      failedAttempts: root.failedAttempts
      fidoPresent: root.fidoPresent
      fidoCanUnlock: root.fidoCanUnlock
      fidoUnlockAnimating: root.fidoUnlockAnimating
      fidoInsertedFlash: root.fidoInsertedFlash
      fidoUnlockBurst: root.fidoUnlockBurst
    }

    // ---- SAMARA: a small seed that grows into a tree, in the corner (60% opacity, 15 fps) ----
    SamaraScene {
      id: samaraCorner
      visible: root.uiHalo && !(root.uiSettings && root.uiSettings.samaraCorner === false)
      z: 0
      width: Math.round(Math.max(120, Math.min(root.width * 0.16, 230)))
      height: Math.round(width * 0.625)
      anchors.right: parent.right
      anchors.bottom: parent.bottom
      anchors.rightMargin: 26
      anchors.bottomMargin: 20
      opacity: 0.6
      running: visible && !root.screenBlanked
      reduced: !!(root.uiSettings && root.uiSettings.reduceMotion === true)
      frameMs: 66
    }

    // ---- Presence Halo + quiet text layers + sector popup ------------------
    PresenceHalo {
      id: presenceHalo
      visible: root.uiHalo
      z: 1
      width: root.haloSize
      height: root.haloSize
      x: Math.round((parent.width - width) / 2)
      y: root.haloY
      posture: root.postureData
      strings: root.tr
      fontFamily: Style.font.family
      detailsVisible: root.postureDetails
      haloState: root.haloState
      signalPercent: root.btSignalPercent
      rssiKnown: root.btRssiKnown
      failedAttempts: root.failedAttempts
      running: root.uiHalo && !root.screenBlanked
      reduced: !!(root.uiSettings && root.uiSettings.reduceMotion === true)
      highlightId: PostureModel.spotlight(root.postureData, root.posFocus).catId
      openIndex: root.posOpen
      onSectorClicked: function(index) {
        root.posOpen = index
        root.wakeRequested()
        root.forcePasswordFocus()
      }
    }

    PostureBars {
      visible: root.uiHalo
      z: 1
      anchors.fill: parent
      posture: root.postureData
      telemetry: root.systemTelemetryData
      strings: root.tr
      fontFamily: Style.font.family
      detailsVisible: root.postureDetails
      focusIndex: root.posFocus
      failedAttempts: root.failedAttempts
      awayMs: root.lockStartedAtMs > 0 ? Math.max(0, root.nowDate.getTime() - root.lockStartedAtMs) : 0
      reportMinAwayMs: root.uiSettings && root.uiSettings.reportMinAwaySec !== undefined ? Number(root.uiSettings.reportMinAwaySec) * 1000 : 60000
      showVitals: !(root.uiSettings && root.uiSettings.hardwareLine === false)
      publicContext: PostureModel.effectiveContext(root.uiSettings ? root.uiSettings.context : "auto") === "public"
      showSpotlight: !intruderCard.shown
      haloX: presenceHalo.x
      haloY: presenceHalo.y
      haloSize: presenceHalo.width
    }

    PosturePopup {
      z: 100
      anchors.fill: parent
      posture: root.postureData
      strings: root.tr
      fontFamily: Style.font.family
      detailsVisible: root.postureDetails
      index: root.uiHalo ? root.posOpen : -1
      onAckRequested: function(rowId, label) { root.postureAckRequested(rowId, label) }
      onCloseRequested: {
        root.posOpen = -1
        root.forcePasswordFocus()
      }
    }

    // ---- Top Stylized Clock & Weather Header -------------------------------
    Column {
      id: clockWeatherHeader
      visible: root.cyberHudEnabled
      anchors.top: parent.top
      anchors.topMargin: Math.max(28, Math.round(parent.height * 0.055))
      anchors.horizontalCenter: parent.horizontalCenter
      spacing: 8

      Row {
        anchors.horizontalCenter: parent.horizontalCenter
        spacing: 8

        Text {
          textFormat: Text.PlainText
          text: root.clockHHMM
          color: Commons.Color.lock.text
          font.family: Style.font.family
          font.pixelSize: 64
          font.bold: true
        }

        Rectangle {
          anchors.bottom: parent.bottom
          anchors.bottomMargin: 12
          width: secTxt.implicitWidth + 16
          height: secTxt.implicitHeight + 6
          radius: height / 2
          color: root.failedAttempts > 0 ? Qt.rgba(0.94, 0.27, 0.27, 0.20) : Qt.rgba(0.02, 0.71, 0.83, 0.16)
          border.width: 1
          border.color: root.failedAttempts > 0 ? Qt.rgba(0.94, 0.27, 0.27, 0.65) : Qt.rgba(0.02, 0.71, 0.83, 0.55)

          Text {
            id: secTxt
            anchors.centerIn: parent
            textFormat: Text.PlainText
            text: root.clockSS
            color: root.failedAttempts > 0 ? "#FCA5A5" : "#22D3EE"
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
            font.bold: true
          }
        }
      }

      Text {
        anchors.horizontalCenter: parent.horizontalCenter
        textFormat: Text.PlainText
        text: root.formattedDateLine
        color: Commons.Color.lock.placeholder
        font.family: Style.font.family
        font.pixelSize: Style.font.heading
        font.bold: true
      }

      // Stylized Floating Weather HUD (Borderless with fine fading horizontal gradient line)
      Item {
        id: weatherCard
        objectName: "lockWeatherCard"
        visible: root.weatherMainLine !== "" && !root.uiHalo
        anchors.horizontalCenter: parent.horizontalCenter
        width: Math.max(weatherMainTxt.implicitWidth, weatherSubTxt.implicitWidth) + 48
        height: weatherCol.implicitHeight + 16

        Rectangle {
          width: parent.width
          height: 1
          anchors.top: parent.top
          gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.5; color: Qt.rgba(0.02, 0.71, 0.83, 0.50) }
            GradientStop { position: 1.0; color: "transparent" }
          }
        }

        Column {
          id: weatherCol
          anchors.centerIn: parent
          anchors.verticalCenterOffset: 3
          spacing: 3

          Text {
            id: weatherMainTxt
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: root.weatherMainLine
            color: Commons.Color.lock.text
            font.family: Style.font.family
            font.pixelSize: Style.font.body
            font.bold: true
          }

          Text {
            id: weatherSubTxt
            anchors.horizontalCenter: parent.horizontalCenter
            textFormat: Text.PlainText
            text: root.weatherSubLine
            color: Commons.Color.lock.placeholder
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }
        }
      }
    }

    BorderSurface {
      id: inputField
      width: root.fieldWidth
      height: root.fieldHeight
      anchors.horizontalCenter: parent.horizontalCenter
      y: root.fieldY
      color: Commons.Color.lock.background
      borderSpec: root.inputBorderSpec
      radius: Style.cornerRadius
      clip: true

      TextInput {
        id: passwordInput
        anchors.fill: parent
        anchors.topMargin: inputField.borderTop
        anchors.rightMargin: inputField.borderRight + 18 + root.fingerprintReserve
        anchors.bottomMargin: inputField.borderBottom
        anchors.leftMargin: inputField.borderLeft + 18 + root.fingerprintReserve
        verticalAlignment: TextInput.AlignVCenter
        horizontalAlignment: TextInput.AlignHCenter
        activeFocusOnPress: true
        clip: true
        enabled: root.inputEnabled && !root.authenticatingPassword
        readOnly: root.authenticatingPassword
        echoMode: TextInput.Password
        passwordCharacter: "\u25CF"
        passwordMaskDelay: 0
        color: Commons.Color.lock.text
        selectionColor: Commons.Color.lock.selection
        selectedTextColor: Commons.Color.lock.text
        font.family: Style.font.family
        font.pixelSize: text.length > 0 ? Math.max(1, Math.floor(root.passwordDotFontSize * root.passwordDotScale)) : root.fieldFontSize
        font.letterSpacing: text.length > 0 ? root.passwordDotLetterSpacing * root.passwordDotScale : 0
        cursorVisible: activeFocus && root.showPasswordCursor && text.length > 0
        cursorDelegate: Rectangle {
          width: 2
          color: Commons.Color.lock.text
          visible: passwordInput.cursorVisible
        }

        onTextChanged: {
          if (!root.syncingPasswordText) root.passwordTextEdited(text)
          if (text.length > 0) {
            root.wakeRequested()
          }
          if (text.length > 0 && root.failureMessage.length > 0) root.clearFailureRequested()
        }

        onAccepted: {
          var submitted = root.passwordText
          root.passwordTextEdited("")
          if (submitted.length > 0) root.submitPassword(submitted)
        }

        Keys.onPressed: function(event) {
          root.wakeRequested()
          if (event.isAutoRepeat && root.dropsAutoRepeat(event.key)) {
            event.accepted = true
            return
          }
          if (event.key === Qt.Key_Escape || (event.modifiers & Qt.ControlModifier && event.key === Qt.Key_U)) {
            root.passwordTextEdited("")
            event.accepted = true
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        anchors.fill: passwordInput
        text: root.authenticatingPassword ? Commons.I18n.t("lock.checking") : (root.failureMessage.length > 0 ? root.failureMessage : root.placeholderText)
        visible: passwordInput.text.length === 0
        color: root.authenticatingPassword ? Commons.Color.lock.text : (root.failureMessage.length > 0 ? Commons.Color.lock.textError : Commons.Color.lock.placeholder)
        font.family: Style.font.family
        font.pixelSize: root.fieldFontSize
        font.italic: !root.authenticatingPassword && root.failureMessage.length > 0
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
        elide: Text.ElideRight
      }

      Text {
        id: fingerprintIcon
        objectName: "fingerprintIndicator"
        textFormat: Text.PlainText
        anchors.right: parent.right
        anchors.rightMargin: inputField.borderRight + 18
        anchors.verticalCenter: parent.verticalCenter
        visible: root.fingerprintConfigured
        text: root.fingerprintUnavailable ? "󰺱" : "󰈷"
        color: root.fingerprintUnavailable ? Commons.Color.lock.textError : Commons.Color.lock.placeholder
        font.family: Style.font.family
        font.pixelSize: Math.round(root.fieldFontSize * 1.1)
        horizontalAlignment: Text.AlignHCenter
        verticalAlignment: Text.AlignVCenter
      }
    }

    Text {
      id: fingerprintNotice
      objectName: "fingerprintUnavailableNotice"
      textFormat: Text.PlainText
      anchors.top: inputField.bottom
      anchors.topMargin: 18
      anchors.horizontalCenter: inputField.horizontalCenter
      visible: root.fingerprintConfigured && root.fingerprintUnavailable
      text: Commons.I18n.t("lock.fingerprintUnavailable")
      color: Commons.Color.lock.textError
      font.family: Style.font.family
      font.pixelSize: Style.font.heading
      font.italic: true
      horizontalAlignment: Text.AlignHCenter
    }

    // Proximity Lock Bluetooth Status Pill shown on the lock screen (Full Capsule)
    Rectangle {
      id: btStatusPill
      objectName: "proximityLockStatusPill"
      visible: root.btEnrolled && !(root.uiHalo && (root.btInPerimeter || intruderCard.shown))
      anchors.top: fingerprintNotice.visible ? fingerprintNotice.bottom : inputField.bottom
      anchors.topMargin: 20
      anchors.horizontalCenter: inputField.horizontalCenter
      height: 36
      width: Math.min(Math.max(380, parent.width - 80), Math.max(root.fieldWidth + 60, pillRow.implicitWidth + 44))
      radius: height / 2
      clip: true
      color: Qt.rgba(0.04, 0.07, 0.12, 0.68)
      border.width: 1
      border.color: root.btInPerimeter ? Qt.rgba(0.13, 0.77, 0.37, 0.65) : Qt.rgba(0.94, 0.27, 0.27, 0.55)
      opacity: 0.94

      Row {
        id: pillRow
        anchors.centerIn: parent
        spacing: 10

        BrandMark {
          id: btPillIcon
          width: 16
          height: 16
          anchors.verticalCenter: parent.verticalCenter
          color: root.btInPerimeter ? "#22C55E" : "#EF4444"
          shackleOpen: !root.btInPerimeter
        }

        Text {
          textFormat: Text.PlainText
          anchors.verticalCenter: parent.verticalCenter
          width: Math.min(implicitWidth, btStatusPill.width - 62)
          text: root.btStatusText
          color: Commons.Color.lock.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
        }
      }

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: {
          root.wakeRequested()
          root.btReconnectRequested()
          root.forcePasswordFocus()
        }
      }
    }

    // Physical FIDO2 / U2F Hardware Key Structured Info Card shown on the lock screen
    Rectangle {
      id: fidoStatusPill
      objectName: "fidoLockStatusPill"
      visible: root.fidoEnabled && !(root.uiHalo && intruderCard.shown)
      anchors.top: btStatusPill.visible ? btStatusPill.bottom : (fingerprintNotice.visible ? fingerprintNotice.bottom : inputField.bottom)
      anchors.topMargin: 12
      anchors.horizontalCenter: inputField.horizontalCenter
      width: Math.min(Math.max(380, parent.width - 80), Math.max(root.fieldWidth + 80, 468))
      height: fidoCardContentCol.implicitHeight + 22
      radius: 22
      clip: true
      scale: root.fidoPillPulseScale
      color: Qt.rgba(
        0.03,
        0.06 + root.fidoInsertedFlash * 0.22,
        0.11 + root.fidoInsertedFlash * 0.14,
        0.84 + root.fidoInsertedFlash * 0.14
      )
      border.width: root.fidoInsertedFlash > 0.08 ? 2 : 1
      border.color: Qt.rgba(
        root.fidoPillAccent.r,
        root.fidoPillAccent.g,
        root.fidoPillAccent.b,
        Math.min(1.0, 0.65 + root.fidoInsertedFlash * 0.35)
      )
      opacity: 0.97

      // Top fine horizontal gradient highlight line
      Rectangle {
        width: parent.width - 36
        height: 1
        anchors.top: parent.top
        anchors.horizontalCenter: parent.horizontalCenter
        gradient: Gradient {
          orientation: Gradient.Horizontal
          GradientStop { position: 0.0; color: "transparent" }
          GradientStop { position: 0.5; color: Qt.rgba(root.fidoPillAccent.r, root.fidoPillAccent.g, root.fidoPillAccent.b, 0.85) }
          GradientStop { position: 1.0; color: "transparent" }
        }
      }

      // Animated subtle light sweep across FIDO card when key is plugged in and ready
      Rectangle {
        id: fidoReadyShimmer
        visible: root.fidoPresent && root.fidoCanUnlock && !root.screenBlanked
        width: 72
        height: parent.height - 2
        y: 1
        radius: 20
        gradient: Gradient {
          orientation: Gradient.Horizontal
          GradientStop { position: 0.0; color: "transparent" }
          GradientStop { position: 0.5; color: Qt.rgba(0.06, 0.73, 0.51, 0.18) }
          GradientStop { position: 1.0; color: "transparent" }
        }
        NumberAnimation on x {
          running: fidoReadyShimmer.visible
          loops: Animation.Infinite
          from: -80
          to: fidoStatusPill.width + 20
          duration: 2400
          easing.type: Easing.InOutQuad
        }
      }

      Column {
        id: fidoCardContentCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.leftMargin: 16
        anchors.rightMargin: 16
        anchors.verticalCenter: parent.verticalCenter
        spacing: 5

        // Row 1: Pulsing Key Orb + Hardware Key Name + Action Pill Badge
        Item {
          width: parent.width
          height: Math.max(fidoOrb.height, fidoActionBadge.height)

          Rectangle {
            id: fidoOrb
            width: 26
            height: 26
            radius: 13
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            color: Qt.rgba(root.fidoPillAccent.r, root.fidoPillAccent.g, root.fidoPillAccent.b, 0.18)
            border.width: 1
            border.color: Qt.rgba(root.fidoPillAccent.r, root.fidoPillAccent.g, root.fidoPillAccent.b, 0.65)

            Text {
              id: fidoKeyGlyph
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: (root.fidoPresent && !root.fidoBlockedByPhone) ? "󰌆" : "󰌊"
              color: root.fidoPillAccent
              font.family: Style.font.family
              font.pixelSize: Style.font.body

              SequentialAnimation on scale {
                running: root.fidoPresent && root.fidoCanUnlock && !root.screenBlanked
                loops: Animation.Infinite
                NumberAnimation { from: 0.96; to: 1.14; duration: 750; easing.type: Easing.OutCubic }
                NumberAnimation { from: 1.14; to: 0.96; duration: 750; easing.type: Easing.InCubic }
              }
            }
          }

          Text {
            id: fidoCardTitleTxt
            textFormat: Text.PlainText
            anchors.left: fidoOrb.right
            anchors.leftMargin: 10
            anchors.right: fidoActionBadge.left
            anchors.rightMargin: 10
            anchors.verticalCenter: parent.verticalCenter
            text: root.fidoCardTitleText
            color: (root.fidoPresent && root.fidoBlockedByPhone) ? "#FCA5A5" : "#F8FAFC"
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            elide: Text.ElideRight
          }

          Rectangle {
            id: fidoActionBadge
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: fidoActionBadgeTxt.implicitHeight + 6
            width: fidoActionBadgeTxt.implicitWidth + 18
            radius: height / 2
            color: Qt.rgba(root.fidoPillAccent.r, root.fidoPillAccent.g, root.fidoPillAccent.b, 0.22)
            border.width: 1
            border.color: Qt.rgba(root.fidoPillAccent.r, root.fidoPillAccent.g, root.fidoPillAccent.b, 0.78)

            Row {
              anchors.centerIn: parent
              spacing: 5

              Rectangle {
                width: 6
                height: 6
                radius: 3
                anchors.verticalCenter: parent.verticalCenter
                color: root.fidoPillAccent

                SequentialAnimation on opacity {
                  running: root.fidoPresent && root.fidoCanUnlock && !root.screenBlanked
                  loops: Animation.Infinite
                  NumberAnimation { from: 0.35; to: 1.0; duration: 650; easing.type: Easing.OutCubic }
                  NumberAnimation { from: 1.0; to: 0.35; duration: 650; easing.type: Easing.InCubic }
                }
              }

              Text {
                id: fidoActionBadgeTxt
                textFormat: Text.PlainText
                anchors.verticalCenter: parent.verticalCenter
                text: root.fidoCardBadgeText
                color: (root.fidoPresent && root.fidoBlockedByPhone) ? "#FCA5A5" : root.fidoPillAccent
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption - 1)
                font.bold: true
              }
            }
          }
        }

        // Row 2: Wrapped clean instruction line (never overflows the border)
        Text {
          width: parent.width
          leftPadding: 36
          textFormat: Text.PlainText
          text: root.fidoCardHintText
          color: (root.fidoPresent && root.fidoBlockedByPhone) ? "#FECACA" : "#94A3B8"
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
          maximumLineCount: 2
          elide: Text.ElideRight
        }
      }

      MouseArea {
        anchors.fill: parent
        cursorShape: Qt.PointingHandCursor
        onClicked: {
          root.wakeRequested()
          root.fidoRetryRequested()
          root.forcePasswordFocus()
        }
      }
    }

    // ---- FIDO2 Cryptographic Touch-Unlock Celebration Overlay --------------
    Item {
      id: fidoUnlockOverlay
      objectName: "fidoUnlockCelebrationCard"
      anchors.centerIn: inputField
      width: Math.max(root.fieldWidth + 140, fidoUnlockCol.implicitWidth + 64)
      height: fidoUnlockCol.implicitHeight + 36
      z: 30
      visible: opacity > 0.001
      opacity: root.fidoUnlockAnimating ? 1.0 : 0.0
      scale: root.fidoUnlockAnimating ? 1.0 : 0.96

      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(180)
          easing.type: Easing.OutCubic
        }
      }
      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(220)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }

      Rectangle {
        anchors.fill: parent
        radius: height / 2
        color: Qt.rgba(0.02, 0.14, 0.11, 0.94)
        border.width: 2
        border.color: "#10B981"

        Rectangle {
          anchors.fill: parent
          anchors.margins: -6
          radius: height / 2
          color: "transparent"
          border.width: 1.5
          border.color: Qt.rgba(0.13, 0.83, 0.93, Math.max(0, 0.75 - root.fidoUnlockBurst * 0.5))
          scale: 0.98 + root.fidoUnlockBurst * 0.08
        }
      }

      Column {
        id: fidoUnlockCol
        anchors.centerIn: parent
        spacing: 4

        Row {
          anchors.horizontalCenter: parent.horizontalCenter
          spacing: 10

          BrandMark {
            width: 20
            height: 20
            anchors.verticalCenter: parent.verticalCenter
            color: "#22C55E"
            shackleOpen: true
          }

          Text {
            textFormat: Text.PlainText
            anchors.verticalCenter: parent.verticalCenter
            text: "󰌆  " + strings.t("lock.fidoUnlockingTitle")
            color: "#34D399"
            font.family: Style.font.family
            font.pixelSize: Style.font.heading
            font.bold: true
          }
        }

        Text {
          anchors.horizontalCenter: parent.horizontalCenter
          textFormat: Text.PlainText
          text: strings.t("lock.fidoUnlockingSubtitle").arg(root.safeFidoLabel)
          color: "#E2E8F0"
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.bold: true
        }
      }
    }

    // ---- Fluid Floating HUD Intruder Deterrence (Stacked, Zero Text Overlap) ----
    Item {
      id: intruderCard
      objectName: "intruderDeterrenceCard"

      readonly property bool shown: root.cyberHudEnabled && Array.isArray(root.sessionIntruders) && root.sessionIntruders.length > 0
      readonly property var latestIntruder: shown ? root.sessionIntruders[0] : null
      readonly property var olderIntruders: shown && root.sessionIntruders.length > 1 ? root.sessionIntruders.slice(1, root.height < 820 ? 3 : 4) : []
      property real alertShiftX: 0
      property real pulseScale: 1.0
      property real alertFlash: 0.0

      function triggerIntruderAnimation() {
        intruderHitAnim.restart()
      }

      visible: opacity > 0.001
      opacity: shown ? 1.0 : 0.0
      scale: shown ? pulseScale : 0.96

      Behavior on opacity {
        NumberAnimation {
          duration: Style.duration(intruderCard.shown ? 180 : 120)
          easing.type: Easing.OutCubic
        }
      }
      Behavior on scale {
        NumberAnimation {
          duration: Style.duration(intruderCard.shown ? 180 : 120)
          easing.type: Easing.Bezier
          easing.bezierCurve: Style.easeOut
        }
      }

      SequentialAnimation {
        id: intruderHitAnim

        ParallelAnimation {
          NumberAnimation {
            target: intruderCard
            property: "alertFlash"
            from: 1.0
            to: 0.0
            duration: Style.duration(260)
            easing.type: Easing.OutCubic
          }
          SequentialAnimation {
            NumberAnimation {
              target: intruderCard
              property: "pulseScale"
              from: 0.96
              to: 1.028
              duration: Style.duration(120)
              easing.type: Easing.OutCubic
            }
            NumberAnimation {
              target: intruderCard
              property: "pulseScale"
              to: 1.0
              duration: Style.duration(140)
              easing.type: Easing.OutCubic
            }
          }
          SequentialAnimation {
            NumberAnimation { target: intruderCard; property: "alertShiftX"; to: -10; duration: Style.duration(42); easing.type: Easing.OutCubic }
            NumberAnimation { target: intruderCard; property: "alertShiftX"; to: 10; duration: Style.duration(42); easing.type: Easing.OutCubic }
            NumberAnimation { target: intruderCard; property: "alertShiftX"; to: -6; duration: Style.duration(42); easing.type: Easing.OutCubic }
            NumberAnimation { target: intruderCard; property: "alertShiftX"; to: 6; duration: Style.duration(42); easing.type: Easing.OutCubic }
            NumberAnimation { target: intruderCard; property: "alertShiftX"; to: 0; duration: Style.duration(42); easing.type: Easing.OutCubic }
          }
        }
      }

      anchors.top: fidoStatusPill.visible ? fidoStatusPill.bottom : (btStatusPill.visible ? btStatusPill.bottom : (fingerprintNotice.visible ? fingerprintNotice.bottom : inputField.bottom))
      anchors.topMargin: 18
      anchors.horizontalCenter: inputField.horizontalCenter
      anchors.horizontalCenterOffset: alertShiftX
      width: Math.min(parent.width - 80, 500)
      height: shown ? intruderCol.implicitHeight : 0

      Column {
        id: intruderCol
        width: parent.width
        spacing: 8

        // Main Hero Capsule Pill: 3 stacked lines so no text ever overlaps
        Rectangle {
          id: heroPasswordPill
          visible: intruderCard.latestIntruder !== null
          width: parent.width
          height: heroInnerCol.implicitHeight + 28
          radius: 28
          color: Qt.rgba(0.08 + intruderCard.alertFlash * 0.18, 0.02, 0.03, 0.90)
          border.width: 1
          border.color: intruderCard.alertFlash > 0.15 ? "#FCA5A5" : Qt.rgba(0.94, 0.27, 0.27, 0.72)

          Column {
            id: heroInnerCol
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.leftMargin: 22
            anchors.rightMargin: 22
            anchors.verticalCenter: parent.verticalCenter
            spacing: 6

            // Line 1: Alert label + timestamp on its own line
            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: "󰀦  " + strings.t("lock.intruderAttemptLabel") + "  •  "
                + ProximityModel.safeText(intruderCard.latestIntruder ? (intruderCard.latestIntruder.timestamp || "") : "", 24)
              color: "#FCA5A5"
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
              horizontalAlignment: Text.AlignHCenter
              elide: Text.ElideRight
            }

            // Line 2: the attempt number on its own line in large bold white font
            Text {
              id: heroPasswordTxt
              width: parent.width
              textFormat: Text.PlainText
              text: root.attemptLabel(intruderCard.latestIntruder)
              color: "#FFFFFF"
              font.family: Style.font.family
              font.pixelSize: Style.font.heading + 6
              font.bold: true
              horizontalAlignment: Text.AlignHCenter
              elide: Text.ElideMiddle
            }

            // Line 3: Concise persistence note on its own line
            Text {
              width: parent.width
              textFormat: Text.PlainText
              text: strings.t(root.failedAttempts >= 5 ? "lock.intruderNote3" : (root.failedAttempts >= 3 ? "lock.intruderNote2" : "lock.intruderNote1"))
              color: root.failedAttempts >= 5 ? "#FCA5A5" : Commons.Color.lock.text
              font.family: Style.font.family
              font.bold: root.failedAttempts >= 5
              font.pixelSize: Style.font.caption
              horizontalAlignment: Text.AlignHCenter
              wrapMode: Text.WordWrap
              opacity: 0.84
            }
          }
        }

        // Older session attempts rendered as separate rounded capsules below
        Repeater {
          model: intruderCard.olderIntruders

          Rectangle {
            id: pwRowItem
            required property var modelData
            required property int index
            width: intruderCol.width
            height: 32
            radius: 16
            color: Qt.rgba(0.08, 0.02, 0.03, 0.84)
            border.width: 1
            border.color: Qt.rgba(0.94, 0.27, 0.27, 0.38)

            Text {
              anchors.verticalCenter: parent.verticalCenter
              anchors.left: parent.left
              anchors.leftMargin: 16
              anchors.right: parent.right
              anchors.rightMargin: 16
              textFormat: Text.PlainText
              text: strings.t("lock.intruderRow")
                .arg(ProximityModel.safeText(modelData.timestamp || "", 24))
                .arg(modelData.attempt > 0 ? modelData.attempt : "—")
              color: "#FCA5A5"
              font.family: Style.font.family
              font.pixelSize: Style.font.caption
              font.bold: true
              horizontalAlignment: Text.AlignHCenter
              elide: Text.ElideRight
            }
          }
        }
      }
    }

    // ---- 1. Top-Left Static Floating HUD: SANS Internet Storm Center ----
    Rectangle {
      id: sansStormCard
      objectName: "sansStormCenterCard"
      visible: root.cyberHudEnabled && !root.uiHalo && root.threatTopPorts.length > 0
      anchors.left: parent.left
      anchors.leftMargin: 36
      anchors.top: parent.top
      anchors.topMargin: 32
      width: Math.min(460, Math.round(parent.width * 0.30))
      height: visible ? sansCol.implicitHeight + 16 : 0
      color: "transparent"
      border.width: 0
      clip: true

      // Fine static horizontal fading gradient line at top
      Rectangle {
        width: parent.width
        height: 1
        anchors.top: parent.top
        gradient: Gradient {
          orientation: Gradient.Horizontal
          GradientStop { position: 0.0; color: Qt.rgba(0.02, 0.71, 0.83, 0.65) }
          GradientStop { position: 0.65; color: Qt.rgba(0.02, 0.71, 0.83, 0.25) }
          GradientStop { position: 1.0; color: "transparent" }
        }
      }

      Column {
        id: sansCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: 8
        spacing: 6

        Item {
          width: parent.width
          height: Math.max(sansTitleTxt.implicitHeight, infoconBadge.height)

          Text {
            id: sansTitleTxt
            anchors.left: parent.left
            anchors.right: infoconBadge.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "Radar  " + strings.t("threat.sansTitle")
            color: "#22D3EE"
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            elide: Text.ElideRight
          }

          Rectangle {
            id: infoconBadge
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: infoconTxt.implicitHeight + 6
            width: infoconTxt.implicitWidth + 14
            radius: height / 2
            color: Qt.rgba(root.threatInfoconColor.r, root.threatInfoconColor.g, root.threatInfoconColor.b, 0.18)
            border.width: 1
            border.color: Qt.rgba(root.threatInfoconColor.r, root.threatInfoconColor.g, root.threatInfoconColor.b, 0.65)

            Text {
              id: infoconTxt
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: strings.t("threat.infocon").arg(root.threatInfoconStatus)
              color: root.threatInfoconColor
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 1)
              font.bold: true
            }
          }
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: strings.t("threat.sansSubtitle")
          color: Commons.Color.lock.placeholder
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }

        Repeater {
          model: root.threatTopPorts

          Column {
            required property var modelData
            required property int index
            readonly property int maxRecs: root.threatTopPorts.length > 0 ? Math.max(1, Number(root.threatTopPorts[0].records || 1)) : 1
            readonly property real baseRatio: Math.max(0.18, Math.min(1.0, Number(modelData.records || 0) / maxRecs))
            width: sansCol.width
            spacing: 3

            Item {
              width: parent.width
              height: 16

              Text {
                id: portRowLeftTxt
                anchors.left: parent.left
                anchors.right: portRowRightTxt.left
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: strings.t("threat.portRow")
                  .arg(String(modelData.port || 22))
                  .arg(ProximityModel.safeText(modelData.service || "TCP", 14))
                color: index === 0 ? "#F97316" : Commons.Color.lock.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
                elide: Text.ElideRight
              }

              Text {
                id: portRowRightTxt
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: strings.t("threat.portStats")
                  .arg(Commons.I18n.formatNumber(Number(modelData.records || 0)))
                  .arg(Commons.I18n.formatNumber(Number(modelData.sources || 0)))
                color: Commons.Color.lock.placeholder
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption - 1)
              }
            }

            // Static attack intensity rounded capsule bar
            Rectangle {
              width: parent.width
              height: 5
              radius: 2.5
              color: Qt.rgba(1, 1, 1, 0.08)

              Rectangle {
                width: Math.round(parent.width * baseRatio)
                height: parent.height
                radius: 2.5
                color: index === 0 ? "#EF4444" : (index === 1 ? "#F97316" : "#06B6D4")
              }
            }
          }
        }
      }
    }

    // ---- 1B. Top-Right Static Floating HUD: Real-Time Hardware Telemetry ----
    Rectangle {
      id: systemTelemetryCard
      objectName: "systemTelemetryCard"
      visible: root.cyberHudEnabled && !root.uiHalo && root.systemTelemetryData !== null
      anchors.right: parent.right
      anchors.rightMargin: 36
      anchors.top: parent.top
      anchors.topMargin: 32
      width: Math.min(460, Math.round(parent.width * 0.30))
      height: visible ? sysCol.implicitHeight + 16 : 0
      color: "transparent"
      border.width: 0
      clip: true

      // Fine static horizontal fading gradient line at top (right-aligned)
      Rectangle {
        width: parent.width
        height: 1
        anchors.top: parent.top
        gradient: Gradient {
          orientation: Gradient.Horizontal
          GradientStop { position: 0.0; color: "transparent" }
          GradientStop { position: 0.35; color: Qt.rgba(0.02, 0.71, 0.83, 0.25) }
          GradientStop { position: 1.0; color: Qt.rgba(0.02, 0.71, 0.83, 0.65) }
        }
      }

      Column {
        id: sysCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: 8
        spacing: 6

        // Header Row: Title + Uptime Pill Badge
        Item {
          width: parent.width
          height: Math.max(sysTitleTxt.implicitHeight, sysUptimeBadge.height)

          Text {
            id: sysTitleTxt
            anchors.left: parent.left
            anchors.right: sysUptimeBadge.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "󰍛  " + strings.t("sys.panelTitle").arg(root.sysCpuModel.toUpperCase())
            color: "#22D3EE"
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            elide: Text.ElideRight
          }

          Rectangle {
            id: sysUptimeBadge
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: sysUptimeTxt.implicitHeight + 6
            width: sysUptimeTxt.implicitWidth + 14
            radius: height / 2
            color: Qt.rgba(0.06, 0.73, 0.51, 0.18)
            border.width: 1
            border.color: Qt.rgba(0.06, 0.73, 0.51, 0.65)

            Text {
              id: sysUptimeTxt
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: "󰔟 " + strings.t("sys.uptimeBadge").arg(root.sysUptime)
              color: "#10B981"
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 1)
              font.bold: true
            }
          }
        }

        // Subtitle Row: CPU model, threads, fan RPM, load avg
        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: strings.t("sys.subtitle")
            .arg(root.sysCpuModel)
            .arg(String(root.sysCpuCores))
            .arg(String(root.sysFanRpm))
            .arg(root.sysLoadAvg)
          color: Commons.Color.lock.placeholder
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          elide: Text.ElideRight
        }

        // 4 Real-Time Hardware Progress Bars (CPU, RAM, GPU, NVMe)
        Repeater {
          model: root.sysMetricRows

          Column {
            required property var modelData
            required property int index
            readonly property real barRatio: Math.max(0.06, Math.min(1.0, Number(modelData.pct || 0) / 100.0))
            width: sysCol.width
            spacing: 3

            Item {
              width: parent.width
              height: 16

              Text {
                id: sysRowLeftTxt
                anchors.left: parent.left
                anchors.right: sysRowRightTxt.left
                anchors.rightMargin: 8
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: String(modelData.left || "")
                color: index === 0 ? "#22D3EE" : Commons.Color.lock.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                font.bold: true
                elide: Text.ElideRight
              }

              Text {
                id: sysRowRightTxt
                anchors.right: parent.right
                anchors.verticalCenter: parent.verticalCenter
                textFormat: Text.PlainText
                text: String(modelData.right || "")
                color: Commons.Color.lock.placeholder
                font.family: Style.font.family
                font.pixelSize: Math.max(9, Style.font.caption - 1)
              }
            }

            Rectangle {
              width: parent.width
              height: 5
              radius: 2.5
              color: Qt.rgba(1, 1, 1, 0.08)

              Rectangle {
                width: Math.round(parent.width * barRatio)
                height: parent.height
                radius: 2.5
                color: modelData.barColor || "#06B6D4"
              }
            }
          }
        }

        // Thermal & Fan Summary Capsule Pill
        Rectangle {
          width: parent.width
          height: 24
          radius: height / 2
          color: root.sysCpuTemp > 80 ? Qt.rgba(0.94, 0.27, 0.27, 0.16) : Qt.rgba(0.02, 0.71, 0.83, 0.12)
          border.width: 1
          border.color: root.sysCpuTemp > 80 ? Qt.rgba(0.94, 0.27, 0.27, 0.45) : Qt.rgba(0.02, 0.71, 0.83, 0.32)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.right: parent.right
            anchors.rightMargin: 12
            textFormat: Text.PlainText
            text: "󰔏  " + strings.t("sys.thermalPill")
              .arg(String(root.sysCpuTemp))
              .arg(String(root.sysGpuTemp))
              .arg(String(root.sysNvmeTemp))
              .arg(String(root.sysFanRpm))
            color: root.sysCpuTemp > 80 ? "#FCA5A5" : "#67E8F9"
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            elide: Text.ElideRight
          }
        }

        // Battery, Swap & Uptime Summary Capsule Pill
        Rectangle {
          width: parent.width
          height: 24
          radius: height / 2
          color: Qt.rgba(0.06, 0.73, 0.51, 0.10)
          border.width: 1
          border.color: Qt.rgba(0.06, 0.73, 0.51, 0.28)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.right: parent.right
            anchors.rightMargin: 12
            textFormat: Text.PlainText
            text: "󰁹  " + strings.t("sys.powerPill")
              .arg(String(root.sysBatteryPercent))
              .arg(root.sysBatteryStatus)
              .arg(root.sysSwapUsed)
              .arg(root.sysUptime)
            color: "#10B981"
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            elide: Text.ElideRight
          }
        }

        // Physical FIDO2 Hardware Key Status Capsule Pill inside Hardware Telemetry HUD
        Rectangle {
          width: parent.width
          height: 24
          radius: height / 2
          color: Qt.rgba(root.fidoPillAccent.r, root.fidoPillAccent.g, root.fidoPillAccent.b, 0.14)
          border.width: 1
          border.color: Qt.rgba(root.fidoPillAccent.r, root.fidoPillAccent.g, root.fidoPillAccent.b, 0.42)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.right: parent.right
            anchors.rightMargin: 12
            textFormat: Text.PlainText
            text: ((root.fidoPresent && !root.fidoBlockedByPhone) ? "󰌆  " : "󰌊  ") + (
              root.fidoPresent
                ? (root.fidoBlockedByPhone
                    ? strings.t("sys.fidoPillBlocked")
                    : strings.t("sys.fidoPillInserted").arg(root.safeFidoLabel))
                : strings.t("sys.fidoPillMissing")
            )
            color: (root.fidoPresent && root.fidoBlockedByPhone) ? "#FCA5A5" : root.fidoPillAccent
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            elide: Text.ElideRight
          }
        }
      }
    }

    // ---- 2. Bottom-Left Static Floating HUD: CVE Vulnerability Advisories ----
    Rectangle {
      id: threatIntelCard
      objectName: "cyberThreatIntelCard"
      visible: root.cyberHudEnabled && !root.uiHalo && root.threatAdvisories.length > 0
      anchors.left: parent.left
      anchors.leftMargin: 36
      anchors.bottom: parent.bottom
      anchors.bottomMargin: 82
      width: Math.min(460, Math.round(parent.width * 0.30))
      height: visible ? threatCol.implicitHeight + 16 : 0
      color: "transparent"
      border.width: 0
      clip: true

      // Fine static horizontal fading gradient line at top
      Rectangle {
        width: parent.width
        height: 1
        anchors.top: parent.top
        gradient: Gradient {
          orientation: Gradient.Horizontal
          GradientStop { position: 0.0; color: Qt.rgba(0.02, 0.71, 0.83, 0.65) }
          GradientStop { position: 0.65; color: Qt.rgba(0.02, 0.71, 0.83, 0.25) }
          GradientStop { position: 1.0; color: "transparent" }
        }
      }

      Column {
        id: threatCol
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: 8
        spacing: 6

        // Header Row: Title + Static LIVE CVE Pill Badge
        Item {
          width: parent.width
          height: Math.max(threatTitleTxt.implicitHeight, liveCveBadge.height)

          Text {
            id: threatTitleTxt
            anchors.left: parent.left
            anchors.right: liveCveBadge.left
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "󰒃  " + strings.t("threat.cvePanelTitle")
            color: "#22D3EE"
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            elide: Text.ElideRight
          }

          Rectangle {
            id: liveCveBadge
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            height: liveCveTxt.implicitHeight + 6
            width: liveCveTxt.implicitWidth + 14
            radius: height / 2
            color: Qt.rgba(0.98, 0.45, 0.09, 0.18)
            border.width: 1
            border.color: Qt.rgba(0.98, 0.45, 0.09, 0.65)

            Text {
              id: liveCveTxt
              anchors.centerIn: parent
              textFormat: Text.PlainText
              text: strings.t("threat.cveLiveBadge")
              color: "#F97316"
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 1)
              font.bold: true
            }
          }
        }

        Repeater {
          model: root.threatAdvisories

          Rectangle {
            required property var modelData
            required property int index
            readonly property string sev: ProximityModel.safeText(modelData.severity || "HIGH", 10).toUpperCase()
            readonly property color sevColor: sev === "CRITICAL" ? "#EF4444" : (sev === "HIGH" ? "#F97316" : (sev === "MEDIUM" ? "#F59E0B" : "#06B6D4"))

            width: threatCol.width
            height: 26
            radius: height / 2
            color: Qt.rgba(0.02, 0.06, 0.10, 0.45)
            border.width: 1
            border.color: Qt.rgba(0.02, 0.71, 0.83, 0.25)

            Row {
              anchors.fill: parent
              anchors.leftMargin: 6
              anchors.rightMargin: 10
              spacing: 8

              Rectangle {
                id: sevPill
                height: 18
                width: sevTxt.implicitWidth + 12
                radius: 9
                anchors.verticalCenter: parent.verticalCenter
                color: Qt.rgba(sevColor.r, sevColor.g, sevColor.b, 0.20)
                border.width: 1
                border.color: Qt.rgba(sevColor.r, sevColor.g, sevColor.b, 0.65)

                Text {
                  id: sevTxt
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: sev
                  color: sevColor
                  font.family: Style.font.family
                  font.pixelSize: Math.max(9, Style.font.caption - 2)
                  font.bold: true
                }
              }

              Text {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - sevPill.width - 16
                textFormat: Text.PlainText
                text: ProximityModel.safeText(modelData.id || "", 20) + " — " + ProximityModel.safeText(modelData.summary || "", 68)
                color: Commons.Color.lock.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }
          }
        }
      }
    }

    // ---- 3. Bottom-Right Static Floating HUD: Botnet C2 Shield & Socket Inspector ----
    Rectangle {
      id: c2ShieldCard
      objectName: "botnetC2ShieldCard"
      visible: root.cyberHudEnabled && !root.uiHalo && root.threatIntelData !== null
      anchors.right: parent.right
      anchors.rightMargin: 36
      anchors.bottom: parent.bottom
      anchors.bottomMargin: 82
      width: Math.min(460, Math.round(parent.width * 0.30))
      height: visible ? c2Col.implicitHeight + 16 : 0
      color: "transparent"
      border.width: 0
      clip: true

      // Fine static horizontal fading gradient line at top
      Rectangle {
        width: parent.width
        height: 1
        anchors.top: parent.top
        gradient: Gradient {
          orientation: Gradient.Horizontal
          GradientStop { position: 0.0; color: "transparent" }
          GradientStop { position: 0.35; color: root.threatC2Alert ? Qt.rgba(0.94, 0.27, 0.27, 0.30) : Qt.rgba(0.06, 0.73, 0.51, 0.30) }
          GradientStop { position: 1.0; color: root.threatC2Alert ? Qt.rgba(0.94, 0.27, 0.27, 0.70) : Qt.rgba(0.06, 0.73, 0.51, 0.70) }
        }
      }

      Column {
        id: c2Col
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.topMargin: 8
        spacing: 6

        // Header Row
        Item {
          width: parent.width
          height: c2TitleTxt.implicitHeight + 2

          Text {
            id: c2TitleTxt
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            textFormat: Text.PlainText
            text: "󰛳  " + strings.t("threat.c2PanelTitle")
            color: root.threatC2Alert ? "#EF4444" : "#10B981"
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            elide: Text.ElideRight
          }
        }

        // Botnet C2 Blocklist / Alert Capsule Pill (abuse.ch Feodo Tracker)
        Rectangle {
          width: parent.width
          height: 24
          radius: height / 2
          color: root.threatC2Alert ? Qt.rgba(0.94, 0.27, 0.27, 0.20) : Qt.rgba(0.02, 0.71, 0.83, 0.12)
          border.width: 1
          border.color: root.threatC2Alert ? Qt.rgba(0.94, 0.27, 0.27, 0.62) : Qt.rgba(0.02, 0.71, 0.83, 0.35)

          Text {
            anchors.verticalCenter: parent.verticalCenter
            anchors.left: parent.left
            anchors.leftMargin: 12
            anchors.right: parent.right
            anchors.rightMargin: 12
            textFormat: Text.PlainText
            text: root.threatC2Alert
              ? ("󰀦  " + strings.t("threat.c2Alert").arg(root.threatC2Matches).arg(root.threatC2Sample))
              : ("󰛳  " + strings.t("threat.c2BlockedRow").arg(root.threatC2Sample))
            color: root.threatC2Alert ? "#FCA5A5" : "#67E8F9"
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
            font.bold: true
            elide: Text.ElideRight
          }
        }

        Text {
          width: parent.width
          textFormat: Text.PlainText
          text: strings.t("threat.c2SocketsHeader").arg(root.threatActiveSockets)
          color: Commons.Color.lock.placeholder
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
          font.bold: true
          elide: Text.ElideRight
        }

        Repeater {
          model: root.threatSocketSamples

          Rectangle {
            required property string modelData
            required property int index
            width: c2Col.width
            height: 24
            radius: height / 2
            color: Qt.rgba(0.06, 0.73, 0.51, 0.10)
            border.width: 1
            border.color: Qt.rgba(0.06, 0.73, 0.51, 0.28)

            Row {
              anchors.left: parent.left
              anchors.leftMargin: 10
              anchors.right: c2CleanLabel.left
              anchors.rightMargin: 8
              anchors.verticalCenter: parent.verticalCenter
              spacing: 6
              clip: true

              Rectangle {
                width: 6
                height: 6
                radius: 3
                anchors.verticalCenter: parent.verticalCenter
                color: "#10B981"
              }

              Text {
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width - 14
                textFormat: Text.PlainText
                text: ProximityModel.safeText(modelData, 42)
                color: Commons.Color.lock.text
                font.family: Style.font.family
                font.pixelSize: Style.font.caption
                elide: Text.ElideRight
              }
            }

            Text {
              id: c2CleanLabel
              anchors.right: parent.right
              anchors.rightMargin: 10
              anchors.verticalCenter: parent.verticalCenter
              textFormat: Text.PlainText
              text: strings.t("threat.c2SocketClean")
              color: "#10B981"
              font.family: Style.font.family
              font.pixelSize: Math.max(9, Style.font.caption - 1)
              font.bold: true
            }
          }
        }
      }
    }
  }
}
