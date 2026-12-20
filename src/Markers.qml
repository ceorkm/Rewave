import QtQuick
import QtQuick.Shapes
import QtQuick.Controls

Popup {
    id: panel
    objectName: "markersPanel"
    property string mode: "List"
    property int columns: 4
    property string format: "PNG"
    property string note: ""
    property bool saving: false
    property bool saved: false
    property bool dirty: false
    property bool sheet: mode === "Marked sheet" || mode === "Overview"
    readonly property bool overview: mode === "Overview"
    readonly property bool empty: !overview && !r.marks.length
    width: Math.min(480, parent.width - 36)
    height: Math.min(parent.height - 24, overview ? 248 : empty ? 276 : 205 + (r.music ? 0 : 41) + (mode === "List" ? 0 : 42) + Math.min(4, r.marks.length) * 42)
    padding: 22
    x: (parent.width - width) / 2
    y: (parent.height - height) / 2
    modal: true
    focus: true
    closePolicy: saving ? Popup.NoAutoClose : Popup.CloseOnEscape | Popup.CloseOnPressOutside
    onAboutToShow: {
        note = "";
        saved = false;
        dirty = false;
    }
    onClosed: {
        if (dirty) {
            dirty = false;
            r.saveMarkers();
        }
    }
    Connections {
        target: markers
        function onStarted() {
            panel.saving = true;
            panel.saved = false;
        }
        function onFinished() {
            panel.saving = false;
        }
        function onNotice(value) {
            panel.note = value;
        }
        function onSaved(path) {
            panel.saved = true;
        }
    }
    Overlay.modal: Rectangle {
        color: "#56000000"
    }
    background: PanelSurface { host: panel }
    component Caption: Text {
        font.pixelSize: 13
        color: "#e9e8eb"
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }
    contentItem: Item {
        Caption {
            text: panel.overview ? "Contact sheet" : "Bookmarks"
            font.pixelSize: 19
            font.weight: 600
        }
        Btn {
            anchors.right: parent.right
            y: -6
            visible: !panel.saving
            glyph: "M5 5L19 19M5 19L19 5"
            hint: "Close"
            onClicked: panel.close()
        }
        Btn {
            visible: !panel.overview && !panel.empty
            y: 37
            x: -10
            text: "+   Mark " + r.preciseClock(r.pos)
            enabled: !panel.saving
            onClicked: {
                r.addMarker();
                panel.note = "";
                list.positionViewAtEnd();
            }
        }
        Caption {
            visible: !panel.empty && !panel.overview
            anchors.right: parent.right
            y: 48
            text: r.marks.length + " saved here"
            opacity: .65
        }
        Caption {
            y: 41
            opacity: .7
            visible: panel.overview
            text: panel.columns * 3 + " frames spaced evenly across the video"
        }
        Item {
            visible: panel.empty
            y: 34
            width: parent.width
            height: parent.height - y
            Column {
                anchors.centerIn: parent
                width: Math.min(parent.width - 24, 290)
                spacing: 0
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 40
                    height: 40
                    radius: 20
                    color: "#10ffffff"
                    border.width: 1
                    border.color: "#1cffffff"
                    Shape {
                        preferredRendererType: Shape.CurveRenderer
                        width: 24
                        height: 24
                        anchors.centerIn: parent
                        scale: 18 / 24
                        ShapePath {
                            strokeWidth: 1.8
                            capStyle: ShapePath.RoundCap
                            joinStyle: ShapePath.RoundJoin
                            strokeColor: "#e6ffffff"
                            fillColor: "transparent"
                            PathSvg {
                                path: "M6.5 4.5Q6.5 3 8 3H16Q17.5 3 17.5 4.5V20.5L12 16.5L6.5 20.5Z"
                            }
                        }
                    }
                }
                Item { width: 1; height: 12 }
                Caption {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: "No bookmarks yet"
                    color: "white"
                    font.pixelSize: 16
                    font.weight: 600
                    font.letterSpacing: -.2
                }
                Item { width: 1; height: 5 }
                Caption {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                    lineHeight: 1.32
                    font.pixelSize: 13
                    color: "#99ffffff"
                    text: "Press M during playback to mark any moment."
                }
                Item { width: 1; height: 18 }
                Btn {
                    anchors.horizontalCenter: parent.horizontalCenter
                    light: true
                    text: "+   Mark " + r.preciseClock(r.pos)
                    enabled: !panel.saving
                    onClicked: {
                        r.addMarker();
                        panel.note = "";
                        list.positionViewAtEnd();
                    }
                }
            }
        }
        ListView {
            id: list
            visible: !panel.overview && !panel.empty
            y: 82
            width: parent.width
            height: Math.max(0, footer.y - y - 6)
            clip: true
            model: r.marks.length
            enabled: !panel.saving
            ScrollBar.vertical: ScrollBar {}

            delegate: Item {
                required property int index
                width: list.width - 8
                height: 42
                Btn {
                    x: -10
                    text: r.preciseClock(r.marks[index]?.ms || 0)
                    onClicked: {
                        r.seek(r.marks[index].ms);
                        panel.close();
                    }
                }
                TextField {
                    objectName: "markerName" + index
                    x: 113
                    width: parent.width - 156
                    height: 35
                    leftPadding: 10
                    rightPadding: 10
                    color: "white"
                    placeholderText: "Name this moment"
                    placeholderTextColor: "#9b9aa1"
                    background: Rectangle {
                        radius: 8
                        color: parent.activeFocus ? "#17171a" : "#0cffffff"
                    }
                    text: r.marks[index]?.name || ""
                    maximumLength: 100
                    property bool renamed: false
                    onTextEdited: {
                        r.renameMarker(index, text);
                        renamed = true;
                        panel.dirty = true;
                    }
                    onAccepted: focus = false
                    onEditingFinished: {
                        if (renamed) {
                            panel.dirty = false;
                            r.saveMarkers();
                        }
                        renamed = false;
                    }
                }
                Btn {
                    anchors.right: parent.right
                    hint: "Remove bookmark"
                    glyph: "M6 7H18M10 4H14M8 7L9 20H15L16 7"
                    sz: 17
                    onClicked: {
                        panel.dirty = false;
                        r.removeMarker(index);
                    }
                }
            }
        }
        Column {
            id: footer
            visible: !panel.empty
            anchors.bottom: parent.bottom
            width: parent.width
            spacing: 6
            Row {
                visible: !panel.overview && !r.music
                enabled: !panel.saving
                Repeater {
                    model: ["List", "Frames", "Marked sheet"]
                    Btn {
                        required property string modelData
                        text: modelData
                        active: panel.mode === text
                        onClicked: {
                            panel.mode = text;
                            panel.note = "";
                            panel.saved = false;
                        }
                    }
                }
            }
            Item {
                visible: panel.mode !== "List"
                height: 36
                width: parent.width
                enabled: !panel.saving

                Row {
                    visible: panel.sheet
                    Caption {
                        text: "Columns"
                        anchors.verticalCenter: parent.verticalCenter
                        opacity: .7
                    }
                    Repeater {
                        model: [2, 3, 4, 5, 6]
                        Btn {
                            required property int modelData
                            text: modelData
                            active: panel.columns === modelData
                            onClicked: panel.columns = modelData
                        }
                    }
                }
                Row {
                    visible: panel.mode !== "List"
                    anchors.right: parent.right
                    Repeater {
                        model: ["PNG", "JPG"]
                        Btn {
                            required property string modelData
                            text: modelData
                            active: panel.format === modelData
                            onClicked: panel.format = modelData
                        }
                    }
                }
            }
            Caption {
                width: parent.width
                height: 24
                opacity: .73
                text: panel.note || (panel.mode === "List" ? "Names and times   ·   Downloads / Rewave / Bookmarks" : "Downloads / Rewave / Frames")
            }
            Row {
                anchors.right: parent.right
                spacing: 8
                Btn {
                    visible: panel.saved
                    subtle: true
                    text: "Show in folder"
                    onClicked: desk.reveal()
                }
                Btn {
                    light: true
                    text: panel.saving ? "Cancel" : panel.mode === "List" ? "Save CSV" : panel.sheet ? "Save sheet" : "Save frames"
                    enabled: panel.saving || panel.mode === "Overview" || r.marks.length > 0
                    onClicked: if (panel.saving)
                        markers.cancel()
                    else
                        markers.export(r.original, r.dur, r.marks, panel.mode, panel.columns, panel.format)
                }
            }
        }
    }
}
