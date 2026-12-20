import QtQuick
import QtQuick.Shapes
import QtQuick.Controls

Popup {
    id: panel
    objectName: "capturePanel"
    property string mode: ""
    property bool live: false
    property bool working: false
    property string status: ""
    property int seconds: 0
    property string picture: ""
    property string resultText: ""
    readonly property bool readEmpty: !live && mode === "Read text" && !picture && !resultText
    readonly property bool sourcesEmpty: !live && !!mode && mode !== "Read text" && sources.count === 0
    width: Math.min(484, parent.width - 24)
    height: live ? 162 : !mode ? 176 : readEmpty ? 286 : sourcesEmpty ? 268 : Math.min(426, parent.height - 24, mode === "Read text" ? 426 : 236 + 38 * sources.count)
    x: (parent.width - width) / 2
    y: (parent.height - height) / 2
    padding: 22
    modal: true
    focus: true
    closePolicy: live ? Popup.NoAutoClose : Popup.CloseOnEscape | Popup.CloseOnPressOutside
    Overlay.modal: Rectangle { color: panel.live ? "#ed121215" : "#80000000" }
    onOpened: {
        mode = "";
        status = "";
        resultText = "";
        picture = "";
    }
    onClosed: {
        if (live) capture.stop();
        capture.clear();
    }
    Connections {
        target: capture
        function onRecording(value) { panel.live = value; }
        function onElapsed(value) { panel.seconds = value; }
        function onMessage(value) { panel.status = value; }
        function onReading(value) { panel.working = value; }
        function onChoices(value) { sources.model = value; sources.currentIndex = -1; }
        function onPreview(value) { panel.picture = value; area.a = area.b = Qt.point(0,0); }
        function onResult(text,n) { panel.resultText = text; }
    }
    background: PanelSurface { host: panel ; glass: !panel.live }
    component Caption: Text {
        textFormat: Text.PlainText
        font.pixelSize: 13
        color: "#f4f3f6"
        elide: Text.ElideRight
    }
    contentItem: Item {
        Caption {
            font.pixelSize: 19
            font.weight: 600
            text: panel.live ? "Recording " + panel.mode.toLowerCase() : "Capture"
        }
        Btn {
            anchors.right: parent.right
            anchors.rightMargin: -8
            y: -6
            visible: !panel.live
            glyph: "M5 5L19 19M5 19L19 5"
            hint: "Close"
            sz: 17
            onClicked: panel.close()
        }
        Segments {
            visible: !panel.live
            width: parent.width
            y: 42
            labels: ["Screen", "Window", "Camera", "Read text"]
            selected: labels.indexOf(panel.mode)
            onPicked: choice => {
                panel.mode = labels[choice];
                panel.resultText = "";
                if (panel.mode === "Read text") capture.frame();
                else capture.listSources(panel.mode);
            }
        }
        Caption {
            visible: !panel.live && !panel.mode
            y: 92
            width: parent.width
            wrapMode: Text.WordWrap
            elide: Text.ElideNone
            lineHeight: 1.32
            font.pixelSize: 13
            color: "#99ffffff"
            text: "Record a screen, window, or camera silently, or read text from a paused video frame."
        }
        Caption {
            visible: panel.live || (!!panel.mode && !panel.readEmpty && !panel.sourcesEmpty)
            y: panel.live ? 40 : 92
            width: parent.width
            wrapMode: Text.Wrap
            elide: Text.ElideNone
            lineHeight: 1.28
            color: "#c4ffffff"
            text: panel.live ? "Microphone off   ·   Downloads / Rewave / Recordings" : panel.status
        }
        Item {
            visible: panel.readEmpty || panel.sourcesEmpty
            y: 92
            width: parent.width
            height: parent.height - y
            Column {
                anchors.centerIn: parent
                width: Math.min(parent.width - 28, 310)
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
                                path: panel.readEmpty ? "M4 8V5.5Q4 4 5.5 4H8 M16 4H18.5Q20 4 20 5.5V8 M20 16V18.5Q20 20 18.5 20H16 M8 20H5.5Q4 20 4 18.5V16 M8 10H16 M8 14H13.5" : "M4 7.5Q4 6 5.5 6H13.5Q15 6 15 7.5V16.5Q15 18 13.5 18H5.5Q4 18 4 16.5Z M15 10.5L20 7.5V16.5L15 13.5"
                            }
                        }
                    }
                }
                Item { width: 1; height: 12 }
                Caption {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    color: "white"
                    font.pixelSize: 15
                    font.weight: 600
                    font.letterSpacing: -.2
                    text: panel.readEmpty ? "No video frame ready" : "No " + panel.mode.toLowerCase() + " available"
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
                    text: panel.status || (panel.readEmpty ? "Open a video and pause on a frame with text." : "Check macOS recording permissions in System Settings.")
                }
            }
        }
        ListView {
            id: sources
            visible: !panel.live && !!panel.mode && panel.mode !== "Read text" && count > 0
            y: 132
            width: parent.width
            height: parent.height - y - 50
            clip: true
            ScrollBar.vertical: ScrollBar {}
            delegate: ItemDelegate {
                id: sourceRow
                required property int index
                required property string modelData
                width: sources.width - 10
                height: 38
                background: Rectangle {
                    radius: 9
                    color: parent.index === sources.currentIndex ? "#26ffffff" : parent.hovered ? "#10ffffff" : "transparent"
                }
                contentItem: Caption { text: (sourceRow.index === sources.currentIndex ? "✓    " : "○    ") + sourceRow.modelData; textFormat: Text.PlainText; elide: Text.ElideMiddle }
                onClicked: sources.currentIndex = index
            }
        }
        Rectangle {
            visible: !panel.resultText && !!panel.picture
            y: 124
            height: parent.height - y - 50
            width: parent.width
            radius: 12
            color: "#3d000000"
            border.width: 1
            border.color: "#18ffffff"
            Image {
                id: frame
                anchors.fill: parent
                anchors.margins: 8
                source: panel.picture
                fillMode: Image.PreserveAspectFit
                cache: false
                MouseArea {
                    id: area
                    anchors.centerIn: parent
                    width: frame.paintedWidth
                    height: frame.paintedHeight
                    cursorShape: Qt.CrossCursor
                    property point a
                    property point b
                    readonly property bool hasSelection: Math.abs(a.x - b.x) >= 6 && Math.abs(a.y - b.y) >= 6
                    onPressed: m => a = b = Qt.point(m.x, m.y)
                    onPositionChanged: m => {
                        if (pressed) b = Qt.point(Math.max(0,Math.min(width,m.x)),Math.max(0,Math.min(height,m.y)));
                    }
                    Rectangle {
                        id: region
                        visible: area.hasSelection
                        x: Math.min(area.a.x, area.b.x)
                        y: Math.min(area.a.y, area.b.y)
                        width: Math.abs(area.a.x - area.b.x)
                        height: Math.abs(area.a.y - area.b.y)
                        radius: 3
                        color: "#26ffffff"
                        border.width: 1.5
                        border.color: "#f2ffffff"
                    }
                }
            }
        }
        ScrollView {
            visible: !!panel.resultText
            y: 124
            height: parent.height - y - 50
            width: parent.width
            clip: true
            TextArea {
                id: editable
                color: "white"
                background: Rectangle { color: "#14000000"; radius: 9; border.width: 1; border.color: "#14ffffff" }
                text: panel.resultText
                wrapMode: Text.Wrap
                textFormat: TextEdit.PlainText
                selectByMouse: true
            }
        }
        Row {
            visible: panel.live
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 8
            spacing: 10
            Rectangle { width: 10; height: 10; radius: 5; color: "#ff6765"; y: 5 }
            Caption {
                font.pixelSize: 16
                text: Math.floor(panel.seconds / 60) + ":" + String(panel.seconds % 60).padStart(2,"0")
            }
        }
        Btn {
            anchors.bottom: parent.bottom
            visible: !!panel.resultText || (!panel.live && panel.mode === "Read text" && !!panel.picture && area.hasSelection)
            subtle: true
            text: panel.resultText ? "Select again" : "Clear selection"
            onClicked: {
                if (panel.resultText) panel.resultText = "";
                else area.a = area.b = Qt.point(0, 0);
            }
        }
        Btn {
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            light: true
            visible: panel.live || (!!panel.mode && !panel.readEmpty && !panel.sourcesEmpty)
            enabled: panel.live || (panel.mode === "Read text" ? !!panel.picture && !panel.working : sources.currentIndex >= 0)
            text: panel.live ? "Stop recording" : panel.mode !== "Read text" ? "Start recording" : panel.working ? "Reading…" : panel.resultText ? "Copy text" : area.hasSelection ? "Read selection" : "Read full frame"
            onClicked: {
                if (panel.live) capture.stop();
                else if (panel.mode !== "Read text") capture.start(sources.currentIndex);
                else if (panel.resultText) desk.copy(editable.text);
                else if (area.hasSelection && area.width > 0 && area.height > 0) capture.read(region.x / area.width, region.y / area.height, region.width / area.width, region.height / area.height);
                else capture.read(0, 0, 1, 1);
            }
        }
    }
}
