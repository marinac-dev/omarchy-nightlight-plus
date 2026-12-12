import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

BarWidget {
  id: root
  moduleName: "marinac.nightlight"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  // Kept in step with the `nightlight` script beside this file.
  readonly property int minTemp: 2500
  readonly property int maxTemp: 5800
  readonly property int defaultTemp: 4800

  readonly property string script: Qt.resolvedUrl("nightlight").toString().replace(/^file:\/\//, "")
  // Bar widgets don't get Omarchy's night light service, so the widget asks the
  // script, and watches the status file the script writes.
  property bool isOn: false

  property int strength: defaultTemp      // saved temperature in kelvin
  property int previewTemp: -1            // while dragging the slider
  property int pendingPreview: -1
  property bool popupOpen: false

  function close() { popupOpen = false }

  function clampTemp(t) { return Math.max(minTemp, Math.min(maxTemp, Math.round(t / 100) * 100)) }

  function refresh() {
    if (!statusProbe.running) statusProbe.running = true
  }

  function toggle() { setOn(!root.isOn) }
  function setOn(value) {
    root.isOn = value
    Quickshell.execDetached([script, value ? "on" : "off"])
  }
  function save(t) {
    root.strength = clampTemp(t)
    root.isOn = true
    Quickshell.execDetached([script, "set", String(root.strength)])
  }

  function applyStatus(json) {
    var status = null
    try { status = JSON.parse(json) } catch (e) { return }
    if (!status || typeof status !== "object") return
    root.isOn = status.enabled === true
    var t = parseInt(status.strength, 10)
    if (!isNaN(t)) root.strength = root.clampTemp(t)
  }

  Component.onCompleted: refresh()

  // The script rewrites this after every change it makes, which keeps every
  // bar (one per monitor) in step without polling.
  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/marinac.nightlight/status.json"
    watchChanges: true
    printErrors: false
    onLoaded: root.applyStatus(text())
    onFileChanged: reload()
  }

  Process {
    id: statusProbe
    command: [root.script, "status"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: root.applyStatus(text)
    }
  }

  // Live preview while dragging; only the latest value is sent, at most every 60ms.
  function preview(t) {
    root.previewTemp = clampTemp(t)
    root.pendingPreview = root.previewTemp
    if (!previewTimer.running) previewTimer.start()
  }

  Timer {
    id: previewTimer
    interval: 60
    onTriggered: {
      if (root.pendingPreview < 0) return
      Quickshell.execDetached(["hyprctl", "hyprsunset", "temperature", String(root.pendingPreview)])
      root.pendingPreview = -1
    }
  }

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰔎"
    dimmed: !root.isOn
    // Catches changes made elsewhere, such as Omarchy's own menu toggle
    onTooltipHoveredChanged: if (tooltipHovered) root.refresh()
    tooltipText: root.isOn
      ? strings.t("tooltip.on").arg(Commons.I18n.formatNumber(root.strength))
      : strings.t("tooltip.off")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) {
        root.popupOpen = !root.popupOpen
        if (root.popupOpen) root.refresh()
      } else root.toggle()
    }
    // Scroll up for stronger (warmer), down for milder
    onWheelMoved: function(delta) {
      root.save(root.strength + (delta > 0 ? -100 : 100))
    }
  }

  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(260))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(10)

      Item {
        width: parent.width
        height: Math.max(titleText.implicitHeight, onSwitch.implicitHeight)

        Text {
          id: titleText
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          text: strings.t("title")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }

        ToggleSwitch {
          id: onSwitch
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          checked: root.isOn
          foreground: Commons.Color.popups.text
          onToggled: root.setOn(!root.isOn)
        }
      }

      Item {
        width: parent.width
        height: strengthLabel.implicitHeight

        Text {
          id: strengthLabel
          anchors.left: parent.left
          textFormat: Text.PlainText
          text: strings.t("strength")
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }

        Text {
          anchors.right: parent.right
          textFormat: Text.PlainText
          text: strings.t("kelvin").arg(Commons.I18n.formatNumber(root.previewTemp > 0 ? root.previewTemp : root.strength))
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          font.bold: true
        }
      }

      // Right is stronger: the slider runs in steps of 100K from mild to warm.
      PanelSlider {
        id: slider
        width: parent.width
        bar: root.bar
        minimum: 0
        maximum: (root.maxTemp - root.minTemp) / 100
        step: 1
        integer: true
        value: (root.maxTemp - root.strength) / 100
        onMoved: function(v) { root.preview(root.maxTemp - v * 100) }
        onReleased: function(v) {
          previewTimer.stop()
          root.pendingPreview = -1
          root.previewTemp = -1
          root.save(root.maxTemp - v * 100)
        }
      }

      Item {
        width: parent.width
        height: mildText.implicitHeight

        Text {
          id: mildText
          anchors.left: parent.left
          textFormat: Text.PlainText
          text: strings.t("mild")
          color: Commons.Color.muted
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }

        Text {
          anchors.right: parent.right
          textFormat: Text.PlainText
          text: strings.t("strong")
          color: Commons.Color.muted
          font.family: Style.font.family
          font.pixelSize: Style.font.caption
        }
      }
    }
  }
}
