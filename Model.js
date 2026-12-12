.pragma library

// Pure schedule and sun logic for Night Light+. No QML, so it can be tested
// with node (see tests/model.test.js).

var OFF_TEMP = 6500
var MIN_TEMP = 2500
var MAX_TEMP = 5800
var MIN_DIM = 40
var HOUR = 3600000
var DAY = 24 * HOUR

var DEFAULTS = {
  strength: 4800,       // night temperature, kelvin
  dim: 100,             // night brightness, percent (hyprsunset gamma)
  schedule: "off",      // "off" | "times" | "sun"
  start: "21:00",       // for "times"
  end: "07:00",
  fade: 30,             // minutes to ease in at the start and out at the end
  override: null,       // { state: "on"|"off", until: ms | null | "auto" }
  location: null        // { latitude, longitude, name }
}

function clamp(v, lo, hi) { return Math.max(lo, Math.min(hi, v)) }

function parseHM(text) {
  var m = /^(\d{1,2}):(\d{2})$/.exec(String(text || "").trim())
  if (!m) return NaN
  var h = parseInt(m[1], 10), mi = parseInt(m[2], 10)
  if (h > 23 || mi > 59) return NaN
  return h * 60 + mi
}

function formatHM(minutes) {
  var m = ((Math.round(minutes) % 1440) + 1440) % 1440
  var h = Math.floor(m / 60), mi = m % 60
  return (h < 10 ? "0" : "") + h + ":" + (mi < 10 ? "0" : "") + mi
}

function validLocation(loc) {
  if (!loc || typeof loc !== "object") return null
  var lat = Number(loc.latitude), lon = Number(loc.longitude)
  if (!isFinite(lat) || !isFinite(lon) || lat < -90 || lat > 90 || lon < -180 || lon > 180) return null
  return { latitude: lat, longitude: lon, name: typeof loc.name === "string" ? loc.name.slice(0, 80) : "" }
}

function normalize(raw) {
  var s = raw && typeof raw === "object" ? raw : {}
  var out = {}
  var strength = parseInt(s.strength, 10)
  out.strength = isNaN(strength) ? DEFAULTS.strength : clamp(Math.round(strength / 100) * 100, MIN_TEMP, MAX_TEMP)
  var dim = parseInt(s.dim, 10)
  out.dim = isNaN(dim) ? DEFAULTS.dim : clamp(Math.round(dim / 5) * 5, MIN_DIM, 100)
  out.schedule = ["off", "times", "sun"].indexOf(s.schedule) !== -1 ? s.schedule : DEFAULTS.schedule
  out.start = isNaN(parseHM(s.start)) ? DEFAULTS.start : formatHM(parseHM(s.start))
  out.end = isNaN(parseHM(s.end)) ? DEFAULTS.end : formatHM(parseHM(s.end))
  var fade = parseInt(s.fade, 10)
  out.fade = isNaN(fade) ? DEFAULTS.fade : clamp(fade, 0, 120)
  out.override = null
  var o = s.override
  if (o && typeof o === "object" && (o.state === "on" || o.state === "off")) {
    var until = o.until === null || o.until === undefined ? null
      : (o.until === "auto" ? "auto" : Number(o.until))
    if (until === null || until === "auto" || isFinite(until)) out.override = { state: o.state, until: until }
  }
  out.location = validLocation(s.location)
  return out
}

// ---------- Sun ----------

function rad(d) { return d * Math.PI / 180 }
function deg(r) { return r * 180 / Math.PI }
function mod(a, n) { return ((a % n) + n) % n }

// Sunrise or sunset on the local calendar day that starts at dayStart, by the
// Almanac for Computers algorithm (accurate to a minute or two). Returns a
// timestamp, or "never" when the sun stays up or down all day.
function sunEvent(dayStart, lat, lon, rising) {
  var date = new Date(dayStart + 12 * HOUR)
  var jan1 = Date.UTC(date.getFullYear(), 0, 1)
  var n = Math.floor((Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) - jan1) / DAY) + 1
  var lngHour = lon / 15
  var t = n + ((rising ? 6 : 18) - lngHour) / 24
  var M = 0.9856 * t - 3.289
  var L = mod(M + 1.916 * Math.sin(rad(M)) + 0.020 * Math.sin(rad(2 * M)) + 282.634, 360)
  var RA = mod(deg(Math.atan(0.91764 * Math.tan(rad(L)))), 360)
  RA = (RA + Math.floor(L / 90) * 90 - Math.floor(RA / 90) * 90) / 15
  var sinDec = 0.39782 * Math.sin(rad(L))
  var cosDec = Math.cos(Math.asin(sinDec))
  var cosH = (Math.cos(rad(90.833)) - sinDec * Math.sin(rad(lat))) / (cosDec * Math.cos(rad(lat)))
  if (cosH > 1 || cosH < -1) return "never"
  var H = (rising ? 360 - deg(Math.acos(cosH)) : deg(Math.acos(cosH))) / 15
  var T = H + RA - 0.06571 * t - 6.622
  var UT = mod(T - lngHour, 24)
  var ms = Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) + UT * HOUR
  while (ms < dayStart) ms += DAY
  while (ms >= dayStart + DAY) ms -= DAY
  return ms
}

