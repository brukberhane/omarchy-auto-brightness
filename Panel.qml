import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import qs.Commons
import qs.Ui

Panel {
  id: root
  moduleName: "io.github.brukb.auto-brightness"
  manageIpc: false

  implicitWidth: service.visibleInBar ? button.implicitWidth : 0
  implicitHeight: service.visibleInBar ? button.implicitHeight : 0
  visible: service.visibleInBar

  readonly property color foreground: bar ? bar.foreground : Color.foreground
  readonly property color activeColor: bar ? bar.urgent : Color.accent
  readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family

  function refreshInterval() {
    var value = root.settings ? root.settings.refreshIntervalSec : undefined
    var n = parseInt(value, 10)
    return isNaN(n) ? 15 : Math.max(5, Math.min(120, n))
  }

  function panelRefreshInterval() {
    var value = root.settings ? root.settings.panelRefreshIntervalSec : undefined
    var n = parseInt(value, 10)
    return isNaN(n) ? 2 : Math.max(1, Math.min(10, n))
  }

  Service {
    id: service
    settings: root.settings
  }

  Timer {
    id: backgroundRefreshTimer
    interval: root.refreshInterval() * 1000
    repeat: true
    running: !root.opened
    onTriggered: service.refresh()
  }

  Timer {
    id: panelRefreshTimer
    interval: root.panelRefreshInterval() * 1000
    repeat: true
    running: root.opened
    triggeredOnStart: true
    onTriggered: service.refresh()
  }

  onOpenedChanged: {
    if (opened) {
      service.refresh()
    }
  }

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    tooltipText: service.enabled ? "Auto brightness on" : "Auto brightness off"
    iconComponent: Component {
      Icon {
        kind: service.enabled ? "on" : "off"
        color: root.foreground
        implicitWidth: Style.space(18)
        implicitHeight: Style.space(18)
      }
    }
    onPressed: function(buttonCode) {
      if (buttonCode === Qt.RightButton || buttonCode === Qt.MiddleButton) {
        service.refresh()
      } else {
        root.toggle()
      }
    }
  }

  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    contentWidth: panel.fittedContentWidth(Style.space(320))
    contentHeight: panel.fittedContentHeight(content.implicitHeight)

    PanelKeyCatcher {
      id: keyCatcher
      anchors.fill: parent
      onCloseRequested: root.close()

      Column {
        id: content
        width: parent.width
        spacing: Style.space(10)

        Text {
          width: parent.width
          text: "Auto Brightness"
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.subtitle
          font.bold: true
        }

        Text {
          width: parent.width
          text: service.enabled ? "Enabled" : "Disabled"
          color: service.enabled ? root.activeColor : root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }

        Text {
          width: parent.width
          visible: service.lux > 0
          text: "Ambient: " + service.lux.toFixed(1) + " lux"
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }

        Text {
          width: parent.width
          visible: service.targetPercent > 0
          text: "Curve target: " + service.targetPercent + "%"
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }

        Text {
          width: parent.width
          visible: service.internalBrightness > 0
          text: "Internal panel: " + service.internalBrightness + "%"
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }

        Text {
          width: parent.width
          visible: service.manualPauseSeconds > 0
          text: "Manual pause: " + service.manualPauseSeconds + "s"
          color: root.foreground
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
        }

        Text {
          width: parent.width
          visible: service.lastError !== ""
          text: service.lastError
          color: root.activeColor
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }

        RowLayout {
          width: parent.width
          spacing: Style.space(8)

          WidgetButton {
            Layout.fillWidth: true
            bar: root.bar
            text: service.enabled ? "Disable" : "Enable"
            enabled: !service.busy
            onPressed: function() { service.toggle() }
          }

          WidgetButton {
            Layout.fillWidth: true
            bar: root.bar
            text: "Restart"
            enabled: !service.busy
            onPressed: function() { service.restartAls() }
          }
        }

        Text {
          width: parent.width
          text: "Config: ~/.config/omarchy/auto-brightness/auto-brightness.conf"
          color: root.foreground
          opacity: 0.7
          font.family: root.fontFamily
          font.pixelSize: Style.font.caption
          wrapMode: Text.WordWrap
        }
      }
    }
  }
}
