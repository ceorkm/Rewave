import QtQuick
import QtQuick.Controls
import QtMultimedia

Popup {
    id: panel
    objectName: "streamsPanel"
    property bool busy: false
    property bool recording: false
    property bool saved: false
    property bool confirming: false
    property string note: ""
    property var channels: []
    property var listings: ({})
    readonly property var liveShow: watching ? listings[channels.find(item => item.link === address)?.channel] : null
    property string address: ""
    property string selected: ""
    property int retries: 0
    property bool watching: address.length > 0
    modal: true
    focus: true
    width: watching ? parent.width : Math.min(496, parent.width - 30)
    height: watching ? parent.height : Math.min(454, parent.height - 24, (channels.length ? 302 + channels.length * 38 : (confirming || note ? 344 : 288)))
    x: (parent.width - width) / 2
    y: (parent.height - height) / 2
    padding: watching ? 0 : 24
    closePolicy: busy || watching ? Popup.NoAutoClose : Popup.CloseOnEscape | Popup.CloseOnPressOutside
    background: PanelSurface { host: panel; solidBlack: panel.watching }
    Overlay.modal: Rectangle { color: "#56000000" }
    Connections {
        target: streams
        function onMessage(value) {
            panel.note = value;
        }
        function onListingsChanged(value) { panel.listings = value }
        function onChannels(value) {
            panel.selected = "";
            field.clear();
            panel.channels = value;
        }
        function onBusy(value) {
            panel.busy = value;
        }
        function onSaved() {
            panel.saved = true;
        }
    }
    property bool sleepPaused: false
    property bool wantPlayback: false
    property bool failed: false
    readonly property bool retryPending: reconnect.running
    function queueRetry() {
        if (!watching || !wantPlayback || sleepPaused || failed || reconnect.running) return;
        if (retries >= 2) {
            failed = true;
            note = "Couldn’t play this stream";
            return;
        }
        reconnect.interval = 1000 * (1 << retries);
        retries++;
        note = "Reconnecting…";
        reconnect.start();
    }
    function togglePlayback() {
        if (!viewer.item) return;
        if (failed || retryPending) {
            reconnect.stop();
            failed = sleepPaused = false;
            retries = 0;
            wantPlayback = true;
            note = "";
            viewer.item.restart();
        } else if (viewer.item.isPlaying) {
            wantPlayback = false;
            viewer.item.pausePlayback();
        } else {
            sleepPaused = false;
            wantPlayback = true;
            viewer.item.resumePlayback();
        }
    }
    function pauseForSleep() {
        if (!watching) return;
        sleepPaused = true;
        wantPlayback = false;
        if (retryPending) {
            failed = true;
            note = "";
        }
        reconnect.stop();
        if (viewer.item) viewer.item.pausePlayback();
    }
    function play() {
        sleepPaused = false;
        let link = streams.url(field.text);
        if (!link) {
            note = "Use HTTP or HTTPS without credentials or query strings";
            return;
        }
        failed = false;
        wantPlayback = true;
        mainDeck.pause();
        otherDeck.pause();
        retries = 0;
        note = "";
        address = link;
    }
    function leave() {
        wantPlayback = false;
        failed = false;
        reconnect.stop();
        address = "";
        note = "";
        if (visible) contentItem.forceActiveFocus();
    }
    onClosed: {
        leave();
        channels = [];
        streams.clear();
        field.clear();
        selected = "";
        confirming = false;
        saved = false;
    }
    Timer {
        id: reconnect
        interval: 2000
        onTriggered: if (panel.watching && panel.wantPlayback && !panel.sleepPaused && viewer.item)
            viewer.item.restart()
    }
    component Caption: Text {
        textFormat: Text.PlainText
        color: "white"
        font.pixelSize: 13
        elide: Text.ElideRight
    }
    contentItem: Item {
        focus: true
        Keys.onEscapePressed: event => {
            if (panel.watching) {
                panel.leave();
                event.accepted = true;
            } else {
                event.accepted = false;
            }
        }
        Item {
            visible: !panel.watching
            anchors.fill: parent
            Caption {
                text: "Open a stream"
                font.pixelSize: 19
                font.weight: 600
            }
            Btn {
                visible: !panel.busy
                anchors.right: parent.right
                anchors.rightMargin: -8
                y: -5
                hint: "Close"
                glyph: "M5 5L19 19M5 19L19 5"
                sz: 17
                onClicked: panel.close()
            }
            TextField {
                id: field
                objectName: "streamLink"
                y: 48
                width: parent.width
                height: 42
                leftPadding: 14
                rightPadding: 14
                font.pixelSize: 14
                color: "white"
                enabled: !panel.busy
                placeholderText: "Paste a media URL"
                placeholderTextColor: "#9d9ba4"
                maximumLength: 4096
                background: Rectangle {
                    radius: 12
                    color: "#46000000"
                    border.color: field.activeFocus ? "#80ffffff" : "#14ffffff"
                }
                onTextEdited: {
                    panel.selected = "";
                    panel.note = "";
                    panel.confirming = false;
                    panel.saved = false;
                }
                onAccepted: panel.play()
            }
            Row {
                y: 100
                spacing: 8
                enabled: !panel.busy
                Btn {
                    subtle: true
                    text: "Open M3U"
                    onClicked: {
                        panel.note = "";
                        streams.pick(false);
                    }
                }
                Btn {
                    visible: !!panel.channels.length
                    subtle: true
                    text: "Load XMLTV guide"
                    onClicked: {
                        panel.note = "";
                        streams.pick(true);
                    }
                }
            }
            ListView {
                id: stations
                y: 142
                height: Math.max(0, parent.height - y - 112)
                width: parent.width
                model: panel.channels
                clip: true
                enabled: !panel.busy
                ScrollBar.vertical: ScrollBar {}
                delegate: ItemDelegate {
                    id: stationRow
                    required property var modelData
                    width: stations.width
                    height: 38
                    background: Rectangle {
                        radius: 9
                        color: parent.hovered || field.text === parent.modelData.link ? "#1cffffff" : "transparent"
                    }
                    readonly property var listing: panel.listings[modelData.channel]
                    contentItem: Row {
                        spacing: 10
                        Caption {
                            width: stationRow.listing?.next ? parent.width * .62 : parent.width
                            text: stationRow.modelData.title + (stationRow.listing?.now ? "  ·  " + stationRow.listing.now : "")
                        }
                        Caption {
                            visible: !!stationRow.listing?.next
                            width: parent.width * .38 - 10
                            opacity: .62
                            text: "Next  " + (stationRow.listing?.next || "")
                        }
                    }
                    onClicked: {
                        field.text = modelData.link;
                        panel.selected = modelData.title;
                        panel.confirming = false;
                        panel.saved = false;
                        panel.note = "";
                    }
                }
            }
            Caption {
                y: 154
                visible: !panel.channels.length
                width: parent.width
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                lineHeight: 1.35
                opacity: .66
                text: "Use a trusted link. HTTP is unencrypted.\nPlaylists stay local until you select a station."
            }
            Caption {
                anchors.bottom: actions.top
                anchors.bottomMargin: 13
                width: parent.width
                opacity: .8
                wrapMode: Text.Wrap
                elide: Text.ElideNone
                text: panel.confirming ? "Only save unprotected media you have permission to copy.\nDownloads / Rewave / " + (panel.recording ? "Recordings" : "Downloads") + "  ·  MKV" : panel.note
            }
            Row {
                id: actions
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                spacing: 8
                Btn {
                    visible: panel.saved
                    subtle: true
                    text: "Show in folder"
                    onClicked: desk.reveal()
                }
                Repeater {
                    model: ["Download", "Record"]
                    Btn {
                        required property int index
                        required property string modelData
                        visible: !panel.confirming && !panel.busy
                        subtle: true
                        enabled: !!streams.url(field.text)
                        text: modelData
                        onClicked: {
                            panel.saved = false;
                            panel.confirming = true;
                            panel.recording = index === 1;
                        }
                    }
                }
                Btn {
                    visible: panel.confirming || panel.busy
                    subtle: true
                    text: panel.busy && panel.recording ? "Stop recording" : "Cancel"
                    onClicked: if (panel.busy)
                        streams.stop()
                    else
                        panel.confirming = false
                }
                Btn {
                    light: true
                    width: Math.max(84, implicitWidth)
                    enabled: !!field.text
                    text: panel.confirming ? (panel.recording ? "Start recording" : "Save copy") : "Play"
                    onClicked: {
                        if (panel.confirming) {
                            panel.confirming = false;
                            streams.save(field.text, panel.recording);
                        } else
                            panel.play();
                    }
                }
            }
        }
        Loader {
            id: viewer
            active: panel.watching
            anchors.fill: parent
            sourceComponent: Item {
                id: activeViewer
                focus: true
                readonly property bool isPlaying: player.playing
                property bool controlsShown: true
                readonly property bool keepControls: !player.hasVideo || !player.playing || panel.busy || panel.failed || panel.retryPending || !!panel.note || pillHover.hovered || streamVol.pressed
                function wakeControls() {
                    controlsShown = true;
                    if (!keepControls) hideControls.restart();
                }
                onKeepControlsChanged: {
                    if (keepControls) {
                        hideControls.stop();
                        controlsShown = true;
                    } else {
                        hideControls.restart();
                    }
                }
                function pausePlayback() { player.pause(); }
                function resumePlayback() { player.play(); }
                Timer {
                    id: hideControls
                    interval: 3200
                    running: !activeViewer.keepControls
                    onTriggered: if (!activeViewer.keepControls) activeViewer.controlsShown = false
                }
                Timer {
                    id: stall
                    interval: 12000
                    running: panel.wantPlayback && !panel.retryPending && !panel.failed &&
                             player.mediaStatus === MediaPlayer.StalledMedia
                    onTriggered: panel.queueRetry()
                }
                Timer {
                    id: stable
                    interval: 20000
                    running: panel.retries > 0 && panel.wantPlayback && !panel.retryPending &&
                             player.playing && player.mediaStatus === MediaPlayer.BufferedMedia
                    onTriggered: panel.retries = 0
                }
                function restart() {
                    player.source = "";
                    player.source = panel.address;
                    player.play();
                }
                Component.onCompleted: {
                    restart();
                    forceActiveFocus();
                }
                MediaPlayer {
                    id: player
                    objectName: "streamPlayer"
                    videoOutput: surface
                    audioOutput: AudioOutput {
                        muted: headless
                        device: mainSound.device
                        volume: r.auxiliaryVolume
                    }
                    onErrorOccurred: if (viewer.item === activeViewer) panel.queueRetry()
                    onMediaStatusChanged: {
                        if (viewer.item === activeViewer && mediaStatus === MediaPlayer.BufferedMedia && panel.wantPlayback && !panel.failed) {
                            reconnect.stop();
                            if (!panel.busy) panel.note = "";
                        }
                    }
                }
                VideoOutput {
                    id: surface
                    anchors.fill: parent
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton
                    onPositionChanged: activeViewer.wakeControls()
                    onPressed: activeViewer.wakeControls()
                }
                Caption {
                    visible: !player.hasVideo
                    anchors.centerIn: parent
                    horizontalAlignment: Text.AlignHCenter
                    width: parent.width * .8
                    font.pixelSize: 22
                    text: panel.liveShow?.now || panel.selected || "Live stream"
                }
                Caption {
                    visible: !player.hasVideo && !!panel.liveShow?.next
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: 34
                    horizontalAlignment: Text.AlignHCenter
                    width: parent.width * .8
                    opacity: .65
                    text: "Next  " + (panel.liveShow?.next || "")
                }
                Rectangle {
                    id: controlsPill
                    color: "#dc16171c"
                    border.width: 1
                    border.color: "#2bffffff"
                    radius: 24
                    width: controls.width + 24
                    height: 48
                    anchors.horizontalCenter: parent.horizontalCenter
                    anchors.bottom: parent.bottom
                    anchors.bottomMargin: 20
                    opacity: activeViewer.controlsShown ? 1 : 0
                    visible: opacity > 0
                    Behavior on opacity {
                        NumberAnimation { duration: r.lessMotion ? 0 : 180 }
                    }
                    HoverHandler { id: pillHover }
                    Row {
                        id: controls
                        anchors.centerIn: parent
                        spacing: 4
                        Btn {
                            text: "Back"
                            onClicked: panel.leave()
                        }
                        Btn {
                            objectName: "streamToggle"
                            text: panel.failed || panel.retryPending ? "Retry" : player.playing ? "Pause" : "Play"
                            onClicked: panel.togglePlayback()
                        }
                        Slider {
                            id: streamVol
                            width: 96
                            height: 28
                            padding: 0
                            value: Math.min(1, r.volumeSetting)
                            Accessible.name: "Stream volume"
                            anchors.verticalCenter: parent.verticalCenter
                            onMoved: r.volumeSetting = value
                            background: Rectangle {
                                y: (streamVol.height - 3) / 2
                                width: streamVol.width
                                height: 3
                                radius: 2
                                color: "#36ffffff"
                                Rectangle {
                                    width: streamVol.visualPosition * parent.width
                                    height: 3
                                    radius: 2
                                    color: "#f3efeb"
                                }
                            }
                            handle: Rectangle {
                                width: 12
                                height: 12
                                radius: 6
                                color: streamVol.pressed || streamVol.visualFocus ? "white" : "#f7f6f5"
                                x: streamVol.visualPosition * (streamVol.width - width)
                                y: (streamVol.height - height) / 2
                            }
                        }
                        Btn {
                            visible: panel.busy
                            text: panel.recording ? "Stop recording" : "Cancel download"
                            onClicked: streams.stop()
                        }
                    }
                    Rectangle {
                        visible: !!panel.note
                        anchors.bottom: parent.top
                        anchors.bottomMargin: 10
                        anchors.horizontalCenter: parent.horizontalCenter
                        color: "#cc14151b"
                        border.width: 1
                        border.color: "#22ffffff"
                        radius: 14
                        width: Math.min(activeViewer.width - 40, streamNote.implicitWidth + 24)
                        height: 28
                        Caption {
                            id: streamNote
                            anchors.centerIn: parent
                            width: Math.min(implicitWidth, parent.width - 24)
                            text: panel.note
                        }
                    }
                }
            }
        }
    }
}
