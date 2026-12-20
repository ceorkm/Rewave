// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: panel
    objectName: "captionStyle"
    property var options: studio.captionStyle()
    readonly property int pixels: [17,22,28,35][options[0]]
    readonly property string face: [Qt.application.font.family, "Georgia", "Courier New"][options[1]]
    readonly property color shade: ["transparent", "#92000000", "#f0000000"][options[2]]
    readonly property int placement: options[3]
    property string error: ""
    function apply(next) {
        options = next;
        error = studio.saveCaptionStyle(next) ? "" : "Changes apply only this time";
    }
    width: Math.min(parent.width - 24, 356)
    height: Math.min(parent.height - 24, content.implicitHeight + 28)
    padding: 14
    x: (parent.width - width) / 2
    y: (parent.height - height) / 2
    focus: true
    modal: true
    Overlay.modal: Rectangle { color: "#56000000" }
    background: PanelSurface { host: panel; radius: 20 }
    contentItem: Flickable {
        clip: true
        contentHeight: content.implicitHeight
        boundsBehavior: Flickable.StopAtBounds
        ColumnLayout {
            id: content
            width: parent.width
            spacing: 8
            RowLayout {
                Layout.fillWidth: true
                Label {
                    text: "Captions"
                    leftPadding: 6
                    color: "white"
                    font.pixelSize: 17
                    font.weight: Font.DemiBold
                    Layout.fillWidth: true
                }
                Btn { text: "Reset"; onClicked: panel.apply([1,0,0,2]) }
                Btn { hint: "Close"; glyph: "M6 6L18 18 M6 18L18 6"; onClicked: panel.close() }
            }
            Rectangle {
                Layout.fillWidth: true
                implicitHeight: 80
                radius: 12
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: "#394954" }
                    GradientStop { position: 1; color: "#977569" }
                }
                Text {
                    anchors.centerIn: parent
                    text: "Rewave"
                    style: Text.Outline
                    styleColor: "black"
                    font.family: panel.face
                    font.pixelSize: panel.pixels
                    color: "white"
                    Rectangle { anchors.fill: parent; anchors.margins: -6; radius: 6; z: -1; color: panel.shade }
                }
            }
            Repeater {
                model: [["Size","S","M","L","XL"],["Font","Sans","Serif","Mono"],["Backdrop","None","Soft","Dark"],["Position","Top","Middle","Bottom"]]
                ColumnLayout {
                    required property int index
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 4
                    Label {
                        leftPadding: 6
                        text: modelData[0]
                        color: "#c9ffffff"
                        font.pixelSize: 12
                    }
                    Segments {
                        objectName: "caption" + modelData[0]
                        Layout.fillWidth: true
                        Layout.preferredHeight: 36
                        labels: modelData.slice(1)
                        selected: panel.options[index]
                        onPicked: choice => {
                            let next = panel.options.slice();
                            next[index] = choice;
                            panel.apply(next);
                        }
                    }
                }
            }
            Label { visible: !!text; text: panel.error; color: "white" }
        }
    }
}
