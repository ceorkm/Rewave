import QtQuick
import QtQuick.Controls

Popup {
    id: panel
    objectName: "captionExport"
    width: Math.min(482, parent.width - 36)
    height: Math.min(parent.height - 42, 239 + Math.max(44, Math.min(5, total) * 36))
    x: (parent.width - width) / 2
    y: (parent.height - height) / 2
    padding: 24
    modal: true
    focus: true
    Overlay.modal: Rectangle { color: "#56000000" }
    property bool working: false
    property bool stopping: false
    property bool attempted: false
    property int saved: 0
    property string format: "SRT"
    property bool subtitles: format === "SRT" || format === "VTT"
    readonly property int total: files.count
    closePolicy: working ? Popup.NoAutoClose : Popup.CloseOnEscape | Popup.CloseOnPressOutside
    ListModel { id: files }
    function reset() {
        captionBatch.resetFormat();
        saved = 0;
        attempted = false;
        for (let i = 0; i < files.count; i++) {
            files.setProperty(i, "stateText", "Ready");
            files.setProperty(i, "output", "");
        }
    }
    function startBatch() {
        if (working || saved === total) return;
        working = true;
        attempted = true;
        captionBatch.export(format.toLowerCase());
    }
    Timer {
        id: followProgress
        property int latest: -1
        interval: 80
        onTriggered: if (latest >= 0 && latest < files.count && !rows.moving)
            rows.positionViewAtIndex(latest, ListView.Contain)
    }
    Connections {
        target: captionBatch
        function onSelection(names) {
            files.clear();
            panel.reset();
            for (let name of names)
                files.append({filename:name, stateText:"Ready", output:""});
        }
        function onStatus(i, state, name) {
            files.setProperty(i, "stateText", state);
            files.setProperty(i, "output", name);
            if (state === "Saved") panel.saved++;
            if (state === "Reading") {
                followProgress.latest = i;
                if (!followProgress.running) followProgress.start();
            }
        }
        function onFinished() {
            followProgress.stop();
            if (!rows.moving && followProgress.latest >= 0)
                rows.positionViewAtIndex(followProgress.latest, ListView.Contain);
            panel.working = false;
            panel.stopping = false;
        }
    }
    onClosed: if (!working) captionBatch.clear()
    background: PanelSurface { host: panel }
    component Label: Text {
        textFormat: Text.PlainText
        color: "#f7f6f9"
        font.pixelSize: 13
        elide: Text.ElideRight
    }
    contentItem: Item {
        Label {
            text: "Export captions"
            font.pixelSize: 19
            font.weight: 600
            font.letterSpacing: -.5
        }
        Btn {
            anchors.right: parent.right
            anchors.rightMargin: -8
            y: -6
            visible: !panel.working
            glyph: "M5 5L19 19M5 19L19 5"
            hint: "Close"
            sz: 17
            onClicked: panel.close()
        }
        Label {
            y: 36
            opacity: .67
            text: "Downloads / Rewave / " + (panel.subtitles ? "Subtitles" : "Transcripts")
        }
        Segments {
            y: 72
            width: parent.width
            labels: ["SRT", "VTT", "TXT", "CSV"]
            selected: labels.indexOf(panel.format)
            enabled: !panel.working
            onPicked: choice => {
                if (selected === choice) return;
                panel.format = labels[choice];
                panel.reset();
            }
        }
        ListView {
            id: rows
            y: 125
            width: parent.width
            height: parent.height - y - 63
            model: files
            clip: true
            ScrollBar.vertical: ScrollBar {}
            delegate: Item {
                required property string filename
                required property string output
                required property string stateText
                width: rows.width - 12
                height: 36
                Label {
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - status.width - 16
                    text: parent.output || parent.filename
                    elide: Text.ElideMiddle
                }
                Label {
                    id: status
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    opacity: .69
                    text: parent.stateText
                    font.pixelSize: 12
                }
            }
            Label {
                anchors.centerIn: parent
                visible: !panel.total
                text: "SRT, VTT, LRC, ASS or SSA"
                opacity: .67
            }
        }
        Btn {
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            visible: !!panel.total && !panel.working
            subtle: true
            text: "Change files"
            onClicked: captionBatch.pick()
        }
        Label {
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 10
            anchors.horizontalCenter: parent.horizontalCenter
            opacity: .69
            visible: panel.attempted
            text: panel.saved + " of " + panel.total + " saved"
        }
        Btn {
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            light: true
            enabled: !panel.stopping
            text: !panel.total ? "Choose files" : panel.working ? (panel.stopping ? "Stopping…" : "Cancel") : panel.saved === panel.total ? "Done" : panel.attempted ? "Retry remaining" : "Export"
            onClicked: {
                if (!panel.total) captionBatch.pick();
                else if (panel.working) {
                    panel.stopping = true;
                    captionBatch.cancel();
                } else if (panel.saved === panel.total) panel.close();
                else panel.startBatch();
            }
        }
    }
}
