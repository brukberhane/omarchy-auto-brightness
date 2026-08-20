import QtQuick

Item {
  id: root

  property string kind: "on"
  property color color: "#ffffff"

  readonly property string glyph: kind === "off" ? "\u2604" : "\u2600"

  Text {
    anchors.centerIn: parent
    text: root.glyph
    color: root.color
    font.pixelSize: Math.max(14, parent.height * 0.72)
    horizontalAlignment: Text.AlignHCenter
    verticalAlignment: Text.AlignVCenter
  }
}
