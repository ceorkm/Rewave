import QtQuick
import QtQuick.Controls

Popup {
    id: editor
    objectName: "cueEditor"
    width: Math.min(494, parent.width - 24)
    height: 340 + waveHeight
    readonly property int waveHeight: peaks.length ? 58 : 0
    property var peaks: []
    property real leftTime: 0
    property real rightTime: 0
    property bool loading: false
    function clearPreview() {
        waveform.cancelCue();
        loading = false;
        peaks = [];
    }
    onClosed: clearPreview()
    function showWave() {
        if (peaks.length || loading) { clearPreview(); return; }
        const a = parse(startText), b = parse(endText);
        if (a < 0 || b <= a || b > r.dur || b-a > 12000) {
            error = "Choose a line of up to 12 seconds inside the track.";
            return;
        }
        error = "";
        loading = true;
        waveform.cue(r.original, a, b);
    }
    Connections {
        target: waveform
        function onCueInvalidated() { editor.clearPreview(); }
        function onCueReady(values, a, b) {
            if (!editor.loading) return;
            editor.loading = false;
            editor.leftTime = a;
            editor.rightTime = b;
            editor.peaks = values;
            if (!values.length) editor.error = "No waveform available for this track.";
        }
    }
    function snapEdges() {
        const pair = waveform.suggestEdges(peaks, leftTime, rightTime, parse(startText), parse(endText));
        if (pair.length !== 2) {
            error = "No clear sound boundaries nearby.";
            return;
        }
        const before = row > 0 ? r.rowEnd(row-1) : 0;
        const after = row+1 < r.lines.length ? r.cueTime(r.lines[row+1].t) : r.dur;
        if (pair[0] < before || pair[1] > after) {
            error = "The suggested times overlap another line.";
            return;
        }
        error = "";
        startText = stamp(pair[0]);
        endText = stamp(pair[1]);
    }
    function setEdge(first, fraction) {
        if (!peaks.length) return;
        error = "";
        const t = Math.round(leftTime + Math.max(0,Math.min(1,fraction))*(rightTime-leftTime));
        if (first && t < parse(endText)) startText = stamp(t);
        if (!first && t > parse(startText)) endText = stamp(t);
    }
    padding: 22
    modal: true
    focus: true
    x: (parent.width - width) / 2
    y: (parent.height - height) / 2
    property int row: -1
    property string originalText: ""
    property string originalStart: ""
    property string originalEnd: ""
    property string error: ""
    property bool timed: true
    property bool anchorSet: false
    signal anchor(int index)
    property double mediaTime: 0
    property alias words: body.text
    property alias startText: start.text
    property alias endText: finish.text
    signal commit(int row, string words, double start, double end)
    function showLine(index, text, from, to, hasTime) {
        clearPreview();
        row = index;
        error = "";
        timed = hasTime;
        words = text;
        startText = stamp(from);
        endText = stamp(to);
        originalText = words;
        originalStart = startText;
        originalEnd = endText;
        open();
        body.forceActiveFocus();
    }
    function stamp(ms) {
        let n = Math.round(Math.max(0, ms));
        return [Math.floor(n / 3600000), Math.floor(n / 60000) % 60, Math.floor(n / 1000) % 60].map(v => String(v).padStart(2, "0")).join(":") + "." + String(n % 1000).padStart(3, "0");
    }
    function parse(value) {
        let clean = value.trim().replace(",", ".");
        if (!/^(?:\d{1,5}:)?(?:[0-5]?\d:)?\d{1,6}(?:\.\d{1,3})?$/.test(clean))
            return -1;
        let parts = clean.split(":");
        if (parts.slice(1).some(v => Number(v) >= 60))
            return -1;
        return Math.round(parts.reduce((a, b) => 60 * a + Number(b), 0) * 1000);
    }
    function submit() {
        if (!words.trim()) {
            error = "Enter the words for this line.";
            return;
        }
        let a = parse(startText), b = parse(endText);
        if (timed && (a < 0 || b <= a)) {
            error = "Enter a start time and a later end time.";
            return;
        }
        commit(row, words.trim(), a, b);
    }
    Overlay.modal: Rectangle { color: "#56000000" }
    background: PanelSurface { host: editor }
    component Field: TextField {
        width: 148
        height: 38
        leftPadding: 10
        color: "white"
        font.pixelSize: 14
        selectByMouse: true
        background: Rectangle {
            radius: 9
            color: "#11000000"
            border.color: parent.activeFocus ? "#99ffffff" : "#26ffffff"
        }
        onAccepted: editor.submit()
    }
    component Small: Text {
        textFormat: Text.PlainText
        color: "#baffffff"
        font.pixelSize: 12
    }
    contentItem: Item {
        Small {
            text: "Edit line " + (editor.row + 1)
            font.pixelSize: 18
            font.weight: 600
            color: "white"
            y: 3
        }
        Btn {
            objectName: "snapToSound"
            visible: editor.peaks.length > 0
            anchors.right: parent.right
            anchors.rightMargin: 84
            y: -4
            subtle: true
            text: "Snap to sound"
            onClicked: editor.snapEdges()
        }
        Btn {
            objectName: "cueWave"
            visible: editor.timed && mainDeck.hasAudio && r.original.startsWith("file:")
            anchors.right: parent.right
            anchors.rightMargin: 42
            y: -4
            glyph: "M3 10V14 M7 6V18 M12 3V21 M17 7V17 M21 10V14"
            active: editor.peaks.length > 0 || editor.loading
            hint: editor.loading ? "Cancel waveform" : active ? "Hide waveform" : "Show waveform"
            onClicked: editor.showWave()
        }
        Btn {
            anchors.right: parent.right
            y: -4
            glyph: "M5 5L19 19M5 19L19 5"
            hint: "Cancel"
            sz: 16
            onClicked: editor.close()
        }
        ScrollView {
            width: parent.width
            height: editor.timed ? 104 : 184
            y: 44
            clip: true
            background: Rectangle {
                color: "#25000000"
                radius: 10
                border.color: body.activeFocus ? "#70ffffff" : "#25ffffff"
            }
            TextArea {
                id: body
                objectName: "cueText"
                textFormat: TextEdit.PlainText
                selectByMouse: true
                wrapMode: TextEdit.Wrap
                font.pixelSize: 16
                color: "white"
                padding: 12
                Accessible.name: "Line text"
                background: null
            }
        }
        Rectangle {
            id: strip
            visible: editor.peaks.length > 0
            y: 158
            width: parent.width
            height: 48
            radius: 8
            clip: true
            color: "#32000000"
            readonly property real span: Math.max(1,editor.rightTime-editor.leftTime)
            readonly property real a: (editor.parse(editor.startText)-editor.leftTime)/span
            readonly property real b: (editor.parse(editor.endText)-editor.leftTime)/span
            Repeater {
                model: editor.peaks.length
                Rectangle {
                    required property int index
                    readonly property real fraction: (index+.5)/editor.peaks.length
                    x: fraction*strip.width-1
                    width: 2
                    radius: 1
                    height: Math.max(2, (editor.peaks[index] || 0)*42)
                    anchors.verticalCenter: parent.verticalCenter
                    color: fraction >= strip.a && fraction <= strip.b ? "white" : "#55ffffff"
                }
            }
            Repeater {
                model: 2
                Rectangle {
                    required property int index
                    x: Math.max(0,Math.min(strip.width-2,strip.width*(index ? strip.b : strip.a)))
                    height: strip.height
                    width: 2
                    color: index ? "#ff8374" : "#65e5af"
                }
            }
            MouseArea {
                anchors.fill: parent
                property bool first
                cursorShape: Qt.SizeHorCursor
                onPressed: m => {
                    first = Math.abs(m.x/width-strip.a) < Math.abs(m.x/width-strip.b);
                    editor.setEdge(first, m.x/width);
                }
                onPositionChanged: m => { if (pressed) editor.setEdge(first, m.x/width); }
            }
        }
        Row {
            visible: editor.timed
            y: 166 + editor.waveHeight
            spacing: 18
            Column {
                spacing: 6
                Small {
                    text: "Start"
                }
                Row {
                    spacing: 6
                    Field {
                        id: start
                        Accessible.name: "Start time"
                    }
                    Btn {
                        subtle: true
                        text: "Now"
                        hint: "Start at playhead"
                        onClicked: start.text = editor.stamp(editor.mediaTime)
                    }
                }
            }
            Column {
                spacing: 6
                Small {
                    text: "End"
                }
                Row {
                    spacing: 6
                    Field {
                        id: finish
                        Accessible.name: "End time"
                    }
                    Btn {
                        subtle: true
                        text: "Now"
                        hint: "End at playhead"
                        onClicked: finish.text = editor.stamp(editor.mediaTime)
                    }
                }
            }
        }
        Small {
            y: 235 + editor.waveHeight
            width: parent.width
            text: editor.error || "Changes stay here until you save a copy."
            color: editor.error ? "#ffb597" : "#9affffff"
        }
        Btn {
            anchors.bottom: parent.bottom
            subtle: true
            text: "Copy selection"
            enabled: body.selectedText.length > 0
            onClicked: desk.copy(body.selectedText)
        }
        Btn {
            visible: editor.timed
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            subtle: true
            enabled: editor.words === editor.originalText && editor.startText === editor.originalStart && editor.endText === editor.originalEnd
            text: editor.anchorSet ? "Match second point" : "Set timing anchor"
            onClicked: editor.anchor(editor.row)
        }
        Btn {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            text: "Apply"
            light: true
            onClicked: editor.submit()
        }
    }
}
