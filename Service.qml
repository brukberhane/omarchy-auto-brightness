import QtQuick
import Quickshell.Io

Item {
  id: root

  property var settings: ({})

  property bool enabled: true
  property real lux: 0
  property int targetPercent: 0
  property int internalBrightness: 0
  property int manualPauseSeconds: 0
  property bool alsServiceActive: false
  property bool busy: false
  property string lastError: ""

  property string _statusOutput: ""
  property string _statusError: ""
  property string _actionOutput: ""
  property string _actionError: ""

  readonly property bool hideWhenDisabled: settings && settings.hideWhenDisabled === true
  readonly property bool visibleInBar: !hideWhenDisabled || enabled

  readonly property string pluginDir: {
    var path = String(Qt.resolvedUrl(".") || "")
    if (path.indexOf("file://") === 0) path = path.substring(7)
    try { path = decodeURIComponent(path) } catch (err) {}
    return path
  }

  function commandFor(args) {
    return ["/bin/sh", "-c", "exec \"${AB_CLI:-$HOME/.local/bin/omarchy-auto-brightness}\" \"$@\"", "ab"].concat(args)
  }

  function ensureInstalled() {
    if (setupProbe.running || bootstrapProcess.running) return
    setupProbe.command = ["/bin/sh", "-c", "test -x \"$HOME/.local/bin/omarchy-auto-brightness\""]
    setupProbe.running = true
  }

  function refresh() {
    if (statusProcess.running) return
    _statusOutput = ""
    _statusError = ""
    statusProcess.command = commandFor(["status", "--json"])
    statusProcess.running = true
  }

  function runAction(args) {
    if (actionProcess.running) return
    busy = true
    _actionOutput = ""
    _actionError = ""
    actionProcess.command = commandFor(args)
    actionProcess.running = true
  }

  function toggle() {
    runAction(["toggle"])
  }

  function restartAls() {
    runAction(["restart", "als"])
  }

  function parseStatus(payload) {
    if (!payload) return
    root.enabled = payload.enabled !== false
    root.lux = payload.lux !== null && payload.lux !== undefined ? payload.lux : 0
    root.targetPercent = payload.targetPercent || 0
    root.internalBrightness = payload.internalBrightness || 0
    root.manualPauseSeconds = payload.manualPauseSeconds || 0
    root.alsServiceActive = payload.alsServiceActive === true
  }

  Component.onCompleted: ensureInstalled()

  Process {
    id: setupProbe
    running: false
    onExited: function(code) {
      if (code !== 0) {
        bootstrapProcess.command = ["/bin/sh", root.pluginDir + "/bin/bootstrap"]
        bootstrapProcess.running = true
      } else {
        root.refresh()
      }
    }
  }

  Process {
    id: bootstrapProcess
    running: false
    onExited: function() { root.refresh() }
  }

  Process {
    id: statusProcess
    running: false
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root._statusOutput = text }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: root._statusError = text }
    onExited: function(code) {
      if (code === 0) {
        try {
          root.parseStatus(JSON.parse(root._statusOutput))
          root.lastError = ""
        } catch (err) {
          root.lastError = "could not parse status"
        }
      } else {
        root.lastError = root._statusError.trim() !== "" ? root._statusError : "status failed"
      }
    }
  }

  Process {
    id: actionProcess
    running: false
    stdout: StdioCollector { waitForEnd: true; onStreamFinished: root._actionOutput = text }
    stderr: StdioCollector { waitForEnd: true; onStreamFinished: root._actionError = text }
    onExited: function(code) {
      root.busy = false
      if (code !== 0) root.lastError = root._actionError.trim() !== "" ? root._actionError : "action failed"
      else root.lastError = ""
      Qt.callLater(function() { root.refresh() })
    }
  }
}
