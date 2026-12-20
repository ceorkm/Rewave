// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls

Item {
    id: control
    required property Item backdrop
    required property string selection
    required property bool reducedMotion
    signal picked(string mode)
    readonly property var modes: ["Split", "Stack", "Wipe", "Overlay", "Difference"]
    readonly property int selectedIndex: Math.max(0, modes.indexOf(selection))
    readonly property int step: 42
    property real lensCenter: 4 + step * (selectedIndex + .5)
    Behavior on lensCenter {
        enabled: control.visible && !control.reducedMotion
        NumberAnimation { duration: 205; easing.type: Easing.OutCubic }
    }
    width: 8 + step * modes.length
    height: 40

    // Only sample the area under the switch. Release the texture when playback hides it.
    Loader {
        id: glass
        objectName: "glassLoader"
        anchors.fill: parent
        active: control.visible && GraphicsInfo.api !== GraphicsInfo.Software
        sourceComponent: ShaderEffect {
            property vector2d extent: Qt.vector2d(width, height)
            property real centerX: control.lensCenter
            property variant source: ShaderEffectSource {
                sourceItem: control.backdrop
                sourceRect: Qt.rect(control.x - 8, control.y - 8, control.width + 16, control.height + 16)
                textureSize: Qt.size(96, 28)
                smooth: true
                live: true
            }
            fragmentShader: "glass.frag.qsb"
        }
    }
    Rectangle {
        visible: !glass.active || glass.item?.status === ShaderEffect.Error
        anchors.fill: parent
        radius: height / 2
        border.color: "#49ffffff"
        gradient: Gradient {
            GradientStop { position: 0; color: "#c3444550" }
            GradientStop { position: .5; color: "#cf1f2025" }
            GradientStop { position: 1; color: "#c334353b" }
        }
        Rectangle {
            x: control.lensCenter - width / 2
            y: 4
            width: control.step
            height: 32
            radius: 16
            border.color: "#65ffffff"
            gradient: Gradient {
                GradientStop { position: 0; color: "#58ffffff" }
                GradientStop { position: .7; color: "#25ffffff" }
                GradientStop { position: 1; color: "#40ffffff" }
            }
        }
    }
    Row {
        anchors.centerIn: parent
        Repeater {
            model: control.modes
            Btn {
                required property string modelData
                required property int index
                objectName: "layout" + modelData
                hint: ["Side by side", "Stacked", "Wipe", "Overlay", "Display RGB difference"][index]
                width: control.step
                height: 32
                active: index === control.selectedIndex
                Accessible.checkable: true
                Accessible.checked: active
                ink: active || hovered ? "white" : "#c0ffffff"
                sz: 20
                background: Rectangle {
                    color: parent.down ? "#28ffffff" : parent.hovered && !parent.active ? "#10ffffff" : "transparent"
                    radius: height / 2
                    border.color: parent.visualFocus ? "white" : "transparent"
                }
                glyph: [
                    "M5 5H8Q10 5 10 7V17Q10 19 8 19H5Q3 19 3 17V7Q3 5 5 5Z M16 5H19Q21 5 21 7V17Q21 19 19 19H16Q14 19 14 17V7Q14 5 16 5Z",
                    "M5 4H19Q21 4 21 6V8Q21 10 19 10H5Q3 10 3 8V6Q3 4 5 4Z M5 14H19Q21 14 21 16V18Q21 20 19 20H5Q3 20 3 18V16Q3 14 5 14Z",
                    "M12 3V21 M7 8L3 12L7 16 M17 8L21 12L17 16",
                    "M9 15H5Q3 15 3 13V5Q3 3 5 3H13Q15 3 15 5V9 M11 9H19Q21 9 21 11V19Q21 21 19 21H11Q9 21 9 19V11Q9 9 11 9Z",
                    "M12 3A9 9 0 1 0 12 21A9 9 0 1 0 12 3Z M12 3V21 M12 8L16 4.9 M12 13L19 7 M12 18L21 10"
                ][index]
                ToolTip.visible: hovered && control.enabled
                ToolTip.delay: 650
                ToolTip.text: hint
                onClicked: control.picked(modelData)
            }
        }
    }
}
