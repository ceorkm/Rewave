import QtQuick
import QtQuick.Shapes
import QtQuick.Controls

AbstractButton {
    id: btn
    property string glyph: ""
    property string hint: text
    property bool filled: false
    property bool light: false
    property bool active: false
    property bool subtle: false
    property real sz: 19
    property color ink: light ? (enabled ? "#171416" : "#d0171416") : "white"
    implicitWidth: text ? Math.max(36, label.implicitWidth + 26) : 36
    implicitHeight: 36
    hoverEnabled: true
    Accessible.name: hint
    readonly property bool dismissButton: !text && (hint === "Close" || hint === "Cancel" || hint === "Stop and close")
    property bool rowStyle: false
    property bool drill: false
    property string shortcutText: ""
    opacity: enabled ? (down ? .65 : 1) : (light ? 1 : .35)
    background: Item {
        Rectangle {
            anchors.fill: parent
            anchors.margins: btn.dismissButton && btn.width > 30 ? 4 : 0
            radius: btn.rowStyle ? 9 : height / 2
            color: btn.light ? (btn.enabled ? "white" : "#73ffffff") : btn.hovered || btn.active ? "#21ffffff" : btn.subtle ? "#18ffffff" : btn.dismissButton ? "#13ffffff" : "transparent"
            border.width: btn.visualFocus ? 1 : 0
            border.color: "#80ffffff"
        }
    }
    contentItem: Item {
        Text {
            id: label
            anchors.verticalCenter: parent.verticalCenter
            x: btn.rowStyle ? (btn.glyph ? 39 : 12) : (parent.width - width) / 2
            color: btn.ink
            width: btn.rowStyle ? Math.max(0, parent.width - x - 12 - (detail.visible && detail.text ? detail.implicitWidth + 10 : 0)) : implicitWidth
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: btn.text
            font.pixelSize: 13
            font.weight: btn.rowStyle ? Font.Normal : Font.Medium
        }
        Text {
            id: detail
            visible: btn.rowStyle
            anchors.right: parent.right
            anchors.rightMargin: 11
            anchors.verticalCenter: parent.verticalCenter
            text: btn.drill ? "›" : btn.shortcutText
            color: "#98ffffff"
            font.pixelSize: btn.drill ? 20 : 12
        }
        Shape {
            preferredRendererType: Shape.CurveRenderer
            width: 24
            height: 24
            anchors.verticalCenter: parent.verticalCenter
            x: btn.rowStyle ? 7 : (parent.width - width) / 2
            opacity: btn.rowStyle ? .83 : 1
            scale: (btn.dismissButton ? 16 : btn.sz) / 24
            ShapePath {
                strokeWidth: btn.filled ? 0 : 1.8
                capStyle: ShapePath.RoundCap
                joinStyle: ShapePath.RoundJoin
                strokeColor: btn.ink
                fillColor: btn.filled ? btn.ink : "transparent"
                PathSvg {
                    path: btn.glyph
                }
            }
        }
    }
}
