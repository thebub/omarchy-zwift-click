import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "io.github.thebub.zwift-click"

  // ---- state ------------------------------------------------------------
  property bool popupOpen: false
  property bool statusLoaded: false
  property bool busy: false
  property string lastError: ""
  property string _statusText: ""
  property string _actionStderr: ""
  // Parsed `zwift-click-bridge-ctl status --json` output.
  property var statusData: ({})

  readonly property color foreground: root.bar ? root.bar.foreground : Commons.Color.foreground
  readonly property color urgent: root.bar ? root.bar.urgent : Commons.Color.urgent
  readonly property string fontFamily: root.bar ? root.bar.fontFamily : Style.font.family

  readonly property string ctlPath: (Quickshell.env("HOME") || "") + "/.local/bin/zwift-click-bridge-ctl"

  readonly property bool active: root.statusData.active === true
  readonly property string serviceState: !root.active
    ? "stopped"
    : (root.statusData.state === "connected" ? "connected" : "waiting")
  readonly property bool connected: root.serviceState === "connected"
  readonly property bool swap: root.statusData.swap === true
  readonly property bool anyWindow: root.statusData.any_window === true
  readonly property bool loginEnabled: root.statusData.enabled === true

  readonly property var firstUnit: {
    if (!root.connected) return null
    var units = root.statusData.units
    if (!units || typeof units.length !== "number") return null
    for (var i = 0; i < units.length; i++) {
      if (units[i] && units[i].connected === true) return units[i]
    }
    return null
  }

  readonly property string tooltipText: {
    if (!root.statusLoaded) return strings.t("tooltip.checking")
    if (!root.active) return strings.t("tooltip.stopped")
    return root.connected ? strings.t("tooltip.connected") : strings.t("tooltip.waiting")
  }

  readonly property string stateText: {
    if (root.serviceState === "connected") return strings.t("state.connected")
    if (root.serviceState === "waiting") return strings.t("state.waiting")
    return strings.t("state.stopped")
  }

  readonly property string detailText: {
    if (!root.statusLoaded && !root.active) return strings.t("detail.checking")
    if (!root.active) return strings.t("detail.stopped")
    if (!root.connected) return strings.t("detail.waiting")
    var unit = root.firstUnit
    if (!unit) return strings.t("detail.waiting")
    var addr = String(unit.address || "")
    var shortAddr = addr.length >= 5 ? addr.slice(-5) : addr
    var battery = (unit.battery !== null && unit.battery !== undefined)
      ? strings.t("detail.battery").arg(Commons.I18n.formatNumber(unit.battery))
      : ""
    return strings.t("detail.connected").arg(shortAddr).arg(battery)
  }

  readonly property string lastPressText: {
    var data = root.statusData
    if (!data || !data.last_press) return strings.t("last.none")
    var lp = data.last_press
    var symbol = lp.button === "plus" ? "+" : "−"
    var keyLabel = lp.key === "up" ? strings.t("key.up") : strings.t("key.down")
    var when = Qt.locale(Commons.I18n.formatLocale).toString(
      new Date(Math.round(Number(lp.time || 0) * 1000)), "HH:mm:ss")
    if (lp.sent === true) return strings.t("last.sent").arg(symbol).arg(keyLabel).arg(when)
    var reason = lp.reason === "unfocused" ? strings.t("reason.unfocused")
      : lp.reason === "test" ? strings.t("reason.test")
      : strings.t("reason.unknown")
    return strings.t("last.skipped").arg(symbol).arg(keyLabel).arg(reason).arg(when)
  }

  Commons.Translations {
    id: strings
    directory: Qt.resolvedUrl("i18n")
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  function close() { popupOpen = false }

  function boundedText(t) {
    var s = String(t || "")
    return s.length > 65536 ? s.slice(0, 65536) : s
  }

  function refresh() {
    if (statusProc.running || root.ctlPath === "") return
    statusProc.command = [root.ctlPath, "status", "--json"]
    statusProc.running = true
  }

  function applyStatus(raw) {
    try {
      var parsed = JSON.parse(raw)
      if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return
      root.statusData = parsed
      root.statusLoaded = true
    } catch (e) {
      if (!root.statusLoaded) root.lastError = strings.t("error.action")
    }
  }

  function ctl(args) {
    if (actionProc.running || root.ctlPath === "") return
    root.busy = true
    root.lastError = ""
    root._actionStderr = ""
    actionProc.command = [root.ctlPath].concat(args)
    actionProc.running = true
  }

  function toggleService() { ctl([root.active ? "stop" : "start"]) }
  function restartService() { ctl(["restart"]) }
  function toggleSwap() { ctl(["set", "swap", root.swap ? "off" : "on"]) }
  function toggleOnlyGame() { ctl(["set", "any-window", root.anyWindow ? "off" : "on"]) }
  function toggleLogin() { ctl([root.loginEnabled ? "disable" : "enable"]) }

  onPopupOpenChanged: {
    if (popupOpen) {
      root.lastError = ""
      refresh()
    }
  }
  onBarChanged: refresh()
  Component.onCompleted: refresh()

  Timer {
    id: pollTimer
    interval: 3000
    repeat: true
    running: true
    triggeredOnStart: true
    onTriggered: root.refresh()
  }

  Timer {
    id: popupPollTimer
    interval: 1200
    repeat: true
    running: root.popupOpen
    onTriggered: root.refresh()
  }

  Timer {
    id: delayedRefresh
    interval: 300
    repeat: false
    onTriggered: root.refresh()
  }

  Process {
    id: statusProc
    running: false
    command: []
    stdout: StdioCollector {
      id: statusStdout
      waitForEnd: true
      onStreamFinished: root._statusText = root.boundedText(text)
    }
    onExited: function(exitCode) {
      if (exitCode === 0) root.applyStatus(root._statusText)
    }
  }

  Process {
    id: actionProc
    running: false
    command: []
    stderr: StdioCollector {
      id: actionStderr
      waitForEnd: true
      onStreamFinished: root._actionStderr = root.boundedText(text).trim().slice(0, 256)
    }
    onExited: function(exitCode) {
      root.busy = false
      if (exitCode !== 0) {
        root.lastError = root._actionStderr !== "" ? root._actionStderr : strings.t("error.action")
        popupPollTimer.restart()
      }
      delayedRefresh.restart()
    }
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰂣"
    dimmed: !root.connected
    tooltipText: root.tooltipText
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.toggleService()
      else if (mouseButton === Qt.MiddleButton) root.restartService()
      else root.popupOpen = !root.popupOpen
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(320))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      anchors.fill: parent
      spacing: Style.space(10)

      Row {
        spacing: Style.space(10)
        width: parent.width

        BorderSurface {
          width: Style.space(44)
          height: Style.space(44)
          radius: Style.spacing.labelGap
          color: Style.normalFillFor(root.foreground, Color.accent)
          borderSpec: Border.controlSpec("normal", root.foreground, Color.accent)

          Text {
            anchors.centerIn: parent
            text: "󰂣"
            color: root.connected ? root.urgent : root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.displayLarge
          }
        }

        Column {
          spacing: Style.space(2)
          width: parent.width - Style.space(54)

          Text {
            textFormat: Text.PlainText
            text: strings.t("title")
            color: root.foreground
            font.family: root.fontFamily
            font.pixelSize: Style.font.subtitle
            font.bold: true
            elide: Text.ElideRight
            width: parent.width
          }

          Text {
            textFormat: Text.PlainText
            text: root.stateText
            color: root.connected ? root.urgent : Qt.darker(root.foreground, 1.4)
            font.family: root.fontFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
            width: parent.width
          }
        }
      }

      Text {
        textFormat: Text.PlainText
        text: root.detailText
        color: Qt.darker(root.foreground, 1.2)
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.Wrap
        width: parent.width
      }

      Rectangle {
        width: parent.width
        height: 1
        color: root.foreground
        opacity: 0.12
      }

      Column {
        spacing: Style.space(2)
        width: parent.width

        Text {
          textFormat: Text.PlainText
          text: strings.t("last.title")
          color: Qt.darker(root.foreground, 1.5)
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
        }

        Text {
          textFormat: Text.PlainText
          text: root.lastPressText
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.bodySmall
          wrapMode: Text.Wrap
          width: parent.width
        }
      }

      Row {
        spacing: Style.space(8)
        width: parent.width

        Button {
          width: (parent.width - parent.spacing) / 2
          text: root.active ? strings.t("control.stop") : strings.t("control.start")
          iconText: root.active ? "󰓛" : "󰐊"
          bordered: true
          foreground: root.foreground
          accent: root.urgent
          fontFamily: root.fontFamily
          enabled: !root.busy
          onClicked: root.toggleService()
        }

        Button {
          width: (parent.width - parent.spacing) / 2
          text: strings.t("control.restart")
          iconText: "󰜉"
          bordered: true
          foreground: root.foreground
          accent: root.urgent
          fontFamily: root.fontFamily
          enabled: !root.busy
          onClicked: root.restartService()
        }
      }

      Toggle {
        width: parent.width
        label: strings.t("toggle.swap.label")
        description: root.swap ? strings.t("toggle.swap.desc.on") : strings.t("toggle.swap.desc.off")
        checked: root.swap
        foreground: root.foreground
        accent: root.urgent
        fontFamily: root.fontFamily
        onClicked: if (!root.busy) root.toggleSwap()
      }

      Toggle {
        width: parent.width
        label: strings.t("toggle.onlygame.label")
        description: root.anyWindow ? strings.t("toggle.onlygame.desc.off") : strings.t("toggle.onlygame.desc.on")
        checked: !root.anyWindow
        foreground: root.foreground
        accent: root.urgent
        fontFamily: root.fontFamily
        onClicked: if (!root.busy) root.toggleOnlyGame()
      }

      Toggle {
        width: parent.width
        label: strings.t("toggle.login.label")
        description: root.loginEnabled ? strings.t("toggle.login.desc.on") : strings.t("toggle.login.desc.off")
        checked: root.loginEnabled
        foreground: root.foreground
        accent: root.urgent
        fontFamily: root.fontFamily
        onClicked: if (!root.busy) root.toggleLogin()
      }

      Text {
        textFormat: Text.PlainText
        visible: root.lastError !== ""
        text: root.lastError
        color: root.urgent
        font.family: root.fontFamily
        font.pixelSize: Style.font.bodySmall
        wrapMode: Text.Wrap
        width: parent.width
      }
    }
  }
}
