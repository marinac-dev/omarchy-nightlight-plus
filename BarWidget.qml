import QtQuick
import Quickshell
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Model.js" as Model

BarWidget {
  id: root
  moduleName: "marinac.nightlight"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // The plugin's own service (NightlightService.qml) runs the schedule; this is its face.
  readonly property var service: bar && bar.shell ? bar.shell.serviceFor("marinac.nightlight") : null
  readonly property var cfg: service ? service.settings : Model.normalize({})
  readonly property var now: service ? service.current : null
  readonly property bool isOn: service ? service.isOn : false

  property bool popupOpen: false
  property int dragTemp: -1
  property int dragDim: -1

  function close() { popupOpen = false }

  function clampTemp(t) { return Math.max(Model.MIN_TEMP, Math.min(Model.MAX_TEMP, Math.round(t / 100) * 100)) }

  function timeText(ms) {
    if (typeof ms !== "number") return ""
    var date = new Date(ms)
    var text = date.toLocaleTimeString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat)
    // Past tomorrow, name the day too.
    if (ms - Date.now() > 20 * 3600000)
      text = date.toLocaleDateString(Qt.locale(Commons.I18n.formatLocale), "ddd") + " " + text
    return text
  }

  readonly property string statusText: {
    if (!service) return strings.t("status.noService")
    if (cfg.schedule === "sun" && !service.location) return strings.t("status.needLocation")
    var n = root.now
    if (!n) return ""
    var until = root.timeText(n.until)
    switch (n.mode) {
    case "paused": return strings.t("status.paused").arg(until)
    case "forced":
    case "scheduled":
      if (n.on) return until ? strings.t(n.factor < 1 ? "status.fadingUntil" : "status.onUntil").arg(until) : strings.t("status.on")
      return until ? strings.t("status.offUntil").arg(until) : strings.t("status.off")
    default: return strings.t(n.on ? "status.on" : "status.off")
    }
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰔎"
    dimmed: !root.isOn
    tooltipText: root.statusText + "\n" + strings.t("tooltip.hint")
    onPressed: function(mouseButton) {
      if (!root.service) return
      if (mouseButton === Qt.RightButton) root.popupOpen = !root.popupOpen
      else root.service.toggle()
    }
    // Scroll up for warmer, down for milder
    onWheelMoved: function(delta) {
      if (root.service) root.service.setStrength(root.clampTemp(root.cfg.strength + (delta > 0 ? -100 : 100)))
    }
  }

  // ---------- Card ----------

  component Label: Text {
    textFormat: Text.PlainText
    color: Commons.Color.popups.text
    font.family: Style.font.family
    font.pixelSize: Style.font.body
  }

  component Caption: Label {
    color: Commons.Color.muted
    font.pixelSize: Style.font.caption
  }

  component Row2: Item {
    default property alias content: holder.data
    property alias label: leftText.text
    property alias value: rightText.text
    width: parent ? parent.width : 0
    height: Math.max(leftText.implicitHeight, holder.childrenRect.height, rightText.implicitHeight)
    Label { id: leftText; anchors.left: parent.left; anchors.verticalCenter: parent.verticalCenter }
    Label { id: rightText; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; font.bold: true }
    Item { id: holder; anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; width: childrenRect.width; height: childrenRect.height }
  }

  // ‹ 21:00 › in 15-minute steps; scroll works too.
  component TimeStepper: Row {
    id: stepper
    property string value: "21:00"
    signal stepped(string value)
    spacing: Style.space(2)
    function step(by) { stepper.stepped(Model.formatHM(Model.parseHM(stepper.value) + by)) }
    Button { text: "‹"; foreground: Commons.Color.popups.text; onClicked: stepper.step(-15) }
    Label {
      anchors.verticalCenter: parent.verticalCenter
      text: stepper.value
      font.bold: true
      width: Style.space(44)
      horizontalAlignment: Text.AlignHCenter
      WheelHandler { onWheel: function(e) { stepper.step(e.angleDelta.y > 0 ? 15 : -15) } }
    }
    Button { text: "›"; foreground: Commons.Color.popups.text; onClicked: stepper.step(15) }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen && root.service !== null
    contentWidth: popup.fittedContentWidth(Style.space(300))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

      // Title, status, and the on/off switch
      Item {
        width: parent.width
        height: Math.max(titleColumn.implicitHeight, onSwitch.implicitHeight)

        Column {
          id: titleColumn
          anchors.left: parent.left
          anchors.right: onSwitch.left
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(2)
          Label { text: strings.t("title"); font.pixelSize: Style.font.subtitle; font.bold: true }
          Caption { width: parent.width; text: root.statusText; elide: Text.ElideRight }
        }

        ToggleSwitch {
          id: onSwitch
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          checked: root.isOn
          foreground: Commons.Color.popups.text
          onToggled: if (root.service) root.service.toggle()
        }
      }

      PanelSeparator { width: parent.width; foreground: Commons.Color.popups.text }

      // Warmth: right is warmer
      Row2 {
        label: strings.t("warmth")
        value: strings.t("kelvin").arg(Commons.I18n.formatNumber(root.dragTemp > 0 ? root.dragTemp : root.cfg.strength))
      }
      PanelSlider {
        width: parent.width
        bar: root.bar
        minimum: 0
        maximum: (Model.MAX_TEMP - Model.MIN_TEMP) / 100
        step: 1
        integer: true
        value: (Model.MAX_TEMP - root.cfg.strength) / 100
        onMoved: function(v) {
          root.dragTemp = Model.MAX_TEMP - v * 100
          root.service.preview(root.dragTemp, root.cfg.dim)
        }
        onReleased: function(v) {
          root.dragTemp = -1
          root.service.setStrength(Model.MAX_TEMP - v * 100)
        }
      }

      // Brightness at night, through hyprsunset's gamma
      Row2 {
        label: strings.t("brightness")
        value: strings.t("percent").arg(Commons.I18n.formatNumber(root.dragDim > 0 ? root.dragDim : root.cfg.dim))
      }
      PanelSlider {
        width: parent.width
        bar: root.bar
        minimum: Model.MIN_DIM / 5
        maximum: 20
        step: 1
        integer: true
        value: root.cfg.dim / 5
        onMoved: function(v) {
          root.dragDim = v * 5
          root.service.preview(root.cfg.strength, root.dragDim)
        }
        onReleased: function(v) {
          root.dragDim = -1
          root.service.setDim(v * 5)
        }
      }

      PanelSeparator { width: parent.width; foreground: Commons.Color.popups.text }

      // Schedule
      Label { text: strings.t("schedule") }
      ButtonGroup {
        width: parent.width
        foreground: Commons.Color.popups.text
        options: [
          { value: "off", label: strings.t("schedule.off") },
          { value: "times", label: strings.t("schedule.times") },
          { value: "sun", label: strings.t("schedule.sun") }
        ]
        value: root.cfg.schedule
        onChanged: function(v) { root.service.setSchedule(v) }
      }

      Row2 {
        visible: root.cfg.schedule === "times"
        label: strings.t("from")
        TimeStepper {
          value: root.cfg.start
          onStepped: function(v) { root.service.setTimes(v, root.cfg.end) }
        }
      }
      Row2 {
        visible: root.cfg.schedule === "times"
        label: strings.t("to")
        TimeStepper {
          value: root.cfg.end
          onStepped: function(v) { root.service.setTimes(root.cfg.start, v) }
        }
      }

      Caption {
        visible: root.cfg.schedule === "sun"
        width: parent.width
        wrapMode: Text.WordWrap
        text: {
          var s = root.service ? root.service.sun : null
          if (!s) return strings.t("sun.needLocation")
          var place = root.service.locationName
          var times = strings.t("sun.times")
            .arg(typeof s.sunset === "number" ? root.timeText(s.sunset) : "–")
            .arg(typeof s.sunrise === "number" ? root.timeText(s.sunrise) : "–")
          return place ? strings.t("sun.at").arg(times).arg(place) : times
        }
      }

      Row2 {
        visible: root.cfg.schedule !== "off"
        label: strings.t("fade")
        ButtonGroup {
          foreground: Commons.Color.popups.text
          options: [
            { value: "0", label: strings.t("fade.off") },
            { value: "15", label: strings.t("minutes").arg(Commons.I18n.formatNumber(15)) },
            { value: "30", label: strings.t("minutes").arg(Commons.I18n.formatNumber(30)) },
            { value: "60", label: strings.t("minutes").arg(Commons.I18n.formatNumber(60)) }
          ]
          value: String(root.cfg.fade)
          onChanged: function(v) { root.service.setFade(parseInt(v, 10)) }
        }
      }

      // Pause tonight, or go back to the schedule
      Button {
        visible: root.cfg.schedule !== "off" && root.now !== null
          && (root.now.mode === "paused" || root.now.mode === "forced" || root.now.night)
        width: parent.width
        bordered: true
        foreground: Commons.Color.popups.text
        text: root.now && (root.now.mode === "paused" || root.now.mode === "forced")
          ? strings.t("resume") : strings.t("pause")
        onClicked: {
          if (root.now.mode === "paused" || root.now.mode === "forced") root.service.resume()
          else root.service.pause()
        }
      }
    }
  }
}
