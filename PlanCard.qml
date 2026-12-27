import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// The MiMo Token Plan card: the current period's quota as a progress bar,
// the plan code and billing period, and the last seven days of token usage
// day by day. PopupCard provides the frame; this is only the content, so it
// can be looked at on its own.
Item {
  id: card

  property bool quotaKnown: false
  property string quotaError: ""
  property string planCode: ""
  property double periodStartMs: 0
  property double periodEndMs: 0
  property real totalCredits: 0
  property real usedCredits: 0
  property real remainingCredits: 0
  property bool autoRenewKnown: false
  property bool autoRenew: false
  property bool dailyKnown: false
  property string dailyError: ""
  property real tokens7: 0
  property real requests7: 0
  property real credits7: 0
  property var daily: ({})
  property bool loading: false
  property double fetchedAt: 0
  property string errorCode: ""
  property string tokenPath: ""
  property string cookiePath: ""

  readonly property var dayLocale: Qt.locale(Commons.I18n.formatLocale)
  // The popup palette is absent when the card is rendered outside the shell
  // (a preview harness), so fall back to the theme's plain foreground.
  readonly property color textColor: Commons.Color.popups ? Commons.Color.popups.text : Commons.Color.foreground
  readonly property color borderColor: Commons.Color.popups ? Commons.Color.popups.border : Commons.Color.foreground
  readonly property color dimColor: Qt.darker(textColor, 1.4)
  readonly property bool warning: errorCode === "expired" || errorCode === "blocked"
    || errorCode === "bad-token" || errorCode === "bad-base-url" || errorCode === "rate-limited"
  readonly property bool unconfigured: errorCode === "no-token"
  readonly property real usedFraction: card.totalCredits > 0 ? Math.min(1, card.usedCredits / card.totalCredits) : 0

  implicitHeight: column.implicitHeight

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  function number(value) {
    var parsed = Number(value)
    if (!isFinite(parsed) || parsed < 0 || parsed > 1e15) return 0
    return parsed
  }

  function compact(value) {
    var count = card.number(value)
    if (count >= 1e9) return Commons.I18n.formatNumber(count / 1e9, 1) + "G"
    if (count >= 1e6) return Commons.I18n.formatNumber(count / 1e6, 1) + "M"
    if (count >= 1e3) return Commons.I18n.formatNumber(count / 1e3, 1) + "k"
    return Commons.I18n.formatNumber(count, 0)
  }

  function usedPercent() {
    if (card.totalCredits <= 0) return 0
    return Math.round(card.usedCredits / card.totalCredits * 100)
  }

  function dateLabel(milliseconds) {
    if (!milliseconds) return "—"
    return card.dayLocale.toString(new Date(milliseconds), "yyyy-MM-dd")
  }

  function daysLeft() {
    if (!card.periodEndMs) return -1
    var days = Math.ceil((card.periodEndMs - Date.now()) / 86400000)
    return days > 0 ? days : 0
  }

  function timeLabel(milliseconds) {
    if (!milliseconds) return strings.t("never")
    return strings.t("updated").arg(card.dayLocale.toString(new Date(milliseconds), "HH:mm"))
  }

  function rowFor(dateKey) {
    var row = card.daily ? card.daily[dateKey] : null
    return row && typeof row === "object" ? row : ({ tokens: 0, requests: 0, credits: 0 })
  }

  function dayLabel(dateKey) {
    return card.dayLocale.toString(new Date(dateKey + "T12:00:00"), "ddd d")
  }

  // Substitutes %1 only when the template has one: QString::arg warns on
  // strings without place markers.
  function withPath(template, path) {
    return template.indexOf("%1") >= 0 ? template.arg(path) : template
  }

  function quotaProblem() {
    if (card.quotaKnown || card.quotaError === "" || card.unconfigured) return ""
    return card.withPath(strings.t("error." + card.quotaError, strings.t("error.failed")), card.tokenPath)
  }

  function dailyProblem() {
    if (card.dailyKnown || card.unconfigured) return ""
    if (card.dailyError === "auth") return strings.t("daily.auth").arg(card.cookiePath)
    if (card.dailyError === "no-cookie" || card.dailyError === "") return strings.t("daily.hint").arg(card.cookiePath)
    return card.withPath(strings.t("daily." + card.dailyError, strings.t("daily.failed")), card.cookiePath)
  }

  function problem() {
    if (card.unconfigured) return strings.t("hint").arg(card.tokenPath).arg(card.cookiePath)
    if (card.errorCode === "") return strings.t("note")
    var path = (card.errorCode === "auth" || card.errorCode === "bad-cookie") ? card.cookiePath : card.tokenPath
    return card.withPath(strings.t("error." + card.errorCode, strings.t("error.failed")), path)
  }

  // The seven dates the card lists, newest first. fetchedAt keeps the binding
  // live across refreshes.
  readonly property var dailyDates: {
    var stamp = card.fetchedAt
    var keys = []
    var map = card.daily
    if (map) {
      for (var key in map) {
        if (/^\d{4}-\d{2}-\d{2}$/.test(key)) keys.push(key)
      }
    }
    keys.sort()
    keys.reverse()
    return keys
  }

  Column {
    id: column
    width: card.width
    spacing: Style.space(10)

    Row {
      width: parent.width
      spacing: Style.space(8)

      Text {
        id: titleText
        textFormat: Text.PlainText
        text: strings.t("title")
        color: card.textColor
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      Item {
        width: Math.max(0, parent.width - titleText.implicitWidth - statusText.implicitWidth - parent.spacing * 2)
        height: 1
      }

      Text {
        id: statusText
        textFormat: Text.PlainText
        text: card.loading ? strings.t("refreshing") : card.timeLabel(card.fetchedAt)
        color: card.dimColor
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }
    }

    Column {
      width: parent.width
      spacing: Style.space(10)
      visible: card.quotaKnown

      Row {
        width: parent.width
        spacing: Style.space(8)

        Text {
          id: labelRemaining
          textFormat: Text.PlainText
          text: strings.t("remaining")
          color: card.dimColor
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Item {
          width: Math.max(0, parent.width - labelRemaining.implicitWidth - valueRemaining.implicitWidth - parent.spacing * 2)
          height: 1
        }

        Text {
          id: valueRemaining
          textFormat: Text.PlainText
          text: card.totalCredits > 0
            ? card.compact(card.remainingCredits) + " / " + card.compact(card.totalCredits)
            : card.compact(card.remainingCredits)
          color: card.textColor
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }
      }

      Item {
        width: parent.width
        height: Style.space(6)

        Rectangle {
          anchors.fill: parent
          radius: height / 2
          color: card.borderColor
          opacity: 0.35
        }

        Rectangle {
          width: parent.width * card.usedFraction
          height: parent.height
          radius: height / 2
          color: card.usedFraction >= 0.9 ? Commons.Color.warning : Commons.Color.accent
        }
      }

      Row {
        width: parent.width
        spacing: Style.space(8)

        Text {
          id: labelUsed
          textFormat: Text.PlainText
          text: strings.t("used")
          color: card.dimColor
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Item {
          width: Math.max(0, parent.width - labelUsed.implicitWidth - valueUsed.implicitWidth - parent.spacing * 2)
          height: 1
        }

        Text {
          id: valueUsed
          textFormat: Text.PlainText
          text: strings.t("usedValue").arg(card.compact(card.usedCredits)).arg(card.usedPercent())
          color: card.textColor
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
      }

      Row {
        width: parent.width
        spacing: Style.space(8)

        Text {
          id: labelPlan
          textFormat: Text.PlainText
          text: strings.t("plan")
          color: card.dimColor
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Item {
          width: Math.max(0, parent.width - labelPlan.implicitWidth - valuePlan.implicitWidth - parent.spacing * 2)
          height: 1
        }

        Text {
          id: valuePlan
          textFormat: Text.PlainText
          text: card.planCode !== "" ? card.planCode : "—"
          color: card.textColor
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
      }

      Row {
        width: parent.width
        spacing: Style.space(8)

        Text {
          id: labelPeriod
          textFormat: Text.PlainText
          text: strings.t("period")
          color: card.dimColor
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Item {
          width: Math.max(0, parent.width - labelPeriod.implicitWidth - valuePeriod.implicitWidth - parent.spacing * 2)
          height: 1
        }

        Text {
          id: valuePeriod
          textFormat: Text.PlainText
          text: strings.t("window").arg(card.dateLabel(card.periodStartMs)).arg(card.dateLabel(card.periodEndMs))
          color: card.textColor
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
      }

      Row {
        width: parent.width
        spacing: Style.space(8)
        visible: card.daysLeft() >= 0

        Text {
          id: labelDays
          textFormat: Text.PlainText
          text: strings.t("daysLeft")
          color: card.dimColor
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Item {
          width: Math.max(0, parent.width - labelDays.implicitWidth - valueDays.implicitWidth - parent.spacing * 2)
          height: 1
        }

        Text {
          id: valueDays
          textFormat: Text.PlainText
          text: Commons.I18n.formatNumber(card.daysLeft(), 0)
          color: card.textColor
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
      }

      Row {
        width: parent.width
        spacing: Style.space(8)
        visible: card.autoRenewKnown

        Text {
          id: labelRenew
          textFormat: Text.PlainText
          text: strings.t("autoRenew")
          color: card.dimColor
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Item {
          width: Math.max(0, parent.width - labelRenew.implicitWidth - valueRenew.implicitWidth - parent.spacing * 2)
          height: 1
        }

        Text {
          id: valueRenew
          textFormat: Text.PlainText
          text: card.autoRenew ? strings.t("on") : strings.t("off")
          color: card.textColor
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
      }
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      wrapMode: Text.WordWrap
      text: card.quotaProblem()
      color: card.warning ? Commons.Color.urgent : card.dimColor
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      visible: !card.quotaKnown && card.quotaError !== "" && !card.unconfigured
    }

    Rectangle {
      width: parent.width
      height: 1
      color: card.borderColor
      opacity: 0.35
      visible: card.dailyKnown
    }

    Column {
      width: parent.width
      spacing: Style.space(10)
      visible: card.dailyKnown

      Row {
        width: parent.width
        spacing: Style.space(8)

        Text {
          id: labelCredits7
          textFormat: Text.PlainText
          text: strings.t("last7")
          color: card.dimColor
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Item {
          width: Math.max(0, parent.width - labelCredits7.implicitWidth - valueCredits7.implicitWidth - parent.spacing * 2)
          height: 1
        }

        Text {
          id: valueCredits7
          textFormat: Text.PlainText
          text: card.compact(card.credits7) + " Credits"
          color: card.textColor
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: strings.tn("summary", card.requests7).arg(card.compact(card.tokens7)).arg(Commons.I18n.formatNumber(card.requests7, 0))
        color: card.dimColor
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: strings.t("daily")
        color: card.dimColor
        font.family: Style.font.family
        font.pixelSize: Style.font.caption
        topPadding: Style.space(2)
      }

      Repeater {
        model: card.dailyDates

        Row {
          required property string modelData
          width: column.width
          spacing: Style.space(8)

          Text {
            id: dayLabelText
            textFormat: Text.PlainText
            text: card.dayLabel(parent.modelData)
            color: card.dimColor
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }

          Item {
            width: Math.max(0, parent.width - dayLabelText.implicitWidth - dayRequestsText.implicitWidth
              - dayTokensText.implicitWidth - dayCreditsText.implicitWidth - parent.spacing * 4)
            height: 1
          }

          Text {
            id: dayRequestsText
            textFormat: Text.PlainText
            text: Commons.I18n.formatNumber(card.rowFor(parent.modelData).requests, 0)
            color: card.dimColor
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          Text {
            id: dayTokensText
            textFormat: Text.PlainText
            text: card.compact(card.rowFor(parent.modelData).tokens)
            color: card.dimColor
            font.family: Style.font.family
            font.pixelSize: Style.font.caption
          }

          Text {
            id: dayCreditsText
            textFormat: Text.PlainText
            text: card.compact(card.rowFor(parent.modelData).credits)
            color: card.rowFor(parent.modelData).credits > 0 ? card.textColor : card.dimColor
            font.family: Style.font.family
            font.pixelSize: Style.font.body
          }
        }
      }
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      wrapMode: Text.WordWrap
      text: card.dailyProblem()
      color: card.dailyError === "no-cookie" || card.dailyError === "" ? card.dimColor : Commons.Color.urgent
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      visible: !card.dailyKnown && !card.unconfigured
    }

    Text {
      width: parent.width
      textFormat: Text.PlainText
      wrapMode: Text.WordWrap
      text: card.problem()
      color: card.warning ? Commons.Color.urgent : card.dimColor
      font.family: Style.font.family
      font.pixelSize: Style.font.caption
      topPadding: Style.space(2)
      visible: card.problem() !== ""
    }
  }
}
