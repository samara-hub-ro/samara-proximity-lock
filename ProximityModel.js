// Pure helpers for Omalock's Bluetooth proximity & security state machine.

function safeText(value, maxLen) {
  var limit = maxLen && maxLen > 0 ? maxLen : 64
  var s = String(value === undefined || value === null ? "" : value)
    .replace(/[\u0000-\u001f\u007f-\u009f\u2028\u2029]/g, " ")
    .trim()
  return s.length > limit ? s.slice(0, limit) + "…" : s
}

function smoothSignal(previousSmoothed, currentSignal) {
  var cur = Number(currentSignal || 0)
  if (!isFinite(cur) || cur <= 0) return 0
  var prev = Number(previousSmoothed || 0)
  if (!isFinite(prev) || prev <= 0) return Math.round(cur)
  // Faster response when signal drops (user walking away) while still filtering spikes
  if (cur < prev) {
    return Math.round(prev * 0.40 + cur * 0.60)
  }
  return Math.round(prev * 0.50 + cur * 0.50)
}

function zoneFromPercent(percent) {
  var p = Number(percent || 0)
  if (p <= 0) return "disconnected"
  if (p >= 75) return "near"
  if (p >= 52) return "medium"
  if (p >= 32) return "far"
  return "very_far"
}

function isSignalWeakForPreset(smoothedPercent, distancePreset) {
  var p = Number(smoothedPercent || 0)
  var preset = String(distancePreset || "far")
  if (preset === "medium") return p < 52
  if (preset === "very_far") return p < 20
  return p < 35 // "far" default
}

function isSignalStrongEnoughForUnlock(smoothedPercent, unlockMinPreset, distancePreset, distanceLockEnabled) {
  var p = Number(smoothedPercent || 0)
  var preset = String(unlockMinPreset || "far")
  var baseMin = 35
  if (preset === "near") baseMin = 70
  else if (preset === "medium") baseMin = 55

  // Enforce hysteresis above the active distance-lock threshold so the session
  // never auto-unlocks at the same signal level that triggered distance lock.
  var hystMin = 0
  if (distanceLockEnabled !== false) {
    var dPreset = String(distancePreset || "far")
    if (dPreset === "medium") hystMin = 64
    else if (dPreset === "very_far") hystMin = 32
    else hystMin = 48 // "far" default
  }

  return p >= Math.max(baseMin, hystMin)
}

function formatTimeHHMMSS(dateObj) {
  var d = dateObj || new Date()
  var hh = String(d.getHours()).padStart(2, "0")
  var mm = String(d.getMinutes()).padStart(2, "0")
  var ss = String(d.getSeconds()).padStart(2, "0")
  return hh + ":" + mm + ":" + ss
}

function formatClockHHMM(dateObj) {
  var d = dateObj || new Date()
  var hh = String(d.getHours()).padStart(2, "0")
  var mm = String(d.getMinutes()).padStart(2, "0")
  return hh + ":" + mm
}

function formatClockSS(dateObj) {
  var d = dateObj || new Date()
  return String(d.getSeconds()).padStart(2, "0")
}

function formatDateShort(dateObj) {
  var d = dateObj || new Date()
  var dd = String(d.getDate()).padStart(2, "0")
  var mo = String(d.getMonth() + 1).padStart(2, "0")
  var yy = String(d.getFullYear())
  return dd + "." + mo + "." + yy
}

function formatDateTimeLocal(dateObj) {
  var d = dateObj || new Date()
  var yy = String(d.getFullYear())
  var mo = String(d.getMonth() + 1).padStart(2, "0")
  var dd = String(d.getDate()).padStart(2, "0")
  return yy + "-" + mo + "-" + dd + " " + formatTimeHHMMSS(d)
}

// A Public context never unlocks hands-free: the phone being near is not enough in a place full of strangers.
function isHandsFreeUnlockAllowed(context) {
  return String(context || "auto").toLowerCase() !== "public"
}
