import QtQuick
import Quickshell
import Quickshell.Io
import "Model.js" as Model

// Runs the schedule, fades, and overrides, and applies them with hyprsunset.
// Settings live in ~/.local/state/marinac.nightlight/settings.json, shared with
// the `nightlight` script, which only edits them.
Item {
  id: root

  // Injected by omarchy-shell.
  property var shell: null

  readonly property string script: Qt.resolvedUrl("nightlight").toString().replace(/^file:\/\//, "")
  readonly property string stateDir: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/marinac.nightlight"

  property bool loaded: false
  property var settings: Model.normalize({})
  property var weatherLocation: null
  readonly property var location: settings.location || weatherLocation
  readonly property string locationName: location ? (location.name || "") : ""

  // What the schedule and overrides want right now (see Model.evaluate).
  property var current: Model.evaluate(settings, Date.now(), location)
  readonly property bool isOn: current.on
  property var sun: location ? Model.sunTimes(Date.now(), location) : null

  // What was last sent to hyprsunset, to send only changes and to notice when
  // something else (Omarchy's menu toggle, a hyprsunset profile) changed it.
  property var lastApplied: null
  property double lastAppliedAt: 0
  property bool previewing: false

  // ---------- Actions for the bar widget ----------

  function toggle() { setOn(!root.isOn) }

  function setOn(value) {
    var s = copy()
    s.override = Model.overrideFor(value ? "on" : "off", root.settings, Date.now(), root.location)
    save(s)
  }

  function pause() {
    var s = copy()
    s.override = { state: "off", until: root.current.night ? root.current.nightEnd : null }
    if (s.override.until === null) s.override = Model.overrideFor("off", root.settings, Date.now(), root.location)
    save(s)
  }

  function resume() {
    var s = copy()
    s.override = null
    save(s)
  }

  function setStrength(kelvin) {
    root.previewing = false
    var s = copy()
    s.strength = kelvin
    // Changing the warmth while off turns it on, so you can see it.
    if (!root.isOn) s.override = Model.overrideFor("on", root.settings, Date.now(), root.location)
    save(s)
  }

  function setDim(percent) {
    root.previewing = false
    var s = copy()
    s.dim = percent
    if (!root.isOn) s.override = Model.overrideFor("on", root.settings, Date.now(), root.location)
    save(s)
  }

  // Live preview while a slider is dragged; nothing is saved.
  function preview(kelvin, gamma) {
    root.previewing = true
    previewThrottle.pending = [String(kelvin), String(gamma)]
    if (!previewThrottle.running) previewThrottle.start()
  }

  function setSchedule(mode) {
    var s = copy()
    s.schedule = mode
    s.override = null
    save(s)
  }

  function setTimes(start, end) {
    var s = copy()
    s.start = start
    s.end = end
    s.override = null
    save(s)
  }

  function setFade(minutes) {
    var s = copy()
    s.fade = minutes
    save(s)
  }

  // ---------- Internals ----------

  function copy() { return JSON.parse(JSON.stringify(root.settings)) }

  function save(next) {
    var normalized = Model.normalize(next)
    root.settings = normalized
    settingsFile.setText(JSON.stringify(normalized, null, 2) + "\n")
    tick()
  }

  function tick() {
    // Nothing is applied before the settings are read, so a shell restart
    // never flashes the screen to defaults.
    if (!root.loaded) return
    var now = Date.now()
    var resolved = Model.resolveOverride(root.settings, now, root.location)
    if (JSON.stringify(resolved) !== JSON.stringify(root.settings.override)) {
      var s = copy()
      s.override = resolved
      save(s)
      return
    }
    root.current = Model.evaluate(root.settings, now, root.location)
    if (root.location) root.sun = Model.sunTimes(now, root.location)
    if (!root.previewing) applyCurrent()
    schedule(now)
  }

  function applyCurrent() {
    var want = { on: root.current.on, temperature: root.current.temperature, gamma: root.current.gamma }
    if (root.lastApplied && root.lastApplied.on === want.on
        && (!want.on || (root.lastApplied.temperature === want.temperature && root.lastApplied.gamma === want.gamma))) {
      probe()
      return
    }
    root.lastApplied = want
    root.lastAppliedAt = Date.now()
    applyProcess.queue(want.on ? [String(want.temperature), String(want.gamma)] : ["off", "100"])
  }

  // Next tick: every 10s through a fade, else once a minute, and right at the
  // next scheduled change.
  function schedule(now) {
    var active = root.settings.schedule !== "off"
      || (root.settings.override && typeof root.settings.override.until === "number")
    if (!active) { ticker.stop(); return }
    var interval = root.current.fading ? 10000 : 60000
    if (typeof root.current.until === "number" && root.current.until > now)
      interval = Math.min(interval, Math.max(1000, root.current.until - now + 500))
    ticker.interval = interval
    ticker.restart()
  }

  function probe() {
    if (!statusProbe.running && Date.now() - root.lastAppliedAt > 5000) statusProbe.running = true
  }

  // Something else changed hyprsunset. Follow it rather than fight it: an on/off
  // change becomes an override until the schedule next changes.
  function adoptExternal(temperature) {
    if (!root.lastApplied || applyProcess.running) return
    var on = temperature !== null && temperature < 6000
    if (on === root.lastApplied.on) {
      if (on && Math.abs(temperature - root.lastApplied.temperature) > 50)
        root.lastApplied = { on: true, temperature: temperature, gamma: root.lastApplied.gamma }
      return
    }
    root.lastApplied = on ? { on: true, temperature: temperature, gamma: root.lastApplied.gamma }
                          : { on: false, temperature: 6500, gamma: 100 }
    var s = copy()
    s.override = Model.overrideFor(on ? "on" : "off", root.settings, Date.now(), root.location)
    save(s)
  }

  Component.onCompleted: tick()

  Timer {
    id: ticker
    repeat: false
    onTriggered: root.tick()
  }

  Timer {
    id: previewThrottle
    interval: 60
    property var pending: null
    onTriggered: {
      if (!pending) return
      Quickshell.execDetached(["hyprctl", "hyprsunset", "temperature", pending[0]])
      Quickshell.execDetached(["hyprctl", "hyprsunset", "gamma", pending[1]])
      pending = null
    }
  }

  Process {
    id: applyProcess
    property var next: null
    function queue(args) {
      if (running) { next = args; return }
      command = [root.script, "apply"].concat(args)
      running = true
    }
    onExited: {
      if (next) { var n = next; next = null; queue(n) }
    }
  }

  Process {
    id: statusProbe
    command: ["hyprctl", "hyprsunset", "temperature"]
    stdout: StdioCollector {
      waitForEnd: true
      onStreamFinished: {
        var m = /\d+/.exec(text)
        root.adoptExternal(m ? parseInt(m[0], 10) : null)
      }
    }
  }

  FileView {
    id: settingsFile
    path: root.stateDir + "/settings.json"
    watchChanges: true
    printErrors: false
    onLoaded: {
      var parsed = {}
      try { parsed = JSON.parse(text()) } catch (e) { parsed = {} }
      var next = Model.normalize(parsed)
      var first = !root.loaded
      root.loaded = true
      if (!first && JSON.stringify(next) === JSON.stringify(root.settings)) return
      root.settings = next
      root.tick()
    }
    onLoadFailed: {
      // First run: start from defaults, carrying over a strength saved by 1.0.
      if (root.loaded) return
      root.loaded = true
      legacyStrength.reload()
    }
    onFileChanged: reload()
  }

  FileView {
    id: legacyStrength
    path: root.stateDir + "/temperature"
    printErrors: false
    blockLoading: false
    preload: false
    onLoaded: {
      var s = root.copy()
      var t = parseInt(text().trim(), 10)
      if (!isNaN(t)) s.strength = t
      root.save(s)
    }
    onLoadFailed: root.save(root.copy())
  }

  // Omarchy's weather location, used for sunset when the plugin has none.
  FileView {
    path: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/omarchy/settings/weather.json"
    watchChanges: true
    printErrors: false
    onLoaded: {
      var parsed = null
      try { parsed = JSON.parse(text()) } catch (e) { parsed = null }
      root.weatherLocation = parsed ? Model.validLocation(parsed) : null
      root.tick()
    }
    onLoadFailed: root.weatherLocation = null
    onFileChanged: reload()
  }
}
