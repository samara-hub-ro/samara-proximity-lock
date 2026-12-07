import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import "FingerprintModel.js" as FingerprintModel
import "ProximityModel.js" as ProximityModel
import "Bridge.js" as Bridge

Item {
  id: root

  PluginTranslations {
    id: strings
    overrideLanguage: root.btSettings && root.btSettings.language ? String(root.btSettings.language) : "ro"
  }

  property var shell: null
  property var manifest: null
  property string omarchyPath: ""

  readonly property string home: Quickshell.env("HOME")
  readonly property string stateHome: home + "/.local/state"
  readonly property string userName: Quickshell.env("USER") || Quickshell.env("LOGNAME")
  readonly property string currentBackgroundLink: stateHome + "/omarchy/current/background"

  readonly property string pluginDir: {
    var dir = manifest && manifest.__sourceDir ? String(manifest.__sourceDir) : ""
    if (dir === "") dir = String(Qt.resolvedUrl(".")).replace(/^file:\/\//, "")
    return dir.replace(/\/$/, "")
  }
  readonly property string btHelperBin: pluginDir + "/bin/proximity-lock-bt"

  // ---- Session Lock & PAM State -------------------------------------------
  property bool lockRequested: false
  property bool pendingSessionLock: false
  property bool authenticatingPassword: false
  property bool fingerprintAuthenticating: false
  property bool passwordPamConfigured: false
  property bool fingerprintConfigured: false
  property int fingerprintUnreachedStreak: 0
  property bool fingerprintAttemptReachedDevice: false
  property bool fingerprintAttemptFastError: false
  property double fingerprintAttemptPromptedAtMs: 0
  property double fingerprintLastNudgeMs: 0
  property double fingerprintLastSettleMs: 0
  property double fingerprintResumedAtMs: 0
  property int fingerprintProbeStreak: 0
  property bool fingerprintPaused: false
  property bool fingerprintSleptWhilePaused: false
  property double fingerprintRetryDueMs: 0
  property int fingerprintRetryBackoffMs: 0
  property int knownScreenCount: 0
  property bool previewVisible: false
  property string enteredPassword: ""
  property string pendingPassword: ""
  property string failureMessage: ""
  property int failedAttempts: 0
  property string backgroundPath: ""
  property string videoPosterPath: ""
  property int backgroundVersion: 0
  property string backgroundSignature: ""
  property string lastEvent: "init"
  property string lastEventAt: ""
  readonly property bool videoBackground: Util.isVideoPath(backgroundPath)
  property bool strandedLock: false
  property bool strandedLockResolved: false

  readonly property bool locked: lockRequested || sessionLock.locked || sessionLock.secure

  function currentlyLocked() {
    return lockRequested || sessionLock.locked || sessionLock.secure
  }

  readonly property bool authenticating: authenticatingPassword || fingerprintAuthenticating || fidoAuthenticating
  readonly property bool fingerprintUnavailable: FingerprintModel.isUnavailable(fingerprintProbeStreak) || (fingerprintConfigured && (!fingerprintAttemptReachedDevice || fingerprintAttemptFastError) && FingerprintModel.isUnavailable(fingerprintUnreachedStreak))

  // ---- Omalock Bluetooth Proximity & Security State -----------------------
  property bool btAdapterPresent: true
  property bool btAdapterPowered: true
  property string btAdapterAddress: ""
  property var enrolledDevice: null
  property var pairedDevices: []
  property var btSettings: ({
    enabled: true,
    language: "ro",
    autoLock: true,
    autoUnlock: false,
    distanceLock: true,
    graceSeconds: 5,
    distancePreset: "far",
    unlockMinPreset: "far",
    reconnectIntervalSec: 4,
    notifications: true,
    cyberHud: true,
    lockScreenTimeoutSec: 3600,
    weatherCity: "București",
    fidoEnabled: true,
    fidoLockOnUnplug: true,
    fidoRequirePhone: false
  })

  property int smoothedSignal: 0
  property string proximityZone: "disconnected"
  property int graceRemainingSec: 0
  property string graceReason: "" // "disconnect" | "distance" | ""
  property bool smartPaused: false
  property bool lockedByProximity: false
  property bool manualLockHold: false
  property double lockStartedAtMs: 0
  property bool btReconnecting: false
  property double lastReconnectAttemptMs: 0
  property double lastSpoofLogMs: 0
  property var activityLog: [] // [{ time: "HH:MM:SS", key: "...", arg1: "", arg2: "", alert: false }]
  property var intruderLog: []
  property var sessionIntruders: []
  property var weatherData: null
  property var threatIntelData: null
  property var systemTelemetryData: null
  // System posture (7 categories around the Halo). Polled only while the screen is locked; cleared on unlock.
  property var postureData: null
  property var fido2Data: null
  property bool fidoPresent: false
  property string fidoDeviceName: ""
  property string fidoVendorProduct: ""
  property string fidoDevicePath: ""
  property bool fidoPamConfigured: false
  property bool fidoEnrolled: false
  property bool fidoHasPresenceOnly: true
  property bool fidoPresenceKnown: false
  property bool fidoAuthenticating: false
  property string fidoStatusMessage: ""
  property bool fidoUnlockAnimating: false
  property int fidoInsertedPulseToken: 0
  property bool screenBlanked: false

  readonly property bool btEnabled: !btSettings || btSettings.enabled !== false
  readonly property bool btEnrolled: !!(enrolledDevice && enrolledDevice.address)
  readonly property bool btConnected: !!(enrolledDevice && enrolledDevice.connected)
  readonly property bool btCryptoVerified: !!(enrolledDevice && enrolledDevice.cryptoVerified)
  readonly property string btDeviceName: enrolledDevice && enrolledDevice.name ? String(enrolledDevice.name) : ""
  readonly property string btDeviceMac: enrolledDevice && enrolledDevice.address ? String(enrolledDevice.address) : ""

  readonly property bool fidoConfigured: fidoPamConfigured && fidoEnrolled
  readonly property bool fidoEnabled: !(btSettings && btSettings.fidoEnabled === false)
  readonly property bool fidoLockOnUnplug: !(btSettings && btSettings.fidoLockOnUnplug === false)
  readonly property bool fidoRequirePhone: !!(btSettings && btSettings.fidoRequirePhone === true)
  readonly property bool btDistanceWeak: {
    if (!btConnected || !btCryptoVerified) return true
    if (enrolledDevice && enrolledDevice.l2capReachable === false) return true
    var distLockOn = !btSettings || btSettings.distanceLock !== false
    var distPreset = btSettings && btSettings.distancePreset ? String(btSettings.distancePreset) : "far"
    return distLockOn && ProximityModel.isSignalWeakForPreset(smoothedSignal, distPreset)
  }
  readonly property bool fidoPhoneAuthorized: {
    // Allow FIDO2 touch unlock whenever:
    // 1. fidoRequirePhone is false (default: FIDO key works even when phone is disconnected), OR
    // 2. The session was locked manually ("Lock Now" / Super+L -> manualLockHold is true), OR
    // 3. Bluetooth Proximity Lock is disabled (btEnabled is false), OR
    // 4. The enrolled phone is connected, cryptographically verified, and within perimeter.
    if (!fidoRequirePhone || !btEnabled || manualLockHold) return true
    return btEnrolled && btConnected && btCryptoVerified && !btDistanceWeak
  }
  readonly property bool fidoCanUnlock: fidoEnabled && fidoConfigured && fidoPresent && fidoPhoneAuthorized
  readonly property bool fidoBlockedByPhone: fidoEnabled && fidoPresent && fidoRequirePhone && btEnabled && !manualLockHold && !fidoPhoneAuthorized

  function pushActivityLog(key, arg1, arg2, isAlert) {
    var entry = {
      time: ProximityModel.formatTimeHHMMSS(new Date()),
      key: String(key || ""),
      arg1: ProximityModel.safeText(arg1, 32),
      arg2: ProximityModel.safeText(arg2, 32),
      alert: !!isAlert
    }
    var next = [entry].concat(activityLog.slice(0, 14))
    activityLog = next
    publishBridge()
  }

  function sendNotification(title, body, urgency) {
    if (!btSettings || btSettings.notifications === false) return
    var safeTitle = ProximityModel.safeText(title, 64)
    var safeBody = ProximityModel.safeText(body, 140)
    var urg = urgency === "critical" ? "critical" : "normal"
    Quickshell.execDetached(["notify-send", "-a", "Proximity Lock", "-u", urg, "-i", "dialog-password", safeTitle, safeBody])
  }

  // ---- Bridge Facade for BarWidget.qml and Panel.qml ----------------------
  readonly property var bridgeFacade: ({
    locked: root.locked,
    enabled: root.btEnabled,
    adapterPresent: root.btAdapterPresent,
    adapterPowered: root.btAdapterPowered,
    adapterAddress: root.btAdapterAddress,
    enrolled: root.enrolledDevice,
    pairedDevices: root.pairedDevices,
    settings: root.btSettings,
    smoothedSignal: root.smoothedSignal,
    proximityZone: root.proximityZone,
    graceRemainingSec: root.graceRemainingSec,
    graceReason: root.graceReason,
    smartPaused: root.smartPaused,
    reconnecting: root.btReconnecting,
    activityLog: root.activityLog,
    intruders: root.intruderLog,
    weather: root.weatherData,
    threatIntel: root.threatIntelData,
    posture: root.postureData,
    fido2: root.fido2Data,
    fidoPresent: root.fidoPresent,
    fidoDeviceName: root.fidoDeviceName,
    fidoVendorProduct: root.fidoVendorProduct,
    fidoDevicePath: root.fidoDevicePath,
    fidoConfigured: root.fidoConfigured,
    fidoCanUnlock: root.fidoCanUnlock,
    fidoBlockedByPhone: root.fidoBlockedByPhone,
    refresh: function() { root.requestBtPoll(false) },
    reconnectNow: function() { root.requestBtPoll(true) },
    enrollDevice: function(mac) { root.runBtCommand(["enroll", String(mac || "")]) },
    unenrollDevice: function() { root.runBtCommand(["unenroll"]) },
    setSetting: function(key, val) { root.runBtCommand(["set", String(key || ""), String(val)]) },
    toggleEnabled: function() { root.runBtCommand(["toggle"]) },
    setEnabled: function(val) { root.runBtCommand(["set", "enabled", String(!!val)]) },
    clearIntruders: function() { root.runBtCommand(["clear-intruders"]) },
    refreshWeather: function() { root.requestWeatherRefresh(true) },
    resumeSmartPause: function() {
      root.smartPaused = false
      root.publishBridge()
      root.requestBtPoll(false)
    },
    lockNow: function() {
      root.cancelGraceCountdown()
      root.lockedByProximity = false
      root.manualLockHold = true
      root.beginLock()
      Quickshell.execDetached(["omarchy", "system", "lock"])
    },
    openBluetoothPanel: function() {
      Quickshell.execDetached(["omarchy-shell", "shell", "summon", "omarchy.bluetooth", "{}"])
    }
  })

  function publishBridge() {
    Bridge.publish({
      locked: root.locked,
      enabled: root.btEnabled,
      adapterPresent: root.btAdapterPresent,
      adapterPowered: root.btAdapterPowered,
      adapterAddress: root.btAdapterAddress,
      enrolled: root.enrolledDevice,
      pairedDevices: root.pairedDevices,
      settings: root.btSettings,
      smoothedSignal: root.smoothedSignal,
      proximityZone: root.proximityZone,
      graceRemainingSec: root.graceRemainingSec,
      graceReason: root.graceReason,
      smartPaused: root.smartPaused,
      reconnecting: root.btReconnecting,
      activityLog: root.activityLog,
      intruders: root.intruderLog,
      weather: root.weatherData,
      threatIntel: root.threatIntelData,
    posture: root.postureData,
      fido2: root.fido2Data,
      fidoPresent: root.fidoPresent,
      fidoDeviceName: root.fidoDeviceName,
      fidoVendorProduct: root.fidoVendorProduct,
      fidoDevicePath: root.fidoDevicePath,
      fidoConfigured: root.fidoConfigured,
      fidoCanUnlock: root.fidoCanUnlock,
      fidoBlockedByPhone: root.fidoBlockedByPhone,
      refresh: root.bridgeFacade.refresh,
      reconnectNow: root.bridgeFacade.reconnectNow,
      enrollDevice: root.bridgeFacade.enrollDevice,
      unenrollDevice: root.bridgeFacade.unenrollDevice,
      setSetting: root.bridgeFacade.setSetting,
      toggleEnabled: root.bridgeFacade.toggleEnabled,
      setEnabled: root.bridgeFacade.setEnabled,
      clearIntruders: root.bridgeFacade.clearIntruders,
      refreshWeather: root.bridgeFacade.refreshWeather,
      resumeSmartPause: root.bridgeFacade.resumeSmartPause,
      lockNow: root.bridgeFacade.lockNow,
      openBluetoothPanel: root.bridgeFacade.openBluetoothPanel
    })
  }

  function requestBtPoll(forceReconnect) {
    if (btPollProc.running) return
    if (forceReconnect) {
      btReconnecting = true
      lastReconnectAttemptMs = Date.now()
      btPollProc.command = [root.btHelperBin, "reconnect"]
    } else {
      btPollProc.command = [root.btHelperBin, "status"]
    }
    btPollProc.running = true
  }

  function runBtCommand(args) {
    if (btActionProc.running) return
    var verb = args && args.length > 0 ? String(args[0]) : ""
    btActionProc.lastVerb = verb
    btActionProc.lastArg = args && args.length > 1 ? String(args[1]) : ""
    btActionProc.command = [root.btHelperBin].concat(args)
    btActionProc.running = true
  }

  function requestWeatherRefresh(force) {
    if (weatherProc.running) return
    weatherProc.command = force ? [root.btHelperBin, "weather", "--force"] : [root.btHelperBin, "weather"]
    weatherProc.running = true
  }

  // The owner marked an alert as seen: accept that item as normal (the helper also journals it), then refresh.
  function requestPostureAck(rowId, label) {
    if (postureAckProc.running || !currentlyLocked()) return
    postureAckProc.command = [root.btHelperBin, "posture-ack", String(rowId), String(label)]
    postureAckProc.running = true
  }

  function requestPosture() {
    if (postureProc.running || !currentlyLocked()) return
    if (btSettings && btSettings.postureEnabled === false) return
    postureProc.running = true
  }

  // Append an event to the tamper-evident journal. Never carries passwords.
  function journalAdd(eventType, data) {
    Quickshell.execDetached([root.btHelperBin, "journal-add", String(eventType), JSON.stringify(data || ({}))])
  }

  function requestFidoPoll() {
    if (fidoPollProc.running) return
    fidoPollProc.running = true
  }

  function applyFido2Object(fidoObj) {
    if (!fidoObj || typeof fidoObj !== "object") return
    fido2Data = fidoObj
    fidoPamConfigured = fidoObj.pamConfigured === true
    fidoEnrolled = fidoObj.enrolled === true
    fidoHasPresenceOnly = fidoObj.hasPresenceOnly !== false

    var nextPresent = fidoObj.present === true
    var prevPresent = fidoPresent
    var wasKnown = fidoPresenceKnown

    if (nextPresent) {
      if (fidoObj.deviceName) fidoDeviceName = ProximityModel.safeText(fidoObj.deviceName, 48)
      if (fidoObj.vendorProduct) fidoVendorProduct = ProximityModel.safeText(fidoObj.vendorProduct, 16)
      if (fidoObj.devicePath) fidoDevicePath = ProximityModel.safeText(fidoObj.devicePath, 24)
    }

    var keyLabel = ProximityModel.safeText(fidoDeviceName || "YubiKey FIDO2", 28)

    if (wasKnown && nextPresent !== prevPresent) {
      fidoPresent = nextPresent
      if (!nextPresent) {
        // Physical FIDO2 key was unplugged from USB
        abortFido2()
        logEvent("fido2-key-removed")
        if (!currentlyLocked() && fidoEnabled && fidoLockOnUnplug) {
          cancelGraceCountdown()
          lockedByProximity = true
          manualLockHold = false
          pushActivityLog("log.fidoUnplugLocked", keyLabel, "", false)
          sendNotification("Proximity Lock", strings.t("log.fidoUnplugLocked").arg(keyLabel), "normal")
          beginLock()
          Quickshell.execDetached(["omarchy", "system", "lock"])
        }
      } else {
        // Physical FIDO2 key was plugged into USB
        fidoInsertedPulseToken += 1
        logEvent("fido2-key-attached")
        pushActivityLog("log.fidoAttached", keyLabel, "", false)
        if (currentlyLocked()) {
          runWake()
          if (sessionLock.secure && fidoCanUnlock) {
            startFido2()
          }
        }
      }
    } else {
      fidoPresent = nextPresent
    }

    fidoPresenceKnown = true

    if (currentlyLocked() && sessionLock.secure && !screenBlanked) {
      if (fidoCanUnlock && !fidoAuthenticating && !fidoRetryTimer.running) {
        startFido2()
      } else if (!fidoCanUnlock && (fidoAuthenticating || fido2Pam.active)) {
        abortFido2()
      }
    }

    publishBridge()
  }

  function cancelGraceCountdown() {
    if (graceCountdownTimer.running || graceRemainingSec > 0) {
      graceCountdownTimer.stop()
      graceRemainingSec = 0
      graceReason = ""
    }
  }

  function startGraceCountdown(reason) {
    if (currentlyLocked() || smartPaused || !btEnabled) {
      cancelGraceCountdown()
      return
    }
    if (!btSettings || btSettings.autoLock === false) {
      cancelGraceCountdown()
      return
    }
    if (graceCountdownTimer.running) return
    var totalSec = Math.max(2, Math.min(60, Number(btSettings.graceSeconds || 5)))
    graceReason = String(reason || "disconnect")
    graceRemainingSec = totalSec
    graceCountdownTimer.start()
  }

  function applyBtPayload(rawText) {
    btReconnecting = false
    var data = null
    try {
      data = JSON.parse(String(rawText || ""))
    } catch (e) {
      return
    }
    if (!data || typeof data !== "object") return

    if (data.adapter && typeof data.adapter === "object") {
      btAdapterPresent = data.adapter.present !== false
      btAdapterPowered = data.adapter.powered !== false
      btAdapterAddress = String(data.adapter.address || "")
    }
    if (data.settings && typeof data.settings === "object") {
      btSettings = data.settings
    }
    if (Array.isArray(data.pairedDevices)) {
      pairedDevices = data.pairedDevices.slice(0, 32)
    }
    if (Array.isArray(data.intruders)) {
      intruderLog = data.intruders.slice(0, 50)
    }
    if (data.weather && typeof data.weather === "object") {
      weatherData = data.weather
    }
    if (data.threatIntel && typeof data.threatIntel === "object") {
      threatIntelData = data.threatIntel
    }
    if (data.systemTelemetry && typeof data.systemTelemetry === "object") {
      systemTelemetryData = data.systemTelemetry
    }

    var enr = data.enrolled && typeof data.enrolled === "object" ? data.enrolled : null
    enrolledDevice = enr

    if (data.fido2 && typeof data.fido2 === "object") {
      applyFido2Object(data.fido2)
    }

    if (!btEnabled) {
      smartPaused = false
      cancelGraceCountdown()
      if (enr && enr.connected && enr.cryptoVerified) {
        smoothedSignal = ProximityModel.smoothSignal(smoothedSignal, enr.signalPercent)
        proximityZone = ProximityModel.zoneFromPercent(smoothedSignal)
      } else {
        smoothedSignal = 0
        proximityZone = "disconnected"
      }
      publishBridge()
      return
    }

    if (!enr || !enr.address) {
      smoothedSignal = 0
      proximityZone = "disconnected"
      smartPaused = false
      cancelGraceCountdown()
      publishBridge()
      return
    }

    var devLabel = ProximityModel.safeText(enr.name || enr.address, 32)

    // Detect unencrypted / unauthenticated connection attempts (anti-spoofing guard)
    if (enr.connected && !enr.cryptoVerified) {
      smoothedSignal = 0
      proximityZone = "disconnected"
      var nowMs = Date.now()
      if (nowMs - lastSpoofLogMs > 15000) {
        lastSpoofLogMs = nowMs
        pushActivityLog("log.spoofBlocked", devLabel, "", true)
      }
      if (!currentlyLocked()) {
        startGraceCountdown("disconnect")
      }
      publishBridge()
      return
    }

    if (enr.connected && enr.cryptoVerified) {
      if (enr.l2capReachable === false) {
        smoothedSignal = Math.max(5, Math.min(20, Number(enr.signalPercent || 10)))
      } else {
        smoothedSignal = ProximityModel.smoothSignal(smoothedSignal, enr.signalPercent)
      }
      proximityZone = ProximityModel.zoneFromPercent(smoothedSignal)

      var distLockOn = !btSettings || btSettings.distanceLock !== false
      var distPreset = btSettings && btSettings.distancePreset ? String(btSettings.distancePreset) : "far"
      var unlockPreset = btSettings && btSettings.unlockMinPreset ? String(btSettings.unlockMinPreset) : "far"
      // RSSI necunoscut: nu putem judeca distanța (deci nu blocăm "pe distanță"; deconectarea blochează
      // oricum) și NU permitem deblocarea automată (fail-closed).
      var rssiKnown = enr.rssiKnown !== false
      var weakByDistance = distLockOn && rssiKnown && ProximityModel.isSignalWeakForPreset(smoothedSignal, distPreset)
      var strongForUnlock = rssiKnown && enr.l2capReachable !== false
        && ProximityModel.isSignalStrongEnoughForUnlock(smoothedSignal, unlockPreset, distPreset, distLockOn)

      // Clear Smart Pause automatically only once the verified phone is back within active range
      if (smartPaused && !weakByDistance) {
        smartPaused = false
        pushActivityLog("log.smartPauseOff", devLabel, "", false)
      }

      if (currentlyLocked()) {
        cancelGraceCountdown()
        // If locked manually while the phone was on the desk, only release the manual lock hold
        // once the phone actually leaves (weak signal or disconnect) so returning later can unlock.
        if (manualLockHold && weakByDistance) {
          manualLockHold = false
        }
        var lockSettled = sessionLock.locked && (Date.now() - root.lockStartedAtMs >= 3000)
        // Auto-Unlock check: when FIDO2 touch unlock is enabled & configured, the phone in range
        // activates the FIDO2 key instead of unlocking hands-free, unless autoUnlock is explicitly
        // enabled while FIDO2 touch requirement is turned off.
        if (btSettings.autoUnlock === true
            && ProximityModel.isHandsFreeUnlockAllowed(btSettings.context)
            && !fidoEnabled
            && !manualLockHold
            && lockSettled
            && strongForUnlock) {
          logEvent("proximity-lock-auto-unlock: " + enr.address)
          finishUnlock(true)
          pushActivityLog("log.autoUnlocked", devLabel, "", false)
          sendNotification("Proximity Lock", strings.t("log.autoUnlocked").arg(devLabel), "normal")
        } else if (sessionLock.secure && !screenBlanked && fidoCanUnlock && !fidoAuthenticating && !fidoRetryTimer.running) {
          startFido2()
        }
      } else {
        // Session is unlocked: check if distance lock should trigger
        if (weakByDistance) {
          startGraceCountdown("distance")
        } else {
          cancelGraceCountdown()
        }
      }
    } else {
      // Disconnected
      smoothedSignal = 0
      proximityZone = "disconnected"
      if (currentlyLocked()) {
        cancelGraceCountdown()
        // Release manualLockHold once the phone disconnects only if Bluetooth auto-unlock is used;
        // if FIDO2 key is plugged in, fidoRequirePhone=false still allows unlocking with the key.
        if (!fidoPresent) {
          manualLockHold = false
        }
        if (!fidoCanUnlock && (fidoAuthenticating || fido2Pam.active)) {
          abortFido2()
        }
      } else if (btAdapterPowered && btSettings.autoLock !== false && !smartPaused) {
        startGraceCountdown("disconnect")
      } else {
        cancelGraceCountdown()
      }
    }

    publishBridge()
  }

  // ---- Screen & Session Lock Helpers --------------------------------------
  function realScreenCount() {
    var screens = Quickshell.screens || []
    var count = 0
    for (var i = 0; i < screens.length; i++) {
      var screen = screens[i]
      if (screen && screen.name && screen.width > 0 && screen.height > 0) count += 1
    }
    return count
  }

  function hasRealScreen() {
    return realScreenCount() > 0
  }

  function queueSessionLock() {
    pendingSessionLock = true
    if (!sessionLockStabilizeTimer.running) logEvent("lock-pending: screen-stabilizing")
    sessionLockStabilizeTimer.restart()
    if (!pendingSessionLockTimer.running) pendingSessionLockTimer.start()
  }

  function requestSessionLock() {
    if (!lockRequested || sessionLock.locked || sessionLock.secure) return
    if (sessionLockStabilizeTimer.running) return

    if (!hasRealScreen()) {
      if (!pendingSessionLock || lastEvent !== "lock-pending: no-real-screen") logEvent("lock-pending: no-real-screen")
      pendingSessionLock = true
      if (!pendingSessionLockTimer.running) pendingSessionLockTimer.start()
      return
    }

    pendingSessionLock = false
    pendingSessionLockTimer.stop()
    sessionLock.locked = true
  }

  function checkStrandedLock() {
    if (strandedLockResolved || strandedLockCheckProc.running) return
    if (currentlyLocked()) {
      strandedLockResolved = true
      return
    }
    strandedLockCheckProc.running = true
  }

  function recoverStrandedLock() {
    if (!strandedLock || currentlyLocked() || !passwordPamConfigured) return
    strandedLock = false
    logEvent("lock-stranded: recovering")
    beginLock()
  }

  function refreshBackground() {
    if (!readlinkProc.running) readlinkProc.running = true
  }

  function refreshPoster() {
    if (!root.videoBackground) {
      root.videoPosterPath = ""
      return
    }
    if (posterProc.running) return
    posterProc.sourcePath = root.backgroundPath
    posterProc.running = true
  }

  function refreshFingerprintStatus() {
    if (!fingerprintCheckProc.running) fingerprintCheckProc.running = true
  }

  function applyFingerprintProbe(text) {
    var status = FingerprintModel.classifyProbe(text)
    if (status === "unknown") {
      if (fingerprintConfigured) return
      fingerprintProbeStreak += 1
      if (lockRequested) {
        fingerprintRecheckTimer.interval = FingerprintModel.retryDelayMs(fingerprintProbeStreak)
        fingerprintRecheckTimer.restart()
      }
      return
    }
    fingerprintProbeStreak = 0
    fingerprintRecheckTimer.stop()
    fingerprintConfigured = status === "yes"
    if (lockRequested && fingerprintConfigured) {
      if (!fingerprintRetryTimer.running) startFingerprint()
    } else if (!fingerprintConfigured) {
      if (fingerprintPam.active) fingerprintPam.abort()
      settleFingerprintAttempt()
      fingerprintRetryTimer.stop()
    }
  }

  function logEvent(event) {
    lastEvent = event
    lastEventAt = new Date().toISOString()
    console.log("omarchy lock " + lastEventAt + " " + event)
  }

  function resetAuthenticationState() {
    enteredPassword = ""
    pendingPassword = ""
    failureMessage = ""
    failedAttempts = 0
    sessionIntruders = []
    fidoUnlockAnimating = false
    fidoUnlockFinishTimer.stop()
    authenticatingPassword = false
    fingerprintAuthenticating = false
    fingerprintUnreachedStreak = 0
    fingerprintAttemptFastError = false
    fingerprintAttemptPromptedAtMs = 0
    fingerprintLastNudgeMs = 0
    fingerprintLastSettleMs = 0
    fingerprintResumedAtMs = 0
    fingerprintProbeStreak = 0
    fingerprintPaused = false
    fingerprintSleptWhilePaused = false
    fingerprintRecheckTimer.stop()
    fingerprintRetryTimer.stop()
    fingerprintReachTimer.stop()
    fingerprintResumeTimer.stop()
    if (passwordPam.active) passwordPam.abort()
    if (fingerprintPam.active) fingerprintPam.abort()
    abortFido2()
  }

  function abortFido2() {
    fidoRetryTimer.stop()
    fidoAuthenticating = false
    fidoStatusMessage = ""
    if (fido2Pam.active) fido2Pam.abort()
  }

  function startFido2() {
    if (!lockRequested || !sessionLock.secure || screenBlanked || fidoUnlockAnimating) return
    if (!fidoCanUnlock) {
      abortFido2()
      return
    }
    if (fido2Pam.active || fidoAuthenticating) return
    fidoRetryTimer.stop()
    fidoAuthenticating = true
    fidoStatusMessage = ""
    if (!fido2Pam.start()) {
      fidoAuthenticating = false
    }
  }

  function handleFido2Message() {
    if (!fidoAuthenticating) return
    if (!fidoCanUnlock) {
      abortFido2()
      return
    }
    // If the key has a presence-only credential (+presence) and pam_u2f timed out on cred #1
    // after 15s and fell through to a second credential asking for a PIN, abort & re-arm cred #1
    // so the user can always unlock with a single touch without typing a PIN.
    if (fido2Pam.responseRequired && fidoHasPresenceOnly) {
      abortFido2()
      if (lockRequested && sessionLock.secure && !screenBlanked && fidoCanUnlock) {
        fidoRetryTimer.interval = 350
        fidoRetryTimer.restart()
      }
      return
    }
    var msg = String(fido2Pam.message || "").trim()
    if (msg.length > 0) {
      fidoStatusMessage = msg
    }
  }

  function handleFido2Finished(result) {
    fidoAuthenticating = false
    fidoStatusMessage = ""
    if (!lockRequested) return
    if (result === PamResult.Success) {
      if (!fidoCanUnlock) {
        logEvent("fido2-blocked: phone-not-in-perimeter")
        return
      }
      var keyLabel = ProximityModel.safeText(fidoDeviceName || "YubiKey FIDO2", 28)
      logEvent("unlocked:fido2")
      pushActivityLog("log.fidoUnlocked", keyLabel, "", false)
      sendNotification("Proximity Lock", strings.t("log.fidoUnlocked").arg(keyLabel), "normal")
      fidoUnlockAnimating = true
      fidoUnlockFinishTimer.restart()
      return
    }
    // Touch wait timed out (~15s): re-arm automatically while screen is awake and key is authorized
    if (lockRequested && sessionLock.secure && !screenBlanked && fidoCanUnlock && !fidoUnlockAnimating) {
      fidoRetryTimer.interval = 450
      fidoRetryTimer.restart()
    }
  }

  onFidoCanUnlockChanged: {
    if (!currentlyLocked() || !sessionLock.secure) return
    if (fidoCanUnlock && !screenBlanked) {
      startFido2()
    } else if (!fidoCanUnlock) {
      abortFido2()
    }
  }

  function beginLock() {
    if (!passwordPamConfigured) {
      logEvent("lock-denied: missing-pam")
      return false
    }
    if (currentlyLocked()) {
      return true
    }

    cancelGraceCountdown()
    resetAuthenticationState()
    if (!lockedByProximity) {
      manualLockHold = true
    }
    lockStartedAtMs = Date.now()
    screenBlanked = false
    lockRequested = true
    armBlankTimer()
    logEvent("lock-requested")
    journalAdd("locked", ({ by: lockedByProximity ? "proximity" : "manual" }))
    queueSessionLock()

    Qt.callLater(function() {
      root.refreshBackground()
      root.refreshFingerprintStatus()
      root.requestFidoPoll()
      root.requestWeatherRefresh(false)
      root.requestPosture()
      root.publishBridge()
    })

    return true
  }

  function finishUnlock(unlockedByBluetooth) {
    if (!root.currentlyLocked()) return

    var distLockOn = !root.btSettings || root.btSettings.distanceLock !== false
    var distPreset = root.btSettings && root.btSettings.distancePreset ? String(root.btSettings.distancePreset) : "far"
    var phoneAwayOrWeak = !root.btCryptoVerified
      || (distLockOn && ProximityModel.isSignalWeakForPreset(root.smoothedSignal, distPreset))

    // Smart Pause: if the user unlocked manually via password/fingerprint while the
    // enrolled phone is away/disconnected or beyond the distance threshold, pause auto-lock
    // until the phone returns within active range so the user is never locked out in a loop.
    if (!unlockedByBluetooth && root.btEnabled && root.btEnrolled && phoneAwayOrWeak) {
      root.smartPaused = true
      root.pushActivityLog("log.smartPauseOn", "", "", false)
    }

    lockedByProximity = false
    manualLockHold = false
    lockRequested = false
    pendingSessionLock = false
    sessionLockStabilizeTimer.stop()
    pendingSessionLockTimer.stop()
    resetAuthenticationState()
    idleBlankTimer.stop()
    sessionLock.locked = false
    postureData = null
    journalAdd("unlocked", ({ by: unlockedByBluetooth ? "bluetooth" : "user" }))
    logEvent(unlockedByBluetooth ? "unlocked:bluetooth" : "unlocked")
    runWake()
    publishBridge()
  }

  function armBlankTimer(delayMs) {
    var cfgSec = (root.btSettings && typeof root.btSettings.lockScreenTimeoutSec === "number")
      ? Number(root.btSettings.lockScreenTimeoutSec)
      : 3600
    if (cfgSec <= 0) {
      idleBlankTimer.stop()
      return
    }
    var targetMs = Math.max(5000, cfgSec * 1000)
    if (typeof delayMs === "number" && delayMs > targetMs) {
      targetMs = delayMs
    }
    idleBlankTimer.interval = targetMs
    idleBlankTimer.armedAt = Date.now()
    idleBlankTimer.restart()
  }

  function runWake() {
    screenBlanked = false
    if (!wakeProcess.running) wakeProcess.running = true
    if (lockRequested) armBlankTimer()
    resumeFingerprint()
    nudgeFingerprint()
    if (lockRequested && sessionLock.secure && fidoCanUnlock && !fidoAuthenticating) {
      startFido2()
    }
  }

  function pauseFingerprint() {
    if (fingerprintPaused) return
    fingerprintPaused = true
    fingerprintRetryTimer.stop()
  }

  function resumeFingerprint() {
    if (!fingerprintPaused) return
    fingerprintPaused = false
    if (fingerprintSleptWhilePaused) {
      fingerprintSleptWhilePaused = false
      noteFingerprintResumed()
      fingerprintRetryBackoffMs = FingerprintModel.MATCH_RETRY_MS
      fingerprintRetryTimer.interval = FingerprintModel.MATCH_RETRY_MS
    } else {
      fingerprintRetryTimer.interval = Math.max(FingerprintModel.MATCH_RETRY_MS, fingerprintRetryDueMs - Date.now())
    }
    if (lockRequested && fingerprintConfigured && !fingerprintAuthenticating) fingerprintRetryTimer.restart()
  }

  function noteSleepRequested() {
    if (!lockRequested || !fingerprintPaused) return
    fingerprintResumeTimer.ticksLeft = 20
    fingerprintResumeTimer.lastTickMs = Date.now()
    fingerprintResumeTimer.restart()
  }

  function nudgeFingerprint() {
    if (!lockRequested) return
    if (!fingerprintConfigured && fingerprintRecheckTimer.running) {
      var now = Date.now()
      if (FingerprintModel.shouldNudge(now, fingerprintLastNudgeMs, now - FingerprintModel.IDLE_CLEAR_MS, fingerprintRecheckTimer.interval)) {
        fingerprintLastNudgeMs = now
        fingerprintRecheckTimer.interval = FingerprintModel.MATCH_RETRY_MS
        fingerprintRecheckTimer.restart()
      }
      return
    }
    if (!fingerprintConfigured) return
    if (fingerprintPam.active || fingerprintAuthenticating) return
    if (!fingerprintRetryTimer.running) return
    var now2 = Date.now()
    if (!FingerprintModel.shouldNudge(now2, fingerprintLastNudgeMs, fingerprintLastSettleMs, fingerprintRetryBackoffMs)) return
    fingerprintLastNudgeMs = now2
    armFingerprintRetry(FingerprintModel.MATCH_RETRY_MS)
  }

  function armFingerprintRetry(delayMs) {
    fingerprintRetryTimer.interval = delayMs
    fingerprintRetryBackoffMs = delayMs
    fingerprintRetryDueMs = Date.now() + delayMs
    if (!fingerprintPaused) fingerprintRetryTimer.restart()
  }

  function noteFingerprintResumed() {
    var now = Date.now()
    if (FingerprintModel.inResumeGrace(now, fingerprintResumedAtMs)) return
    logEvent("fingerprint-resume: streak=" + fingerprintUnreachedStreak)
    fingerprintResumedAtMs = now
    fingerprintUnreachedStreak = 0
  }

  function restartFingerprintAfterSleep() {
    noteFingerprintResumed()
    if (fingerprintAuthenticating || fingerprintPam.active) {
      if (fingerprintPam.active) fingerprintPam.abort()
      settleFingerprintAttempt()
      return
    }
    if (!fingerprintRetryTimer.running) return
    armFingerprintRetry(FingerprintModel.MATCH_RETRY_MS)
  }

  function runBlank() {
    screenBlanked = true
    pauseFingerprint()
    abortFido2()
    if (!blankProcess.running) blankProcess.running = true
  }

  function submitPassword(value) {
    var password = String(value || "")
    if (!lockRequested || authenticatingPassword || password.length === 0) return

    runWake()
    pendingPassword = password
    failureMessage = ""
    authenticatingPassword = true

    if (!passwordPam.start()) {
      handleAuthError()
      return
    }

    Qt.callLater(respondToPasswordPrompt)
  }

  function respondToPasswordPrompt() {
    if (!authenticatingPassword || !passwordPam.active || !passwordPam.responseRequired) return
    passwordPam.respond(pendingPassword)
  }

  // The typed password lives only inside the PAM exchange (`pendingPassword`, cleared as soon as PAM answers).
  // A failed unlock is recorded as metadata only: time, attempt number and phone state.
  function handlePasswordFailure() {
    if (!lockRequested) return

    authenticatingPassword = false
    enteredPassword = ""
    pendingPassword = ""
    failedAttempts += 1
    failureMessage = I18n.t("lock.authenticationFailed").arg(I18n.formatNumber(failedAttempts))

    var now = new Date()
    var devState = (root.btConnected && root.btCryptoVerified) ? "present" : "away"
    var item = {
      id: now.getTime(),
      timestamp: ProximityModel.formatDateTimeLocal(now),
      timeShort: ProximityModel.formatTimeHHMMSS(now),
      dateShort: ProximityModel.formatDateShort(now),
      attempt: failedAttempts,
      deviceState: devState
    }
    sessionIntruders = [item].concat(sessionIntruders.slice(0, 9))
    intruderLog = [item].concat(intruderLog.slice(0, 49))
    pushActivityLog("log.intruderAttempt", String(failedAttempts), item.timeShort, true)
    if (!logIntruderProc.running) {
      logIntruderProc.environment = ({})
      logIntruderProc.command = [root.btHelperBin, "log-intruder", String(failedAttempts), devState]
      logIntruderProc.running = true
    }

    runWake()
  }

  // A PAM error is not a wrong password: it can happen even when the correct one was typed.
  // It is not counted, not journaled as an intrusion, and nothing about the input is kept.
  function handleAuthError() {
    if (!lockRequested) return
    authenticatingPassword = false
    enteredPassword = ""
    pendingPassword = ""
    failureMessage = I18n.t("lock.authError")
    runWake()
  }

  function startFingerprint() {
    if (!lockRequested || !sessionLock.secure || !fingerprintConfigured || fingerprintPaused) return
    if (fingerprintPam.active || fingerprintAuthenticating) return

    fingerprintAuthenticating = true
    fingerprintAttemptReachedDevice = false
    fingerprintAttemptFastError = false
    fingerprintAttemptPromptedAtMs = 0
    if (!fingerprintPam.start()) {
      settleFingerprintAttempt()
      refreshFingerprintStatus()
      return
    }
    fingerprintReachTimer.restart()
  }

  function noteFingerprintReachedDevice() {
    if (fingerprintAttemptReachedDevice) return
    fingerprintAttemptReachedDevice = true
    fingerprintAttemptPromptedAtMs = Date.now()
    fingerprintReachTimer.stop()
  }

  function timeoutFingerprintReach() {
    logEvent("fingerprint-reach-timeout")
    if (fingerprintPam.active) fingerprintPam.abort()
    settleFingerprintAttempt()
  }

  function settleFingerprintAttempt(deviceError) {
    if (!fingerprintAuthenticating) return
    fingerprintAuthenticating = false
    fingerprintReachTimer.stop()
    if (!lockRequested || !fingerprintConfigured) return

    var now = Date.now()
    fingerprintAttemptFastError = !!deviceError && fingerprintAttemptReachedDevice && now - fingerprintAttemptPromptedAtMs < FingerprintModel.FAST_ERROR_MS
    var usableAttempt = fingerprintAttemptReachedDevice && !fingerprintAttemptFastError
    if (!usableAttempt && fingerprintSleepWatch.running
        && FingerprintModel.spannedSleep(now - fingerprintSleepWatch.lastTickMs, fingerprintSleepWatch.interval)) {
      noteFingerprintResumed()
    }

    var previousStreak = fingerprintUnreachedStreak
    var inGrace = FingerprintModel.inResumeGrace(now, fingerprintResumedAtMs)
    fingerprintUnreachedStreak = FingerprintModel.nextStreak(previousStreak, usableAttempt, inGrace)
    if (!usableAttempt) {
      var crossed = !FingerprintModel.isUnavailable(previousStreak) && FingerprintModel.isUnavailable(fingerprintUnreachedStreak)
      logEvent((crossed ? "fingerprint-unavailable" : "fingerprint-unreached") + ": streak=" + fingerprintUnreachedStreak)
    } else if (previousStreak > 0) {
      logEvent("fingerprint-recovered: streak=" + previousStreak)
    }
    fingerprintLastSettleMs = now
    armFingerprintRetry(FingerprintModel.retryDelayMs(fingerprintUnreachedStreak))
  }

  function handleFingerprintFinished(result) {
    if (result === PamResult.Success && lockRequested) {
      if (fingerprintUnreachedStreak > 0) logEvent("fingerprint-recovered: streak=" + fingerprintUnreachedStreak)
      finishUnlock(false)
    } else {
      settleFingerprintAttempt(result === PamResult.Error)
    }
  }

  // ---- Wayland Session Lock & Preview Surfaces ----------------------------
  WlSessionLock {
    id: sessionLock

    locked: false

    onSecureStateChanged: {
      root.logEvent("secure=" + secure)
      if (secure) {
        root.pendingSessionLock = false
        sessionLockStabilizeTimer.stop()
        pendingSessionLockTimer.stop()
        root.startFingerprint()
        root.startFido2()
      }
    }

    onLockStateChanged: {
      root.logEvent("session-locked=" + locked)

      if (locked) {
        root.pendingSessionLock = false
        sessionLockStabilizeTimer.stop()
        pendingSessionLockTimer.stop()
      }

      if (!locked && root.lockRequested) {
        root.lockedByProximity = false
        root.manualLockHold = false
        root.lockRequested = false
        root.pendingSessionLock = false
        sessionLockStabilizeTimer.stop()
        pendingSessionLockTimer.stop()
        root.resetAuthenticationState()
        root.runWake()
      }
      root.publishBridge()
    }

    WlSessionLockSurface {
      id: lockSurface

      color: Commons.Color.background

      LockView {
        id: lockView
        anchors.fill: parent
        backgroundPath: root.backgroundPath
        videoPosterPath: root.videoPosterPath
        backgroundVersion: root.backgroundVersion
        fingerprintConfigured: root.fingerprintConfigured || root.fingerprintUnavailable
        fingerprintUnavailable: root.fingerprintUnavailable
        authenticatingPassword: root.authenticatingPassword
        failureMessage: root.failureMessage
        failedAttempts: root.failedAttempts
        inputEnabled: root.lockRequested
        loadBackground: root.locked
        passwordText: root.enteredPassword
        btEnrolled: root.btEnrolled
        btDeviceName: root.btDeviceName
        btDeviceMac: root.btDeviceMac
        btAdapterPowered: root.btAdapterPowered
        btAutoUnlockEnabled: root.btEnabled && !!(root.btSettings && root.btSettings.autoUnlock !== false)
        btConnected: root.btConnected
        btCryptoVerified: root.btCryptoVerified
        btSignalPercent: root.smoothedSignal
        btReconnecting: root.btReconnecting
        cyberHudEnabled: !(root.btSettings && root.btSettings.cyberHud === false)
        screenBlanked: root.screenBlanked
        pluginLanguage: root.btSettings && root.btSettings.language ? String(root.btSettings.language) : "ro"
        weatherData: root.weatherData
        threatIntelData: root.threatIntelData
        systemTelemetryData: root.systemTelemetryData
        postureData: root.postureData
        uiSettings: root.btSettings
        lockStartedAtMs: root.lockStartedAtMs
        btRssiKnown: root.enrolledDevice ? root.enrolledDevice.rssiKnown !== false : true
        sessionIntruders: root.sessionIntruders
        fidoEnabled: root.fidoEnabled
        fidoConfigured: root.fidoConfigured
        fidoPresent: root.fidoPresent
        fidoDeviceName: root.fidoDeviceName
        fidoVendorProduct: root.fidoVendorProduct
        fidoCanUnlock: root.fidoCanUnlock
        fidoBlockedByPhone: root.fidoBlockedByPhone
        fidoAuthenticating: root.fidoAuthenticating
        fidoUnlockAnimating: root.fidoUnlockAnimating
        fidoInsertedPulseToken: root.fidoInsertedPulseToken
        onPasswordTextEdited: function(password) { root.enteredPassword = password }
        onSubmitPassword: function(password) { root.submitPassword(password) }
        onClearFailureRequested: root.failureMessage = ""
        onWakeRequested: root.runWake()
        onPostureAckRequested: function(rowId, label) { root.requestPostureAck(rowId, label) }
        onFidoRetryRequested: {
          root.runWake()
          root.startFido2()
        }
        onBtReconnectRequested: {
          root.manualLockHold = false
          root.requestBtPoll(true)
        }
      }
    }
  }

  PanelWindow {
    id: previewWindow

    visible: root.previewVisible
    anchors { top: true; bottom: true; left: true; right: true }
    color: "transparent"
    WlrLayershell.namespace: "omarchy-lock-preview"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    exclusionMode: ExclusionMode.Ignore

    LockView {
      anchors.fill: parent
      backgroundPath: root.backgroundPath
      videoPosterPath: root.videoPosterPath
      backgroundVersion: root.backgroundVersion
      fingerprintConfigured: root.fingerprintConfigured || root.fingerprintUnavailable
      fingerprintUnavailable: root.fingerprintUnavailable
      authenticatingPassword: false
      failureMessage: ""
      failedAttempts: root.failedAttempts
      inputEnabled: false
      loadBackground: root.previewVisible
      passwordText: ""
      btEnrolled: root.btEnrolled
      btDeviceName: root.btDeviceName
      btDeviceMac: root.btDeviceMac
      btAdapterPowered: root.btAdapterPowered
      btAutoUnlockEnabled: root.btEnabled && !!(root.btSettings && root.btSettings.autoUnlock !== false)
      btConnected: root.btConnected
      btCryptoVerified: root.btCryptoVerified
      btSignalPercent: root.smoothedSignal
      btReconnecting: root.btReconnecting
      cyberHudEnabled: !(root.btSettings && root.btSettings.cyberHud === false)
      screenBlanked: false
      pluginLanguage: root.btSettings && root.btSettings.language ? String(root.btSettings.language) : "ro"
      weatherData: root.weatherData
      threatIntelData: root.threatIntelData
      systemTelemetryData: root.systemTelemetryData
      postureData: root.postureData
      uiSettings: root.btSettings
      lockStartedAtMs: root.lockStartedAtMs
      btRssiKnown: root.enrolledDevice ? root.enrolledDevice.rssiKnown !== false : true
      sessionIntruders: root.sessionIntruders
      fidoEnabled: root.fidoEnabled
      fidoConfigured: root.fidoConfigured
      fidoPresent: root.fidoPresent
      fidoDeviceName: root.fidoDeviceName
      fidoVendorProduct: root.fidoVendorProduct
      fidoCanUnlock: root.fidoCanUnlock
      fidoBlockedByPhone: root.fidoBlockedByPhone
      fidoAuthenticating: root.fidoAuthenticating
      fidoUnlockAnimating: root.fidoUnlockAnimating
      fidoInsertedPulseToken: root.fidoInsertedPulseToken
    }

    MouseArea {
      anchors.fill: parent
      acceptedButtons: Qt.LeftButton | Qt.RightButton
      onClicked: root.previewVisible = false
    }
  }

  // ---- PAM Contexts -------------------------------------------------------
  PamContext {
    id: passwordPam
    config: "omarchy-lock-password"
    user: root.userName

    onResponseRequiredChanged: root.respondToPasswordPrompt()
    onPamMessage: root.respondToPasswordPrompt()

    onCompleted: function(result) {
      root.authenticatingPassword = false
      root.pendingPassword = ""

      if (!root.lockRequested) return
      if (result === PamResult.Success) root.finishUnlock(false)
      else if (result === PamResult.Failed || result === PamResult.MaxTries) root.handlePasswordFailure()
      else root.handleAuthError()
    }

    onError: function(error) {
      root.pendingPassword = ""
      root.handleAuthError()
    }
  }

  PamContext {
    id: fingerprintPam
    config: "omarchy-lock-fingerprint"
    user: root.userName

    onPamMessage: {
      if (!messageIsError) root.noteFingerprintReachedDevice()
    }

    onCompleted: function(result) {
      root.handleFingerprintFinished(result)
    }

    onError: function(error) {
      root.settleFingerprintAttempt(true)
    }
  }

  PamContext {
    id: fido2Pam
    config: "omarchy-lock-fido2"
    user: root.userName

    onResponseRequiredChanged: root.handleFido2Message()
    onPamMessage: root.handleFido2Message()

    onCompleted: function(result) {
      root.handleFido2Finished(result)
    }

    onError: function(error) {
      root.handleFido2Finished(PamResult.Error)
    }
  }

  Timer {
    id: fidoRetryTimer
    interval: 450
    repeat: false
    onTriggered: root.startFido2()
  }

  Timer {
    id: fidoUnlockFinishTimer
    interval: 620
    repeat: false
    onTriggered: {
      root.fidoUnlockAnimating = false
      // Pass false so that if the user unlocked with FIDO2 while the phone is disconnected,
      // Smart Pause activates and prevents Bluetooth auto-lock from re-locking in a loop.
      root.finishUnlock(false)
    }
  }

  Process {
    id: fidoPollProc
    command: [root.btHelperBin, "fido"]
    stdout: StdioCollector { id: fidoPollStdout; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        try {
          var parsed = JSON.parse(String(fidoPollStdout.text || ""))
          if (parsed && typeof parsed === "object") {
            root.applyFido2Object(parsed)
          }
        } catch (e) {}
      }
    }
  }

  Timer {
    id: fidoWatchTimer
    interval: 850
    running: root.fidoEnabled || root.currentlyLocked()
    repeat: true
    onTriggered: root.requestFidoPoll()
  }

  readonly property string lockWallpaperPath: videoBackground ? videoPosterPath : backgroundPath
  readonly property string lockWallpaperUrl: lockWallpaperPath && !Util.isVideoPath(lockWallpaperPath)
    ? Util.fileUrl(lockWallpaperPath) + (backgroundVersion ? "?v=" + backgroundVersion : "")
    : ""

  Variants {
    model: Quickshell.screens

    Image {
      required property var modelData
      visible: false
      source: root.lockWallpaperUrl
      sourceSize.width: modelData.width
      sourceSize.height: modelData.height
      fillMode: Image.PreserveAspectCrop
      asynchronous: true
      cache: true
    }
  }

  // ---- Omalock Bluetooth Processes & Timers -------------------------------
  Process {
    id: btPollProc
    command: [root.btHelperBin, "status"]
    stdout: StdioCollector { id: btPollStdout; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 0) root.applyBtPayload(btPollStdout.text)
      else root.btReconnecting = false
    }
  }

  Process {
    id: btActionProc
    property string lastVerb: ""
    property string lastArg: ""
    command: [root.btHelperBin, "status"]
    stdout: StdioCollector { id: btActionStdout; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        root.applyBtPayload(btActionStdout.text)
        if (lastVerb === "enroll" && root.enrolledDevice) {
          root.pushActivityLog("log.enrolled", root.enrolledDevice.name, root.enrolledDevice.address, false)
        } else if (lastVerb === "unenroll") {
          root.pushActivityLog("log.unenrolled", "", "", false)
        } else if (lastVerb === "toggle" || (lastVerb === "set" && lastArg === "enabled")) {
          root.pushActivityLog(root.btEnabled ? "log.pluginEnabled" : "log.pluginDisabled", "", "", false)
        } else if (lastVerb === "clear-intruders") {
          root.sessionIntruders = []
          root.pushActivityLog("log.intrudersCleared", "", "", false)
        }
      }
    }
  }

  Process {
    id: logIntruderProc
    command: [root.btHelperBin, "status"]
    stdout: StdioCollector { id: logIntruderStdout; waitForEnd: true }
    onExited: function(exitCode) {
      logIntruderProc.environment = ({})
      logIntruderProc.command = [root.btHelperBin, "status"]
      var intruderId = 0
      if (exitCode === 0) {
        root.applyBtPayload(logIntruderStdout.text)
        try {
          intruderId = Number(JSON.parse(String(logIntruderStdout.text || "")).intruderId) || 0
        } catch (e) {
          intruderId = 0
        }
      }
      // Optional photo (setting off by default): only for an entry the helper confirmed it persisted (its stable id),
      // so a failed log write never produces a photo and a photo is never attached to another entry.
      if (intruderId > 0 && root.btSettings && root.btSettings.intruderPhoto === true
          && !captureEvidenceProc.running) {
        captureEvidenceProc.command = [root.btHelperBin, "capture-evidence", String(intruderId)]
        captureEvidenceProc.running = true
      }
    }
  }

  Process {
    id: captureEvidenceProc
    command: [root.btHelperBin, "status"]
    onExited: function(exitCode) {
      captureEvidenceProc.command = [root.btHelperBin, "status"]
    }
  }

  Process {
    id: weatherProc
    command: [root.btHelperBin, "weather"]
    stdout: StdioCollector { id: weatherStdout; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        try {
          var parsed = JSON.parse(String(weatherStdout.text || ""))
          if (parsed && parsed.weather && typeof parsed.weather === "object") {
            root.weatherData = parsed.weather
          }
          if (parsed && parsed.threatIntel && typeof parsed.threatIntel === "object") {
            root.threatIntelData = parsed.threatIntel
          }
          root.publishBridge()
        } catch (e) {}
      }
    }
  }

  Timer {
    id: weatherRefreshTimer
    interval: 600000 // 10 minutes
    running: !(root.btSettings && root.btSettings.cyberHud === false)
    repeat: true
    onTriggered: root.requestWeatherRefresh(false)
  }

  Process {
    id: postureAckProc
    command: [root.btHelperBin, "posture-ack", "", ""]
    onExited: function(exitCode) {
      if (root.currentlyLocked()) { postureProc.running = false; root.requestPosture() }
    }
  }

  Process {
    id: postureProc
    command: [root.btHelperBin, "posture"]
    stdout: StdioCollector { id: postureStdout; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode !== 0 || !root.currentlyLocked()) return
      try {
        var parsed = JSON.parse(String(postureStdout.text || ""))
        root.postureData = (parsed && parsed.categories && parsed.categories.length > 0) ? parsed : null
      } catch (e) {}
    }
  }

  Timer {
    id: postureTimer
    interval: Math.max(5, Number(root.btSettings && root.btSettings.postureIntervalSec || 10)) * 1000
    running: root.locked && !root.screenBlanked && !(root.btSettings && root.btSettings.postureEnabled === false)
    repeat: true
    onRunningChanged: if (running) root.requestPosture()
    onTriggered: root.requestPosture()
  }

  Timer {
    id: btMonitorTimer
    interval: !root.btEnabled ? 5000 : (root.currentlyLocked() ? 2200 : 2500)
    running: true
    repeat: true
    onTriggered: {
      if (root.btEnabled && root.currentlyLocked() && root.btEnrolled && root.btAdapterPowered && !root.btConnected && root.btSettings && root.btSettings.autoUnlock !== false) {
        var now = Date.now()
        var reconnectMs = Math.max(2000, Number(root.btSettings.reconnectIntervalSec || 4) * 1000)
        if (now - root.lastReconnectAttemptMs >= reconnectMs) {
          root.requestBtPoll(true)
          return
        }
      }
      root.requestBtPoll(false)
    }
  }

  Timer {
    id: graceCountdownTimer
    interval: 1000
    repeat: true
    onTriggered: {
      if (root.currentlyLocked() || root.smartPaused || !root.btEnabled || !root.btSettings || root.btSettings.autoLock === false) {
        root.cancelGraceCountdown()
        root.publishBridge()
        return
      }
      if (root.graceRemainingSec > 1) {
        root.graceRemainingSec -= 1
        root.publishBridge()
        return
      }
      var reason = root.graceReason
      var devLabel = ProximityModel.safeText(root.btDeviceName || root.btDeviceMac, 32)
      var sig = root.smoothedSignal
      root.cancelGraceCountdown()
      root.lockedByProximity = true
      root.manualLockHold = false
      if (reason === "distance") {
        root.pushActivityLog("log.autoLockedDistance", devLabel, String(sig), false)
        root.sendNotification("Proximity Lock", strings.t("log.autoLockedDistance").arg(devLabel).arg(sig), "normal")
      } else {
        root.pushActivityLog("log.autoLockedDisconnect", devLabel, "", false)
        root.sendNotification("Proximity Lock", strings.t("log.autoLockedDisconnect").arg(devLabel), "normal")
      }
      root.beginLock()
      Quickshell.execDetached(["omarchy", "system", "lock"])
      root.publishBridge()
    }
  }

  FileView {
    id: deviceConfigWatcher
    path: root.home + "/.config/omarchy/proximity-lock-device.json"
    watchChanges: true
    printErrors: false
    onFileChanged: {
      reload()
      root.requestBtPoll(false)
    }
  }

  FileView {
    id: settingsConfigWatcher
    path: root.home + "/.config/omarchy/proximity-lock-settings.json"
    watchChanges: true
    printErrors: false
    onFileChanged: {
      reload()
      root.requestBtPoll(false)
    }
  }

  // ---- Standard Lock Timers & Processes -----------------------------------
  Timer {
    id: fingerprintRetryTimer
    interval: FingerprintModel.MATCH_RETRY_MS
    repeat: false
    onTriggered: root.startFingerprint()
  }

  Timer {
    id: fingerprintSleepWatch
    interval: 1000
    repeat: true
    running: root.lockRequested && root.fingerprintConfigured && (!root.fingerprintPaused || root.fingerprintAuthenticating)
    property double lastTickMs: 0
    onRunningChanged: lastTickMs = Date.now()
    onTriggered: {
      var now = Date.now()
      var slept = FingerprintModel.spannedSleep(now - lastTickMs, interval)
      lastTickMs = now
      if (slept) root.restartFingerprintAfterSleep()
    }
  }

  Timer {
    id: fingerprintResumeTimer
    interval: 1000
    repeat: true
    property int ticksLeft: 0
    property double lastTickMs: 0
    onTriggered: {
      var now = Date.now()
      var slept = FingerprintModel.spannedSleep(now - lastTickMs, interval)
      lastTickMs = now
      if (slept && root.lockRequested && root.fingerprintPaused) {
        stop()
        root.fingerprintSleptWhilePaused = true
        root.resumeFingerprint()
        root.armBlankTimer(idleBlankTimer.resumeMs)
      } else if (slept || !root.fingerprintPaused || --ticksLeft <= 0) {
        stop()
      }
    }
  }

  Timer {
    id: fingerprintReachTimer
    interval: FingerprintModel.REACH_TIMEOUT_MS
    repeat: false
    onTriggered: root.timeoutFingerprintReach()
  }

  Process {
    id: readlinkProc
    command: ["bash", "-c", "path=$(readlink -f -- \"$1\") && printf '%s\\n%s\\n' \"$path\" \"$(stat -Lc %Y:%s -- \"$path\" 2>/dev/null)\"", "_", root.currentBackgroundLink]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var lines = String(text || "").split("\n")
        var next = String(lines[0] || "").trim()
        var signature = String(lines[1] || "").trim()
        if (next !== root.backgroundPath) {
          root.videoPosterPath = ""
          root.backgroundPath = next
          root.backgroundSignature = signature
          root.backgroundVersion += 1
        } else if (signature !== root.backgroundSignature) {
          root.backgroundSignature = signature
          root.backgroundVersion += 1
        }
        root.refreshPoster()
      }
    }
  }

  Process {
    id: posterProc
    property string sourcePath: ""
    command: ["bash", root.pluginDir + "/poster.sh", sourcePath]
    stdout: StdioCollector { id: posterOutput; waitForEnd: true }
    onExited: function(exitCode) {
      if (sourcePath !== root.backgroundPath) {
        root.refreshPoster()
      } else {
        root.videoPosterPath = exitCode === 0 ? String(posterOutput.text || "").trim() : ""
      }
    }
  }

  Process {
    id: fingerprintCheckProc
    command: ["bash", "-c", "if [[ -f /etc/pam.d/omarchy-lock-fingerprint ]] && command -v fprintd-list >/dev/null 2>&1; then LC_ALL=C fprintd-list \"$USER\" 2>&1; else echo no; fi"]
    stdout: StdioCollector { id: fingerprintCheckStdout; waitForEnd: true }
    onExited: root.applyFingerprintProbe(fingerprintCheckStdout.text)
  }

  Timer {
    id: fingerprintRecheckTimer
    interval: FingerprintModel.ERROR_RETRY_BASE_MS
    repeat: false
    onTriggered: root.refreshFingerprintStatus()
  }

  Process {
    id: strandedLockCheckProc
    command: ["bash", "-c", "omarchy-hyprland-session-lock-stranded \"$PPID\""]
    onExited: function(exitCode) {
      if (exitCode === 2) return
      root.strandedLockResolved = true
      root.strandedLock = exitCode === 0 && !root.currentlyLocked()
      root.recoverStrandedLock()
    }
  }

  Process {
    id: wakeProcess
    command: ["bash", "-c", "omarchy-system-wake"]
  }

  Process {
    id: blankProcess
    command: ["bash", "-c", "omarchy-brightness-keyboard off; omarchy-brightness-display off"]
  }

  Timer {
    id: idleBlankTimer
    readonly property int idleMs: 3600000
    readonly property int resumeMs: 15000
    interval: 3600000
    repeat: false
    property double armedAt: 0
    onTriggered: {
      if (Date.now() - armedAt > interval + 2000) {
        root.armBlankTimer(resumeMs)
        return
      }
      if (root.lockRequested && !root.authenticatingPassword) root.runBlank()
    }
  }

  Timer {
    id: sessionLockStabilizeTimer
    interval: 500
    repeat: false
    onTriggered: root.requestSessionLock()
  }

  Timer {
    id: pendingSessionLockTimer
    interval: 100
    repeat: true
    onTriggered: root.requestSessionLock()
  }

  Timer {
    id: strandedLockRetryTimer
    interval: 500
    repeat: true
    readonly property int budget: 20
    property int remaining: 20
    running: !root.strandedLockResolved && remaining > 0

    function rearm() {
      if (!root.strandedLockResolved) remaining = budget
    }

    onTriggered: {
      remaining -= 1
      root.checkStrandedLock()
    }
  }

  Connections {
    target: Quickshell
    function onScreensChanged() {
      var screens = root.realScreenCount()
      if (screens > root.knownScreenCount) {
        root.resumeFingerprint()
        if (root.lockRequested) root.armBlankTimer()
      }
      root.knownScreenCount = screens
      root.requestSessionLock()

      strandedLockRetryTimer.rearm()
      root.checkStrandedLock()
    }
  }

  onBtSettingsChanged: {
    if (root.lockRequested) {
      root.armBlankTimer()
    }
  }

  onAuthenticatingPasswordChanged: {
    if (!lockRequested) return
    if (authenticatingPassword) idleBlankTimer.stop()
    else armBlankTimer()
  }

  FileView {
    path: "/etc/pam.d/omarchy-lock-password"
    watchChanges: true
    printErrors: false
    onLoaded: root.passwordPamConfigured = true
    onLoadFailed: root.passwordPamConfigured = false
    onFileChanged: reload()
  }

  onPasswordPamConfiguredChanged: {
    if (!passwordPamConfigured) return
    strandedLock = false
    strandedLockResolved = false
    strandedLockRetryTimer.rearm()
    checkStrandedLock()
  }

  Component.onCompleted: {
    knownScreenCount = realScreenCount()
    refreshBackground()
    refreshFingerprintStatus()
    requestFidoPoll()
    checkStrandedLock()
    publishBridge()
    requestBtPoll(false)
    requestWeatherRefresh(false)
  }

  Component.onDestruction: {
    Bridge.unpublish(Bridge.current())
  }

  ShellIpc {
    target: "lock"

    function lock(): string {
      if (!root.passwordPamConfigured) return "missing-pam"
      if (root.currentlyLocked()) {
        if (Date.now() - root.lockStartedAtMs > 2500) root.noteSleepRequested()
        return "ok"
      }
      if (!root.beginLock()) return "failed"
      return "ok"
    }

    function isLocked(): string {
      return root.currentlyLocked() ? "true" : "false"
    }

    function status(): string {
      return JSON.stringify({
        plugin: "samara-hub-ro.proximity-lock",
        locked: root.currentlyLocked(),
        requested: root.lockRequested,
        pending: root.pendingSessionLock,
        sessionLocked: sessionLock.locked,
        secure: sessionLock.secure,
        realScreens: root.realScreenCount(),
        passwordPam: root.passwordPamConfigured,
        fingerprint: root.fingerprintConfigured,
        fingerprintUnavailable: root.fingerprintUnavailable,
        authenticating: root.authenticating,
        btEnabled: root.btEnabled,
        btEnrolled: root.btEnrolled,
        btDeviceName: root.btDeviceName,
        btDeviceMac: root.btDeviceMac,
        btConnected: root.btConnected,
        btCryptoVerified: root.btCryptoVerified,
        btSignalPercent: root.smoothedSignal,
        btProximityZone: root.proximityZone,
        btSmartPaused: root.smartPaused,
        btLockedByProximity: root.lockedByProximity,
        btManualLockHold: root.manualLockHold,
        btGraceRemainingSec: root.graceRemainingSec,
        fidoEnabled: root.fidoEnabled,
        fidoConfigured: root.fidoConfigured,
        fidoPresent: root.fidoPresent,
        fidoDeviceName: root.fidoDeviceName,
        fidoVendorProduct: root.fidoVendorProduct,
        fidoCanUnlock: root.fidoCanUnlock,
        fidoBlockedByPhone: root.fidoBlockedByPhone,
        fidoAuthenticating: root.fidoAuthenticating,
        lockScreenTimeoutSec: root.btSettings && typeof root.btSettings.lockScreenTimeoutSec === "number" ? Number(root.btSettings.lockScreenTimeoutSec) : 3600,
        blankTimerIntervalMs: idleBlankTimer.interval,
        blankTimerRunning: idleBlankTimer.running,
        lastEvent: root.lastEvent,
        lastEventAt: root.lastEventAt
      })
    }

    function preview(): string {
      root.refreshBackground()
      root.refreshFingerprintStatus()
      root.previewVisible = true
      return "ok"
    }

    function hidePreview(): string {
      root.previewVisible = false
      return "ok"
    }
  }
}
