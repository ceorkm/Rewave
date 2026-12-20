import QtQuick
import QtQuick.Controls
import QtMultimedia

Popup {
    id: panel
    objectName: "sourcesPanel"
    property var queueRows: []
    property int currentIndex: -1
    property var clips: []
    property var pendingViews: []
    function openViews(urls) {
        if (!visible || section !== "Video grid" || urls.length < 4) return;
        mainDeck.pause();
        otherDeck.pause();
        note = "";
        clips = urls;
        pendingViews = [];
        running = true;
    }
    property bool grid: clips.length > 0
    property bool running: false
    property int soundIndex: -1
    property bool copying: false
    property bool imaging: false
    property var titles: []
    property bool pickingTitle: titles.length>0
    property real timeline: 0
    property real span: 0
    function finishAt(ms) {
        playAll(false);
        span = timeline = ms;
        seekAll(ms);
    }
    function seekAll(ms) {
        timeline = ms;
        for (let i=0; i<views.count; i++) {
            let d=views.itemAt(i).deck;
            if (d.seekable) d.position = Math.min(ms,d.duration);
        }
    }
    Timer {
        running: panel.visible && panel.grid && panel.running
        repeat:true; interval:400
        onTriggered:{
            let end=Infinity, clock=0;
            for (let i=0; i<views.count; i++) {
                let d=views.itemAt(i).deck;
                if (!d.hasVideo || !d.duration) continue;
                end=Math.min(end,d.duration);
                if (i===0) clock=d.position;
            }
            if (!isFinite(end)) return;
            panel.span=end;
            panel.timeline=clock;
            if (clock>=end) { panel.finishAt(end);return; }
            for(let i=1;i<views.count;i++){
                let d=views.itemAt(i).deck;
                if(d.playing && d.seekable && Math.abs(d.position-clock)>200) d.position=clock;
            }
        }
    }
    Connections {
        target: discImage
        function onListing(values){panel.titles=values;}
        function onStatus(text){panel.note=text;}
        function onStarted(){panel.imaging=true;}
        function onFinished(){panel.imaging=false;}
        function onLoaded(path){panel.close();}
    }
    readonly property bool converting: section === "Convert queue"
    readonly property bool queueAction: converting || section === "Transfer queue"
    property int preset: 0
    property bool compact: false
    property bool progress: false
    property var positions: ({})
    property string note: ""
    function resume(url) {
        let t = positions[url];
        if (t) delete positions[url];
        return t || studio.position(url);
    }
    function transfer() {
        let rows = queueRows.map((item,i) => ({
            url:item.url, music:!!item.music,
            position:converting || !progress ? 0 : i === currentIndex ? mainDeck.position : studio.position(item.url)
        }));
        if (converting) sources.convertQueue(rows, preset);
        else sources.transfer(rows, compact);
    }
    AudioOutput { id: gridAudio; muted:headless; volume:r.auxiliaryVolume; device:mainSound.device }
    function playerAt(i) { return views.itemAt(i).deck; }
    function frameCount() {
        let count = 0;
        for (let i=0; i<views.count; ++i) {
            let tile = views.itemAt(i);
            if (tile && tile.deck.position > 0 && tile.deck.hasVideo) count++;
        }
        return count;
    }
    function playAll(active) {
        if (active && span > 0 && timeline >= span) seekAll(0);
        running = active;
        for (let i=0; i<views.count; ++i) {
            let view = views.itemAt(i);
            if (view) active ? view.deck.play() : view.deck.pause();
        }
    }
    function resetGrid() {
        playAll(false);
        soundIndex = -1;
        clips = [];
    }
    onClosed: { pendingViews = []; resetGrid(); titles=[]; timeline=span=0; }
    onAboutToShow: note = ""
    property string section: "Video grid"
    readonly property bool busy: imaging || copying
    width: grid ? parent.width - 24 : Math.min(queueAction ? 366 : 332,parent.width - 24)
    height: grid ? parent.height - 24 : Math.min(parent.height - 24, statusArea.height + (pickingTitle ? 131 + 36*titles.length : queueAction ? 246 : (section === "Discs" ? 192 : 204) + (busy ? 50 : 0)))
    padding: grid ? 12 : 22
    x: (parent.width-width)/2
    y: (parent.height-height)/2
    modal: true
    focus: true
    closePolicy: copying || imaging ? Popup.NoAutoClose : Popup.CloseOnEscape | Popup.CloseOnPressOutside
    Overlay.modal: Rectangle { color: "#56000000" }
    background: PanelSurface { host: panel ; glass: !panel.grid }
    Connections {
        target: sources
        function onStatus(message) { panel.note = message; }
        function onStarted() { panel.copying = true; }
        function onFinished() { panel.copying = false; }
        function onRestored(values) { panel.positions = values; }
        function onAngles(urls, warning) {
            if (!panel.visible || panel.section !== "Video grid") return;
            if (warning) {
                panel.pendingViews = urls;
                panel.note = warning;
            } else panel.openViews(urls);
        }
    }
    component Caption: Text {
        color: "#faf9fb"
        textFormat: Text.PlainText
        font.pixelSize: 13
        elide: Text.ElideRight
    }
    contentItem: Item {
        Item {
            visible: !panel.grid
            anchors.fill: parent
            Caption {
                text: panel.pickingTitle ? "Choose title" : panel.section
                font.pixelSize: 18
                font.weight: 600
            }
            Btn {
                anchors.right: parent.right
                y: -6
                visible: !panel.busy
                hint: "Close"
                glyph: r.closeIcon
                sz: 16
                onClicked: panel.close()
            }
            Item {
                visible: panel.section === "Video grid"
                width: parent.width
                y: 41
                height: 108
                Grid {
                    anchors.horizontalCenter: parent.horizontalCenter
                    columns: 2
                    spacing: 3
                    Repeater {
                        model: 4
                        Rectangle {
                            required property int index
                            width: 54; height: 30; radius: 5
                            color: ["#45ffffff","#22ffffff","#22ffffff","#35ffffff"][index]
                        }
                    }
                }
                Btn {
                    y: 77
                    anchors.horizontalCenter: parent.horizontalCenter
                    objectName: "startGrid"
                    enabled: !panel.busy
                    text: panel.pendingViews.length ? "Open " + panel.pendingViews.length + " views" : "Choose 4–6 videos"
                    light: true
                    onClicked: if (panel.pendingViews.length) panel.openViews(panel.pendingViews); else sources.choose("grid")
                }
            }
            Column {
                visible: panel.section === "Discs" && !panel.pickingTitle
                y: 38
                width: parent.width
                enabled: !panel.busy
                Btn {
                    text: "Disc folder"
                    glyph: "M2 7V5H9L11 7H22V20H2Z M2 10H22"
                    rowStyle: true
                    width: parent.width
                    drill: true
                    onClicked: if (sources.choose("disc")) panel.close()
                }
                Btn {
                    text: "ISO image"
                    glyph: "M21 12A9 9 0 1 1 3 12A9 9 0 1 1 21 12 M15 12A3 3 0 1 1 9 12A3 3 0 1 1 15 12"
                    rowStyle: true
                    width: parent.width
                    drill: true
                    onClicked: discImage.pick()
                }
                Btn {
                    text: "Save CD tracks"
                    glyph: "M4 15V20H20V15 M12 3V15 M7 10L12 15L17 10"
                    shortcutText: "FLAC"
                    rowStyle: true
                    width: parent.width
                    onClicked: sources.choose("cd")
                }
            }
            Column {
                visible: panel.queueAction
                enabled: !panel.busy
                y: 29
                spacing: 13
                width: parent.width
                Caption {
                    opacity: .65
                    text: panel.queueRows.length === 1 ? "1 file" : panel.queueRows.length + " files"
                }
                Segments {
                    objectName: "transferFormat"
                    width: parent.width
                    labels: panel.converting ? ["720p", "1080p", "FLAC"] : ["Originals", "720p / AAC"]
                    selected: panel.converting ? panel.preset : panel.compact ? 1 : 0
                    onPicked: choice => {
                        if (panel.converting) panel.preset = choice;
                        else panel.compact = choice === 1;
                    }
                }
                Caption {
                    visible: panel.converting
                    width: parent.width
                    opacity: .74
                    wrapMode: Text.Wrap
                    text: panel.preset === 2 ? "First audio track only. Every file needs sound."
                        : "MP4 for video, AAC for music. First tracks only. Subtitles and chapters are omitted."
                }
                AbstractButton {
                    id: positionsToggle
                    objectName: "positions"
                    visible: !panel.converting
                    width: parent.width
                    height: 38
                    hoverEnabled: true
                    checkable: true
                    checked: panel.progress
                    Accessible.name: "Include playback positions"
                    onClicked: panel.progress = !panel.progress
                    background: Rectangle {
                        radius: 10
                        color: positionsToggle.hovered ? "#1cffffff" : "#0effffff"
                        border.width: positionsToggle.visualFocus ? 1 : 0
                        border.color: "#80ffffff"
                    }
                    contentItem: Item {
                        Caption {
                            anchors.left: parent.left
                            anchors.leftMargin: 12
                            anchors.right: toggleTrack.left
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            text: "Include playback positions"
                        }
                        Rectangle {
                            id: toggleTrack
                            anchors.right: parent.right
                            anchors.rightMargin: 10
                            anchors.verticalCenter: parent.verticalCenter
                            width: 34
                            height: 20
                            radius: 10
                            color: panel.progress ? "#f3efeb" : "#26ffffff"
                            border.width: panel.progress ? 0 : 1
                            border.color: "#30ffffff"
                            Rectangle {
                                width: 14
                                height: 14
                                radius: 7
                                anchors.verticalCenter: parent.verticalCenter
                                x: panel.progress ? 17 : 3
                                color: panel.progress ? "#171416" : "#d8ffffff"
                                Behavior on x {
                                    NumberAnimation { duration: r.lessMotion ? 0 : 120; easing.type: Easing.OutCubic }
                                }
                            }
                        }
                    }
                }
            }
            ListView {
                id: titleList
                visible: panel.pickingTitle
                enabled: !panel.busy
                model: panel.titles
                y: 38
                width: parent.width
                height: Math.max(36,parent.height - 87 - statusArea.height)
                clip: true
                ScrollBar.vertical: ScrollBar {}
                delegate: Btn {
                    required property string modelData
                    required property int index
                    text: modelData; width: titleList.width; rowStyle: true
                    glyph: "M6 4L19 12L6 20Z"
                    onClicked: discImage.select(index)
                }
            }
            Item {
                id: actions
                anchors.bottom: parent.bottom
                width: parent.width
                visible: panel.busy || panel.pickingTitle || panel.queueAction
                height: visible ? 36 : 0
                Btn {
                    visible: !panel.busy && !panel.converting
                    subtle: true
                    text: panel.pickingTitle ? "Back" : "Load positions"
                    onClicked: if (panel.pickingTitle) {panel.titles=[];panel.note=""} else sources.choose("progress")
                }
                Btn {
                    anchors.right: parent.right
                    light: true
                    visible: panel.busy || panel.queueAction
                    enabled: panel.busy || panel.queueRows.length > 0
                    objectName: "saveQueueCopies"
                    text: panel.busy ? "Cancel" : panel.converting ? "Save copies" : "Choose folder"
                    onClicked: panel.imaging ? discImage.cancel() : panel.copying ? sources.cancel() : panel.transfer()
                }
            }
            Caption {
                id: statusArea
                anchors.bottom: actions.top
                width: parent.width
                text: panel.note
                height: panel.note ? 60 : 0
                wrapMode: Text.Wrap
                maximumLineCount: 3
                opacity: .7
            }
        }
        Grid {
            id: tiles
            visible: panel.grid
            width: parent.width
            height: parent.height - 52
            columns: panel.clips.length > 4 ? 3 : 2
            spacing: 4
            Repeater {
                id: views
                model: panel.clips
                delegate: Rectangle {
                    required property string modelData
                    required property int index
                    property alias deck: player
                    width: Math.floor((tiles.width-(tiles.columns-1)*tiles.spacing)/tiles.columns)
                    height: Math.floor((tiles.height-tiles.spacing)/2)
                    color: "black"
                    VideoOutput { id: output; anchors.fill: parent }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: if (player.hasAudio) panel.soundIndex = panel.soundIndex===parent.index ? -1 : parent.index
                    }
                    Btn {
                        visible: player.hasAudio
                        x: 8; y: 8
                        hint: panel.soundIndex===parent.index ? "Mute this view" : "Listen to view "+(parent.index+1)
                        active: panel.soundIndex===parent.index
                        glyph: active ? "M3 9H7L12 5V19L7 15H3Z M16 8Q20 12 16 16M19 5Q25 12 19 19" : "M3 9H7L12 5V19L7 15H3Z M16 9L22 15M16 15L22 9"
                        onClicked: panel.soundIndex=active ? -1 : parent.index
                    }
                    MediaPlayer {
                        id: player
                        audioOutput: panel.soundIndex===index ? gridAudio : null
                        objectName: "angle" + index
                        videoOutput: output
                        source: modelData
                        autoPlay: true
                        onMediaStatusChanged: {
                            if (mediaStatus === MediaPlayer.EndOfMedia && panel.running) {
                                panel.finishAt(duration);
                            }
                        }
                    }
                    Caption {
                        anchors.centerIn: parent
                        visible: player.error !== MediaPlayer.NoError
                        text: "Couldn’t play this video"
                    }
                    Component.onDestruction: player.stop()
                }
            }
        }
        Row {
            visible: panel.grid
            anchors.bottom: parent.bottom
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 12
            Slider {
                id: gridSeek
                width: Math.min(420, panel.width - 192)
                height: 28
                padding: 0
                anchors.verticalCenter: parent.verticalCenter
                Accessible.name: "Seek all videos"
                from: 0; to: Math.max(1, panel.span)
                enabled: panel.span > 0
                value: panel.timeline
                onMoved: panel.timeline = value
                onPressedChanged: if (!pressed && panel.grid) panel.seekAll(value)
                background: Rectangle {
                    y: (gridSeek.height - 3) / 2
                    width: gridSeek.width
                    height: 3
                    radius: 2
                    color: "#29ffffff"
                    Rectangle {
                        width: gridSeek.visualPosition * parent.width
                        height: 3
                        radius: 2
                        color: "#f3efeb"
                    }
                }
                handle: Rectangle {
                    width: 12
                    height: 12
                    radius: 6
                    color: gridSeek.pressed || gridSeek.visualFocus ? "white" : "#f7f6f5"
                    x: gridSeek.visualPosition * (gridSeek.width - width)
                    y: (gridSeek.height - height) / 2
                }
            }
            Btn { hint: "Restart"; glyph: "M4 10A8 8 0 1 1 5 17 M4 4V10H10"; onClicked: {
                    for (let i=0; i<views.count; ++i) views.itemAt(i).deck.position = 0;
                    panel.playAll(true);
                } }
            Btn { hint: panel.running ? "Pause all" : "Play all"; glyph: panel.running ? r.pauseIcon : r.playIcon; filled: true; light: true; onClicked: panel.playAll(!panel.running) }
            Btn { hint: "Close grid"; glyph: r.closeIcon; onClicked: panel.close() }
        }
    }
}
