import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: panel
    objectName: "looksPanel"
    width: Math.min(416, parent.width - 32)
    height: Math.min(parent.height - 28, body.implicitHeight + 44)
    x: (parent.width - width) / 2
    y: (parent.height - height) / 2
    modal: true
    focus: true
    padding: 22
    Overlay.modal: Rectangle { color: "#56000000" }
    property real lightness: 0
    property real contrast: 0
    property real saturation: 0
    property bool applied: !!(lightness || contrast || saturation)
    readonly property string inactiveNote: body.softwareGraphics
        ? "Color adjustments require hardware graphics."
        : r.compare ? "Paused while comparing two videos."
        : r.idx < 0 || r.music ? "Applies during single-video playback."
        : ""
    function reset() {
        lightness = contrast = saturation = 0;
    }
    Connections {
        target: looks
        function onUpdated(v) {
            panel.lightness = v.brightness;
            panel.contrast = v.contrast;
            panel.saturation = v.saturation;
        }
    }
    background: PanelSurface { host: panel }
    component Rail: Slider {
        id: rail
        implicitHeight: 28
        padding: 0
        background: Rectangle {
            y: (rail.height - 3) / 2
            width: rail.width
            height: 3
            radius: 2
            color: "#29ffffff"
            Rectangle {
                x: (parent.width - 1) / 2
                y: -2
                width: 1
                height: 7
                color: "#40ffffff"
            }
            Rectangle {
                color: "#efb28e"
                x: Math.min(.5, rail.visualPosition) * parent.width
                width: Math.abs(.5 - rail.visualPosition) * parent.width
                height: 3
                radius: 2
            }
        }
        handle: Rectangle {
            width: 12
            height: 12
            radius: 6
            color: rail.pressed || rail.visualFocus ? "#ffc19c" : "#f7f6f5"
            x: rail.visualPosition * (rail.width - width)
            y: (rail.height - height) / 2
        }
    }
    contentItem: ColumnLayout {
        id: body
        readonly property bool softwareGraphics: GraphicsInfo.api === GraphicsInfo.Software
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: "Display and effects"
                color: "white"
                font.pixelSize: 19
                font.weight: 600
                textFormat: Text.PlainText
                elide: Text.ElideRight
            }
            Btn {
                Layout.rightMargin: -4
                glyph: r.closeIcon
                hint: "Close"
                sz: 16
                onClicked: panel.close()
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 4
            Repeater {
                model: ["Brightness", "Contrast", "Saturation"]
                RowLayout {
                    id: adjustRow
                    required property string modelData
                    required property int index
                    readonly property int percent: Math.round([panel.lightness, panel.contrast, panel.saturation][index] * 100)
                    Layout.fillWidth: true
                    Layout.preferredHeight: 36
                    spacing: 10
                    Text {
                        text: adjustRow.modelData
                        color: "#f4f3f6"
                        Layout.preferredWidth: 82
                        font.pixelSize: 13
                        textFormat: Text.PlainText
                    }
                    Rail {
                        Layout.fillWidth: true
                        from: -1
                        to: 1
                        stepSize: .01
                        Accessible.name: adjustRow.modelData
                        value: [panel.lightness, panel.contrast, panel.saturation][adjustRow.index]
                        onMoved: if (adjustRow.index === 0)
                            panel.lightness = value
                        else if (adjustRow.index === 1)
                            panel.contrast = value
                        else
                            panel.saturation = value
                    }
                    Text {
                        text: (adjustRow.percent > 0 ? "+" : "") + adjustRow.percent
                        Layout.preferredWidth: 38
                        horizontalAlignment: Text.AlignRight
                        font.pixelSize: 12
                        color: adjustRow.percent ? "#ffc19c" : "#98ffffff"
                        textFormat: Text.PlainText
                    }
                }
            }
        }
        Text {
            visible: !!panel.inactiveNote
            Layout.fillWidth: true
            text: panel.inactiveNote
            color: "#a8ffffff"
            font.pixelSize: 12
            wrapMode: Text.Wrap
            textFormat: Text.PlainText
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 2
            spacing: 8
            Btn {
                Layout.fillWidth: true
                subtle: true
                text: "Load display settings"
                onClicked: looks.load()
            }
            Btn {
                Layout.fillWidth: true
                subtle: true
                text: "Save for display"
                onClicked: looks.save({
                    brightness: panel.lightness,
                    contrast: panel.contrast,
                    saturation: panel.saturation
                })
            }
        }
        Rectangle {
            Layout.fillWidth: true
            Layout.topMargin: 2
            Layout.preferredHeight: 1
            color: "#16ffffff"
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.topMargin: 2
            spacing: 8
            Btn {
                subtle: true
                text: "Open preset"
                onClicked: looks.preset()
            }
            Btn {
                subtle: true
                text: "Reset"
                onClicked: panel.reset()
            }
            Item { Layout.fillWidth: true }
            Btn {
                Layout.preferredWidth: 82
                text: "Done"
                light: true
                onClicked: panel.close()
            }
        }
    }
}
