import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Xiaomi MiMo Token Plan quota in the bar: remaining credits for the current
// billing period as a number, and a card with the quota, the period, and
// auto-renew.
//
// fetch.sh asks the documented Token Plan API (GET /v1/platform/token_plan)
// with a plan API key (tp-…) the user saves to ~/.config/omarchy/mimo/token.
// Nothing here talks to the network itself.
BarWidget {
  id: root
  moduleName: "zjm.mimo-token-plan"

  property bool popupOpen: false
  property bool loading: false
  property bool configured: true
  property bool hasData: false
  property string errorCode: ""
  property string planCode: ""
  property double periodStartMs: 0
  property double periodEndMs: 0
  property real totalCredits: 0
  property real usedCredits: 0
  property real remainingCredits: 0
  property bool autoRenewKnown: false
  property bool autoRenew: false
  property double fetchedAt: 0

  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string configHome: Quickshell.env("XDG_CONFIG_HOME") || (home + "/.config")
  readonly property string tokenPath: configHome + "/omarchy/mimo/token"
  readonly property string scriptPath: configHome + "/omarchy/plugins/" + moduleName + "/fetch.sh"

  readonly property bool warning: errorCode === "expired" || errorCode === "blocked"
    || errorCode === "bad-token" || errorCode === "bad-base-url" || errorCode === "rate-limited"
  readonly property bool unconfigured: !configured || errorCode === "no-token"

  readonly property string barText: {
    if (root.unconfigured || !root.hasData) return "\u{F029A}"
    return "\u{F029A} " + root.compact(root.remainingCredits)
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function open() {
    root.popupOpen = true
    root.refresh(false)
  }

  function close() {
    root.popupOpen = false
  }

  readonly property bool opened: popupOpen

  function refresh(force) {
    if (proc.running) return
    if (!force && root.fetchedAt > 0 && (Date.now() - root.fetchedAt) < 60000) return
    root.loading = true
    proc.running = true
  }

  function number(value) {
    var parsed = Number(value)
    if (!isFinite(parsed) || parsed < 0 || parsed > 1e15) return 0
    return parsed
  }

  function compact(value) {
    var count = root.number(value)
    if (count >= 1e9) return Commons.I18n.formatNumber(count / 1e9, 1) + "G"
    if (count >= 1e6) return Commons.I18n.formatNumber(count / 1e6, 1) + "M"
    if (count >= 1e3) return Commons.I18n.formatNumber(count / 1e3, 1) + "k"
    return Commons.I18n.formatNumber(count, 0)
  }

  function usedPercent() {
    if (root.totalCredits <= 0) return 0
    return Math.round(root.usedCredits / root.totalCredits * 100)
  }

  // The platform reports period bounds as UTC "YYYY-MM-DD HH:mm:ss".
  function utcMillis(stamp) {
    if (typeof stamp !== "string" || !/^\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}$/.test(stamp)) return 0
    var date = new Date(stamp.replace(" ", "T") + "Z")
    return isNaN(date.getTime()) ? 0 : date.getTime()
  }

  function tooltip() {
    if (root.unconfigured) return strings.t("tooltip.setup")
    if (root.warning) return strings.t("tooltip.problem").arg(root.errorCode)
    if (!root.hasData) return strings.t("title")
    return strings.t("tooltip").arg(root.compact(root.remainingCredits)).arg(root.compact(root.totalCredits)).arg(root.usedPercent())
  }

  function applyPayload(raw) {
    var body = String(raw || "").trim()
    if (body === "") { root.errorCode = "failed"; return }

    var data
    try { data = JSON.parse(body) } catch (error) { root.errorCode = "failed"; return }
    if (!data || typeof data !== "object") { root.errorCode = "failed"; return }

    if (data.ok !== true) {
      var code = (typeof data.error === "string" && /^[a-z-]{1,24}$/.test(data.error)) ? data.error : "failed"
      root.errorCode = code
      if (code === "no-token") root.configured = false
      return
    }

    root.configured = true
    root.errorCode = ""
    root.planCode = (typeof data.planCode === "string" && /^[A-Za-z0-9._-]{1,32}$/.test(data.planCode)) ? data.planCode : ""
    root.periodStartMs = root.utcMillis(data.periodStart)
    root.periodEndMs = root.utcMillis(data.periodEnd)
    root.totalCredits = root.number(data.totalCredits)
    root.usedCredits = root.number(data.usedCredits)
    root.remainingCredits = root.number(data.remainingCredits)
    root.autoRenewKnown = data.autoRenewKnown === true
    root.autoRenew = data.autoRenew === true
    root.hasData = true
    root.fetchedAt = Date.now()
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: root.barText
    tooltipText: root.tooltip()
    active: root.warning
    dimmed: root.unconfigured || !root.hasData
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.refresh(true)
      } else if (mouseButton === Qt.LeftButton) {
        if (root.popupOpen) root.close()
        else root.open()
      }
    }
  }

  Process {
    id: proc
    command: ["bash", root.scriptPath]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyPayload(text)
    }
    stderr: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var message = String(text || "").trim()
        if (message !== "") console.warn("mimo-token-plan:", message)
      }
    }
    onExited: function(exitCode) {
      root.loading = false
      if (exitCode !== 0) root.errorCode = "failed"
    }
  }

  // Ten minutes between background refreshes is gentle on the platform and
  // keeps a stale card from surviving a whole session.
  Timer {
    interval: 600000
    running: true
    repeat: true
    triggeredOnStart: true
    onTriggered: root.refresh(false)
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(300))
    contentHeight: popup.fittedContentHeight(cardView.implicitHeight, Style.space(480))

    PlanCard {
      id: cardView
      width: parent.width
      planCode: root.planCode
      periodStartMs: root.periodStartMs
      periodEndMs: root.periodEndMs
      totalCredits: root.totalCredits
      usedCredits: root.usedCredits
      remainingCredits: root.remainingCredits
      autoRenewKnown: root.autoRenewKnown
      autoRenew: root.autoRenew
      loading: root.loading
      fetchedAt: root.fetchedAt
      errorCode: root.unconfigured ? "no-token" : root.errorCode
      tokenPath: root.tokenPath
    }
  }
}
