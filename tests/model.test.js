// Run: node tests/model.test.js
const fs = require("fs"), path = require("path"), assert = require("assert")
const src = fs.readFileSync(path.join(__dirname, "..", "Model.js"), "utf8").replace(/^\.pragma library\s*$/m, "")
const M = new Function(src + "\nreturn { normalize, parseHM, formatHM, sunTimes, scheduleAt, evaluate, overrideFor, resolveOverride, nightIntervals }")()

const at = (y, mo, d, h, mi) => new Date(y, mo - 1, d, h, mi || 0).getTime()
const hm = ms => { const d = new Date(ms); return String(d.getHours()).padStart(2, "0") + ":" + String(d.getMinutes()).padStart(2, "0") }
const near = (ms, expected, tol, label) => {
  const [h, m] = expected.split(":").map(Number), d = new Date(ms)
  const diff = Math.abs(d.getHours() * 60 + d.getMinutes() - (h * 60 + m))
  assert(diff <= tol, `${label}: got ${hm(ms)}, expected ~${expected}`)
}
let n = 0
// Times below are wall-clock times in Krefeld unless a test sets its own zone.
const test = (name, fn, tz) => { process.env.TZ = tz || "Europe/Berlin"; fn(); n++; console.log("ok", name) }

const krefeld = { latitude: 51.33645, longitude: 6.55381, name: "Krefeld" }

test("normalize clamps and fills defaults", () => {
  const s = M.normalize({ strength: 9000, dim: 10, schedule: "bogus", start: "25:00", fade: 999 })
  assert.deepStrictEqual([s.strength, s.dim, s.schedule, s.start, s.end, s.fade], [5800, 40, "off", "21:00", "07:00", 120])
  assert.strictEqual(M.normalize({ strength: 4249 }).strength, 4200)
  assert.strictEqual(M.normalize({ override: { state: "x" } }).override, null)
  assert.strictEqual(M.normalize({ location: { latitude: 200, longitude: 0 } }).location, null)
})

test("Krefeld sun times in December and June (local time, DST)", () => {
  let t = M.sunTimes(at(2026, 12, 12, 12), krefeld)
  near(t.sunrise, "08:31", 4, "Dec sunrise"); near(t.sunset, "16:26", 4, "Dec sunset")
  t = M.sunTimes(at(2026, 6, 21, 12), krefeld)
  near(t.sunrise, "05:17", 4, "Jun sunrise"); near(t.sunset, "21:53", 4, "Jun sunset")
})

test("times schedule wraps midnight and fades in and out", () => {
  const s = M.normalize({ schedule: "times", start: "21:00", end: "07:00", fade: 30, strength: 4000, dim: 80 })
  let e = M.evaluate(s, at(2026, 12, 12, 20, 0))
  assert(!e.on && e.temperature === 6500 && e.gamma === 100 && hm(e.until) === "21:00")
  e = M.evaluate(s, at(2026, 12, 12, 21, 15))
  assert(e.on && e.fading && Math.abs(e.factor - 0.5) < 1e-9 && e.temperature === 5250 && e.gamma === 90)
  e = M.evaluate(s, at(2026, 12, 13, 2, 0))
  assert(e.factor === 1 && e.temperature === 4000 && e.gamma === 80 && hm(e.until) === "07:00")
  e = M.evaluate(s, at(2026, 12, 13, 6, 45))
  assert(Math.abs(e.factor - 0.5) < 1e-9)
  e = M.evaluate(s, at(2026, 12, 13, 7, 0))
  assert(!e.on && hm(e.until) === "21:00")
  assert(M.evaluate(s, at(2026, 12, 12, 20, 59)).fading, "ticks speed up just before a fade")
})

test("no fade switches at once", () => {
  const s = M.normalize({ schedule: "times", start: "21:00", end: "07:00", fade: 0 })
  assert.strictEqual(M.evaluate(s, at(2026, 12, 12, 21, 0)).factor, 1)
})

