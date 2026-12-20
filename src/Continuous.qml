import QtQuick
import QtQuick.Controls
import QtMultimedia
import QtQuick.Shapes

Popup {
    id: panel
    objectName: "continuousPanel"
    property bool sleepPaused: false
    function pauseForSleep() {
        sleepPaused = true;
        if (deck.playing) deck.pause();
    }
    property int fade: 0
    property string note: ""
    property bool working: false
    property var songs: []
    width: Math.min(380, parent.width - 24)
    height: 178 + (statusLine.visible ? statusLine.implicitHeight + 12 : 0)
    x: (parent.width - width) / 2
    y: (parent.height - height) / 2
    modal: true
    focus: true
    padding: 20
    onAboutToShow: {
        sleepPaused = false;
        songs = r.list.slice(r.idx, r.idx + 24).filter(row => row.music).map(row => row.url);
        note = "";
    }
    onClosed: {
        deck.stop();
        deck.source = "";
        continuous.cancel();
        songs = [];
    }
    Connections {
        target: continuous
        function onMessage(text, busy) {
            panel.note = text;
            panel.working = busy;
        }
        function onReady(url) {
            if (!panel.visible)
                return;
            mainDeck.pause();
            deck.source = url;
            if (!panel.sleepPaused) deck.play();
        }
    }
    MediaPlayer {
        id: deck
        audioOutput: AudioOutput {
            muted: headless
            volume: r.auxiliaryVolume
            device: mainSound.device
        }
        onErrorOccurred: panel.note = "Could not play this mix"
    }
    Overlay.modal: Rectangle {
        color: "#56000000"
    }
    background: PanelSurface { host: panel }
    contentItem: Item {
        Text {
            text: "Crossfade"
            color: "white"
            font.pixelSize: 18
            font.weight: 600
        }
        Text {
            y: 26
            text: panel.songs.length < 2 ? "Add another song" : panel.songs.length + " tracks"
            font.pixelSize: 13
            color: "#baffffff"
        }
        Btn {
            anchors.right: parent.right
            y: -6
            hint: deck.playing ? "Stop and close" : "Close"
            glyph: r.closeIcon
            sz: 16
            onClicked: panel.close()
        }
        Shape {
            id: parentShape
            y: 58
            width: parent.width
            height: 22
            preferredRendererType: Shape.CurveRenderer
            property real span: panel.fade ? width * (.16 + panel.fade * .065) : 0
            property real drop: 1 + Math.min(20, span)
            property real mid: width / 2
            Behavior on span { NumberAnimation { duration: r.lessMotion ? 0 : 190 } }
            ShapePath {
                fillColor: "transparent"
                strokeColor: "#f0e4df"
                strokeWidth: 2
                capStyle: ShapePath.RoundCap
                startX: 1; startY: 1
                PathLine { x: parentShape.mid - parentShape.span; y: 1 }
                PathCubic {
                    control1X: parentShape.mid; control1Y: 1
                    control2X: parentShape.mid; control2Y: parentShape.drop
                    x: parentShape.mid + parentShape.span; y: parentShape.drop
                }
            }
            ShapePath {
                fillColor: "transparent"
                strokeColor: "#a9ffffff"
                strokeWidth: 2
                capStyle: ShapePath.RoundCap
                startX: parentShape.mid - parentShape.span; startY: parentShape.drop
                PathCubic {
                    control1X: parentShape.mid; control1Y: parentShape.drop
                    control2X: parentShape.mid; control2Y: 1
                    x: parentShape.mid + parentShape.span; y: 1
                }
                PathLine { x: parentShape.width - 1; y: 1 }
            }
        }
        Segments {
            objectName: "fade"
            visible: !deck.source.toString()
            enabled: !panel.working
            y: 98
            width: parent.width - 58
            labels: ["Gapless", "1 s", "3 s", "5 s"]
            selected: [0,1,3,5].indexOf(panel.fade)
            onPicked: choice => panel.fade = [0,1,3,5][choice]
        }
        Slider {
            id: mixSeek
            visible: !!deck.source.toString()
            width: parent.width - 58
            y: 98
            height: 36
            padding: 0
            enabled: deck.seekable
            from: 0
            to: Math.max(1, deck.duration)
            value: deck.position
            onMoved: deck.position = value
            Accessible.name: "Mix position"
            background: Rectangle {
                y: (mixSeek.height - 3) / 2
                width: mixSeek.width
                height: 3
                radius: 2
                color: "#29ffffff"
                Rectangle {
                    width: mixSeek.visualPosition * parent.width
                    height: 3
                    radius: 2
                    color: "#f3efeb"
                }
            }
            handle: Rectangle {
                width: 12
                height: 12
                radius: 6
                color: mixSeek.pressed || mixSeek.visualFocus ? "white" : "#f7f6f5"
                x: mixSeek.visualPosition * (mixSeek.width - width)
                y: (mixSeek.height - height) / 2
            }
        }
        Btn {
            objectName: "mixPlay"
            anchors.right: parent.right
            y: 95
            width: 42; height: 42
            light: true
            enabled: panel.songs.length >= 2
            hint: panel.working ? "Cancel" : deck.playing ? "Pause" : "Play mix"
            glyph: panel.working ? "M6 6H18V18H6Z" : deck.playing ? r.pauseIcon : r.playIcon
            filled: true
            onClicked: if (panel.working) continuous.cancel()
                else if (deck.playing) deck.pause()
                else if (deck.source.toString()) deck.play()
                else continuous.prepare(panel.songs, panel.fade)
        }
        Text {
            id: statusLine
            y: 150
            width: parent.width
            visible: !!text
            text: deck.duration > 0 && !deck.error ? r.clock(deck.position) + " / " + r.clock(deck.duration) : panel.note
            wrapMode: Text.Wrap
            font.pixelSize: 12
            color: "#bbffffff"
        }
    }
}
