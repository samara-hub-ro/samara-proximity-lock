import QtQuick
import QtQuick.Shapes
import "PostureModel.js" as PM

// The whole panel UI: header, page tabs and five pages (Presence, Lock screen, Security, Journal, About).
// Pure QtQuick with no shell imports. The host (Panel.qml) feeds it state and connects its signals, so this
// file can be rendered and tested on its own. All colours come from `th`.
Item {
  id: root

  // ---- theme and language ---------------------------------------------------
  property var th
  property var tr: null

  // ---- state from the host --------------------------------------------------
  property bool pluginEnabled: true
  property string statusText: ""
  property color statusColor: "#5EE6B8"
  property string markMode: "static"
  property bool markShackleOpen: false
  property bool hasEnrolled: false
  property var enrolled: null
  property var pairedList: []
  property bool isVerified: false
  property int signalPct: 0
  property string zoneLabel: ""
  property bool smartPaused: false
  property var settings: ({})
  property var fido: ({ present: false, name: "", meta: "", configured: false, blockedByPhone: false })
  property var intruders: []
  property var posture: null
  property var journalEvents: []
  property var journalCheck: null
  property var evidenceInfo: ({ tool: "", cameras: 0, device: "" })
  property string version: ""
  property bool active: true
  property bool baselineAccepted: false
  property string tab: "presence"

  // ---- requests to the host -------------------------------------------------
  signal toggleEnabled()
  signal lockNow()
  signal closeRequested()
  signal setSetting(string key, var value)
  signal enroll(string mac)
  signal unenroll()
  signal reconnect()
  signal openBluetooth()
  signal resumeSmartPause()
  signal clearIntruders()
  signal acceptBaseline()
  signal refreshPosture()
  signal verifyJournal()
  signal tabPicked(string id)

  function t(key, fallback) { return PM.t(tr, key, fallback) }
  function s(key, fallback) { return (settings && settings[key] !== undefined) ? settings[key] : fallback }
  function set(key, value) { root.setSetting(key, value) }
  function listText(key) { var v = s(key, []); return Array.isArray(v) ? v.join(", ") : "" }
  function setList(key, text) {
    var parts = String(text).split(",").map(function (x) { return x.trim() }).filter(function (x) { return x.length > 0 })
    root.set(key, JSON.stringify(parts))
  }
  function categoryOn(id) { var c = s("postureCategories", PM.ORDER); return Array.isArray(c) && c.indexOf(id) >= 0 }
  function toggleCategory(id, on) {
    var cur = (Array.isArray(s("postureCategories", PM.ORDER)) ? s("postureCategories", PM.ORDER) : PM.ORDER).slice()
    var out = PM.ORDER.filter(function (c) { return c === id ? on : cur.indexOf(c) >= 0 })
    root.set("postureCategories", JSON.stringify(out.length > 0 ? out : PM.ORDER))
  }
  function sectorStatus(id) {
    var list = PM.categories(posture)
    for (var i = 0; i < list.length; i++) if (list[i].id === id) return PM.categoryStatus(list[i])
    return "na"
  }
  function clock(ts) { var m = String(ts || "").match(/(\d\d:\d\d:\d\d)/); return m ? m[1] : "" }
  function dateShort(ts) { var m = String(ts || "").match(/^(\d{4})-(\d\d)-(\d\d)/); return m ? m[3] + "." + m[2] : "" }

  readonly property var tabs: [
    { id: "presence", label: t("p2.tab.presence") },
    { id: "screen", label: t("p2.tab.screen") },
    { id: "security", label: t("p2.tab.security") },
    { id: "journal", label: t("p2.tab.journal") },
    { id: "about", label: t("p2.tab.about") }
  ]

  // ===========================================================================
  Column {
    id: frame
    anchors.fill: parent
    spacing: 14

    // ---- header -------------------------------------------------------------
    Item {
      width: parent.width
      height: 48

      Row {
        anchors.left: parent.left
        anchors.verticalCenter: parent.verticalCenter
        spacing: 12

        BrandMark {
          width: 36
          height: 36
          anchors.verticalCenter: parent.verticalCenter
          color: root.pluginEnabled ? "#22C55E" : "#EF4444"
          shackleOpen: root.markShackleOpen
          mode: root.markMode
          animated: root.active && !(root.settings && root.settings.reduceMotion === true)
        }
        Column {
          anchors.verticalCenter: parent.verticalCenter
          spacing: 3
          Row {
            spacing: 10
            Text {
              textFormat: Text.PlainText
              text: root.t("plugin.title")
              color: root.th.fg
              font.family: root.th.font
              font.pixelSize: root.th.heading
              font.bold: true
            }
            Rectangle {
              anchors.verticalCenter: parent.verticalCenter
              height: badge.implicitHeight + 6
              width: badge.implicitWidth + 18
              radius: height / 2
              color: Qt.rgba(root.statusColor.r, root.statusColor.g, root.statusColor.b, 0.16)
              border.width: 1
              border.color: Qt.rgba(root.statusColor.r, root.statusColor.g, root.statusColor.b, 0.55)
              Text {
                id: badge
                anchors.centerIn: parent
                textFormat: Text.PlainText
                text: root.statusText
                color: root.th.fg
                font.family: root.th.font
                font.pixelSize: root.th.caption
                font.bold: true
              }
            }
          }
          Text {
            textFormat: Text.PlainText
            text: root.t("plugin.subtitle")
            color: root.th.dim
            font.family: root.th.font
            font.pixelSize: root.th.caption
          }
        }
      }

      Row {
        anchors.right: parent.right
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8
        PButton {
          th: root.th
          kind: root.pluginEnabled ? "danger" : "accent"
          text: root.pluginEnabled ? root.t("action.disablePlugin") : root.t("action.enablePlugin")
          onClicked: root.toggleEnabled()
        }
        PButton { th: root.th; kind: "accent"; text: root.t("action.lockNow"); onClicked: root.lockNow() }
        PButton { th: root.th; text: "✕"; onClicked: root.closeRequested() }
      }
    }

    PTabs {
      th: root.th
      width: parent.width
      tabs: root.tabs
      current: root.tab
      onPicked: function (id) { root.tabPicked(id) }
    }

    // ---- pages --------------------------------------------------------------
    Flickable {
      id: scroller
      width: parent.width
      height: parent.height - 48 - 38 - frame.spacing * 2
      clip: true
      contentWidth: width
      contentHeight: pages.implicitHeight + 6
      boundsBehavior: Flickable.StopAtBounds
      interactive: contentHeight > height
      // Vector shapes inside a scrolling area are not always cut at the edge; a texture layer guarantees it.
      layer.enabled: true

      Item {
        id: pages
        width: scroller.width - 8
        implicitHeight: root.tab === "presence" ? pPresence.implicitHeight : (root.tab === "screen" ? pScreen.implicitHeight : (root.tab === "security" ? pSecurity.implicitHeight : (root.tab === "journal" ? pJournal.implicitHeight : pAbout.implicitHeight)))

        // ======== PRESENCE ====================================================
        Column {
          id: pPresence
          width: parent.width
          spacing: 12
          visible: root.tab === "presence"

          PSection {
            th: root.th
            title: root.t("p2.sec.phone")

            Item {
              visible: root.hasEnrolled
              width: parent.width
              height: phoneCol.implicitHeight
              Column {
                id: phoneCol
                width: parent.width
                spacing: 10
                Row {
                  spacing: 10
                  Text {
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: root.enrolled ? String(root.enrolled.name || root.enrolled.address) : ""
                    color: root.th.fg
                    font.family: root.th.font
                    font.pixelSize: root.th.heading
                    font.bold: true
                  }
                  Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    height: vtxt.implicitHeight + 6
                    width: vtxt.implicitWidth + 16
                    radius: height / 2
                    color: Qt.rgba(root.isVerified ? 0.37 : 0.53, root.isVerified ? 0.9 : 0.59, root.isVerified ? 0.72 : 0.67, 0.16)
                    border.width: 1
                    border.color: root.isVerified ? root.th.accent : "#2C4157"
                    Text {
                      id: vtxt
                      anchors.centerIn: parent
                      textFormat: Text.PlainText
                      text: root.isVerified ? root.t("p2.phone.verified") : root.t("p2.phone.notVerified")
                      color: root.isVerified ? root.th.accent : root.th.dim
                      font.family: root.th.font
                      font.pixelSize: root.th.caption
                      font.bold: true
                    }
                  }
                }
                Text {
                  textFormat: Text.PlainText
                  text: root.t("device.mac").arg(root.enrolled ? root.enrolled.address : "")
                  color: root.th.faint
                  font.family: root.th.font
                  font.pixelSize: root.th.caption
                }
                Item {
                  width: parent.width
                  height: 22
                  visible: root.isVerified
                  Rectangle {
                    anchors.left: parent.left
                    anchors.right: sigText.left
                    anchors.rightMargin: 12
                    anchors.verticalCenter: parent.verticalCenter
                    height: 6
                    radius: 3
                    color: "#1E2B3B"
                    Rectangle {
                      width: parent.width * Math.max(0.04, Math.min(1, root.signalPct / 100))
                      height: parent.height
                      radius: 3
                      color: root.th.accent
                      Behavior on width { NumberAnimation { duration: 300; easing.type: Easing.OutCubic } }
                    }
                  }
                  Text {
                    id: sigText
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    textFormat: Text.PlainText
                    text: root.signalPct + "% · " + root.zoneLabel
                    color: root.th.dim
                    font.family: root.th.font
                    font.pixelSize: root.th.caption
                  }
                }
                Flow {
                  width: parent.width
                  spacing: 8
                  PButton { th: root.th; text: root.t("action.reconnectNow"); onClicked: root.reconnect() }
                  PButton { th: root.th; visible: root.smartPaused; kind: "accent"; text: root.t("action.resumeAutoLock"); onClicked: root.resumeSmartPause() }
                  PButton { th: root.th; kind: "danger"; text: root.t("action.removeDevice"); onClicked: root.unenroll() }
                }
              }
            }

            Column {
              visible: !root.hasEnrolled
              width: parent.width
              spacing: 8
              Text {
                width: parent.width
                textFormat: Text.PlainText
                wrapMode: Text.WordWrap
                text: root.pairedList.length > 0 ? root.t("p2.phone.none") : root.t("device.noPaired")
                color: root.th.dim
                font.family: root.th.font
                font.pixelSize: root.th.body
              }
              Repeater {
                model: root.pairedList
                delegate: Rectangle {
                  width: parent.width
                  height: 46
                  radius: 12
                  color: "#0E1621"
                  border.width: 1
                  border.color: root.th.border
                  Column {
                    anchors.left: parent.left
                    anchors.leftMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: 2
                    Text { textFormat: Text.PlainText; text: modelData.name; color: root.th.fg; font.family: root.th.font; font.pixelSize: root.th.body; font.bold: true }
                    Text { textFormat: Text.PlainText; text: modelData.address; color: root.th.faint; font.family: root.th.font; font.pixelSize: root.th.caption }
                  }
                  PButton {
                    th: root.th
                    anchors.right: parent.right
                    anchors.rightMargin: 8
                    anchors.verticalCenter: parent.verticalCenter
                    kind: "accent"
                    text: root.t("action.enrollDevice")
                    onClicked: root.enroll(modelData.address)
                  }
                }
              }
              PButton { th: root.th; text: root.t("action.openBluetooth"); onClicked: root.openBluetooth() }
            }
          }

          PSection {
            th: root.th
            title: root.t("p2.sec.rules")
            PToggle { th: root.th; label: root.t("setting.autoLock"); hint: root.t("setting.autoLockDesc"); checked: root.s("autoLock", true); onToggled: function (v) { root.set("autoLock", String(v)) } }
            PToggle { th: root.th; label: root.t("setting.distanceLock"); hint: root.t("setting.distanceLockDesc"); checked: root.s("distanceLock", true); onToggled: function (v) { root.set("distanceLock", String(v)) } }
            PToggle { th: root.th; label: root.t("setting.autoUnlock"); hint: root.t("setting.autoUnlockDesc"); checked: root.s("autoUnlock", false); onToggled: function (v) { root.set("autoUnlock", String(v)) } }
            PChoice {
              th: root.th
              label: root.t("setting.distancePreset")
              current: root.s("distancePreset", "far")
              options: [{ value: "medium", label: root.t("preset.medium") }, { value: "far", label: root.t("preset.far") }, { value: "very_far", label: root.t("preset.very_far") }]
              onPicked: function (v) { root.set("distancePreset", v) }
            }
            PStepper {
              th: root.th
              label: root.t("setting.graceSeconds")
              value: root.s("graceSeconds", 5)
              from: 2
              to: 60
              suffix: " s"
              onChanged: function (v) { root.set("graceSeconds", String(v)) }
            }
            PToggle { th: root.th; label: root.t("setting.notifications"); checked: root.s("notifications", true); onToggled: function (v) { root.set("notifications", String(v)) } }
          }

          PSection {
            th: root.th
            title: root.t("p2.sec.fido")
            Text {
              width: parent.width
              textFormat: Text.PlainText
              wrapMode: Text.WordWrap
              text: (root.fido.present ? root.t("fido.inserted") + " · " + root.fido.name : root.t("fido.notInserted")) + (root.fido.meta ? "  (" + root.fido.meta + ")" : "")
              color: root.fido.blockedByPhone ? root.th.warn : (root.fido.present ? root.th.accent : root.th.dim)
              font.family: root.th.font
              font.pixelSize: root.th.caption + 1
            }
            PToggle { th: root.th; label: root.t("setting.fidoEnabled"); hint: root.t("setting.fidoEnabledDesc"); checked: root.s("fidoEnabled", true); onToggled: function (v) { root.set("fidoEnabled", String(v)) } }
            PToggle { th: root.th; label: root.t("setting.fidoLockOnUnplug"); hint: root.t("setting.fidoLockOnUnplugDesc"); checked: root.s("fidoLockOnUnplug", true); onToggled: function (v) { root.set("fidoLockOnUnplug", String(v)) } }
            PToggle { th: root.th; label: root.t("setting.fidoRequirePhone"); hint: root.t("setting.fidoRequirePhoneDesc"); checked: root.s("fidoRequirePhone", false); onToggled: function (v) { root.set("fidoRequirePhone", String(v)) } }
          }
        }

        // ======== LOCK SCREEN ===================================================
        Column {
          id: pScreen
          width: parent.width
          spacing: 12
          visible: root.tab === "screen"

          PSection {
            th: root.th
            title: root.t("p2.sec.look")
            PChoice {
              th: root.th
              label: root.t("p2.design")
              hint: root.t("p2.design.hint")
              current: root.s("uiDesign", "halo")
              options: [{ value: "halo", label: root.t("p2.design.halo") }, { value: "classic", label: root.t("p2.design.classic") }]
              onPicked: function (v) { root.set("uiDesign", v) }
            }
            PChoice {
              th: root.th
              label: root.t("setting.language")
              current: root.s("language", "ro")
              options: [{ value: "auto", label: root.t("lang.auto") }, { value: "ro", label: "Română" }, { value: "en", label: "English" }, { value: "fr", label: "Français" }, { value: "hu", label: "Magyar" }, { value: "de", label: "Deutsch" }, { value: "es", label: "Español" }]
              onPicked: function (v) { root.set("language", v) }
            }
            PToggle { th: root.th; label: root.t("p2.samara"); hint: root.t("p2.samara.desc"); checked: root.s("samaraCorner", true); onToggled: function (v) { root.set("samaraCorner", String(v)) } }
            PToggle { th: root.th; label: root.t("p2.reduceMotion"); hint: root.t("p2.reduceMotion.desc"); checked: root.s("reduceMotion", false); onToggled: function (v) { root.set("reduceMotion", String(v)) } }
          }

          PSection {
            th: root.th
            title: root.t("p2.sec.privacy")
            PToggle { th: root.th; label: root.t("p2.discreet"); hint: root.t("p2.discreet.desc"); checked: root.s("discreetMode", true); onToggled: function (v) { root.set("discreetMode", String(v)) } }
            PChoice {
              th: root.th
              label: root.t("p2.context")
              hint: root.t("p2.context.desc")
              current: root.s("context", "auto")
              options: [{ value: "auto", label: root.t("p2.context.auto") }, { value: "home", label: root.t("posture.ctx.home") }, { value: "office", label: root.t("posture.ctx.office") }, { value: "public", label: root.t("posture.ctx.public") }]
              onPicked: function (v) { root.set("context", v) }
            }
          }

          PSection {
            th: root.th
            title: root.t("p2.sec.shown")
            PToggle { th: root.th; label: root.t("p2.hardwareLine"); hint: root.t("p2.hardwareLine.desc"); checked: root.s("hardwareLine", true); onToggled: function (v) { root.set("hardwareLine", String(v)) } }
            PChoice {
              th: root.th
              label: root.t("p2.report")
              hint: root.t("p2.report.desc")
              current: root.s("reportMinAwaySec", 60)
              options: [{ value: 0, label: root.t("p2.report.off") }, { value: 30, label: "30 s" }, { value: 60, label: "1 min" }, { value: 300, label: "5 min" }, { value: 900, label: "15 min" }]
              onPicked: function (v) { root.set("reportMinAwaySec", String(v)) }
            }
          }

          PSection {
            th: root.th
            title: root.t("p2.sec.display")
            PChoice {
              th: root.th
              label: root.t("setting.lockScreenTimeout")
              current: root.s("lockScreenTimeoutSec", 3600)
              options: [{ value: 60, label: root.t("timeout.60") }, { value: 900, label: root.t("timeout.900") }, { value: 1800, label: root.t("timeout.1800") }, { value: 3600, label: root.t("timeout.3600") }, { value: 0, label: root.t("timeout.0") }]
              onPicked: function (v) { root.set("lockScreenTimeoutSec", String(v)) }
            }
          }
        }

        // ======== SECURITY ======================================================
        Column {
          id: pSecurity
          width: parent.width
          spacing: 12
          visible: root.tab === "security"

          PSection {
            th: root.th
            title: root.t("p2.sec.system")
            PToggle { th: root.th; label: root.t("p2.postureEnabled"); hint: root.t("p2.postureEnabled.desc"); checked: root.s("postureEnabled", true); onToggled: function (v) { root.set("postureEnabled", String(v)) } }
            PStepper {
              th: root.th
              label: root.t("p2.postureInterval")
              value: root.s("postureIntervalSec", 10)
              from: 5
              to: 120
              step: 5
              suffix: " s"
              onChanged: function (v) { root.set("postureIntervalSec", String(v)) }
            }
          }

          PSection {
            th: root.th
            title: root.t("p2.sec.sectors")
            hint: root.t("p2.sectors.hint")
            Repeater {
              model: PM.ORDER
              delegate: Item {
                width: parent.width
                height: sectorToggle.implicitHeight
                Shape {
                  x: 2
                  y: (parent.height - 22) / 2
                  width: 24
                  height: 24
                  scale: 22 / 24
                  transformOrigin: Item.TopLeft
                  preferredRendererType: Shape.CurveRenderer
                  ShapePath {
                    strokeColor: PM.tone(root.sectorStatus(modelData))
                    strokeWidth: 1.6
                    fillColor: "transparent"
                    capStyle: ShapePath.RoundCap
                    joinStyle: ShapePath.RoundJoin
                    PathSvg { path: PM.ICONS[modelData] }
                  }
                }
                PToggle {
                  id: sectorToggle
                  th: root.th
                  leftPad: 40
                  label: PM.catLabel(root.tr, modelData)
                  checked: root.categoryOn(modelData)
                  onToggled: function (v) { root.toggleCategory(modelData, v) }
                }
              }
            }
            Flow {
              width: parent.width
              spacing: 8
              PButton { th: root.th; text: root.t("action.refresh"); onClicked: root.refreshPosture() }
            }
          }

          PSection {
            th: root.th
            title: root.t("p2.accept")
            hint: root.t("p2.accept.desc")
            Row {
              spacing: 10
              PButton { th: root.th; kind: "accent"; text: root.t("p2.accept"); onClicked: root.acceptBaseline() }
              Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.baselineAccepted
                textFormat: Text.PlainText
                text: "✓ " + root.t("p2.accept.done")
                color: root.th.accent
                font.family: root.th.font
                font.pixelSize: root.th.caption + 1
              }
            }
          }

          PSection {
            th: root.th
            title: root.t("p2.sec.custom")
            PField { th: root.th; label: root.t("p2.aiNames"); hint: root.t("p2.aiNames.hint"); text: root.listText("aiProcessNames"); placeholder: "claude, ollama, myagent"; onAccepted: function (v) { root.setList("aiProcessNames", v) } }
            PField { th: root.th; label: root.t("p2.watchFiles"); hint: root.t("p2.watchFiles.hint"); text: root.listText("watchExtraFiles"); placeholder: "~/.config/myapp/config"; onAccepted: function (v) { root.setList("watchExtraFiles", v) } }
            PField { th: root.th; label: root.t("p2.netIgnore"); hint: root.t("p2.netIgnore.hint"); text: root.listText("netIgnoreProcesses"); placeholder: "backup-tool"; onAccepted: function (v) { root.setList("netIgnoreProcesses", v) } }
          }
        }

        // ======== JOURNAL =======================================================
        Column {
          id: pJournal
          width: parent.width
          spacing: 12
          visible: root.tab === "journal"

          PSection {
            th: root.th
            title: root.t("p2.sec.attempts")
            PToggle { th: root.th; label: root.t("p2.photo"); hint: root.t("p2.photo.desc"); checked: root.s("intruderPhoto", false); onToggled: function (v) { root.set("intruderPhoto", String(v)) } }
            Text {
              width: parent.width
              textFormat: Text.PlainText
              wrapMode: Text.WordWrap
              text: root.evidenceInfo.tool === "" ? root.t("p2.photo.notool") : (root.evidenceInfo.cameras < 1 ? root.t("p2.photo.nocam") : root.t("p2.photo.ready").arg(root.evidenceInfo.tool))
              color: (root.evidenceInfo.tool !== "" && root.evidenceInfo.cameras > 0) ? root.th.accent : root.th.warn
              font.family: root.th.font
              font.pixelSize: root.th.caption
            }
            Rectangle { width: parent.width; height: 1; color: root.th.border }
            Text {
              visible: root.intruders.length === 0
              width: parent.width
              textFormat: Text.PlainText
              text: root.t("intruder.empty")
              color: root.th.dim
              font.family: root.th.font
              font.pixelSize: root.th.body
            }
            Repeater {
              model: root.intruders.slice(0, 8)
              delegate: Rectangle {
                width: parent.width
                height: 40
                radius: 10
                color: "#0E1621"
                Text {
                  anchors.left: parent.left
                  anchors.leftMargin: 12
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: root.dateShort(modelData.timestamp) + " " + (modelData.timeShort || root.clock(modelData.timestamp))
                  color: root.th.faint
                  font.family: root.th.font
                  font.pixelSize: root.th.caption
                }
                Text {
                  anchors.centerIn: parent
                  textFormat: Text.PlainText
                  text: modelData.attempt > 0 ? root.t("lock.intruderAttemptNo").arg(modelData.attempt) : root.t("p2.ev.wrong_password")
                  color: root.th.urgent
                  font.family: root.th.font
                  font.pixelSize: root.th.body
                  font.bold: true
                }
                Text {
                  anchors.right: parent.right
                  anchors.rightMargin: 12
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: modelData.deviceState === "present" ? root.t("intruder.phonePresent") : root.t("intruder.phoneAway")
                  color: root.th.dim
                  font.family: root.th.font
                  font.pixelSize: root.th.caption
                }
              }
            }
            PButton { th: root.th; visible: root.intruders.length > 0; kind: "danger"; text: root.t("action.clearIntruders"); onClicked: root.clearIntruders() }
          }

          PSection {
            th: root.th
            title: root.t("p2.sec.events")
            Text {
              visible: root.journalEvents.length === 0
              width: parent.width
              textFormat: Text.PlainText
              text: root.t("p2.events.empty")
              color: root.th.dim
              font.family: root.th.font
              font.pixelSize: root.th.body
            }
            Repeater {
              model: root.journalEvents.slice(0, 12)
              delegate: Item {
                width: parent.width
                height: 28
                Text {
                  anchors.left: parent.left
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: root.dateShort(modelData.ts) + " " + root.clock(modelData.ts)
                  color: root.th.faint
                  font.family: root.th.font
                  font.pixelSize: root.th.caption
                }
                Text {
                  anchors.left: parent.left
                  anchors.leftMargin: 112
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: root.t("p2.ev." + modelData.type, modelData.type)
                  color: modelData.type === "wrong_password" ? root.th.urgent : root.th.fg
                  font.family: root.th.font
                  font.pixelSize: root.th.body - 1
                }
                Text {
                  anchors.right: parent.right
                  anchors.verticalCenter: parent.verticalCenter
                  textFormat: Text.PlainText
                  text: modelData.data && modelData.data.by ? modelData.data.by : (modelData.data && modelData.data.key ? modelData.data.key : (modelData.data && modelData.data.label ? modelData.data.label : ""))
                  color: root.th.faint
                  font.family: root.th.font
                  font.pixelSize: root.th.caption
                }
              }
            }
            Row {
              spacing: 12
              PButton { th: root.th; text: root.t("p2.verify"); onClicked: root.verifyJournal() }
              Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: root.journalCheck !== null
                textFormat: Text.PlainText
                text: root.journalCheck === null ? "" : (root.journalCheck.ok ? "✓ " + root.t("p2.verify.ok").arg(root.journalCheck.events) : "✕ " + root.t("p2.verify.bad").arg(root.journalCheck.brokenAt).arg(root.journalCheck.reason))
                color: (root.journalCheck !== null && root.journalCheck.ok) ? root.th.accent : root.th.urgent
                font.family: root.th.font
                font.pixelSize: root.th.caption + 1
              }
            }
          }
        }

        // ======== ABOUT =========================================================
        Column {
          id: pAbout
          width: parent.width
          spacing: 12
          visible: root.tab === "about"

          Rectangle {
            width: parent.width
            height: aboutCol.implicitHeight + 36
            radius: 16
            color: root.th.card
            border.width: 1
            border.color: root.th.border
            clip: true

            Column {
              id: aboutCol
              x: 20
              y: 18
              width: parent.width - 40
              spacing: 10

              SamaraScene {
                width: parent.width
                height: Math.min(190, parent.width * 0.55)
                running: root.active && root.tab === "about"
                reduced: root.settings && root.settings.reduceMotion === true
              }
              Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: root.t("p2.about.created").toUpperCase()
                color: "#E9B949"
                font.family: root.th.font
                font.pixelSize: root.th.body
                font.bold: true
                font.letterSpacing: 2.4
              }
              Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.WordWrap
                textFormat: Text.PlainText
                text: root.t("p2.about.story")
                color: root.th.dim
                font.family: root.th.font
                font.pixelSize: root.th.caption + 1
                lineHeight: 1.25
              }
              Text {
                width: parent.width
                horizontalAlignment: Text.AlignHCenter
                textFormat: Text.PlainText
                text: root.t("p2.about.version").arg(root.version) + "  ·  samara-hub-ro  ·  " + root.t("p2.about.license")
                color: root.th.faint
                font.family: root.th.font
                font.pixelSize: root.th.caption
              }
            }
          }

          PSection {
            th: root.th
            title: root.t("p2.sec.safe")
            Text { width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText; text: root.t("p2.safe.text"); color: root.th.dim; font.family: root.th.font; font.pixelSize: root.th.caption + 1 }
            Rectangle {
              width: parent.width
              height: 34
              radius: 8
              color: "#0A1018"
              Text { anchors.verticalCenter: parent.verticalCenter; x: 12; textFormat: Text.PlainText; text: "proximity-lock-rescue to-omarchy-lock"; color: root.th.accent; font.family: root.th.font; font.pixelSize: root.th.caption + 1 }
            }
            Text { width: parent.width; wrapMode: Text.WordWrap; textFormat: Text.PlainText; text: root.t("p2.safe.classic"); color: root.th.dim; font.family: root.th.font; font.pixelSize: root.th.caption + 1 }
            Rectangle {
              width: parent.width
              height: 34
              radius: 8
              color: "#0A1018"
              Text { anchors.verticalCenter: parent.verticalCenter; x: 12; textFormat: Text.PlainText; text: "proximity-lock-bt set uiDesign classic"; color: root.th.accent; font.family: root.th.font; font.pixelSize: root.th.caption + 1 }
            }
          }
        }
      }
    }
  }
}