test("sun schedule uses sunset to next sunrise", () => {
  const s = M.normalize({ schedule: "sun", fade: 0 })
  let e = M.evaluate(s, at(2026, 12, 12, 12), krefeld)
  assert(!e.on); near(e.until, "16:26", 4, "turns on at sunset")
  e = M.evaluate(s, at(2026, 12, 12, 23), krefeld)
  assert(e.on); near(e.until, "08:32", 4, "until next sunrise")
  e = M.evaluate(s, at(2026, 12, 13, 3), krefeld)
  assert(e.on, "after midnight is still night")
})

test("sun schedule without a location does nothing", () => {
  const e = M.evaluate(M.normalize({ schedule: "sun" }), at(2026, 12, 12, 23), null)
  assert(!e.on && e.until === null)
})

test("polar night and polar day (Tromsø)", () => {
  const tromso = { latitude: 69.65, longitude: 18.96 }
  const s = M.normalize({ schedule: "sun", fade: 0 })
  assert(M.evaluate(s, at(2026, 12, 21, 12), tromso).on, "December noon is night")
  assert(!M.evaluate(s, at(2026, 6, 21, 0, 30), tromso).on, "June midnight is day")
})

test("pausing at night lasts until morning, then the schedule resumes", () => {
  const s = M.normalize({ schedule: "times", start: "21:00", end: "07:00", fade: 0 })
  const now = at(2026, 12, 12, 23)
  s.override = M.overrideFor("off", s, now)
  assert.strictEqual(hm(s.override.until), "07:00")
  let e = M.evaluate(s, now)
  assert(!e.on && e.mode === "paused")
  e = M.evaluate(s, at(2026, 12, 13, 22))
  assert(e.on && e.mode === "scheduled", "next evening runs normally")
  assert.strictEqual(M.resolveOverride(s, at(2026, 12, 13, 8)), null, "expired override is dropped")
})

test("turning on during the day lasts until the evening schedule takes over", () => {
  const s = M.normalize({ schedule: "times", start: "21:00", end: "07:00" })
  const now = at(2026, 12, 12, 14)
  s.override = M.overrideFor("on", s, now)
  assert.strictEqual(hm(s.override.until), "21:00")
  const e = M.evaluate(s, now)
  assert(e.on && e.mode === "forced" && e.factor === 1)
  assert.strictEqual(M.overrideFor("off", s, now), null, "off during the day needs no override")
})

test("manual mode keeps its state with no end", () => {
  const s = M.normalize({ schedule: "off", strength: 4800 })
  s.override = M.overrideFor("on", s, at(2026, 12, 12, 14))
  const e = M.evaluate(s, at(2027, 1, 5, 3))
  assert(e.on && e.mode === "manual" && e.until === null && e.temperature === 4800)
})

test("a CLI 'auto' override resolves to the next schedule change", () => {
  const s = M.normalize({ schedule: "times", start: "21:00", end: "07:00", override: { state: "off", until: "auto" } })
  const o = M.resolveOverride(s, at(2026, 12, 12, 23))
  assert.strictEqual(hm(o.until), "07:00")
})

test("Los Angeles sun times on a Los Angeles clock", () => {
  const la = { latitude: 34.05, longitude: -118.24 }
  const t = M.sunTimes(at(2026, 12, 12, 12), la)
  near(t.sunrise, "06:49", 4, "LA sunrise"); near(t.sunset, "16:44", 4, "LA sunset")
}, "America/Los_Angeles")

test("Tokyo sun times on a Tokyo clock", () => {
  const t = M.sunTimes(at(2026, 12, 12, 12), { latitude: 35.68, longitude: 139.69 })
  near(t.sunrise, "06:42", 4, "Tokyo sunrise"); near(t.sunset, "16:28", 4, "Tokyo sunset")
}, "Asia/Tokyo")

test("start equal to end means no night", () => {
  const s = M.normalize({ schedule: "times", start: "07:00", end: "07:00" })
  assert(!M.evaluate(s, at(2026, 12, 12, 23)).on)
})

console.log(`\n${n} tests passed`)
