import QtQuick
import QtQuick.Controls

Popup {
    id: panel
    objectName: "loudnessPanel"
    property var reading: ({
            mode: "Off",
            busy: "",
            message: "",
            db: 0
        })
    property var songs: []
    property string current: ""
    property bool picking: false
    property var chosen: []
    readonly property bool measuring: reading.busy === "Measuring" || reading.busy === "Album"
    function toggleSong(url) {
        if (!url || url === current) return;
        if (chosen.includes(url)) chosen = chosen.filter(s => s !== url);
        else if (chosen.length < 32) chosen = chosen.concat([url]);
    }
    function chooseSongs() {
        chosen = [current];
        picking = true;
    }
    onClosed: { picking = false; chosen = []; }
    property real applied: 0
    property bool confirmClear: false
    width: Math.min(412, parent.width - 24)
    height: picking ? Math.min(parent.height - 24, 394) : 296
    x: (parent.width - width) / 2
    y: (parent.height - height) / 2
    modal: true
    focus: true
    padding: 22
    onAboutToShow: {
        confirmClear = false;
        loudness.inspect();
    }
    function summary() {
        if (reading.busy === "Album") return "Measuring album…";
        if (reading.busy === "Reading")
            return "Checking this file…";
        if (reading.busy === "Measuring")
            return "Measuring this song…";
        if (reading.mode === "Off")
            return "Original volume";
        if (!reading.available)
            return "No " + reading.mode.toLowerCase() + " level";
        let db = applied.toFixed(1);
        return reading.mode + "   " + (applied > 0 ? "+" : "") + db + " dB";
    }
    function explanation() {
        if (reading.busy === "Album") return "Changing songs cancels this measurement.";
        if (reading.message)
            return reading.message;
        if (reading.busy === "Measuring")
            return "Playback continues. Only this song is being checked.";
        if (reading.mode === "Off")
            return "Track balances individual songs. Album preserves their relative volume.";
        if (reading.mode === "Album")
            return reading.measuredAlbum ? "Using your saved album measurement." : reading.album ? "Using the album level saved in this file." : "No album tag found. This song keeps its original volume.";
        if (!reading.track)
            return "No track tag found. Measure this song to match it.";
        return reading.measured ? "Using your local measurement for this song." : "Using the track level saved in this file.";
    }
    Overlay.modal: Rectangle { color: "#56000000" }
    background: PanelSurface { host: panel }
    component Caption: Text {
        textFormat: Text.PlainText
        color: "white"
        font.pixelSize: 13
        wrapMode: Text.Wrap
    }
    contentItem: Item {
        Item {
            visible: panel.picking
            anchors.fill: parent
            Caption { text: "Album songs"; font.pixelSize: 18; font.weight: 600; y: 6 }
            Btn { subtle: true; text: "Back"; anchors.right: parent.right; onClicked: panel.picking = false }
            ListView {
                objectName: "albumSongs"
                y: 48
                width: parent.width
                height: parent.height - 104
                clip: true
                model: panel.picking ? panel.songs.filter(s => s.music && s.url.startsWith("file:")) : []
                ScrollBar.vertical: ScrollBar {}
                delegate: Btn {
                    required property var modelData
                    width: ListView.view.width
                    rowStyle: true
                    text: modelData.title
                    active: panel.chosen.includes(modelData.url)
                    shortcutText: active ? "✓" : ""
                    Accessible.checkable: true
                    Accessible.checked: active
                    enabled: modelData.url !== panel.current && (active || panel.chosen.length < 32)
                    onClicked: panel.toggleSong(modelData.url)
                }
            }
            Caption {
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 10
                color: "#baffffff"
                text: panel.chosen.length + " selected · 32 max"
            }
            Btn {
                objectName: "measureAlbum"
                light: true
                text: "Measure album"
                enabled: panel.chosen.length > 1
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                onClicked: {
                    const selected = panel.chosen;
                    panel.picking = false;
                    loudness.analyseAlbum(selected);
                }
            }
        }
        Item {
            anchors.fill: parent
            visible: !panel.picking
            Caption {
                text: "Match volume"
                font.pixelSize: 19
                font.weight: 600
                y: 4
            }
            Btn {
                anchors.right: parent.right
                anchors.rightMargin: -8
                y: -5
                glyph: "M5 5L19 19M5 19L19 5"
                hint: "Close"
                sz: 17
                onClicked: panel.close()
            }
            Segments {
                width: parent.width
                y: 47
                labels: ["Off", "Track", "Album"]
                selected: labels.indexOf(panel.reading.mode)
                enabled: !panel.measuring
                onPicked: choice => loudness.choose(labels[choice])
            }
            Caption {
                y: 108
                text: panel.summary()
                font.pixelSize: 16
                font.weight: 550
            }
            Caption {
                y: 134
                width: parent.width
                text: panel.explanation()
                color: "#bcffffff"
                lineHeight: 1.15
            }
            Rectangle {
                width: parent.width
                height: 1
                y: 187
                color: "#18ffffff"
            }
            Row {
                y: 202
                spacing: 8
                Btn {
                    light: true
                    objectName: "measureSelection"
                    text: panel.measuring ? "Cancel" : panel.confirmClear ? "Clear all measurements" :
                          panel.reading.mode === "Album" ? "Choose songs" : "Measure this song"
                    enabled: panel.reading.busy !== "Reading"
                    onClicked: {
                        if (panel.measuring)
                            loudness.cancel();
                        else if (panel.confirmClear) {
                            loudness.clear();
                            panel.confirmClear = false;
                        } else if (panel.reading.mode === "Album")
                            panel.chooseSongs();
                        else
                            loudness.analyse();
                    }
                }
                Btn {
                    subtle: true
                    text: panel.confirmClear ? "Cancel" : "Clear saved"
                    visible: !panel.reading.busy
                    onClicked: panel.confirmClear = !panel.confirmClear
                }
            }
            Caption {
                y: 245
                font.pixelSize: 11
                color: "#95ffffff"
                text: "Measurements stay on this device. Files stay unchanged."
            }
        }
    }
}
