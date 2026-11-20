// Pure helpers for the Presence Halo (system posture around the phone-proximity ring).
// No QML types here, so it is unit-tested with node (tests/test_posture_model.py).
.pragma library

var ORDER = ["def", "cfg", "dev", "exp", "net", "ai", "priv"]

// Sector icons: SVG path data on a 24x24 grid (drawn with PathSvg).
var ICONS = {
  def:  "M12 3l7 3v5c0 5-3 8-7 10-4-2-7-5-7-10V6z M9 12l2 2 4-4",
  cfg:  "M7 3h7l4 4v14H7z M14 3v4h4 M9.5 14l2 2 3.5-4",
  dev:  "M9 3v5 M15 3v5 M7 8h10v4a5 5 0 0 1-10 0z M12 17v4",
  exp:  "M2 9a15 15 0 0 1 20 0 M5 13a10 10 0 0 1 14 0 M8.5 16.5a5 5 0 0 1 7 0 M12 20h.01",
  net:  "M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18 M3 12h18 M12 3c3 3 3 15 0 18 M12 3c-3 3-3 15 0 18",
  ai:   "M7 8h10a2 2 0 0 1 2 2v6a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2v-6a2 2 0 0 1 2-2z M12 4v4 M9 13h.01 M15 13h.01",
  priv: "M12 3a3 3 0 0 1 3 3v5a3 3 0 0 1-6 0V6a3 3 0 0 1 3-3z M6 11a6 6 0 0 0 12 0 M12 17v4"
}

var TONES = {
  ok: "#5EE6B8", info: "#5EE6B8", warn: "#FFB454", bad: "#FF6B6B",
  na: "#8696AA", unknown: "#8696AA", neutral: "#8696AA"
}

var HALO_TONES = { trusted: "#5EE6B8", searching: "#4CC9F0", alert: "#FF6B6B", nophone: "#4CC9F0" }

function rank(status) {
  if (status === "bad") return 3
  if (status === "warn") return 2
  if (status === "unknown") return 1
  if (status === "na") return -1
  return 0
}

function tone(status) { return TONES[status] || TONES.neutral }
function haloTone(state) { return HALO_TONES[state] || HALO_TONES.searching }

function t(strings, key, fallback) {
  if (strings && typeof strings.t === "function") return strings.t(key, fallback !== undefined ? fallback : key)
  return fallback !== undefined ? fallback : key
}

// Categories present in the payload, in the canonical order around the ring.
function categories(posture) {
  if (!posture || !Array.isArray(posture.categories)) return []
  var byId = {}
  posture.categories.forEach(function (c) { if (c && c.id) byId[c.id] = c })
  var out = []
  ORDER.forEach(function (id) { if (byId[id]) out.push(byId[id]) })
  return out
}

function slotIds(posture) {
  var cats = categories(posture)
  return cats.length > 0 ? cats.map(function (c) { return c.id }) : ORDER.slice()
}

function visibleRows(cat) {
  if (!cat || !Array.isArray(cat.rows)) return []
  return cat.rows.filter(function (r) { return r.status !== "na" })
}

function categoryStatus(cat) {
  var rows = visibleRows(cat)
  if (rows.length === 0) return "na"
  var worst = "ok"
  rows.forEach(function (r) { if (rank(r.status) > rank(worst)) worst = r.status })
  return worst
}

function counts(cat) {
  var c = { ok: 0, info: 0, warn: 0, bad: 0, unknown: 0, total: 0 }
  visibleRows(cat).forEach(function (r) {
    c[r.status] = (c[r.status] || 0) + 1
    c.total += 1
  })
  return c
}

// All rows that need attention, most urgent first. Each item keeps its category.
function problems(posture) {
  var out = []
  categories(posture).forEach(function (cat) {
    visibleRows(cat).forEach(function (r) {
      if (r.status === "bad" || r.status === "warn") out.push({ catId: cat.id, row: r })
    })
  })
  out.sort(function (a, b) { return rank(b.row.status) - rank(a.row.status) })
  return out
}

// The one sentence under the ring. Problems win; otherwise a calm sentence for the focused sector.
function spotlight(posture, focusIndex) {
  var probs = problems(posture)
  if (probs.length > 0) {
    var p = probs[Math.abs(focusIndex) % probs.length]
    return { calm: false, catId: p.catId, status: p.row.status, row: p.row, more: probs.length - 1 }
  }
  var cats = categories(posture)
  if (cats.length === 0) return { calm: true, catId: "", status: "ok", row: null, more: 0 }
  var cat = cats[Math.abs(focusIndex) % cats.length]
  return { calm: true, catId: cat.id, status: categoryStatus(cat), row: null, more: 0, counts: counts(cat) }
}

// Row text, translated when a catalog entry exists, English from the engine otherwise.
function rowLabel(strings, row) {
  return t(strings, "posture.check." + row.id, row.label)
}
// `value` is language-neutral data (numbers, names, ports); `vcode` is the state word, translated here.
function rowValue(strings, row) {
  var parts = []
  if (row.value) parts.push(row.value)
  if (row.vcode) {
    var word = t(strings, "posture.val." + row.vcode, "")
    if (word) parts.push(word)
  }
  return parts.join(" · ")
}
function groupLabel(strings, g) { return t(strings, "posture.group." + g, g) }
function catLabel(strings, id) { return t(strings, "posture.cat." + id, id) }

// Can the owner mark this alert as seen? Only changes the owner can judge: files, USB sticks, open ports,
// programs on the network and the Wi-Fi network. Botnet matches and unverified lists cannot be waved away.
function canAck(catId, r) {
  if (r.status !== "warn" && r.status !== "bad") return false
  var id = String(r.id)
  if (catId === "cfg") return true
  return id.indexOf("tcp:") === 0 || id.indexOf("usb:") === 0 || (id.indexOf("proc:") === 0 && id !== "proc:?") || id === "wifi"
}

