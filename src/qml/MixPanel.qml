// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Layouts
import QtQuick.Controls

Popup {
    id: panel
    objectName: "mixPanel"
    property bool mix: true
    property var tracks: []
    property int choice: 0
    property string warning: ""
    property var values: ({})
    width: Math.min(parent.width-24, 396)
    height: layout.implicitHeight + 32
    x: (parent.width-width)/2
    y: (parent.height-height)/2
    modal: true
    focus: true
    Overlay.modal: Rectangle { color: "#56000000" }
    padding: 16
    background: PanelSurface { host: panel; radius: 20 }
    function begin(url, combine) {
        if (!url) return;
        mix = combine;
        values = {sourceLevel:50, addedLevel:mix ? 50 : 100, delay:0,
                  sourceIn:0, sourceOut:0, addedIn:0, addedOut:0};
        tracks = [];
        choice = 0;
        warning = "Reading audio…";
        open();
        mixdown.inspect(url);
    }
    function update(key, text) {
        const input = text.trim().replace(",",".");
        const number = /^[-+]?(?:[0-9]+(?:[.][0-9]*)?|[.][0-9]+)$/.test(input) ? Number(input) : NaN;
        values[key] = number;
    }
    function submit() {
        if (!tracks.length) return;
        if (mixdown.save(mix,choice,values)) close();
    }
    onClosed: { mixdown.cancel(); tracks = []; }
    Connections {
        target: mixdown
        function onReady(items) { panel.tracks = items; panel.warning = ""; }
        function onFailed(note) { panel.warning = note; }
    }
    component Field: TextField {
        required property string setting
        Layout.preferredWidth: 66
        Layout.fillWidth: true
        Layout.preferredHeight: 36
        maximumLength: 10
        selectByMouse: true
        horizontalAlignment: TextInput.AlignHCenter
        text: String(panel.values[setting] ?? 0)
        onTextEdited: panel.update(setting,text)
        onAccepted: panel.submit()
        color: "white"
        font.pixelSize: 14
        background: Rectangle {
            radius: 9
            color: "#46000000"
            border.color: parent.activeFocus ? "#88ffffff" : "#13ffffff"
        }
    }
    component Caption: Label { font.pixelSize: 12; color: "#bcffffff" }
    contentItem: ColumnLayout {
        id: layout
        spacing: 10
        RowLayout {
            Label {
                text: panel.mix ? "Mix in audio" : "Replace audio"
                color: "white"
                font.pixelSize: 17
                font.weight: Font.DemiBold
                Layout.fillWidth: true
            }
            Btn { hint: "Close"; glyph: r.closeIcon; onClicked: panel.close() }
        }
        RowLayout {
            Label {
                Layout.fillWidth: true
                textFormat: Text.PlainText
                text: panel.tracks[panel.choice]?.label || "Choose audio"
                elide: Text.ElideMiddle
                font.pixelSize: 14
                color: "white"
            }
            Btn {
                visible: panel.tracks.length > 1
                text: (panel.choice+1) + " / " + panel.tracks.length + "  ›"
                hint: "Next imported track"
                active: true
                onClicked: panel.choice = (panel.choice + 1) % panel.tracks.length
            }
            Btn {
                hint: "Choose another file"
                glyph: "M3 6Q3 4 5 4H10L13 7H19Q21 7 21 9V18Q21 20 19 20H5Q3 20 3 18Z M3 10H21"
                onClicked: panel.begin(desk.pick("Choose audio"),panel.mix)
            }
        }
        GridLayout {
            columns: 4
            Layout.fillWidth: true
            rowSpacing: 8
            columnSpacing: 6
            Item { Layout.preferredWidth: 72 }
            Caption { text: "Level %"; Layout.alignment: Qt.AlignHCenter }
            Caption { text: "Fade in (s)"; Layout.alignment: Qt.AlignHCenter }
            Caption { text: "Fade out (s)"; Layout.alignment: Qt.AlignHCenter }
            Caption { text: "Original"; visible: panel.mix }
            Field { visible: panel.mix; setting: "sourceLevel"; Accessible.name: "Original volume percent" }
            Field { visible: panel.mix; setting: "sourceIn"; Accessible.name: "Original fade in seconds" }
            Field { visible: panel.mix; setting: "sourceOut"; Accessible.name: "Original fade out seconds" }
            Caption { text: "Added" }
            Field { setting: "addedLevel"; Accessible.name: "Added volume percent" }
            Field { setting: "addedIn"; Accessible.name: "Added fade in seconds" }
            Field { setting: "addedOut"; Accessible.name: "Added fade out seconds" }
        }
        RowLayout {
            Caption { text: "Added track delay (s)" }
            Item { Layout.fillWidth: true }
            Field { setting: "delay"; Layout.maximumWidth: 94; Accessible.name: "Delay in seconds, negative to start earlier" }
        }
        RowLayout {
            Label {
                Layout.fillWidth: true
                text: panel.warning
                wrapMode: Text.Wrap
                color: "#ffd6bf"
                font.pixelSize: 12
            }
            Btn { light: true; text: "Save copy"; enabled: !!panel.tracks.length; onClicked: panel.submit() }
        }
    }
}
