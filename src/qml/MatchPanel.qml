import QtQuick
import QtQuick.Controls

Popup {
    id: panel
    objectName: "matchPanel"
    property bool working: false
    property string feedback: ""
    property string method: ""
    property double suggestion: 0
    property var anchor: null
    property bool restoring: false
    property double currentOffset: 0
    property bool synced: false
    signal useOffset(double offset)
    width: Math.min(380, parent.width - 24)
    height: 254
    x: (parent.width - width) / 2
    y: (parent.height - height) / 2
    padding: 18
    modal: true
    focus: true
    onOpened: {
        feedback = "";
        method = "";
    }
    onClosed: matcher.cancel()
    function seconds(value) {
        return (value > 0 ? "+" : "") + (value / 1000).toFixed(3) + " s";
    }
    function acceptMatch() {
        if (!method)
            return;
        useOffset(suggestion);
        close();
    }
    function restore() {
        if (anchor === null)
            return;
        restoring = true;
        useOffset(anchor);
        restoring = false;
        close();
    }
    Overlay.modal: Rectangle { color: "#56000000" }
    background: PanelSurface { host: panel }
    Connections {
        target: matcher
        function onBusy(value) {
            panel.working = value;
            if (value) {
                panel.feedback = "";
                panel.method = "";
            }
        }
        function onProposal(offset, mode) {
            panel.suggestion = offset;
            panel.method = mode;
        }
        function onMessage(value) {
            panel.feedback = value;
        }
        function onInvalidated() {
            panel.anchor = null;
            panel.method = "";
            if (panel.visible)
                panel.close();
        }
    }
    component Copy: Text {
        textFormat: Text.PlainText
        color: "white"
        font.pixelSize: 13
        verticalAlignment: Text.AlignVCenter
    }
    contentItem: Item {
        Copy {
            text: "Match videos"
            font.pixelSize: 18
            font.weight: 600
            x: 6
            height: 36
        }
        Btn {
            anchors.right: parent.right
            hint: "Close"
            glyph: "M5 5L19 19M5 19L19 5"
            sz: 16
            onClicked: panel.close()
        }
        Copy {
            x: 6
            y: 42
            opacity: .66
            text: panel.synced ? "Current offset for B    " + panel.seconds(panel.currentOffset) : "Independent playback"
        }
        Item {
            visible: !panel.method && !panel.working
            y: 74
            width: parent.width
            height: 98
            Row {
                spacing: 8
                Btn {
                    text: "Use sound"
                    light: true
                    onClicked: matcher.start("Sound")
                }
                Btn {
                    subtle: true
                    text: "Use timecode"
                    onClicked: matcher.start("Timecode")
                }
            }
            Copy {
                x: 6
                y: 48
                width: parent.width - 12
                wrapMode: Text.WordWrap
                opacity: .73
                text: panel.feedback || "Sound uses the first 20 seconds."
            }
        }
        Copy {
            x: 6
            y: 95
            visible: panel.working
            text: "Checking both videos…"
        }
        Column {
            x: 6
            y: 78
            visible: !!panel.method
            spacing: 8
            Copy {
                font.pixelSize: 25
                font.weight: 550
                text: "B   " + panel.seconds(panel.suggestion)
            }
            Copy {
                opacity: .7
                width: panel.width - 50
                wrapMode: Text.WordWrap
                text: panel.method + " match. " + (panel.suggestion === 0 ? "Both start together." : "B shows a " + (panel.suggestion > 0 ? "later" : "earlier") + " timestamp.")
            }
        }
        Row {
            anchors.bottom: parent.bottom
            spacing: 8
            Btn {
                visible: !panel.working && !panel.method && panel.anchor !== null
                subtle: true
                text: "Restore manual"
                onClicked: panel.restore()
            }
            Btn {
                visible: !panel.working && !panel.method
                subtle: true
                text: "Reset offset"
                onClicked: {
                    panel.useOffset(0);
                    panel.close();
                }
            }
            Btn {
                visible: !!panel.method
                text: "Use match"
                light: true
                onClicked: panel.acceptMatch()
            }
            Btn {
                visible: !!panel.method || panel.working
                subtle: true
                text: "Cancel"
                onClicked: panel.close()
            }
        }
    }
}