// Rows grouped for the popup: [{type:"group", text}, {type:"row", ...}]. `seen` marks alerts the owner just accepted.
function flatRows(strings, cat, seen) {
  var rows = visibleRows(cat)
  var out = []
  var last = ""
  var marked = seen || {}
  rows.forEach(function (r) {
    if (r.g !== last) { out.push({ type: "group", text: groupLabel(strings, r.g) }); last = r.g }
    var wasSeen = !!marked[r.id]
    out.push({
      type: "row", id: r.id, status: wasSeen ? "ok" : r.status, label: rowLabel(strings, r),
      value: rowValue(strings, r), canAck: !wasSeen && !!cat && canAck(cat.id, r), seen: wasSeen
    })
  })
  return out
}

function ackCount(strings, cat) {
  return flatRows(strings, cat, null).filter(function (x) { return x.type === "row" && x.canAck }).length
}

function zoneFromPercent(p, known) {
  if (known === false) return "unknown"
  var v = Number(p || 0)
  if (v <= 0) return "unknown"
  if (v >= 75) return "near"
  if (v >= 52) return "medium"
  if (v >= 32) return "far"
  return "very_far"
}

// Hardware line: CPU and RAM come from the existing telemetry, GPUs / disks / battery from the posture engine.
function vitals(strings, posture, telemetry) {
  var parts = []
  var tm = telemetry && typeof telemetry === "object" ? telemetry : null
  if (tm && tm.cpuPercent !== undefined) {
    parts.push({ label: "CPU", value: Math.round(tm.cpuPercent) + "%" + (tm.cpuTempC > 0 ? " " + tm.cpuTempC + "°" : "") })
  }
  var v = posture && posture.vitals ? posture.vitals : null
  if (v && Array.isArray(v.gpus)) {
    v.gpus.forEach(function (g) {
      var name = g.vendor === "nvidia" ? "RTX" : (g.vendor === "amd" ? "iGPU" : "GPU")
      if (g.vendor === "nvidia" && g.name) {
        var m = String(g.name).match(/(RTX|GTX)\s*\d+\w*/i)
        name = m ? m[0] : "NVIDIA"
      }
      if (g.state === "sleeping") { parts.push({ label: name, value: t(strings, "posture.vitals.sleeping", "idle") }); return }
      var txt = []
      if (g.pct !== null && g.pct !== undefined) txt.push(Math.round(g.pct) + "%")
      if (g.tempC !== null && g.tempC !== undefined) txt.push(Math.round(g.tempC) + "°")
      if (g.powerW) txt.push(Math.round(g.powerW) + " W")
      if (txt.length) parts.push({ label: name, value: txt.join(" ") })
    })
  }
  if (v && Array.isArray(v.disks) && v.disks.length > 0) {
    var temps = v.disks.filter(function (d) { return d.tempC !== null && d.tempC !== undefined }).map(function (d) { return Math.round(d.tempC) + "°" })
    if (temps.length) parts.push({ label: "NVMe", value: temps.join(" / ") })
  }
  if (tm && tm.ramTotalGb) parts.push({ label: "RAM", value: tm.ramUsedGb + " / " + tm.ramTotalGb + " GB" })
  if (v && v.battery && v.battery.pct !== null && v.battery.pct !== undefined) {
    var b = v.battery
    parts.push({ label: b.ac ? t(strings, "posture.vitals.ac", "AC") : t(strings, "posture.vitals.battery", "Battery"),
                 value: b.pct + "%" + (!b.ac && b.watts ? " " + b.watts + " W" : "") })
  }
  return parts
}

// "While you were away": counts derived from the same posture payload.
function absence(posture, failedAttempts) {
  var res = { attempts: Number(failedAttempts || 0), usb: 0, ports: 0, apps: 0, config: 0 }
  categories(posture).forEach(function (cat) {
    visibleRows(cat).forEach(function (r) {
      if (cat.id === "dev" && r.g === "usb" && r.vcode === "new") res.usb += 1
      if (cat.id === "exp" && r.vcode === "exposed") res.ports += 1
      if (cat.id === "net" && r.vcode === "new") res.apps += 1
      if (cat.id === "cfg" && (r.status === "warn" || r.status === "bad")) res.config += 1
    })
  })
  res.any = res.attempts + res.usb + res.ports + res.apps + res.config > 0
  return res
}

function formatMinutes(ms) {
  var m = Math.max(0, Math.round(ms / 60000))
  if (m < 60) return m + " min"
  var h = Math.floor(m / 60)
  return h + " h " + (m % 60) + " min"
}

// Which sector the pointer is over, or -1. Angles start at the top and go clockwise.
function hitSector(x, y, width, height, count, minRatio, maxRatio) {
  if (count <= 0) return -1
  var half = Math.min(width, height) / 2
  var dx = x - width / 2, dy = y - height / 2
  var d = Math.sqrt(dx * dx + dy * dy)
  if (d < half * (minRatio === undefined ? 0.74 : minRatio) || d > half * (maxRatio === undefined ? 1.1 : maxRatio)) return -1
  var a = Math.atan2(dy, dx) + Math.PI / 2
  if (a < 0) a += Math.PI * 2
  return Math.round(a / (Math.PI * 2 / count)) % count
}

// Details are shown only to a verified owner, never in a public context.
function detailsAllowed(trusted, discreetMode, context) {
  if (context === "public") return false
  return !discreetMode || !!trusted
}

function effectiveContext(setting) {
  var c = String(setting || "auto")
  return c === "auto" ? "home" : c
}