// Whether the sun is up at noon, for days with no sunrise or no sunset.
function polarDay(dayStart, lat) {
  var date = new Date(dayStart + 12 * HOUR)
  var n = Math.floor((Date.UTC(date.getFullYear(), date.getMonth(), date.getDate()) - Date.UTC(date.getFullYear(), 0, 1)) / DAY) + 1
  var decl = 23.44 * Math.sin(rad(360 / 365 * (n - 81)))
  return lat * decl > 0
}

function localDayStart(ms, offsetDays) {
  var d = new Date(ms)
  return new Date(d.getFullYear(), d.getMonth(), d.getDate() + (offsetDays || 0)).getTime()
}

function sunTimes(ms, loc) {
  var day = localDayStart(ms, 0)
  return {
    sunrise: sunEvent(day, loc.latitude, loc.longitude, true),
    sunset: sunEvent(day, loc.latitude, loc.longitude, false)
  }
}

// ---------- Schedule ----------

// Night intervals [start, end) around `now`, merged where they touch.
function nightIntervals(settings, now, location) {
  var list = []
  for (var off = -1; off <= 2; off++) {
    var day = localDayStart(now, off)
    if (settings.schedule === "times") {
      var s = parseHM(settings.start), e = parseHM(settings.end)
      if (s === e) continue
      var d = new Date(day)
      var start = new Date(d.getFullYear(), d.getMonth(), d.getDate(), Math.floor(s / 60), s % 60).getTime()
      var end = new Date(d.getFullYear(), d.getMonth(), d.getDate() + (e <= s ? 1 : 0), Math.floor(e / 60), e % 60).getTime()
      list.push([start, end])
    } else if (settings.schedule === "sun" && location) {
      var next = localDayStart(now, off + 1)
      var set = sunEvent(day, location.latitude, location.longitude, false)
      var rise = sunEvent(next, location.latitude, location.longitude, true)
      if (set === "never") {
        if (!polarDay(day, location.latitude)) list.push([day, next])   // polar night
        continue
      }
      if (rise === "never") rise = polarDay(next, location.latitude) ? next : localDayStart(now, off + 2)
      list.push([set, rise])
    }
  }
  list.sort(function(a, b) { return a[0] - b[0] })
  var merged = []
  for (var i = 0; i < list.length; i++) {
    var last = merged[merged.length - 1]
    if (last && list[i][0] <= last[1]) last[1] = Math.max(last[1], list[i][1])
    else merged.push([list[i][0], list[i][1]])
  }
  return merged
}

// What the schedule alone says at `now`: { night, factor, start, end, next }
// factor runs 0..1 through the fades; `next` is when it next turns on or off.
function scheduleAt(settings, now, location) {
  if (settings.schedule === "off" || (settings.schedule === "sun" && !location))
    return { night: false, factor: 0, start: null, end: null, next: null }
  var list = nightIntervals(settings, now, location)
  for (var i = 0; i < list.length; i++) {
    var iv = list[i]
    if (now >= iv[0] && now < iv[1]) {
      var fade = Math.min(settings.fade * 60000, (iv[1] - iv[0]) / 2)
      var f = fade <= 0 ? 1 : Math.min(1, (now - iv[0]) / fade, (iv[1] - now) / fade)
      return { night: true, factor: Math.max(0, f), start: iv[0], end: iv[1], next: iv[1] }
    }
    if (iv[0] > now) return { night: false, factor: 0, start: iv[0], end: iv[1], next: iv[0] }
  }
  return { night: false, factor: 0, start: null, end: null, next: null }
}

// The full decision: schedule plus any manual override.
// mode: "manual" (no schedule), "scheduled", "forced" (on/off until the
// schedule next changes; off during the night is "paused").
function evaluate(settings, now, location) {
  var sched = scheduleAt(settings, now, location)
  var o = settings.override
  var factor = sched.factor, mode = settings.schedule === "off" ? "manual" : "scheduled", until = sched.next
  if (o) {
    var active = o.until === null || o.until === "auto" || now < o.until
    if (active) {
      factor = o.state === "on" ? 1 : 0
      until = o.until === null || o.until === "auto" ? (settings.schedule === "off" ? null : sched.next) : o.until
      mode = settings.schedule === "off" || o.until === null ? "manual"
        : (o.state === "off" && sched.night ? "paused" : "forced")
    }
  }
  var fading = factor > 0 && factor < 1
  // Speed up ticks shortly before a fade starts as well as during one.
  var soon = sched.start !== null && sched.start > now && sched.start - now < 120000
  return {
    on: factor > 0,
    factor: factor,
    temperature: Math.round(OFF_TEMP - factor * (OFF_TEMP - settings.strength)),
    gamma: Math.round(100 - factor * (100 - settings.dim)),
    mode: mode,
    until: until,
    night: sched.night,
    nightEnd: sched.night ? sched.end : null,
    fading: fading || soon
  }
}

// The override a click should set: until the schedule next changes.
function overrideFor(state, settings, now, location) {
  if (settings.schedule === "off") return { state: state, until: null }
  var sched = scheduleAt(settings, now, location)
  // Matching the schedule needs no override at all.
  if (state === "on" ? sched.factor >= 1 : sched.factor <= 0) return null
  return { state: state, until: sched.next }
}

// Turn a CLI-written { until: "auto" } into a concrete time.
function resolveOverride(settings, now, location) {
  var o = settings.override
  if (!o) return null
  if (o.until === "auto") return overrideFor(o.state, settings, now, location)
  if (o.until !== null && now >= o.until) return null
  return o
}
