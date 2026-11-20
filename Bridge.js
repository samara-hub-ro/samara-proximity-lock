// Shared between Service.qml, BarWidget.qml, and Panel.qml so UI surfaces can
// read proximity state and invoke safe management actions even when Service.qml
// is isolated in Omarchy's AuthServiceStore.
//
// `.pragma library` creates one singleton instance per QML engine. The service
// publishes a read/action facade here — never the Service QObject itself, and
// never PAM or password state.
.pragma library

var api = null
var listeners = []

function publish(value) {
  api = value || null
  notify()
}

function unpublish(value) {
  if (api !== value) return
  api = null
  notify()
}

function current() {
  return api
}

function subscribe(fn) {
  if (typeof fn !== "function") return function() {}
  listeners.push(fn)
  return function() {
    var idx = listeners.indexOf(fn)
    if (idx !== -1) listeners.splice(idx, 1)
  }
}

function notify() {
  var snapshot = listeners.slice()
  for (var i = 0; i < snapshot.length; i++) {
    try {
      snapshot[i](api)
    } catch (e) {
      console.warn("omalock bridge listener failed: " + e)
    }
  }
}
