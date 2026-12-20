import QtQuick
import QtQuick.Controls

Popup {
    id: panel
    objectName: "filePanel"
    property string sourceFile
    property string artwork
    property string poster: ""
    property var result: null
    property var signalPath: []
    property bool checking: false
    property string checkLabel: "Check tracks"
    readonly property bool checkable: !!result && result.rows.some(row => row.stream !== undefined)
    function checkTracks() {
        if (checking) {
            fileDetails.cancel();
            checking = false;
        } else if (checkable) {
            checking = true;
            fileDetails.checkStreams(sourceFile, result.rows);
        }
    }
    readonly property var detailsRows: result ? result.rows.concat(signalPath) : []
    Connections {
        target: waveform
        function onInspected(rows) { panel.signalPath = rows.concat(panel.signalPath); }
    }
    width: Math.min(480, parent.width - 36)
    height: Math.min(parent.height - 42, Math.max(216, headerRow.height + 14 + column.implicitHeight + 104))
    x: (parent.width - width) / 2
    y: (parent.height - height) / 2
    modal: true
    Overlay.modal: Rectangle { color: "#56000000" }
    focus: true
    padding: 24
    onSourceFileChanged: if (visible) close()
    onAboutToShow: {
        result = null;
        signalPath = [];
        checking = false;
        checkLabel = "Check tracks";
        waveform.inspect();
        poster = artwork || desk.poster();
        scroll.contentY = 0;
        fileDetails.read(sourceFile, !poster);
    }
    onClosed: {
        checking = false;
        waveform.stopInspection();
        fileDetails.cancel();
        poster = "";
        result = null;
    }
    Connections {
        target: fileDetails
        function onChecked(rows) {
            if (!panel.checking || !panel.result) return;
            panel.checking = false;
            panel.checkLabel = rows.length ? "Checked" : "Unavailable";
            if (rows.length) panel.result = Object.assign({}, panel.result, {rows: rows});
        }
        function onReady(details) {
            if (details.art) panel.poster = details.art;
            panel.result = details;
        }
    }
    function report() {
        if (!result) return "";
        return [result.title, result.summary].concat(detailsRows.map(entry => entry.label + "    " + entry.value)).filter(Boolean).join("\n");
    }
    background: PanelSurface { host: panel }
    component Caption: Text {
        textFormat: Text.PlainText
        color: "#f7f6f9"
        font.pixelSize: 14
        wrapMode: Text.Wrap
    }
    contentItem: Item {
        Item {
            id: headerRow
            width: parent.width
            height: Math.max(header.implicitHeight, art.height) + 8
            Image {
                id: art
                width: status === Image.Ready ? 70 : 0
                height: width ? Math.min(96, width * sourceSize.height / Math.max(1, sourceSize.width)) : 0
                fillMode: Image.PreserveAspectFit
                cache: false
                source: panel.poster
            }
            Column {
                id: header
                x: art.width ? art.width + 16 : 0
                y: (parent.height - 8 - implicitHeight) / 2
                width: Math.max(0, parent.width - x - 38)
                spacing: 6
                Caption {
                    width: parent.width
                    text: panel.result?.title || "Reading file…"
                    font.pixelSize: 22
                    font.weight: 600
                    font.letterSpacing: -.45
                }
                Caption {
                    width: parent.width
                    text: panel.result?.summary || ""
                    opacity: .68
                    font.pixelSize: 13
                }
            }
            Btn {
                anchors.right: parent.right
                anchors.rightMargin: -4
                y: -6
                glyph: r.closeIcon
                hint: "Close"
                sz: 16
                onClicked: panel.close()
            }
        }
        Flickable {
            id: scroll
            y: headerRow.height + 14
            width: parent.width
            height: Math.max(0, parent.height - y - 48)
            clip: true
            contentWidth: width
            contentHeight: column.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            Column {
                id: column
                width: parent.width - 10
                spacing: 14
                Repeater {
                    model: panel.detailsRows
                    Item {
                        required property var modelData
                        width: column.width
                        height: Math.max(fieldLabel.implicitHeight, value.implicitHeight)
                        Caption {
                            id: fieldLabel
                            width: 108
                            elide: Text.ElideRight
                            wrapMode: Text.NoWrap
                            text: parent.modelData.label
                            opacity: .62
                        }
                        Caption {
                            id: value
                            x: 118
                            width: parent.width - x
                            text: parent.modelData.value
                            lineHeight: 1.15
                        }
                    }
                }
            }
        }
        Btn {
            anchors.bottom: parent.bottom
            anchors.left: parent.left
            subtle: true
            text: "Copy details"
            enabled: !!panel.result
            onClicked: desk.copy(panel.report())
        }
        Btn {
            objectName: "checkStreams"
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            visible: panel.checkable
            subtle: true
            enabled: panel.checkLabel === "Check tracks"
            text: panel.checking ? "Cancel" : panel.checkLabel
            hint: panel.checking ? "Cancel track check" : "Test the first second of each audio and video track"
            onClicked: panel.checkTracks()
        }
        Btn {
            anchors.bottom: parent.bottom
            anchors.right: parent.right
            text: "Done"
            light: true
            width: 82
            onClicked: panel.close()
        }
    }
}
