// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Shapes
import QtQuick.Layouts
import QtQuick.Controls

Popup {
    id: panel
    objectName: "trackPanel"
    property bool second: false
    property bool subtitles: false
    property var rows: []
    property string preferred: ""
    property string problem: ""
    readonly property var deck: second ? otherDeck : mainDeck
    property int current: -1
    readonly property string selectedCode: rows.find(row => row.id === current)?.code || ""
    function refresh() {
        current = subtitles ? deck.activeSubtitleTrack : deck.activeAudioTrack;
        rows = trackPicker.options(second, subtitles);
        preferred = trackPicker.preference(subtitles);
        problem = "";
        choices.currentIndex = rows.findIndex(row => row.id === current);
    }
    function showTracks(text) {
        second = false;
        subtitles = text;
        refresh();
        open();
    }
    function choose(i) {
        if (i < 0 || i >= rows.length) return;
        if (!trackPicker.choose(second,subtitles,rows[i].id))
            problem = "Couldn’t switch tracks";
        else {
            current = rows[i].id;
            choices.currentIndex = i;
            problem = "";
        }
    }
    function remember(code) {
        if (!trackPicker.prefer(second, subtitles, code)) problem = "Couldn’t save the preference";
        else refresh();
    }
    onOpened: choices.forceActiveFocus()
    Connections {
        target: trackPicker
        function onFlagsReady(second) {
            if (!panel.visible || !panel.subtitles || panel.second !== second) return;
            const index = choices.currentIndex;
            panel.refresh();
            if (index >= 0 && index < panel.rows.length) choices.currentIndex = index;
        }
    }
    Connections {
        target: panel.visible ? panel.deck : null
        function onTracksChanged() { panel.refresh(); }
        function onSourceChanged() { panel.close(); }
    }
    width: Math.min(378, parent.width - 28)
    height: Math.min(parent.height - 30, 168 + Math.max(!rows.length ? 124 : 46, Math.min(240, rows.length * 40)))
    x: (parent.width-width)/2
    y: (parent.height-height)/2
    modal: true
    focus: true
    Overlay.modal: Rectangle { color: "#56000000" }
    padding: 15
    background: PanelSurface { host: panel; radius: 20 }
    contentItem: ColumnLayout {
        spacing: 7
        RowLayout {
            Label {
                Layout.fillWidth: true
                leftPadding: 7
                text: "Tracks"
                font.pixelSize: 17
                font.weight: Font.DemiBold
                color: "white"
            }
            Segments {
                visible: r.compare
                labels: ["A","B"]
                Layout.preferredWidth: 92
                Layout.preferredHeight: 34
                selected: panel.second ? 1 : 0
                onPicked: i => { panel.second = i === 1; panel.refresh(); }
            }
            Btn { hint: "Close"; glyph: r.closeIcon; onClicked: panel.close() }
        }
        Segments {
            objectName: "trackKind"
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            labels: ["Audio", "Subtitles"]
            selected: panel.subtitles ? 1 : 0
            onPicked: i => { panel.subtitles = i === 1; panel.refresh(); choices.forceActiveFocus(); }
        }
        ListView {
            id: choices
            objectName: "trackChoices"
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: panel.rows
            boundsBehavior: Flickable.StopAtBounds
            keyNavigationEnabled: true
            Keys.onReturnPressed: panel.choose(currentIndex)
            Keys.onEnterPressed: panel.choose(currentIndex)
            Keys.onSpacePressed: panel.choose(currentIndex)
            ScrollBar.vertical: ScrollBar {}
            Column {
                anchors.centerIn: parent
                visible: !choices.count
                width: Math.min(parent.width - 20, 260)
                spacing: 0
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 36
                    height: 36
                    radius: 18
                    color: "#10ffffff"
                    border.width: 1
                    border.color: "#1cffffff"
                    Shape {
                        preferredRendererType: Shape.CurveRenderer
                        width: 24
                        height: 24
                        anchors.centerIn: parent
                        scale: 17 / 24
                        ShapePath {
                            strokeWidth: 1.8
                            capStyle: ShapePath.RoundCap
                            joinStyle: ShapePath.RoundJoin
                            strokeColor: "#e6ffffff"
                            fillColor: "transparent"
                            PathSvg {
                                path: "M4 9.5H7.5L12 5.5V18.5L7.5 14.5H4Z M16 9.5L20.5 14 M20.5 9.5L16 14"
                            }
                        }
                    }
                }
                Item { width: 1; height: 8 }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    color: "white"
                    font.pixelSize: 14
                    font.weight: Font.DemiBold
                    textFormat: Text.PlainText
                    text: "No audio tracks"
                }
                Item { width: 1; height: 3 }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    font.pixelSize: 12
                    color: "#94ffffff"
                    textFormat: Text.PlainText
                    text: "This file doesn’t contain an audio stream."
                }
            }
            delegate: Btn {
                required property var modelData
                required property int index
                width: choices.width-6
                height: 40
                rowStyle: true
                active: choices.activeFocus && choices.currentIndex === index
                text: modelData.label
                hint: text + (modelData.id === panel.current ? ", selected" : "")
                shortcutText: modelData.id === panel.current ? "✓" : ""
                onClicked: panel.choose(index)
            }
        }
        RowLayout {
            Label {
                leftPadding: 7
                Layout.fillWidth: true
                text: panel.problem || (panel.preferred ? "Default  ·  " + trackPicker.displayName(panel.preferred) : "File default")
                elide: Text.ElideRight
                font.pixelSize: 12
                color: "#c5ffffff"
            }
            Btn {
                text: "Reset"
                visible: !!panel.preferred
                onClicked: panel.remember("")
            }
            Btn {
                text: panel.selectedCode === "off" ? "Keep off" : panel.selectedCode.startsWith("forced:") ? "Prefer forced" : "Prefer language"
                visible: !!panel.selectedCode && panel.preferred !== panel.selectedCode
                active: true
                onClicked: panel.remember(panel.selectedCode)
            }
        }
    }
}
