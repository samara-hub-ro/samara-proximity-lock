import QtQuick
import Quickshell.Io
import qs.Commons as Commons

QtObject {
  id: root

  property var directory: Qt.resolvedUrl("i18n")
  property string overrideLanguage: "auto"

  readonly property var supportedCodes: ["ro", "en", "fr", "hu", "de", "es"]

  readonly property string language: {
    var ov = String(overrideLanguage || "").trim().toLowerCase()
    if (ov !== "" && ov !== "auto" && supportedCodes.indexOf(ov) !== -1) {
      return ov
    }
    return Commons.I18n.language || "ro"
  }

  readonly property string baseLanguage: language.split("-")[0]

  readonly property string formatLocale: {
    var code = baseLanguage
    if (code === "ro") return "ro_RO"
    if (code === "en") return "en_US"
    if (code === "fr") return "fr_FR"
    if (code === "hu") return "hu_HU"
    if (code === "de") return "de_DE"
    if (code === "es") return "es_ES"
    return Commons.I18n.formatLocale
  }

  readonly property string directoryPath: String(directory).replace(/^file:\/\//, "").replace(/\/+$/, "")

  readonly property var englishStrings: parseCatalog(englishFile.text())
  readonly property var baseStrings: parseCatalog(baseFile.text())
  readonly property var languageStrings: parseCatalog(languageFile.text())

  readonly property var strings: {
    var merged = ({})
    var layers = [root.englishStrings, root.baseStrings, root.languageStrings]
    for (var i = 0; i < layers.length; i++) {
      for (var key in layers[i]) {
        if (typeof layers[i][key] === "string" || (layers[i][key] && typeof layers[i][key] === "object")) {
          merged[key] = layers[i][key]
        }
      }
    }
    return merged
  }

  function t(key, fallback) {
    var value = root.strings[key]
    if (value && typeof value === "object") value = value.other
    if (typeof value === "string" && value.length > 0) return value
    return fallback !== undefined ? fallback : key
  }

  function parseCatalog(raw) {
    try {
      var parsed = JSON.parse(raw || "{}")
      return (parsed && typeof parsed === "object" && !Array.isArray(parsed)) ? parsed : ({})
    } catch (e) {
      return ({})
    }
  }

  function catalogPath(code) {
    return root.directoryPath !== "" ? root.directoryPath + "/" + code + ".json" : ""
  }

  property FileView englishFile: FileView {
    path: root.catalogPath("en")
    watchChanges: true
    printErrors: false
    blockLoading: true
    onFileChanged: reload()
  }

  property FileView baseFile: FileView {
    path: root.baseLanguage !== root.language && root.baseLanguage !== "en" ? root.catalogPath(root.baseLanguage) : ""
    watchChanges: true
    printErrors: false
    blockLoading: true
    onFileChanged: reload()
  }

  property FileView languageFile: FileView {
    path: root.language !== "en" ? root.catalogPath(root.language) : ""
    watchChanges: true
    printErrors: false
    blockLoading: true
    onFileChanged: reload()
  }
}
