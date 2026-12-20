import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import QtMultimedia
import QtQuick.Effects
import QtQuick.Shapes

Rectangle {
    id: r
    width: 1160
    height: 720
    color: "#0e0d10"
    focus: true
    property bool macTitle: Qt.platform.os === "osx" && !full
    property int inset: macTitle ? 86 : 0
    readonly property bool videoPip: mini && !music
    readonly property bool pipControlsVisible: videoPip && ((windowHover.hovered && awake) || options.visible || tools.visible || stageMenu.visible)
    readonly property bool extraPanel: appearancePanel.visible || sizePanel.visible || mixPanel.visible || trackPanel.visible || favouritesPanel.visible || podcastPanel.visible || studyPanel.visible || captions.visible || rangePanel.visible || joinPanel.visible || shortcutPanel.visible || volumePanel.visible || equalizer.visible || matchPanel.visible || collectionPanel.visible || markersPanel.visible || sharingPanel.visible || continuousPanel.visible || looksPanel.visible || lookupPanel.visible || sourcesPanel.visible || streamsPanel.visible || capturePanel.visible || batchPanel.visible || infoPanel.visible || choiceMenu.visible || chapterMenu.visible || closeConfirm.visible
    property bool showButtons: videoPip ? pipControlsVisible : (idx < 0 || !!error || !!edit || music || awake || (!mainDeck.playing && !reversing) || options.visible || tools.visible || stageMenu.visible || compareMenu.visible || exportPair.visible || mixMenu.visible || !!remainingSide || lyrics)
    onShowButtonsChanged: studio.buttons(showButtons)
    property string layoutMode: "Split"
    property string inspectedSide: ""
    property bool swapped: false
    property bool linkZoom: true
    PairZoom { id: zoomA; output: video; objectName: "zoomA" }
    PairZoom { id: zoomB; output: videoB; objectName: "zoomB" }
    function resetZoom() {
        zoomA.reset();
        zoomB.reset();
    }
    readonly property bool separateViews: compare && (layoutMode === "Split" || layoutMode === "Stack")
    onLayoutModeChanged: {
        pairClick.stop();
        inspectedSide = "";
    }
    property real blend: .5
    property bool mini: false
    property string videoControls: studio.videoControls()
    readonly property var controlChoices: ["Full", "Compact", "Minimal"]
    readonly property bool minimalVideo: !music && !compare && videoControls === "Minimal"
    readonly property bool inlineVideo: minimalVideo || videoControls === "Compact" || mini || screen.width < 500
    property bool remember: studio.remembers()
    property var cuts: []
    property var removed: null
    property var bag: []
    property var heard: new Set()
    onShuffleChanged: {
        heard = new Set();
        bag = [];
        if (shuffle && idx >= 0)
            heard.add(track.url);
    }
    property real inPoint: -1
    property real outPoint: -1
    property bool savedSubtitles: false
    property double lineDelay: 0
    property double secondDelay: 0
    property double cueRate: 1
    property var syncPoint: null
    property bool repeatQueue: false
    property bool joinedPreview: false
    property int rotationDegrees: 0
    property bool fill: false
    property bool mirror: false
    property bool lessMotion: false
    property bool waves: false
    readonly property bool waveMode: waves && !extraPanel && music && !lessMotion && !mini && !lyrics && !edit && !queue && !error && !compare
    readonly property bool waveActive: waveMode && (headless || (windowView.visible && windowView.visibility !== Window.Minimized))
    onWaveActiveChanged: waveform.enable(waveActive)
    property var envelope: []
    Connections {
        target: waveform
        function onUpdated(values) { envelope = values; }
    }
    property var pendingSound: ({})
    property string pendingEffect: ""
    property string albumColor: ""
    property string effect: "Original"
    property string tab: "Playback"
    property var tabs: ["Playback", "Picture", "Sound", "Queue", "Words", "Save", "Connect"]
    property var pages: ({
            Connect: ["Share on Wi-Fi", "Capture", "Open stream", "Podcasts", "Video grid", "Discs", "Transfer queue" ],
            Playback: ["Start over", "Tracks", "Play backwards", "Bookmarks", "File info", "Chapters", "Skip intro and credits", "Compare openings", "Compare endings", "Skip quiet gaps", "Undo last skip", "Stop skipping", "Full", "Compact", "Minimal", "Mini player", "Repeat current", "Sleep in 15 minutes", "Sleep in 30 minutes", "Cancel sleep", "Remember positions", "Export history", "Clear history", "Clear cache", "Keyboard shortcuts", "Reduce motion"],
            Picture: ["Display and effects", "Fit", "Fill", "Rotate right", "Mirror", "Original picture", "Compare videos", "Save denoised copy", "Save stabilized copy", "Save brighter copy", "Save 2× enlargement", "Save smooth 60 fps", "Save left eye", "Save right eye", "Save top eye", "Save bottom eye", "Save 360° front", "Save 360° left", "Save 360° right"],
            Sound: ["Continuous listening", "Audio output", "Match volume", "Waveform", "Original", "Auto bass", "Clear voices", "Reduce vocals", "Save backing track", "Night", "Volume lift", "Bright", "Equalizer"],
            Queue: ["Show queue", "Appearance", "Favourites", "Smart playlist", "Edit song tags", "Add folder", "Save playlist", "Sort by title", "Sort by duration", "Shuffle", "Repeat queue", "Undo removal"],
            Words: ["Find subtitles", "Caption style", "Load text", "Choose encoding", "Export caption files", "Read embedded subtitles", "Add second captions", "Remove second captions", "Remember subtitles", "Forget subtitles", "Clear timing anchor", "Edit line", "Undo text change", "Copy timestamps", "Save selection as SRT", "Save second SRT", "Earlier by 0.1 s", "Later by 0.1 s", "Repeat sentence", "Study card", "Clip sentence", "Save TXT", "Save SRT", "Save VTT", "Save CSV", "Transcribe offline"],
            Save: ["Clip a moment", "Cut out sections", "Crop", "Save frame", "Copy frame", "Save frame range", "Contact sheet", "Save GIF", "Extract audio", "Rotate copy", "Mirror copy", "Silent copy", "Join videos", "Mix in audio", "Replace audio", "Smaller MP4", "Fit to size", "Convert queue", "Copy streams to MKV", "Recover playable copy", "Save WAV", "Play last copy"]
        })
    property real volumeSetting: .55
    property real volumeBeforeMute: .55
    property bool swappingSound: false
    property string outputKey: ""
    property var outputLevels: ({})
    property var levelInfo: ({
            mode: "Off",
            busy: "",
            db: 0
        })
    property real transitionDb: levelInfo.db
    Behavior on transitionDb {
        enabled: mainDeck.playing && levelInfo.mode !== "Off" && music
        NumberAnimation {
            duration: 145
        }
    }
    function volumeToSlider(v) {
        const clamped = Math.max(0, Math.min(3, v));
        return clamped <= 1 ? clamped * .6 : .6 + (clamped - 1) * .2;
    }
    function sliderToVolume(p, snap) {
        const clamped = Math.max(0, Math.min(1, p));
        if (snap && Math.abs(clamped - .6) <= .025)
            return 1;
        return clamped <= .6 ? clamped / .6 : 1 + (clamped - .6) / .2;
    }
    function boostDb(v) {
        if (v <= 1) return 0;
        const t = Math.min(3, v) - 1;
        return 15 * t - 3 * t * t;
    }
    function boostLinear(v) {
        if (v <= 0) return 0;
        if (v <= 1) return v;
        return Math.pow(10, boostDb(v) / 20);
    }
    function boostColor(v) {
        if (v <= 1.0001) return "white";
        const t = Math.max(0, Math.min(1, (v - 1) / 2));
        return Qt.rgba(1.0, (179 + (94 - 179) * t) / 255, (71 + (87 - 71) * t) / 255, 1);
    }
    function adjustVolumeStep(delta) {
        if (!delta) return;
        if (delta > 0) {
            if (volumeSetting < 1 && volumeSetting + delta > 1)
                volumeSetting = 1;
            else
                volumeSetting = Math.min(3, volumeSetting + (volumeSetting >= 1 ? delta * 2 : delta));
        } else {
            if (volumeSetting > 1) {
                const next = volumeSetting + delta * 2;
                volumeSetting = next < 1 ? Math.max(0, 1 + (next - 1) / 2) : next;
            } else {
                volumeSetting = Math.max(0, volumeSetting + delta);
            }
        }
    }
    function resetBoostSafety() {
        if (volumeSetting > 1)
            volumeSetting = 1;
        if (volumeBeforeMute > 1)
            volumeBeforeMute = 1;
        for (let k in outputLevels) {
            if (outputLevels[k].volume > 1)
                outputLevels[k].volume = 1;
            if (outputLevels[k].previous > 1)
                outputLevels[k].previous = 1;
        }
    }
    readonly property real effectiveDb: volumeSetting > 0
        ? (volumeSetting <= 1 ? Math.min(transitionDb, -20 * Math.log(volumeSetting) / Math.LN10) : transitionDb)
        : 0
    readonly property real outputVolume: Math.min(1, Math.min(1, volumeSetting) * Math.pow(10, effectiveDb / 20))
    readonly property bool boostActive: volumeSetting > 1.0001 && (!compare || gainA > 0)
    readonly property real boostGain: boostActive
        ? sleepGain * boostLinear(volumeSetting) * (compare ? gainA : Math.pow(10, effectiveDb / 20))
        : 0
    onBoostActiveChanged: booster.configure(boostActive, boostGain)
    onBoostGainChanged: if (boostActive) booster.configure(true, boostGain)
    function muteToggle() {
        if (volumeSetting > 0) {
            volumeBeforeMute = volumeSetting;
            volumeSetting = 0;
        } else
            volumeSetting = volumeBeforeMute;
    }
    function changeOutput(key) {
        if (key === outputKey)
            return;
        outputLevels[outputKey] = {
            volume: volumeSetting,
            previous: volumeBeforeMute
        };
        outputKey = key;
        let saved = outputLevels[key];
        volumeBeforeMute = saved?.volume || saved?.previous || .55;
        if (volumeSetting > 0)
            volumeSetting = saved?.volume ?? Math.min(volumeSetting, .55);
    }
    CollectionPanel { id: collectionPanel }
    Markers { id: markersPanel }
    property bool rangeSaving: false
    property bool rangeCrop: false
    property string rangeFormat: "PNG"
    property string savingSource: ""
    Connections {
        target: markers
        function onNotice(value) {
            if (!markersPanel.visible)
                toast(value);
        }
        function onSaved(path) {
            if (rangeSaving && edit === "Frames" && original === savingSource)
                closeEdit();
        }
        function onFinished() { rangeSaving = false; }
    }
    Sources { id: sourcesPanel; queueRows: r.list; currentIndex: r.idx }
    Streams { id: streamsPanel }
    MixPanel { id: mixPanel }
    TrackPanel { id: trackPanel }
    Favourites { id: favouritesPanel }
    Podcasts { id: podcastPanel }
    Capture { id: capturePanel }
    Sharing { id: sharingPanel }
    Looks { id: looksPanel }
    Lookup { id: lookupPanel }
    Continuous { id: continuousPanel }
    Btn {
        visible: !!sharingPanel.link && !sharingPanel.visible
        z: 24
        anchors.horizontalCenter: parent.horizontalCenter
        y: 48
        light: true
        text: "Stop sharing"
        onClicked: sharing.stop()
    }
    property var keyBindings: keyMap.current()
    function keyLabel(action) { return keyMap.display(keyBindings[action]); }
    StudyPanel { id: studyPanel; onExported: message => r.toast(message) }
    CaptionStyle { id: captions }
    ShortcutPanel {
        id: shortcutPanel
        bindings: r.keyBindings
        onSaved: updated => r.keyBindings = updated
    }
    Popup {
        id: sizePanel
        objectName: "sizePanel"
        width: 356
        height: 212
        anchors.centerIn: parent
        modal: true
        focus: true
        padding: 20
        Overlay.modal: Rectangle { color: "#56000000" }
        background: PanelSurface { host: sizePanel }
        property alias targetMB: sizeInput.text
        property var estimate: ({})
        function refresh() {
            estimate = sizeInput.acceptableInput ? desk.estimateSize(Number(targetMB)) : {};
        }
        onAboutToShow: refresh()
        onOpened: { sizeInput.forceActiveFocus(); sizeInput.selectAll() }
        Connections {
            target: r
            function onOriginalChanged() { if (sizePanel.visible) sizePanel.close() }
        }
        contentItem: Column {
            spacing: 12
            Row {
                width: parent.width
                LabelText { width: parent.width - 36; anchors.verticalCenter: parent.verticalCenter; text: "Fit to size"; font.pixelSize: 17; font.weight: 600 }
                Btn { glyph: r.closeIcon; hint: "Cancel"; onClicked: sizePanel.close() }
            }
            Row {
                spacing: 10
                TextField {
                    id: sizeInput
                    width: 76; height: 34
                    text: "25"
                    color: "white"
                    horizontalAlignment: TextInput.AlignHCenter
                    validator: IntValidator { bottom: 1; top: 9999 }
                    maximumLength: 4
                    Accessible.name: "Maximum size in megabytes"
                    background: Rectangle { radius: 9; color: "#18ffffff"; border.color: "#22ffffff" }
                    onTextChanged: if (sizePanel.visible) sizePanel.refresh()
                    onAccepted: if (saveSized.enabled) saveSized.click()
                }
                LabelText { text: "MB"; anchors.verticalCenter: parent.verticalCenter }
                LabelText { anchors.verticalCenter: parent.verticalCenter; opacity: .75; text: sizePanel.estimate.quality ? "~ " + sizePanel.estimate.quality + " quality" : "Check size" }
            }
            LabelText { text: "Selected video and audio only. No subtitles."; font.pixelSize: 13; opacity: .76 }
            Btn {
                id: saveSized
                objectName: "saveSized"
                anchors.right: parent.right
                light: true
                text: "Save MP4"
                enabled: !!sizePanel.estimate.limit && !r.busy
                onClicked: { sizePanel.close(); desk.fitSize(Number(sizeInput.text)) }
            }
        }
    }
    JoinPanel { id: joinPanel }
    CaptionExport { id: batchPanel }
    FileInfo {
        id: infoPanel
        sourceFile: r.original
        artwork: r.cover
    }
    Shortcut {
        sequence: r.keyBindings["File info"]
        objectName: "shortcutFile info"
        enabled: !extraPanel && idx >= 0 && !lineEditor.visible && !mini && !infoPanel.visible
        onActivated: {
            options.close();
            tools.close();
            infoPanel.open();
        }
    }
    Loudness {
        id: volumePanel
        songs: r.list
        current: r.original
        reading: levelInfo
        applied: effectiveDb
    }
    Connections {
        target: loudness
        function onChanged(state) {
            levelInfo = state;
        }
    }
    Binding {
        target: mainSound
        property: "volume"
        value: sleepGain * (compare ? Math.min(1, volumeSetting) * gainA : outputVolume)
    }
    Binding {
        target: otherSound
        property: "volume"
        value: sleepGain * Math.min(1, volumeSetting) * (compare ? gainB : 1)
    }
    Equalizer {
        id: equalizer
        available: music && !bassPending
        onApplySettings: values => {
            pendingSound = values;
            pendingEffect = "Equalizer";
            bassPending = true;
            desk.request("EQ", 0);
        }
    }
    property bool skipping: false
    property bool fastGaps: false
    property real normalRate: 0
    readonly property real selectedRate: normalRate || mainDeck.playbackRate
    readonly property bool allowGaps: skipping && mainDeck.playing && !edit && !compare && pointB <= 0 && mainDeck.seekable
    onAllowGapsChanged: if (!allowGaps) restoreRate()
    function restoreRate() {
        if (!normalRate) return;
        mainDeck.playbackRate = normalRate;
        normalRate = 0;
    }
    function setRate(rate) {
        if (normalRate) normalRate = rate;
        otherDeck.playbackRate = rate;
        mainDeck.playbackRate = normalRate ? Math.min(4, rate * 2) : rate;
    }
    property int introStart: -1
    property int introEnd: -1
    property double introReturn: -1
    function previewIntro(end) {
        if (introStart < 0) return;
        if (introReturn < 0) introReturn = pos;
        mainDeck.pause();
        seek(end ? introEnd : introStart);
    }
    function finishIntro(accept) {
        const back = introReturn;
        if (accept) listening.acceptOpening();
        else listening.dismissOpening();
        if (back >= 0) seek(back);
    }
    property bool pickingOutput: false
    property string encodedFile: ""
    Connections {
        target: listening
        function onSuggestion(start, end) {
            introStart = start;
            introEnd = end;
            introReturn = -1;
        }
        function onOutputLost() {
            reversing = false;
            mainDeck.pause();
            otherDeck.pause();
        }
        function onOutputsUpdated(rows) {
            if (choiceMenu.visible && pickingOutput)
                choiceView.model = rows;
        }
        function onOutputSelected(key) {
            changeOutput(key);
        }
        function onChanged(enabled) {
            skipping = enabled;
        }
        function onNotice(message) {
            toast(message);
        }
        function onAvailable(rows) {
            pickingOutput = true;
            choiceView.model = rows;
            choiceMenu.open();
        }
    }
    Popup {
        id: choiceMenu
        objectName: "choiceMenu"
        onClosed: encodedFile = ""
        width: Math.min(414, r.width - 18)
        height: Math.min(385, r.height - 24, (encodedFile || pickingOutput ? 76 : 122) + Math.max(1, choiceView.count) * 36)
        x: (r.width - width) / 2
        y: (r.height - height) / 2
        padding: 15
        modal: true
        focus: true
        Overlay.modal: Rectangle { color: "#56000000" }
        background: PanelSurface { host: choiceMenu; radius: 22 }
        contentItem: ListView {
            id: choiceView
            clip: true
            ScrollBar.vertical: ScrollBar {}
            header: Column {
                width: choiceView.width
                height: encodedFile || pickingOutput ? 42 : 88
                Item {
                    width: parent.width
                    height: 42
                    LabelText {
                        text: encodedFile ? "Text encoding" : pickingOutput ? "Audio output" : "Quiet gaps"
                        anchors.verticalCenter: parent.verticalCenter
                        x: 12
                        width: parent.width - 52
                        font.pixelSize: 18
                        font.weight: 600
                    }
                    Btn {
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        glyph: r.closeIcon
                        sz: 16
                        hint: "Close"
                        onClicked: choiceMenu.close()
                    }
                }
                Segments {
                    visible: !encodedFile && !pickingOutput
                    width: parent.width
                    labels: ["Skip", "Speed up"]
                    selected: fastGaps ? 1 : 0
                    onPicked: choice => fastGaps = choice === 1
                }
            }
            delegate: Btn {
                required property var modelData
                width: choiceView.width
                rowStyle: true
                text: modelData.title
                shortcutText: pickingOutput ? (modelData.key === outputKey ? "✓" : "") : modelData.hint
                onClicked: {
                    if (encodedFile) desk.load(encodedFile, false, modelData.codec);
                    else if (pickingOutput)
                        listening.choose(modelData.key);
                    else
                        listening.quiet(modelData.db, fastGaps);
                    choiceMenu.close();
                }
            }
        }
    }
    Popup {
        id: chapterMenu
        objectName: "chapterMenu"
        focus: true
        onOpened: chapterView.forceActiveFocus()
        onClosed: chapterView.model = []
        width: Math.min(414, r.width - 18)
        height: Math.min(385, r.height - 24, 76 + Math.max(1, chapterView.count) * 36)
        x: (r.width - width) / 2
        y: (r.height - height) / 2
        padding: 15
        modal: true
        Overlay.modal: Rectangle { color: "#56000000" }
        background: PanelSurface { host: chapterMenu; radius: 22 }
        contentItem: ListView {
            id: chapterView
            objectName: "chapterList"
            keyNavigationEnabled: true
            Keys.onReturnPressed: activateChapter()
            Keys.onEnterPressed: activateChapter()
            function activateChapter() {
                if (currentIndex < 0 || currentIndex >= count) return;
                r.seek(model[currentIndex].t);
                chapterMenu.close();
            }
            clip: true
            ScrollBar.vertical: ScrollBar {}
            header: Item {
                width: chapterView.width
                height: 42
                LabelText {
                    text: cueTracks.length ? "Album tracks" : "Chapters"
                    anchors.verticalCenter: parent.verticalCenter
                    x: 12
                    width: parent.width - 52
                    font.pixelSize: 18
                    font.weight: 600
                }
                Btn {
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    glyph: r.closeIcon
                    sz: 16
                    hint: "Close"
                    onClicked: chapterMenu.close()
                }
            }
            delegate: Btn {
                required property var modelData
                required property int index
                active: ListView.isCurrentItem
                width: chapterView.width
                rowStyle: true
                text: modelData.title
                shortcutText: clock(modelData.t)
                onClicked: {
                    chapterView.currentIndex = index;
                    chapterView.activateChapter();
                }
            }
        }
    }
    function askClose() {
        closeConfirm.open();
    }
    Popup {
        id: closeConfirm
        objectName: "closeConfirm"
        width: Math.min(390, r.width - 16)
        height: 144
        x: (r.width - width) / 2
        y: (r.height - height) / 2
        modal: true
        focus: true
        padding: 21
        Overlay.modal: Rectangle { color: "#56000000" }
        background: PanelSurface { host: closeConfirm; radius: 22 }
        contentItem: Column {
            spacing: 12
            LabelText {
                text: "An export is still running"
                font.pixelSize: 18
                font.weight: 600
            }
            LabelText {
                text: "Close Rewave when the copy is ready?"
                opacity: .7
            }
            Row {
                spacing: 6
                Btn {
                    text: "Stay"
                    subtle: true
                    onClicked: closeConfirm.close()
                }
                Btn {
                    text: "Cancel export"
                    subtle: true
                    onClicked: {
                        closeConfirm.close();
                        desk.closeAfter(true);
                    }
                }
                Btn {
                    text: "Finish and close"
                    light: true
                    onClicked: {
                        closeConfirm.close();
                        desk.closeAfter(false);
                    }
                }
            }
        }
    }
    function miniMode() {
        if (!mini) {
            queue = false;
            lyrics = false;
            closeEdit();
            stopCompare();
            options.close();
            stageMenu.close();
            if (full)
                windowView.showNormal();
        }
        note = "";
        mini = !mini;
        if (mini && !music) {
            fade.stop();
            awake = false;
        } else {
            wake();
        }
        studio.mini(mini);
    }
    function command(t) {
        if (t === "Appearance") return appearancePanel.open();
        if (controlChoices.includes(t)) {
            videoControls = t;
            if (!studio.saveVideoControls(t)) toast("Couldn’t remember the layout");
            wake();
            return;
        }
        if (t === "Play backwards") {
            if (reversing) {
                reversing = false;
                return;
            }
            if (!mainDeck.hasVideo || !mainDeck.seekable || compare || edit || !mainDeck.source.toString().startsWith("file:")) {
                toast("Choose a local video outside Compare or Edit");
                return;
            }
            mainDeck.pause();
            frameSteps.cancel();
            reverseStep = Math.max(16, Math.min(1000, desk.frameTime()));
            reverseInterval = Math.round(reverseStep);
            reversing = true;
            toast("Playing backwards · Space to pause");
            if (pos <= 0)
                mainDeck.position = Math.max(0, dur - 1);
            reverseTick.restart();
            return;
        }
        if (t === "Smart playlist" || t === "Edit song tags") {
            collectionPanel.editing = t === "Edit song tags";
            collectionPanel.open();
            return;
        }
        if (t === "Bookmarks" || t === "Contact sheet") {
            if (rangeSaving) return toast("Finish saving frames first");
            markersPanel.mode = t === "Bookmarks" ? "List" : "Overview";
            markersPanel.open();
            return;
        }
        if (t === "Save backing track") {
            if (!music)
                return toast("Choose a song first");
            desk.save("Backing", 0, dur, 0, 0, 1, 1);
            return;
        }
        if (t === "Continuous listening") {
            if (!music)
                return toast("Choose a song first");
            continuousPanel.open();
            return;
        }
        if (t === "Choose encoding") {
            encodedFile = desk.pick("Load text");
            if (!encodedFile) return;
            pickingOutput = false;
            choiceView.model = [
                ["Automatic", "auto"], ["Western", "cp1252"], ["Cyrillic", "cp1251"],
                ["Arabic", "cp1256"], ["Greek", "iso8859_7"], ["Japanese", "shift_jis"],
                ["Simplified Chinese", "gb18030"], ["Traditional Chinese", "big5"],
                ["Korean", "euc_kr"]
            ].map(pair => ({title: pair[0], codec: pair[1], hint: pair[1]}));
            choiceMenu.open();
            return;
        }
        if (t === "Study card") {
            const span = chosenSpan();
            if (!span || span[1]-span[0] > 60000) return toast("Select up to a minute of timed text");
            if (!original.startsWith("file:")) return toast("Choose a local file");
            mainDeck.pause();
            if (compare && linked) otherDeck.pause();
            studyPanel.prepare({
                url: original, text: transcriptRows.slice(firstLine,lastLine+1).map(row => row.line).join("\n"),
                start: span[0], end: span[1], sound: mainDeck.activeAudioTrack,
                still: music ? -1 : mainDeck.activeVideoTrack
            });
            return;
        }
        if (t === "Caption style") { captions.open(); return; }
        if (t === "Find subtitles") { lookupPanel.open(); return; }
        if (t === "Display and effects") { looksPanel.open(); return; }
        if (t === "Share on Wi-Fi") { sharingPanel.open(); return; }
        if (t === "Capture") { capturePanel.open(); return; }
        if (t === "Tracks") { trackPanel.showTracks(false); return; }
        if (t === "Favourites") { favouritesPanel.open(); return; }
        if (t === "Podcasts") { podcastPanel.open(); return; }
        if (t === "Open stream") { streamsPanel.open(); return; }
        if (["Video grid", "Discs", "Transfer queue", "Convert queue"].includes(t)) {
            sourcesPanel.section = t;
            sourcesPanel.open();
            return;
        }
        if (t === "Export caption files") {
            batchPanel.open();
            return;
        }
        if (t === "Mix in audio" || t === "Replace audio") {
            if (music || !mainDeck.hasVideo) return toast("Choose a video first");
            if (t === "Mix in audio" && mainDeck.activeAudioTrack < 0)
                return toast("Use Replace audio for a silent video");
            mixPanel.begin(desk.pick("Choose audio"), t === "Mix in audio");
            return;
        }
        if (t === "Join videos" || t === "Join another video") {
            if (!mainDeck.hasVideo || !original)
                return toast("Choose a video first");
            joinPanel.begin(track.title, original);
            return;
        }
        if (t === "Keyboard shortcuts") {
            shortcutPanel.open();
            return;
        }
        if (t === "File info") {
            infoPanel.open();
            return;
        }
        let effectMap = {
            "Clear voices": "Voice",
            "Reduce vocals": "Backing",
            "Auto bass": "enhanced",
            "Night": "Night",
            "Volume lift": "Lift",
            "Bright": "Treble"
        };
        let edits = {
            "Clip a moment": "Clip",
            "Cut out sections": "Cut",
            "Crop": "Crop",
            "Save frame range": "Frames",
            "Save GIF": "GIF"
        };
        let outputs = {
            "Save denoised copy": "Denoise",
            "Save stabilized copy": "Stabilize",
            "Save brighter copy": "Brighten",
            "Save 2× enlargement": "Upscale",
            "Save smooth 60 fps": "Smooth",
            "Save left eye": "Left eye",
            "Save right eye": "Right eye",
            "Save top eye": "Top eye",
            "Save bottom eye": "Bottom eye",
            "Save 360° front": "Front",
            "Save 360° left": "Look left",
            "Save 360° right": "Look right",
            "Save frame": "Frame",
            "Extract audio": "Audio",
            "Rotate copy": "Rotate",
            "Mirror copy": "Mirror",
            "Silent copy": "Mute",
            "Smaller MP4": "Convert",
            "Copy streams to MKV": "Repack",
            "Save WAV": "Wave"
        };
        if (t === "Copy frame") {
            if (music || idx < 0 || error) return toast("Pause on a video frame to copy");
            desk.copyFrame();
            return;
        }
        if (t === "Fit to size") {
            if (music || !dur || !original.startsWith("file:")) return toast("Choose a local video");
            sizePanel.open();
            return;
        }
        if (t === "Recover playable copy") {
            if (!busy) desk.save("Recover", 0, mainDeck.duration, 0, 0, 1, 1);
            return;
        }
        if (t === "Audio output")
            return listening.devicesList();
        if (t === "Compare openings" || t === "Compare endings")
            return listening.matchEpisode(desk.pick("Choose another episode"), t === "Compare endings");
        if (t === "Skip intro and credits")
            return desk.chapters(true);
        if (t === "Stop skipping")
            return listening.reset();
        if (t === "Undo last skip") {
            let back = listening.undo();
            if (back >= 0)
                seek(back);
            return;
        }
        if (t === "Skip quiet gaps") {
            pickingOutput = false;
            choiceView.model = [
                {
                    title: "Only silence",
                    db: -55,
                    hint: "−55 dB"
                },
                {
                    title: "Normal",
                    db: -45,
                    hint: "−45 dB"
                },
                {
                    title: "Background noise",
                    db: -35,
                    hint: "−35 dB"
                }
            ];
            choiceMenu.open();
            return;
        }
        if (t === "Chapters") {
            if (cueTracks.length) showChapters(cueTracks);
            else desk.chapters();
            return;
        }
        if (t === "Play last copy") {
            queue = false;
            desk.playCopy();
            return;
        }
        if (t === "Waveform") {
            if (lessMotion)
                return toast("Turn off Reduce motion to show the waveform");
            waves = !waves;
            if (waves) {
                lyrics = false;
                queue = false;
            }
            return;
        }
        if (t === "Match volume") {
            if (!music)
                return toast("Choose a song first");
            volumePanel.open();
            return;
        }
        if (t === "Equalizer") {
            if (!music)
                return toast("Choose a song first");
            equalizer.open();
            return;
        }
        if (effectMap[t]) {
            if (!music)
                return toast("Choose a song first");
            if (bassPending)
                return toast("Applying sound preset…");
            pendingEffect = t;
            bassPending = true;
            desk.request(effectMap[t], 0);
        } else if (edits[t]) {
            if (music && ["Crop", "Save GIF", "Save frame range"].includes(t))
                return toast("Choose a video first");
            tool(edits[t]);
        } else if (outputs[t]) {
            if (music && !["Extract audio", "Save WAV", "Copy streams to MKV"].includes(t))
                return toast("Choose a video first");
            desk.save(outputs[t], t === "Save frame" ? pos : 0, dur, 0, 0, 1, 1);
        } else if (t === "Original") {
            loudness.choose("Off");
            desk.cancelSound();
            bassPending = false;
            pendingEffect = "";
            if (bass)
                changeSound(original, false);
            effect = t;
        } else if (t === "Start over")
            seek(0);
        else if (t === "Repeat current") {
            loop = !loop;
            toast(loop ? "Repeat on" : "Repeat off");
        } else if (t === "Mini player" || t === "Picture-in-Picture")
            miniMode();
        else if (t.startsWith("Sleep in")) {
            setSleep(parseInt(t.split(" ")[2]) * 60000);
            toast(t);
        } else if (t === "Cancel sleep") {
            setSleep(0);
            toast("Sleep timer off");
        } else if (t === "Remember positions") {
            remember = !remember;
            studio.remember(remember);
            if (!sessionMarkers && idx >= 0) {
                if (remember) privateMarks = marks;
                marks = remember ? studio.bookmarks(original) : privateMarks;
            }
            toast(remember ? "Resume on" : "Resume off");
        } else if (t === "Export history") {
            if (idx >= 0 && dur > 0)
                studio.store(original, pos, dur);
            studio.exportHistory();
        } else if (t === "Clear history") {
            studio.forget();
            privateMarks = [];
            if (!sessionMarkers) marks = [];
            savedSubtitles = false;
        } else if (t === "Clear cache") {
            studio.clearCache();
        } else if (t === "Reduce motion") {
            lessMotion = !lessMotion;
            toast(lessMotion ? "Reduced motion" : "Motion on");
        } else if (t === "Fit" || t === "Fill") {
            if (music || !mainDeck.hasVideo)
                return toast("Choose a video first");
            resetZoom();
            fill = t === "Fill";
        } else if (t === "Rotate right") {
            if (music || !mainDeck.hasVideo)
                return toast("Choose a video first");
            rotationDegrees = (rotationDegrees + 90) % 360;
        } else if (t === "Mirror") {
            if (music || !mainDeck.hasVideo)
                return toast("Choose a video first");
            mirror = !mirror;
        } else if (t === "Original picture") {
            if (music)
                return toast("Choose a video first");
            resetZoom();
            looksPanel.reset();
            rotationDegrees = 0;
            fill = false;
            mirror = false;
        } else if (t === "Compare videos") {
            if (music || !mainDeck.hasVideo)
                return toast("Choose a video first");
            second(desk.pick("Compare videos"));
        } else if (t === "Show queue")
            queue = true;
        else if (t === "Add folder") {
            queue = true;
            studio.folder();
        } else if (t === "Save playlist")
            studio.write("m3u8", "Rewave queue", list, 0, 0);
        else if (t.startsWith("Sort")) {
            let order = list.map((_, i) => i), current = idx;
            if (t.endsWith("title"))
                order = studio.titleOrder(list.map(row => row.sortTitle || row.title));
            else
                order.sort((a, b) => (list[a].duration || 0) - (list[b].duration || 0));
            list = order.map(i => list[i]);
            idx = order.indexOf(current);
            bag = [];
            queue = true;
        } else if (t === "Shuffle") {
            shuffle = !shuffle;
            bag = [];
            toast(shuffle ? "Shuffle on" : "Shuffle off");
        } else if (t === "Repeat queue") {
            repeatQueue = !repeatQueue;
            toast(repeatQueue ? "Repeat queue on" : "Repeat queue off");
        } else if (t === "Undo removal") {
            if (removed) {
                let q = list.slice(), current = idx;
                q.splice(removed.n, 0, removed.row);
                list = q;
                bag = [];
                idx = current + (removed.n <= current ? 1 : 0);
                removed = null;
                queue = true;
            }
        } else if (t === "Remember subtitles") {
            if (desk.rememberCaptions(original, secondLines.length > 0, lineDelay, cueRate, secondDelay)) {
                savedSubtitles = true;
                toast("Subtitle files and timing saved");
            } else toast("Load local subtitle files first");
        } else if (t === "Forget subtitles") {
            if (desk.forgetCaptions(original)) {
                savedSubtitles = false;
                toast("Subtitle link removed");
            } else toast("Couldn’t remove the subtitle link");
        } else if (t === "Load text") {
            let u = desk.pick("Load text");
            if (u)
                desk.load(u);
        } else if (t === "Read embedded subtitles")
            desk.request("captions", 0);
        else if (t === "Transcribe offline")
            tool("Transcript");
        else if (!lines.length)
            toast("Load text first");
        else if (t === "Add second captions") {
            let url = desk.pick("Load text");
            if (url)
                desk.load(url, true);
        } else if (t === "Remove second captions") {
            replaceSecond([]);
        } else if (t === "Clear timing anchor") {
            syncPoint = null;
            toast("Timing anchor cleared");
        } else if (t === "Edit line")
            editLine(canEdit ? firstLine : 0);
        else if (t === "Undo text change")
            undoWords();
        else if (t === "Copy timestamps") {
            timestamps = !timestamps;
            toast(timestamps ? "Include times when copying" : "Copy words only");
        } else if (t === "Save second SRT") {
            if (secondLines.length) studio.write("srt", track.title + " · Second", secondLines, dur, secondDelay);
        } else if (t === "Save selection as SRT")
            savePassage();
        else if (plainText && t !== "Save TXT")
            toast("This text has no timing");
        else if (t.startsWith("Save "))
            studio.write(t.slice(5).toLowerCase(), track.title, cueRate === 1 ? lines : lines.map(row => ({
                        t: row.t * cueRate,
                        end: row.end < 0 ? -1 : row.end * cueRate,
                        line: row.line
                    })), dur, lineDelay);
        else if (t.includes("0.1 s")) {
            adjustTiming(false, t.startsWith("Earlier") ? -100 : 100);
            toast("Timing  " + Math.round(lineDelay) + " ms");
        } else if (t === "Repeat sentence" || t === "Clip sentence") {
            let span = chosenSpan();
            if (!span)
                return toast("Select a timed line first");
            let s = span[0], e = span[1];
            if (t === "Repeat sentence") {
                pointA = s;
                pointB = e;
                seek(s);
                mainDeck.play();
            } else {
                tool("Clip");
                lo = s;
                hi = e;
                seek(lo);
            }
        }
    }
    function toggleCrop(square) {
        const before = rangeState();
        rangeCrop = !rangeCrop;
        if (square && rangeCrop) sizeCrop(1);
        rememberRange(before);
    }
    function chooseCrop(ratio) {
        const before = rangeState();
        sizeCrop(ratio);
        rememberRange(before);
    }
    function sizeCrop(ratio) {
        if (ratio < 0) {
            crop.preset = -1;
            return;
        }
        let w = picture.width, h = picture.height;
        if (ratio > 0) {
            w = Math.min(w, h * ratio);
            h = w / ratio;
        }
        if (!picture.width || !picture.height) return;
        crop.area = Qt.rect((1 - w/picture.width)/2, (1 - h/picture.height)/2,
                            w/picture.width, h/picture.height);
        crop.preset = ratio;
    }
    function openPanel(t) {
        options.close();
        stageMenu.close();
        tab = t;
        tools.open();
    }
    function openStageMenu(cx, cy) {
        if (edit || extraPanel)
            return;
        options.close();
        tools.close();
        stageMenu.menuX = cx;
        stageMenu.menuY = cy;
        stageMenu.open();
    }
    property real sleepGain: 1
    property int sleepDuration: 0
    readonly property real auxiliaryVolume: Math.min(1, volumeSetting) * sleepGain
    function setSleep(ms) {
        sleepTimer.stop();
        sleepFade.stop();
        sleepGain = 1;
        sleepDuration = Math.max(0, Math.round(ms));
        if (!sleepDuration) return;
        sleepFade.duration = Math.min(10000, sleepDuration);
        if (sleepDuration > sleepFade.duration) {
            sleepTimer.interval = sleepDuration - sleepFade.duration;
            sleepTimer.start();
        } else sleepFade.start();
    }
    Timer {
        id: sleepTimer
        onTriggered: sleepFade.start()
    }
    NumberAnimation {
        id: sleepFade
        target: r
        property: "sleepGain"
        from: 1
        to: 0
        easing.type: Easing.InQuad
        onFinished: {
            reversing = false;
            mainDeck.pause();
            otherDeck.pause();
            if (sourcesPanel.grid) sourcesPanel.playAll(false);
            continuousPanel.pauseForSleep();
            streamsPanel.pauseForSleep();
            sleepDuration = 0;
            sleepGain = 1;
            wake();
        }
    }
    Shortcut {
        sequence: r.keyBindings["Clip start"]
        objectName: "shortcutClip start"
        enabled: !mini && !extraPanel && idx >= 0 && !lineEditor.visible && !search.activeFocus && !filterText.activeFocus && !tools.visible
        onActivated: {
            inPoint = pos;
            outPoint = -1;
            toast("Start  " + clock(pos));
        }
    }
    Shortcut {
        sequence: r.keyBindings["Clip end"]
        objectName: "shortcutClip end"
        enabled: !mini && !extraPanel && idx >= 0 && !lineEditor.visible && !search.activeFocus && !filterText.activeFocus && !tools.visible
        onActivated: {
            if (pos > inPoint) {
                outPoint = pos;
                tool("Clip");
            }
        }
    }
    Shortcut {
        sequence: r.keyBindings["Mini player"]
        objectName: "shortcutMini player"
        enabled: !extraPanel && idx >= 0 && !lineEditor.visible && !search.activeFocus && !filterText.activeFocus && !tools.visible
        onActivated: miniMode()
    }
    Shortcut {
        sequence: r.keyBindings["Tools"]
        objectName: "shortcutTools"
        enabled: !extraPanel && idx >= 0 && !lineEditor.visible && !search.activeFocus && !filterText.activeFocus && !tools.visible && !mini
        onActivated: openPanel("Playback")
    }
    Shortcut {
        enabled: !extraPanel && !lineEditor.visible
        sequence: "Media Play"
        onActivated: toggle()
    }
    Shortcut {
        enabled: !extraPanel && !lineEditor.visible
        sequence: "Media Next"
        onActivated: next()
    }
    Shortcut {
        enabled: !extraPanel && !lineEditor.visible
        sequence: "Media Previous"
        onActivated: r.previous(true)
    }
    component ToggleRow: Btn {
        required property string label
        required property string symbol
        required property bool stateOn
        width: parent.width
        height: 44
        rowStyle: true
        text: label
        glyph: symbol
        sz: 17
        Accessible.checkable: true
        Accessible.checked: stateOn
        Rectangle {
            anchors.right: parent.right
            anchors.rightMargin: 8
            anchors.verticalCenter: parent.verticalCenter
            width: 35; height: 21; radius: 11
            color: parent.stateOn ? "#31bd72" : "#42ffffff"
            Rectangle {
                width: 17; height: 17; radius: 9
                y: 2; x: parent.parent.stateOn ? 16 : 2
                Behavior on x { NumberAnimation { duration: r.lessMotion ? 0 : 130 } }
                color: "white"
            }
        }
    }
    Popup {
        id: tools
        objectName: "tools"
        onClosed: { timeCode.clear(); timeCode.invalid = false; sleepOptions.close() }
        focus: true
        closePolicy: Popup.CloseOnPressOutside
        Overlay.modal: Rectangle { color: "transparent" }
        property var icons: ["M21 12A9 9 0 1 1 3 12A9 9 0 1 1 21 12 M10 8L16 12L10 16Z", "M5 4H19Q22 4 22 7V17Q22 20 19 20H5Q2 20 2 17V7Q2 4 5 4 M3 17L9 11L13 15L17 12L21 16 M16 8H16.1", "M3 10V14 M7 6V18 M12 3V21 M17 6V18 M21 10V14", queueIcon, "M5 4H19Q22 4 22 7V15Q22 18 19 18H11L6 21V18H5Q2 18 2 15V7Q2 4 5 4 M7 9H17 M7 13H13", "M4 14V18Q4 21 7 21H17Q20 21 20 18V14 M12 15V3 M7 8L12 3L17 8", "M3 8Q12 1 21 8M6 12Q12 7 18 12M9 16Q12 13 15 16M12 19v1"]
        property string section: ""
        readonly property var groups: ({
            Playback: {
                "Video controls": r.controlChoices,
                "Skipping": ["Skip intro and credits", "Compare openings", "Compare endings", "Skip quiet gaps", "Undo last skip", "Stop skipping"],
                "History and storage": ["Export history", "Clear history", "Clear cache"]
            },
            Picture: {
                "Framing": ["Fit", "Fill", "Rotate right", "Mirror", "Original picture"],
                "Enhance a copy": ["Save denoised copy", "Save stabilized copy", "Save brighter copy", "Save 2× enlargement", "Save smooth 60 fps"],
                "3D and 360°": ["Save left eye", "Save right eye", "Save top eye", "Save bottom eye", "Save 360° front", "Save 360° left", "Save 360° right"]
            },
            Sound: {
                "Sound presets": ["Original", "Auto bass", "Clear voices", "Reduce vocals", "Night", "Volume lift", "Bright"]
            },
            Queue: {
                "Playlist": ["Smart playlist", "Edit song tags", "Save playlist"],
                "Order": ["Sort by title", "Sort by duration", "Shuffle", "Repeat queue"]
            },
            Words: {
                "Subtitle tracks": ["Load text", "Choose encoding", "Read embedded subtitles", "Add second captions", "Remove second captions", "Remember subtitles", "Forget subtitles"],
                "Timing": ["Clear timing anchor", "Earlier by 0.1 s", "Later by 0.1 s"],
                "Edit and study": ["Edit line", "Undo text change", "Copy timestamps", "Repeat sentence", "Study card", "Clip sentence"],
                "Save text": ["Save selection as SRT", "Save second SRT", "Save TXT", "Save SRT", "Save VTT", "Save CSV"]
            },
            Save: {
                "Sound and video": ["Extract audio", "Silent copy", "Join videos", "Mix in audio", "Replace audio", "Save WAV"],
                "Convert a copy": ["Rotate copy", "Mirror copy", "Smaller MP4", "Fit to size", "Convert queue", "Copy streams to MKV", "Recover playable copy"]
            }
        })
        readonly property var categories: groups[tab] || ({})
        function rows(actions) {
            if (!actions.length) return ["Open files"];
            if (section && categories[section])
                return categories[section].filter(a => actions.includes(a));
            let output = [];
            for (let action of actions) {
                let group = Object.keys(categories).find(key => categories[key].includes(action));
                if (!output.includes(group || action))
                    output.push(group || action);
            }
            return output;
        }
        function back() {
            if (section) section = "";
            else advanced = false;
            confirmClear = false;
        }
        // Closing the popup releases its list delegates. Dispatch from the popup
        // so the action retains a live QML context even after the list is gone.
        function runAction(action) {
            tools.close();
            if (action === "Open files") r.openMedia();
            else r.command(action);
        }
        function symbol(name) {
            const drawings = {
                "Open files": "M3 6H10L13 8H21V19H3Z M3 11H21",
                "Start over": "M4 10A8 8 0 1 1 5 17 M4 4V10H10",
                "Play backwards": "M19 5L6 12L19 19Z M4 5V19",
                "Bookmarks": "M6 4H18V21L12 16L6 21Z",
                "File info": "M21 12A9 9 0 1 1 3 12A9 9 0 1 1 21 12 M12 11V16 M12 7V7.5",
                "Chapters": icons[3],
                "Appearance": "M3 5H21V19H3Z M15 5V19 M18 9H18.2 M18 12H18.2",
                "Video controls": "M3 5H21V19H3Z M6 15H18 M9 13V17",
                "Skipping": "M5 5L16 12L5 19Z M19 5V19",
                "Mini player": "M20 9V4H3V18H9 M12 12H21V20H12Z",
                "History and storage": "M3 5V10H8 M3 10A9 9 0 1 1 5 18 M12 7V12L15 14",
                "Keyboard shortcuts": "M3 6H21V18H3Z M6 10H7 M10 10H11 M14 10H15 M18 10H19 M8 14H16",
                "Reduce motion": "M3 7H16 M8 12H21 M3 17H12",
                "Audio output": "M3 15V11A9 9 0 0 1 21 11V15 M3 13H7V20H5Q3 20 3 18Z M21 13H17V20H19Q21 20 21 18Z",
                "Continuous listening": "M3 7C15 7 9 17 21 17 M3 17C15 17 9 7 21 7",
                "Match volume": "M3 12H7L10 6L14 18L17 12H21",
                "Waveform": icons[2],
                "Sound presets": "M4 7H20 M4 17H20 M9 4V10 M15 14V20",
                "Save backing track": icons[5],
                "Equalizer": "M5 4V20 M12 4V20 M19 4V20 M3 8H7 M10 15H14 M17 10H21",
                "Show queue": icons[3],
                "Playlist": "M10 17V6L20 4V15 M10 17A3 3 0 1 1 4 17A3 3 0 1 1 10 17 M20 15A3 3 0 1 1 14 15A3 3 0 1 1 20 15",
                "Add folder": "M3 6H10L13 8H21V20H3Z M9 14H15 M12 11V17",
                "Order": "M3 6H16 M3 12H12 M3 18H8 M18 10V20 M14 16L18 20L22 16",
                "Undo removal": "M9 5L3 11L9 17 M4 11H15Q21 11 21 18",
                "Find subtitles": "M17 10A7 7 0 1 1 3 10A7 7 0 1 1 17 10 M15 15L21 21",
                "Subtitle tracks": icons[4],
                "Export caption files": icons[5],
                "Timing": "M21 12A9 9 0 1 1 3 12A9 9 0 1 1 21 12 M12 7V12L16 14",
                "Edit and study": "M4 16L16 4L20 8L8 20H4Z M14 6L18 10",
                "Save text": "M4 15V20H20V15 M12 3V15 M8 11L12 15L16 11",
                "Transcribe offline": icons[2],
                "Display and effects": "M4 7H12 M16 7H20 M4 17H8 M12 17H20 M16 7A2 2 0 1 1 12 7A2 2 0 1 1 16 7 M12 17A2 2 0 1 1 8 17A2 2 0 1 1 12 17",
                "Framing": "M3 9V4H9 M15 4H21V9 M21 15V20H15 M9 20H3V15",
                "Compare videos": "M4 4H20V20H4Z M12 4V20",
                "Enhance a copy": "M10 4Q10 13 2 13Q10 13 10 22Q10 13 18 13Q10 13 10 4 M18 2V8 M15 5H21",
                "3D and 360°": "M3 7L12 2L21 7V17L12 22L3 17Z M3 7L12 12L21 7 M12 12V22",
                "Clip a moment": "M8 6A3 3 0 1 1 2 6A3 3 0 1 1 8 6 M8 18A3 3 0 1 1 2 18A3 3 0 1 1 8 18 M7 8L21 20 M7 16L21 4",
                "Cut out sections": "M7 4H4V20H7 M17 4H20V20H17 M9 12H15",
                "Crop": "M6 3V18H21 M3 6H18V21",
                "Save frame": icons[1],
                "Copy frame": "M9 9H19V19H9Z M5 15H4Q3 15 3 14V4Q3 3 4 3H14Q15 3 15 4V5",
                "Save frame range": "M7 4H21V17H7Z M3 8V21H17",
                "Contact sheet": "M3 4H21V20H3Z M9 4V20 M15 4V20 M3 12H21",
                "Save GIF": "M4 4H20V20H4Z M10 8L16 12L10 16Z",
                "Sound and video": icons[2],
                "Convert a copy": icons[5],
                "Play last copy": icons[0],
                "Share on Wi-Fi": icons[6],
                "Capture": "M3 6H15V18H3Z M15 10L21 6V18L15 14",
                "Tracks": "M3 6H21 M3 12H21 M3 18H21 M7 4V8 M16 10V14 M10 16V20",
                "Favourites": heartIcon,
                "Podcasts": "M8 17A8 8 0 1 1 16 17 M9 13A4 4 0 1 1 15 13 M11 15H13V21H11Z",
                "Open stream": "M9 15L15 9 M9 7L12 4A5.6 5.6 0 0 1 20 12L17 15 M7 9L4 12A5.6 5.6 0 0 0 12 20L15 17",
                "Video grid": "M3 3H10V10H3Z M14 3H21V10H14Z M3 14H10V21H3Z M14 14H21V21H14Z",
                "Discs": "M21 12A9 9 0 1 1 3 12A9 9 0 1 1 21 12 M15 12A3 3 0 1 1 9 12A3 3 0 1 1 15 12",
                "Transfer queue": icons[5]
            };
            return section ? "" : (drawings[name] || "");
        }
        property bool advanced: false
        property bool confirmClear: false
        readonly property bool timing: tab === "Words" && section === "Timing"
        property bool quick: tab === "Playback" && !advanced && idx >= 0
        width: Math.min(352, r.width - 24)
        height: Math.min(r.height - 24, 122 + (quick ? quickView.height : timing ? timingControls.height : Math.min(8, Math.max(1, Math.floor((r.height - 216) / 36)), commands.count) * 36))
        x: Math.max(12, stage.width - width - 20)
        y: Math.max(12, r.height - 104 - Math.max(height, 383))
        modal: true
        padding: 16
        onAboutToShow: {
            advanced = false;
            section = "";
            confirmClear = false;
            commands.positionViewAtBeginning();
        }
        background: PanelSurface { host: tools }
        contentItem: Column {
            focus: true
            Keys.onEscapePressed: event => {
                if (sleepOptions.visible) sleepOptions.close();
                else if (tools.section || tools.advanced) tools.back();
                else tools.close();
                event.accepted = true;
            }
            spacing: 10
            Item {
                width: parent.width
                height: 28
                Btn {
                    visible: tools.advanced || !!tools.section
                    glyph: "M15 6L9 12L15 18"
                    width: 28; height: 28
                    hint: "Back"
                    onClicked: tools.back()
                }
                LabelText {
                    x: tools.advanced || tools.section ? 32 : 6
                    anchors.verticalCenter: parent.verticalCenter
                    text: tools.section || tab
                    font.pixelSize: 19
                    font.weight: 580
                    font.letterSpacing: -.5
                }
                Btn {
                    glyph: closeIcon
                    hint: "Close"
                    anchors.right: parent.right
                    width: 28; height: 28; sz: 16
                    active: true
                    onClicked: tools.close()
                }
            }
            Rectangle {
                id: navRail
                width: parent.width
                height: 42
                radius: 21
                color: "#31000000"
                border.color: "#0affffff"
                property real cell: (width-6)/tabs.length
                Rectangle {
                    width: navRail.cell
                    height: 36
                    y: 3
                    x: 3 + navRail.cell * tabs.indexOf(tab)
                    Behavior on x {
                        enabled: tools.visible && !lessMotion
                        NumberAnimation { duration: 180; easing.type: Easing.OutCubic }
                    }
                    radius: 18
                    border.color: "#54ffffff"
                    gradient: Gradient {
                        GradientStop { position: 0; color: "#45ffffff" }
                        GradientStop { position: .6; color: "#22ffffff" }
                        GradientStop { position: 1; color: "#38ffffff" }
                    }
                }
                Row {
                    x: 3; y: 3
                    Repeater {
                        model: tabs
                        Btn {
                            required property string modelData
                            required property int index
                            objectName: "tools" + modelData
                            hint: modelData
                            glyph: tools.icons[index]
                            sz: 20
                            ink: tab === modelData || hovered ? "white" : "#bbffffff"
                            width: navRail.cell
                            Accessible.checkable: true
                            Accessible.checked: tab === modelData
                            ToolTip.visible: hovered && tools.visible
                            ToolTip.delay: 520
                            ToolTip.text: hint
                            onClicked: {
                                tools.section = "";
                                tools.advanced = false;
                                tools.confirmClear = false;
                                tab = modelData;
                            }
                        }
                    }
                }
            }
            Column {
                id: quickView
                visible: tools.quick
                width: parent.width
                Row {
                    height: 41
                    Repeater {
                        model: [.5,.75,1,1.25,1.5,2]
                        Btn {
                            required property real modelData
                            width: quickView.width / 6
                            height: 31
                            text: modelData + "×"
                            active: r.selectedRate === modelData
                            ink: active || hovered ? "white" : "#c8ffffff"
                            onClicked: r.setRate(modelData)
                        }
                    }
                }
                Rectangle { width: parent.width - 12; x: 6; height: 1; color: "#22ffffff" }
                Item { width: 1; height: 5 }
                Btn {
                    width: parent.width; height: 44
                    rowStyle: true
                    text: timeCode.invalid ? "Check time" : "Jump to"
                    ink: timeCode.invalid ? "#ffab9d" : "white"
                    glyph: "M21 12A9 9 0 1 1 3 12A9 9 0 1 1 21 12 M12 7V12L15 14"
                    sz: 17
                    onClicked: timeCode.forceActiveFocus()
                    Rectangle {
                        anchors.right: parent.right
                        anchors.rightMargin: 5
                        anchors.verticalCenter: parent.verticalCenter
                        width: 138; height: 32; radius: 11
                        color: "#31000000"
                        border.color: timeCode.activeFocus ? "#70ffffff" : "#16ffffff"
                        TextField {
                            id: timeCode
                            objectName: "timeCode"
                            Accessible.name: "Time"
                            property bool invalid: false
                            onTextChanged: invalid = false
                            width: parent.width - 32; height: parent.height
                            horizontalAlignment: Text.AlignHCenter
                            verticalAlignment: Text.AlignVCenter
                            font.pixelSize: 13
                            color: "white"
                            placeholderText: tools.visible ? r.clock(pos) : ""
                            placeholderTextColor: "#ccffffff"
                            background: Item {}
                            onAccepted: jump.clicked()
                        }
                        Btn {
                            id: jump
                            width: 24; height: 24; sz: 16
                            x: parent.width - 28; y: 4
                            glyph: "M4 12H20M14 6L20 12L14 18"
                            active: true
                            hint: "Jump to time"
                            onClicked: {
                                let input = timeCode.text.trim();
                                let parts = input.split(":").map(Number);
                                let target = Math.round(parts.reduce((v,c) => v*60+c,0)*1000);
                                if (!/^([0-9]+:){0,2}[0-9]+([.][0-9]+)?$/.test(input) || parts.slice(1).some(n => n>=60) || target > dur) {
                                    timeCode.invalid = true;
                                    timeCode.forceActiveFocus();
                                    timeCode.selectAll();
                                    return;
                                }
                                seek(target);
                                tools.close();
                            }
                        }
                    }
                }
                ToggleRow {
                    label: "Repeat"
                    symbol: "M4 10V8Q4 6 6 6H20L17 3 M20 6L17 9M20 14V16Q20 18 18 18H4L7 21M4 18L7 15"
                    stateOn: r.loop
                    onClicked: r.loop = !r.loop
                }
                Btn {
                    width: parent.width; height: 44
                    rowStyle: true
                    glyph: "M21 14A9 9 0 0 1 10 3A9 9 0 1 0 21 14Z"
                    sz: 17
                    text: "Sleep timer"
                    shortcutText: (sleepDuration ? sleepDuration / 60000 + " min" : "Off") + "  ⌄"
                    onClicked: sleepOptions.open()
                    Popup {
                        id: sleepOptions
                        width: 128
                        x: parent.width - width
                        y: -40
                        padding: 5
                        focus: true
                        background: PanelSurface { radius: 15 }
                        contentItem: Column {
                            Repeater {
                                model: [0,15,30,60]
                                Btn {
                                    required property int modelData
                                    width: 118; height: 32
                                    rowStyle: true
                                    text: modelData ? modelData + " min" : "Off"
                                    active: (sleepDuration/60000) === modelData
                                    onClicked: {
                                        sleepOptions.close();
                                        r.setSleep(modelData * 60000);
                                    }
                                }
                            }
                        }
                    }
                }
                Item { width: 1; height: 5 }
                Rectangle { width: parent.width - 12; x: 6; height: 1; color: "#22ffffff" }
                ToggleRow {
                    label: "Remember position"
                    symbol: "M3 5V10H8 M3 10A9 9 0 1 1 5 18 M12 7V12L15 14"
                    stateOn: r.remember
                    onClicked: r.command("Remember positions")
                }
                Btn {
                    width: parent.width; height: 33
                    rowStyle: true; drill: true
                    text: "More playback options"
                    ink: "#c7ffffff"
                    onClicked: tools.advanced = true
                }
            }
            Loader {
                id: timingControls
                objectName: "timingControls"
                active: tools.visible && tools.timing
                visible: active
                width: parent.width
                sourceComponent: Column {
                    spacing: 6
                    Repeater {
                        model: secondLines.length ? 2 : 1
                        Row {
                            required property int index
                            readonly property bool second: index === 1
                            readonly property real offset: second ? r.secondDelay : r.lineDelay
                            height: 38
                            width: timingControls.width
                            LabelText {
                                width: parent.width - 168
                                anchors.verticalCenter: parent.verticalCenter
                                text: parent.second ? "Second" : "Main"
                                leftPadding: 10
                            }
                            Btn {
                                objectName: "earlier" + parent.index
                                glyph: "M5 12H19"
                                hint: parent.second ? "Second earlier" : "Main earlier"
                                onClicked: r.adjustTiming(parent.second, -100)
                            }
                            Btn {
                                objectName: "resetDelay" + parent.index
                                width: 96
                                text: (parent.offset > 0 ? "+" : "") + (parent.offset / 1000).toFixed(2) + " s"
                                hint: parent.second ? "Reset second delay" : "Reset main delay"
                                onClicked: r.adjustTiming(parent.second, 0)
                            }
                            Btn {
                                objectName: "later" + parent.index
                                glyph: "M5 12H19 M12 5V19"
                                hint: parent.second ? "Second later" : "Main later"
                                onClicked: r.adjustTiming(parent.second, 100)
                            }
                        }
                    }
                    Btn {
                        visible: !!syncPoint
                        text: "Clear timing anchor"
                        onClicked: tools.runAction(text)
                    }
                }
            }
            ListView {
                id: commands
                objectName: "toolList"
                visible: !tools.quick && !tools.timing
                width: parent.width
                height: Math.max(0, tools.height - 122)
                snapMode: ListView.SnapToItem
                onModelChanged: positionViewAtBeginning()
                clip: true
                property var available: pages[tab].filter(action => {
                    if (idx >= 0 && tab === "Playback" && ["Remember positions", "Repeat current", "Sleep in 15 minutes", "Sleep in 30 minutes", "Cancel sleep"].includes(action)) return false;
                    if (["Export history", "Clear history", "Remember positions"].includes(action)) return action !== "Export history" || remember;
                    if (action === "Caption style" || action === "Keyboard shortcuts") return true;
                    if (idx < 0) return tab === "Connect" || ["Find subtitles","Export caption files","Add folder","Favourites"].includes(action);
                    if (r.controlChoices.includes(action)) return !music && !compare;
                    if (action === "Compare openings" || action === "Compare endings") return !music && !compare && !edit && original.startsWith("file:");
                    if (["Undo last skip", "Stop skipping"].includes(action))
                        return skipping;
                    if (["Continuous listening", "Match volume", "Reduce vocals", "Save backing track"].includes(action)) return music;
                    if (action === "Fit to size") return !music && dur > 0 && original.startsWith("file:");
                    if (action === "Waveform")
                        return music && !lessMotion;
                    if (action === "Forget subtitles") return savedSubtitles;
                    if (action === "Remember subtitles") return lines.length > 0 && !plainText && original.startsWith("file:");
                    if (action === "Clear timing anchor")
                        return !!syncPoint;
                    if (action === "Choose encoding" || action === "Find subtitles" || action === "Export caption files")
                        return true;
                    if (tab === "Words" && !lines.length)
                        return ["Load text", "Read embedded subtitles", "Transcribe offline"].includes(action);
                    if (tab === "Words" && plainText)
                        return ["Load text", "Read embedded subtitles", "Edit line", "Undo text change", "Save TXT", "Transcribe offline"].includes(action) && (action !== "Undo text change" || corrections.length > 0);
                    if (action === "Edit line" && browseSecond) return false;
                    if (action === "Undo text change")
                        return corrections.length > 0;
                    if (action === "Remove second captions" || action === "Save second SRT")
                        return secondLines.length > 0;
                    if (action === "Save selection as SRT")
                        return canEdit && !plainText;
                    if (action === "Undo removal")
                        return !!removed;
                    if (action === "Cancel sleep")
                        return sleepDuration > 0;
                    if (music && tab === "Save")
                        return ["Clip a moment", "Cut out sections", "Extract audio", "Convert queue", "Copy streams to MKV", "Recover playable copy", "Save WAV"].includes(action);
                    return true;
                })
                model: tools.visible ? tools.rows(available) : []
                ScrollBar.vertical: ScrollBar {
                    policy: commands.count * 36 > commands.height + .5 ? ScrollBar.AlwaysOn : ScrollBar.AlwaysOff
                    width: 3
                    padding: 0
                    background: Item {}
                    contentItem: Rectangle {
                        radius: 1.5
                        color: parent.pressed ? "#b0ffffff" : "#4affffff"
                        implicitWidth: 3
                        implicitHeight: 20
                    }
                }
                delegate: Btn {
                    required property string modelData
                    glyph: tools.symbol(modelData)
                    sz: 17
                    drill: !tools.section && !!tools.categories[modelData]
                    rowStyle: true
                    width: ListView.view.width
                    height: 36
                    text: modelData === "Clear history" && tools.confirmClear ? "Clear history, marks and links?" : modelData
                    shortcutText: active ? "✓" : ({
                            "Mini player": r.keyLabel("Mini player"),
                            "Show queue": r.keyLabel("Show queue"),
                            "Clip a moment": r.keyLabel("Clip start") + "   " + r.keyLabel("Clip end")
                        })[text] || ""
                    active: (tools.section === "Video controls" && text === r.videoControls) || (text === "Waveform" && waves) || (text === "Match volume" && levelInfo.mode !== "Off") || (text === "Copy timestamps" && timestamps) || (text === "Repeat current" && loop) || (text === "Remember positions" && remember) || (text === "Repeat queue" && repeatQueue) || (text === "Shuffle" && shuffle) || (text === "Reduce motion" && lessMotion) || (tab === "Sound" && effect === text)
                    onClicked: {
                        if (drill) {
                            tools.section = modelData;
                            return;
                        }
                        if (modelData === "Clear history" && !tools.confirmClear) {
                            tools.confirmClear = true;
                            return;
                        }
                        tools.runAction(modelData);
                    }
                }
            }
        }
    }
    property var list: []
    property int idx: -1
    property var track: list[idx] || ({
            title: "",
            kind: "",
            url: ""
        })
    property bool music: !!track.music || (mainDeck.hasAudio && !mainDeck.hasVideo)
    property string original: track.url
    property bool bass: false
    property bool bassPending: false
    property double pointA: -1
    property double pointB: -1
    readonly property bool intervalLoop: pointA >= 0 && pointB > pointA && mainDeck.seekable && !edit
    property var marks: []
    property var privateMarks: []
    property bool sessionMarkers: false
    function saveMarkers() {
        if (!sessionMarkers && remember && !studio.storeBookmarks(original, marks))
            toast("Bookmarks kept for this session only");
    }
    function addMarker() {
        let ms = Math.round(pos);
        if (!marks.some(entry => entry.ms === ms)) {
            marks = marks.concat([{ms:ms,name:""}]);
            saveMarkers();
        }
    }
    function renameMarker(i,name) {
        if (i < 0 || i >= marks.length) return;
        let copy=marks.slice();
        copy[i]={ms:copy[i].ms,name:name};
        marks=copy;
    }
    function removeMarker(i) {
        marks=marks.filter((entry,n)=>n!==i);
        saveMarkers();
    }
    property string previewUrl: ""
    property bool queue: false
    property bool filtering: false
    property bool earlier: false
    readonly property int upcoming: Math.max(0, list.length - idx - 1)
    readonly property bool showingEarlier: earlier && idx > 0 && !filtering
    property var recentList: []
    property var recentThumbs: ({})
    property var pendingRecentResume: null
    function refreshRecents() {
        const items = typeof studio.startRecents === "function" ? (studio.startRecents() || []) : [];
        recentList = items;
        let next = {};
        const canThumb = typeof studio.requestRecentThumb === "function";
        let requested = 0;
        for (let i = 0; i < items.length; i++) {
            const item = items[i];
            if (!item || !item.url)
                continue;
            const existing = item.thumb || recentThumbs[item.url] || "";
            if (existing) {
                next[item.url] = existing;
            } else if (requested < 10 && canThumb) {
                requested++;
                studio.requestRecentThumb(item.url, item.pos || 0, item.dur || 0, !!item.music);
            }
        }
        let same = Object.keys(next).length === Object.keys(recentThumbs).length;
        if (same) {
            for (let k in next) {
                if (recentThumbs[k] !== next[k]) {
                    same = false;
                    break;
                }
            }
        }
        if (!same)
            recentThumbs = next;
    }
    function saveCurrentRecent(positionOverride) {
        if (idx < 0 || error || missingMedia || swappingSound)
            return;
        if (positionOverride === undefined && soundResume >= 0)
            return;
        if (!original || !original.startsWith("file:"))
            return;
        if (typeof studio.recordRecent !== "function")
            return;
        const knownDur = mainDeck.duration > 0 ? mainDeck.duration : (track.duration || 0);
        const curPos = positionOverride !== undefined ? positionOverride : pos;
        studio.recordRecent(original, curPos, knownDur, track.title || track.filename || "", !!music);
    }
    function openRecent(item) {
        if (!item || (!item.path && !item.url))
            return;
        if (item.pos > 1000 && item.dur > 0 && item.pos < item.dur - 1500)
            pendingRecentResume = { url: item.url, pos: item.pos };
        else
            pendingRecentResume = null;
        if (typeof desk.openPaths === "function" && item.path)
            desk.openPaths([item.path]);
        else if (item.url)
            desk.drop([item.url]);
    }
    onIdxChanged: {
        earlier = false;
        up.positionViewAtBeginning();
        if (idx < 0)
            refreshRecents();
        syncNowPlaying();
    }
    property var matches: queue && filtering && filterText.text ? list.map((row, i) => i).filter(i => i !== idx && (list[i].title + " " + (list[i].artist || "") + " " + (list[i].caption || "") + " " + (list[i].filename || "")).toLowerCase().includes(filterText.text.toLowerCase())) : null
    onQueueChanged: {
        if (!queue) {
            if (filterText.activeFocus || up.activeFocus)
                r.forceActiveFocus();
            filtering = false;
            earlier = false;
            filterText.clear();
            desk.clearThumbs();
        } else
            lyrics = false;
    }
    onLyricsChanged: {
        if (!lyrics && search.activeFocus)
            r.forceActiveFocus();
        if (lyrics) {
            queue = false;
            if (!lines.length && original)
                desk.sidecar(original, music);
        } else
            desk.cancelSongText();
    }
    property bool lyrics: false
    property bool compare: false
    property bool linked: true
    property string pairMode: "A"
    readonly property bool listenB: pairMode === "B"
    property real mixA: .5
    property real mixB: .5
    // Bound the combined peak even when both recordings contain the same signal.
    readonly property real mixScale: Math.max(1, mixA + mixB)
    readonly property real gainA: pairMode === "A" ? 1 : pairMode === "Mix" ? mixA / mixScale : 0
    readonly property real gainB: listenB ? 1 : pairMode === "Mix" ? mixB / mixScale : 0
    readonly property bool pairSilent: !(gainA && mainDeck.hasAudio && mainDeck.activeAudioTrack >= 0)
                                        && !(gainB && otherDeck.hasAudio && otherDeck.activeAudioTrack >= 0)
    property double delta: 0
    property double matchOrigin: 0
    property double manualOrigin: 0
    readonly property double overlapStart: Math.max(0, -delta)
    readonly property double overlapEnd: Math.min(dur, otherDeck.duration - delta)
    readonly property double overlapSpan: Math.max(0, overlapEnd - overlapStart)
    readonly property double matchElapsed: pos - matchOrigin
    property bool awake: true
    property bool full: windowView.visibility === 5
    property string edit: ""
    property bool trimming: ["Clip", "Cut", "GIF", "Frames"].includes(edit)
    property double lo: 0
    property double hi: 0
    readonly property var cueTracks: track.cueTracks ? track.cueTracks.filter(row => row.t < dur) : []
    readonly property int cueIndex: cueTracks.length ? rowAt(cueTracks, pos) : -1
    readonly property string playingTitle: cueTracks[cueIndex]?.title || track.title || ""
    readonly property string playingArtist: cueTracks[cueIndex]?.artist || track.caption || track.artist || track.kind || ""
    function showChapters(rows) {
        chapterView.model = rows;
        chapterView.currentIndex = Math.max(0, rowAt(rows, pos));
        chapterMenu.open();
        chapterView.positionViewAtIndex(chapterView.currentIndex, ListView.Contain);
    }
    property double pos: mainDeck.position
    property double dur: Math.max(1, mainDeck.duration)
    property bool loop: false
    property bool shuffle: false
    property var lines: []
    property int currentLine: -1
    property string cover: ""
    property string sheet: ""
    property bool busy: false
    property string error: ""
    property bool missingMedia: false
    property string recoveredFile: ""
    property string recoveredStatus: ""
    function openRecovered() {
        if (!recoveredFile) return;
        queue = false;
        note = "";
        desk.drop([recoveredFile]);
    }
    function retryOriginal() {
        if (idx < 0 || busy) return;
        mainDeck.stop();
        mainDeck.source = desk.emptyUrl();
        select(idx);
    }
    property string note: ""
    property var appearance: studio.appearance()
    readonly property int preferredPanel: appearance[1] === 1 ? 280 : appearance[1] === 2 ? 410 :
                                         width < 850 && !music ? 320 : Math.max(width >= 900 ? 320 : 270, Math.min(356, width * .31))
    readonly property bool sheetQueue: queue && (appearance[2] === 2 || width - preferredPanel < (music ? 360 : 460) ||
                                                (appearance[2] === 0 && width < 850 && !music))
    readonly property int panel: queue ? Math.min(width, preferredPanel) : 0
    function setAppearance(slot, choice) {
        const next = appearance.slice();
        next[slot] = choice;
        if (studio.saveAppearance(next[0], next[1], next[2])) appearance = next;
        else toast("Couldn’t save appearance");
    }
    function resetAppearance() {
        if (studio.saveAppearance(0,0,0) && studio.saveVideoControls("Full")) {
            appearance = [0,0,0];
            videoControls = "Full";
        } else toast("Couldn’t restore appearance");
    }
    Popup {
        id: appearancePanel
        objectName: "appearancePanel"
        width: Math.min(368, r.width - 24)
        height: Math.min(336, r.height - 24)
        x: Math.round((r.width - width)/2)
        y: Math.round((r.height - height)/2)
        modal: true
        focus: true
        padding: 18
        Overlay.modal: Rectangle { color: "#56000000" }
        background: PanelSurface { host: appearancePanel }
        contentItem: Flickable {
            clip: true
            contentHeight: layoutChoices.height
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: layoutChoices
                width: parent.width
                spacing: 9
                Item {
                    width: parent.width
                    height: 32
                    LabelText { anchors.verticalCenter: parent.verticalCenter; text: "Appearance"; font.pixelSize: 18; font.weight: 600 }
                    Btn { anchors.right: parent.right; anchors.verticalCenter: parent.verticalCenter; glyph: closeIcon; sz: 16; hint: "Close"; onClicked: appearancePanel.close() }
                }
                Repeater {
                    model: ["Theme", "Queue width", "Queue position"]
                    Column {
                        required property int index
                        required property string modelData
                        width: layoutChoices.width
                        spacing: 6
                        LabelText { text: parent.modelData; opacity: .75; font.pixelSize: 12 }
                        Segments {
                            objectName: "appearanceChoice" + parent.index
                            width: parent.width
                            labels: [["Artwork", "Graphite", "Dusk"], ["Auto", "Slim", "Wide"], ["Auto", "Beside", "Overlay"]][parent.index]
                            selected: r.appearance[parent.index]
                            onPicked: choice => r.setAppearance(parent.index, choice)
                        }
                    }
                }
                Btn {
                    objectName: "resetAppearance"
                    anchors.horizontalCenter: parent.horizontalCenter
                    subtle: true
                    text: "Restore Rewave layout"
                    onClicked: r.resetAppearance()
                }
            }
        }
    }
    readonly property double queuedTime: {
        if (!queue || showingEarlier || filtering)
            return 0;
        let total = 0;
        for (let n = idx + 1; n < list.length; n++) {
            if (!list[n].duration)
                return 0;
            total += list[n].duration;
        }
        return total;
    }
    property color tint: appearance[0] === 1 ? "#33353b" : appearance[0] === 2 ? "#583758" : music ? albumColor || ["#832909", "#1b487f", "#494447", "#89341b"][track.artIndex ?? (Math.max(0, idx) % 4)] : "#292134"
    readonly property string playIcon: "M6 3 L21 12 L6 21 Z"
    readonly property string pauseIcon: "M5 4 H10 V20 H5 Z M14 4 H19 V20 H14 Z"
    readonly property string closeIcon: "M5 5 L19 19 M5 19 L19 5"
    readonly property string heartIcon: "M12 21L4 13C-2 6 7 0 12 6C17 0 26 6 20 13Z"
    readonly property string queueIcon: "M3 6 H21 M3 12 H14 M3 18 H12 M17 13 L22 16 L17 19 Z"
    function wake() {
        awake = true;
        fade.restart();
    }
    function toggleFull() {
        if (mini) {
            miniMode();
            return;
        }
        if (full)
            windowView.showNormal();
        else
            windowView.showFullScreen();
    }
    function toast(t) {
        note = t;
        timeout.restart();
    }
    function openMedia() {
        desk.pick("media");
    }
    function select(i) {
        selectTrack(i, false);
    }
    function replaceMissing(url) {
        if (!url || idx < 0 || !missingMedia) return;
        const old = original;
        const replacement = studio.locate(old,url);
        if (!replacement.url) { toast("Couldn’t read this file"); return; }
        list = list.map((item, index) => item.url === old ?
            Object.assign({}, replacement, {artIndex: index % 4}) : item);
        bag = [];
        select(idx);
    }
    property bool seekLastCue: false
    function selectTrack(i, paused, lastCue = false) {
        pairClick.stop();
        chapterMenu.close();
        seekLastCue = lastCue;
        pendingPlan = null;
        if (sharingPanel.link) sharing.stop();
        lyrics = false;
        if (!error) {
            studio.store(original, pos, dur);
            saveCurrentRecent();
        }
        missingMedia = false;
        recoveredFile = recoveredStatus = "";
        albumColor = "";
        lineDelay = 0;
        effect = "Original";
        pendingEffect = "";
        inPoint = -1;
        outPoint = -1;
        search.clear();
        if (!list.length)
            return;
        desk.resetTasks();
        bassPending = false;
        bass = false;
        pointA = -1;
        pointB = -1;
        privateMarks = [];
        sessionMarkers = false;
        marks = [];
        closeEdit();
        stopCompare();
        error = "";
        lines = [];
        desk.clearCaptionFiles();
        resetWords();
        cover = "";
        currentLine = -1;
        idx = (i + list.length) % list.length;
        savedSubtitles = desk.hasCaptionLink(original);
        if (shuffle)
            heard.add(track.url);
        volumePanel.close();
        loudness.select(track.music ? original : "");
        if (!desk.readable(track.url)) {
            mainDeck.stop();
            mainDeck.source = desk.emptyUrl();
            missingMedia = true;
            error = "Couldn’t read this file";
            return;
        }
        if (remember) marks = studio.bookmarks(original);
        let resumeAt = paused ? 0 : sourcesPanel.resume(original);
        if (pendingRecentResume) {
            if (!paused && pendingRecentResume.url === original && resumeAt <= 0)
                resumeAt = pendingRecentResume.pos;
            pendingRecentResume = null;
        }
        const sameSource = mainDeck.source.toString() === track.url;
        soundResume = resumeAt > 0 && !sameSource ? resumeAt : -1;
        mainDeck.source = track.url;
        if (track.music)
            albumArt.request(original, true);
        if (paused) {
            mainDeck.pause();
        } else {
            if (sameSource) {
                mainDeck.position = seekLastCue && cueTracks.length ? cueTracks[cueTracks.length - 1].t : resumeAt;
                seekLastCue = false;
            }
            mainDeck.play();
        }
        wake();
    }
    property real soundResume: -1
    function changeSound(url, enhance) {
        let p = pos, active = mainDeck.playing;
        bass = enhance;
        bassPending = false;
        soundResume = p;
        swappingSound = true;
        try {
            mainDeck.source = url;
        } finally {
            swappingSound = false;
        }
        if (active)
            mainDeck.play();
        else
            mainDeck.pause();
    }
    function setRange() {
        if (!mainDeck.seekable || !dur || edit) {
            toast("Choose a seekable track outside the editor");
            return;
        }
        if (pointA < 0) {
            pointA = pos;
            toast("Loop starts at " + clock(pointA));
        } else if (pointB < 0 && pos > pointA + 100) {
            pointB = pos;
            seek(pointA);
            toast("Looping selection");
        } else {
            pointA = -1;
            pointB = -1;
            toast("Loop cleared");
        }
    }
    // One outstanding seek. Slow decoders naturally step at the delivered rate.
    property bool reversing: false
    property real reverseStep: 40
    property int reverseInterval: 40
    property double reverseStarted: 0
    property bool awaitingFrame: false
    onReversingChanged: {
        if (!reversing) {
            frameSteps.cancel();
            reverseTick.stop();
            reverseTimeout.stop();
            awaitingFrame = false;
        }
    }
    onEditChanged: reversing = false
    onCompareChanged: reversing = false
    Timer {
        id: reverseTick
        interval: reverseInterval
        onTriggered: {
            if (!reversing) return;
            if (!mainDeck.seekable || pos <= 0) {
                reversing = false;
                return;
            }
            reverseTimeout.restart();
            reverseStarted = Date.now();
            frameSteps.reverse(Math.round(reverseStep));
        }
    }
    Timer {
        id: reverseTimeout
        interval: 4500
        onTriggered: {
            reversing = false;
            toast("Reverse paused. Use frame stepping instead.");
        }
    }
    Connections {
        target: reversing ? video.videoSink : null
        function onVideoFrameChanged() {
            if (!awaitingFrame || !reversing) return;
            awaitingFrame = false;
            reverseTimeout.stop();
            if (pos <= 0) {
                reversing = false;
                return;
            }
            // Subtract lookup and decode time without queueing catch-up seeks.
            reverseInterval = Math.max(16, reverseInterval - Math.max(0, Date.now() - reverseStarted));
            reverseTick.restart();
        }
    }
    function step(dir) {
        reversing = false;
        const side = compare && inspectedSide === "B" ? "B" : "A";
        if (side === "A" || linked) mainDeck.pause();
        if (compare && (side === "B" || linked)) otherDeck.pause();
        frameSteps.request(side, dir, false, compare && linked, delta);
        wake();
    }
    function previous(mediaKey) {
        if (cueIndex >= 0) {
            if (pos - cueTracks[cueIndex].t > 3000) return seek(cueTracks[cueIndex].t);
            if (cueIndex > 0) return seek(cueTracks[cueIndex - 1].t);
        }
        if (!mediaKey && cueIndex < 0 && pos > 3000) return seek(0);
        selectTrack(idx - 1, false, cueIndex === 0 && !!list[(idx + list.length - 1) % list.length]?.cueTracks);
    }
    function next() {
        if (cueIndex + 1 < cueTracks.length) return seek(cueTracks[cueIndex + 1].t);
        advance(false);
    }
    function advance(automatic) {
        if (!list.length)
            return;
        if (!shuffle) {
            if (!automatic || idx + 1 < list.length || repeatQueue)
                select(idx + 1);
            return;
        }
        let i = shuffleIndex(automatic);
        if (i >= 0)
            select(i);
    }
    function shuffleIndex(automatic) {
        // Defer building the pool until needed. Edits invalidate indices only.
        while (bag.length) {
            let j = Math.floor(Math.random() * bag.length);
            let i = bag[j];
            bag[j] = bag[bag.length - 1];
            bag.pop();
            if (list[i] && !heard.has(list[i].url))
                return i;
        }
        let unique = new Set();
        for (let i = 0; i < list.length; ++i) {
            let key = list[i].url;
            if (!unique.has(key) && !heard.has(key))
                bag.push(i);
            unique.add(key);
        }
        if (bag.length)
            return shuffleIndex(automatic);
        if (automatic && !repeatQueue)
            return -1;
        heard = new Set();
        if (unique.size < 2)
            return idx;
        // Avoid repeating the last track at the boundary, then admit it later.
        heard.add(track.url);
        let first = shuffleIndex(true);
        heard.clear();
        bag.push(idx);
        return first;
    }
    function removeQueued(n) {
        if (n < 0 || n === idx || n >= list.length)
            return;
        let q = list.slice(), current = idx;
        removed = {
            n: n,
            row: q[n]
        };
        q.splice(n, 1);
        list = q;
        idx = current - (n < current ? 1 : 0);
        bag = [];
        toast("Removed   ·   Undo");
    }
    function move(i, j) {
        if (i < 0 || i >= list.length || i === idx || i === j || j < 0 || j >= list.length)
            return;
        let current = idx, cp = list.slice();
        cp.splice(j, 0, cp.splice(i, 1)[0]);
        list = cp;
        idx = current + (i > current && j <= current ? 1 : i < current && j >= current ? -1 : 0);
        bag = [];
    }
    property string remainingSide: ""
    function endOverlap(ended) {
        if (!linked || !compare)
            return;
        if (ended === "A")
            otherDeck.pause();
        else
            mainDeck.pause();
        if (loop) {
            Qt.callLater(replayPair);
            return;
        }
        let difference = otherDeck.duration - delta - dur;
        remainingSide = Math.abs(difference) < 60 ? "None" : difference > 0 ? "B" : "A";
        wake();
    }
    function replayPair() {
        if (!linked || !compare)
            return;
        seek(Math.max(0, -delta));
        mainDeck.play();
        otherDeck.play();
    }
    function continueLonger() {
        if (!compare || !linked || !["A", "B"].includes(remainingSide))
            return;
        let side = remainingSide;
        linked = false;
        remainingSide = "";
        pairMode = side;
        if (listenB)
            otherDeck.play();
        else
            mainDeck.play();
    }
    onLinkedChanged: { frameSteps.cancel(); remainingSide = ""; }
    function toggle() {
        pairClick.stop();
        if (reversing) {
            reversing = false;
            wake();
            return;
        }
        if (compare && linked && remainingSide) {
            replayPair();
            return;
        }
        if (mainDeck.playing) {
            mainDeck.pause();
            if (compare && linked)
                otherDeck.pause();
        } else {
            if (trimming && !joinedPreview && (pos >= hi - 40 || pos < lo))
                seek(lo);
            mainDeck.play();
            if (compare && linked)
                otherDeck.play();
        }
        wake();
    }
    function seek(t) {
        restoreRate();
        frameSteps.cancel();
        reversing = false;
        remainingSide = "";
        if (compare && linked && otherDeck.duration > 0)
            t = Math.max(0, -delta, Math.min(t, dur, otherDeck.duration - delta));
        if (boostActive) booster.flush();
        mainDeck.position = Math.max(0, Math.min(dur, t));
        if (!mainDeck.playing) frameSteps.checkSeek(false);
        if (compare && linked) {
            otherDeck.position = Math.max(0, t + delta);
            if (!otherDeck.playing) frameSteps.checkSeek(true);
        }
    }
    function matchHere() {
        remainingSide = "";
        delta = otherDeck.position - pos;
        manualOrigin = matchOrigin = mainDeck.position;
        matchPanel.anchor = delta;
        linked = true;
        if (mainDeck.playing)
            otherDeck.play();
        else
            otherDeck.pause();
    }
    function nudge(side, direction) {
        if (!compare)
            return;
        mainDeck.pause();
        otherDeck.pause();
        remainingSide = "";
        frameSteps.request(side, direction, true, false, delta);
    }
    Connections {
        target: frameSteps
        function onReverseReady(target, hold) {
            if (!reversing) return;
            reverseInterval = hold;
            awaitingFrame = true;
            reverseTimeout.restart();
            mainDeck.position = target;
        }
        function onReady(side, target, partner, nudgeOnly) {
            remainingSide = "";
            const focusDeck = side === "A" ? mainDeck : otherDeck;
            const pairedDeck = side === "A" ? otherDeck : mainDeck;
            focusDeck.position = target;
            if (partner >= 0)
                pairedDeck.position = partner;
            frameSteps.checkSeek(side === "B");
            if (partner >= 0) frameSteps.checkSeek(side === "A");
            if (nudgeOnly) {
                delta = otherDeck.position - mainDeck.position;
                manualOrigin = matchOrigin = mainDeck.position;
                matchPanel.anchor = delta;
            }
        }
    }
    MatchPanel {
        id: matchPanel
        currentOffset: delta
        synced: linked
        onUseOffset: value => {
            if (!compare || value <= -dur || value >= otherDeck.duration)
                return toast("These videos don’t overlap");
            delta = value;
            matchOrigin = matchPanel.restoring ? manualOrigin : Math.max(0, -value);
            linked = true;
            seek(pos);
            if (mainDeck.playing)
                otherDeck.play();
            else
                otherDeck.pause();
        }
    }
    property var restoringPair: null
    function saveSession() {
        desk.saveSession(original, otherDeck.source, {
            a: mainDeck.position, b: otherDeck.position, delta: delta, linked: linked,
            tracks: trackPicker.sessionTracks(),
            origin: matchOrigin, manualOrigin: manualOrigin, anchor: matchPanel.anchor,
            layout: layoutMode, blend: blend, swapped: swapped, inspect: inspectedSide, marks: marks,
            sound: pairMode, mixA: mixA, mixB: mixB, linkZoom: linkZoom,
            zoomA: [zoomA.factor, zoomA.horizontal, zoomA.vertical],
            zoomB: [zoomB.factor, zoomB.horizontal, zoomB.vertical]
        });
    }
    function finishRestore() {
        const s = restoringPair;
        if (!s || !compare || !mainDeck.seekable || !otherDeck.seekable ||
            !mainDeck.hasVideo || !otherDeck.hasVideo || !dur || !otherDeck.duration)
            return;
        restoringPair = null;
        if (s.a > dur || s.b > otherDeck.duration || s.origin > dur ||
            s.delta <= -dur || s.delta >= otherDeck.duration || s.marks.some(m => m.ms > dur)) {
            stopCompare();
            toast("Session times don’t match the videos");
            return;
        }
        mainDeck.pause();
        otherDeck.pause();
        if (s.tracks && !trackPicker.restoreSessionTracks(s.tracks)) {
            stopCompare();
            toast("Saved tracks are unavailable");
            return;
        }
        mainDeck.position = s.a;
        otherDeck.position = s.b;
        delta = s.delta;
        matchOrigin = s.origin;
        manualOrigin = s.manualOrigin;
        matchPanel.anchor = s.anchor;
        swapped = !!s.swapped;
        layoutMode = s.layout;
        blend = s.blend;
        inspectedSide = s.inspect;
        sessionMarkers = true;
        marks = s.marks;
        mixA = s.mixA;
        mixB = s.mixB;
        pairMode = s.sound;
        linkZoom = s.linkZoom;
        for (let side of [zoomA, zoomB]) {
            const values = side === zoomA ? s.zoomA : s.zoomB;
            side.factor = values[0];
            side.horizontal = values[1];
            side.vertical = values[2];
        }
        linked = s.linked;
        wake();
    }
    Timer {
        running: !!restoringPair
        interval: 10000
        onTriggered: {
            stopCompare();
            toast("Couldn’t load both videos");
        }
    }
    function second(url) {
        if (!url || !desk.readable(url))
            return;
        restoringPair = null;
        closeEdit();
        lyrics = false;
        note = "";
        matcher.invalidate();
        queue = false;
        pairMode = "A";
        pairClick.stop();
        resetZoom();
        linkZoom = true;
        swapped = false;
        inspectedSide = "";
        compare = true;
        linked = false;
        delta = manualOrigin = matchOrigin = 0;
        otherDeck.source = url;
        otherDeck.position = 0;
        if (mainDeck.playing)
            otherDeck.play();
        else
            otherDeck.pause();
    }
    function stopCompare() {
        restoringPair = null;
        compareMenu.close();
        exportPair.close();
        if (compare)
            matcher.invalidate();
        pairClick.stop();
        resetZoom();
        linkZoom = true;
        swapped = false;
        inspectedSide = "";
        compare = false;
        remainingSide = "";
        otherDeck.stop();
        otherDeck.source = desk.emptyUrl();
        pairMode = "A";
        mixA = mixB = .5;
        mixMenu.close();
    }
    property var rangeUndo: []
    property var rangeRedo: []
    property bool rangeLoop: false
    readonly property var removals: {
        if (edit !== "Cut") return [];
        const sorted = cuts.concat([[lo, hi]]).sort((a,b) => a[0] - b[0]);
        let merged = [];
        for (const span of sorted) {
            const last = merged[merged.length - 1];
            if (last && span[0] <= last[1])
                last[1] = Math.max(last[1], span[1]);
            else
                merged.push([span[0],span[1]]);
        }
        return merged;
    }
    readonly property double savedDuration: edit === "Cut" ? Math.max(0, dur - removals.reduce((n, span) => n + span[1] - span[0], 0)) : hi-lo
    property real exportSpeed: 1
    property var exportCues: []
    function chosenCaptions() {
        if (!rangePanel.canRemove || !rangePanel.includePicture) return [];
        const choice = rangePanel.textChoice;
        if (choice === "Saved") return exportCues;
        if (choice === "Off") return [];
        const main = choice === "Main";
        const rows = main ? lines : secondLines;
        const result = [];
        let unchanged = true;
        for (let i = 0; i < rows.length; ++i) {
            const row = rows[i];
            const t = Math.max(0, main ? cueTime(row.t) : row.t + secondDelay);
            const rawEnd = row.end >= 0 ? row.end : rows[i+1]?.t;
            const end = main ? rowEnd(i) : rawEnd === undefined ? dur : Math.min(dur, rawEnd + secondDelay);
            if (end <= t || !row.line.trim()) continue;
            const old = exportCues[result.length];
            if (old && old.t === t && old.end === end && old.line === row.line)
                result.push(old);
            else {
                unchanged = false;
                result.push({t, end, line: row.line});
            }
        }
        return unchanged && result.length === exportCues.length ? exportCues : result;
    }
    property bool exportFlac: false
    property int exportTurn: 0
    property int exportFlip: 0
    property real exportTilt: 0
    property real exportFade: 0
    property real exportGain: 1
    function rangeState() {
        const a = crop.area;
        return {area: Qt.rect(a.x, a.y, a.width, a.height), preset: crop.preset, rangeCrop, mode: edit, from: lo, to: hi, previous: cuts.slice(), exportSpeed, exportGain, exportTurn, exportFlip, exportTilt, exportFade, exportFlac, exportCues};
    }
    function sameTimeline(state) {
        return ((!state.exportCues.length && !exportCues.length) || state.exportCues === exportCues) &&
            state.exportFlac === exportFlac && state.exportTurn === exportTurn && state.exportFlip === exportFlip && state.exportTilt === exportTilt && state.exportFade === exportFade &&
            state.exportSpeed === exportSpeed && state.exportGain === exportGain &&
            state.from === lo && state.to === hi && state.mode === edit &&
            state.previous.length === cuts.length &&
            state.previous.every((pair,i) => pair[0] === cuts[i][0] && pair[1] === cuts[i][1]);
    }
    function rememberRange(state) {
        const a = state.area, b = crop.area;
        if (state.rangeCrop === rangeCrop && state.preset === crop.preset &&
            a.x === b.x && a.y === b.y && a.width === b.width && a.height === b.height &&
            sameTimeline(state)) return;
        rangeUndo = rangeUndo.slice(-99).concat([state]);
        rangeRedo = [];
    }
    function restoreRange(redo) {
        const stack = redo ? rangeRedo : rangeUndo;
        if (!stack.length) return;
        if (redo) {
            rangeUndo = rangeUndo.concat([rangeState()]);
            rangeRedo = stack.slice(0,-1);
        } else {
            rangeRedo = rangeRedo.concat([rangeState()]);
            rangeUndo = stack.slice(0,-1);
        }
        const last = stack[stack.length - 1];
        crop.area = last.area;
        crop.preset = last.preset;
        rangeCrop = last.rangeCrop;
        if (edit === "Crop" && last.mode === "Crop") {
            exportTurn = last.exportTurn;
            exportFlip = last.exportFlip;
            exportTilt = last.exportTilt;
            return;
        }
        if (sameTimeline(last)) return;
        mainDeck.pause();
        joinedPreview = false;
        edit = last.mode;
        if (edit === "Cut") rangeLoop = false;
        cuts = last.previous;
        exportSpeed = last.exportSpeed;
        exportCues = last.exportCues;
        exportFlac = last.exportFlac;
        exportTurn = last.exportTurn;
        exportFlip = last.exportFlip;
        exportTilt = last.exportTilt;
        exportFade = last.exportFade;
        exportGain = last.exportGain;
        lo = last.from;
        hi = last.to;
        seek(lo);
    }
    function applyRange(start, finish, cutting) {
        let old = rangeState();
        mainDeck.pause();
        joinedPreview = false;
        if (edit === "Clip" || edit === "Cut")
            edit = cutting ? "Cut" : "Clip";
        if (cutting) rangeLoop = false;
        exportSpeed = rangePanel.speed;
        exportCues = chosenCaptions();
        exportFlac = rangePanel.flac;
        exportTurn = rangePanel.turn;
        exportFlip = rangePanel.includePicture ? rangePanel.flip : 0;
        exportTilt = rangePanel.includePicture ? rangePanel.tilt : 0;
        exportFade = rangePanel.fadeSeconds;
        exportGain = rangePanel.gain;
        lo = start;
        hi = finish;
        rememberRange(old);
        seek(lo);
    }
    function addCut() {
        if (edit !== "Cut" || hi <= lo || cuts.some(span => span[0] === lo && span[1] === hi)) return;
        const old = rangeState();
        joinedPreview = false;
        mainDeck.pause();
        cuts = cuts.concat([[lo, hi]]);
        rememberRange(old);
    }
    RangePanel {
        id: rangePanel
        primaryAvailable: r.lines.length > 0 && !r.plainText
        secondaryAvailable: r.secondLines.length > 0
        video: !r.music
        sound: mainDeck.activeAudioTrack >= 0
        parser: lineEditor
        duration: dur
        onAccepted: (start, finish, cutting) => r.applyRange(start, finish, cutting)
        onCropAccepted: area => {
            const old = r.rangeState();
            crop.area = area;
            crop.preset = -1;
            r.exportTurn = turn;
            r.exportFlip = flip;
            r.exportTilt = tilt;
            r.rememberRange(old);
        }
    }
    Shortcut {
        sequences: [StandardKey.Undo]
        enabled: (trimming || edit === "Crop") && !extraPanel && !tools.visible && !lineEditor.visible
        onActivated: restoreRange(false)
    }
    Shortcut {
        sequences: [StandardKey.Redo]
        enabled: (trimming || edit === "Crop") && !extraPanel && !tools.visible && !lineEditor.visible
        onActivated: restoreRange(true)
    }
    function closeEdit() {
        rangePanel.close();
        exportCues = [];
        rangeUndo = rangeRedo = [];
        rangeLoop = false;
        edit = "";
        cuts = [];
        joinedPreview = false;
        sheet = "";
        desk.stopStrip();
    }
    function tool(m) {
        queue = false;
        if (m === "Frame" || m === "Audio" || m === "Transcript") {
            desk.save(m, m === "Frame" ? pos : 0, dur, 0, 0, 1, 1);
            return;
        }
        stopCompare();
        lyrics = false;
        fill = false;
        rotationDegrees = 0;
        mirror = false;
        if (m !== "Crop")
            mainDeck.pause();
        pointA = pointB = -1;
        note = "";
        rangeCrop = false;
        exportCues = [];
        exportFlac = false;
        exportTurn = exportFlip = exportTilt = exportFade = 0;
        exportSpeed = exportGain = 1;
        rangeUndo = rangeRedo = cuts = [];
        rangeLoop = joinedPreview = false;
        edit = m;
        lo = Math.min(pos, Math.max(0, dur - 1000));
        hi = Math.min(dur, lo + (m === "Frames" ? 1000 : 15000));
        if (trimming && outPoint > Math.max(0, inPoint)) {
            lo = Math.max(0, inPoint);
            hi = outPoint;
            inPoint = -1;
            outPoint = -1;
            seek(lo);
        }
        crop.area = Qt.rect(.1, .1, .8, .8);
        crop.preset = -1;
        if (trimming && !music)
            desk.thumbnails();
    }
    function saveCroppedStill() {
        if (edit !== "Crop" || !picture.width || !picture.height) return;
        mainDeck.pause();
        desk.save("Frame", pos, dur, crop.x / picture.width, crop.y / picture.height,
                  crop.width / picture.width, crop.height / picture.height);
    }
    property var pendingPlan: null
    function savePlan() {
        const area = crop.area;
        desk.savePlan(original, Object.assign(rangeState(), {
            duration: dur, rangeCrop: rangeCrop, format: rangeFormat,
            area: [area.x, area.y, area.width, area.height],
            audio: mainDeck.activeAudioTrack, video: mainDeck.activeVideoTrack
        }));
    }
    Timer {
        interval: 60
        running: !!pendingPlan
        repeat: true
        onTriggered: {
            const plan = pendingPlan;
            if (!plan) return;
            if (Date.now() > plan.deadline || error) {
                pendingPlan = null;
                toast("Couldn’t open this edit");
                return;
            }
            if (!mainDeck.seekable || mainDeck.duration <= 0 || (!mainDeck.hasVideo && !mainDeck.hasAudio)) return;
            pendingPlan = null;
            if (Math.abs(plan.duration - dur) > 250 || plan.video >= mainDeck.videoTracks.length ||
                plan.audio >= mainDeck.audioTracks.length || (plan.video < 0 && !music) ||
                (music && (plan.audio < 0 || !["Clip","Cut"].includes(plan.mode)))) {
                toast("This edit doesn’t match the file");
                return;
            }
            mainDeck.pause();
            mainDeck.activeAudioTrack = plan.audio;
            mainDeck.activeVideoTrack = plan.video;
            tool(plan.mode);
            lo = Math.max(0, Math.min(dur, plan.from));
            hi = Math.max(lo, Math.min(dur, plan.to));
            cuts = plan.previous;
            exportSpeed = plan.exportSpeed ?? 1;
            exportCues = plan.exportCues ?? [];
            exportFlac = plan.exportFlac ?? false;
            exportTurn = plan.exportTurn ?? 0;
            exportFlip = plan.exportFlip ?? 0;
            exportTilt = plan.exportTilt ?? 0;
            exportFade = plan.exportFade ?? 0;
            exportGain = plan.exportGain ?? 1;
            rangeCrop = plan.rangeCrop;
            rangeFormat = plan.format;
            crop.area = Qt.rect(...plan.area);
            seek(lo);
        }
    }
    function saveEdit() {
        let w = Math.max(1, picture.width), h = Math.max(1, picture.height);
        if (edit === "Frames") {
            if (rangeSaving) return;
            savingSource = original;
            let rect = rangeCrop ? [crop.x / w, crop.y / h, crop.width / w, crop.height / h] : [];
            rangeSaving = markers.sequence(original, dur, lo, hi, rangeFormat, rect);
            return;
        }
        if (trimming && (!rangeCrop || music || exportFlac)) {
            desk.save(edit, lo, hi, 0, 0, 1, 1);
            return;
        }
        desk.save(edit, edit === "Crop" ? 0 : lo, edit === "Crop" ? dur : hi, crop.x / w, crop.y / h, crop.width / w, crop.height / h);
    }
    property var secondLines: []
    property int secondIndex: -1
    property bool browseSecond: false
    readonly property var transcriptRows: browseSecond ? secondLines : lines
    readonly property int transcriptIndex: browseSecond ? secondIndex : currentLine
    onBrowseSecondChanged: {
        clearHits();
        selectedStart = selectedEnd = -1;
        wordsView.follow = true;
    }
    function transcriptTime(t) {
        return browseSecond ? Math.max(0, t + secondDelay) : cueTime(t);
    }
    function transcriptEnd(i) {
        if (!browseSecond) return rowEnd(i);
        const row = secondLines[i];
        if (!row) return 0;
        const end = row.end >= 0 ? row.end : secondLines[i+1]?.t;
        return end === undefined ? dur : Math.min(dur, end + secondDelay);
    }
    property int selectedStart: -1
    property int selectedEnd: -1
    property int foundLine: -1
    property var phraseHits: null
    property int hitIndex: -1
    onLinesChanged: clearHits()
    function clearHits() {
        foundLine = hitIndex = -1;
        phraseHits = null;
    }
    property bool timestamps: false
    property var corrections: []
    readonly property bool plainText: lines.length === 1 && lines[0].plain === true
    readonly property int firstLine: selectedStart >= 0 ? Math.min(selectedStart, selectedEnd) : transcriptIndex
    readonly property int lastLine: selectedStart >= 0 ? Math.max(selectedStart, selectedEnd) : transcriptIndex
    readonly property bool canEdit: firstLine >= 0 && lastLine < transcriptRows.length
    function resetWords() {
        browseSecond = false;
        secondLines = [];
        secondIndex = -1;
        secondDelay = 0;
        selectedStart = selectedEnd = foundLine = -1;
        corrections = [];
        cueRate = 1;
        syncPoint = null;
        lineDelay = 0;
        search.clear();
        lineEditor.close();
    }
    function lyricIndex(parts, time) {
        let left=0, right=parts.length;
        while (left < right) {
            const mid = (left + right) >> 1;
            if (cueTime(parts[mid].t) <= time) left = mid + 1;
            else right = mid;
        }
        return left - 1;
    }
    function lyricText(parts, active) {
        return parts.map((word, index) => {
            const safe = word.line.replace(/&/g,"&amp;").replace(/</g,"&lt;").replace(/>/g,"&gt;");
            return index <= active ? safe : "<font color='#acaab0'>" + safe + "</font>";
        }).join("");
    }
    function clipWord(index, character) {
        const parts = lines[index]?.words;
        if (!parts || character < 0) return;
        let offset = 0;
        for (let i = 0; i < parts.length; ++i) {
            offset += parts[i].line.length;
            if (character >= offset && i+1 < parts.length) continue;
            const start = Math.max(0, cueTime(parts[i].t));
            const end = Math.min(rowEnd(index), i+1 < parts.length ? cueTime(parts[i+1].t) : dur);
            if (end <= start) return;
            tool("Clip");
            lo = start;
            hi = end;
            seek(start);
            return;
        }
    }
    function cueTime(source) {
        return Math.round(source * cueRate + lineDelay);
    }
    function anchorLine(index) {
        if (index < 0 || index >= lines.length || plainText)
            return;
        let source = lines[index].t;
        if (!syncPoint || source === syncPoint.source) {
            syncPoint = {
                source: source,
                video: pos,
                index: index
            };
            lineEditor.close();
            toast("First point set. Match a later line to its sound.");
            return;
        }
        let rate = (pos - syncPoint.video) / (source - syncPoint.source);
        if (source <= syncPoint.source || pos <= syncPoint.video || rate < .5 || rate > 2) {
            lineEditor.error = "Choose a later line at its matching playback time.";
            return;
        }
        corrections = corrections.slice(-49).concat([
            {
                index: -2,
                delay: lineDelay,
                rate: cueRate
            }
        ]);
        cueRate = rate;
        lineDelay = syncPoint.video - syncPoint.source * rate;
        syncPoint = null;
        lineEditor.close();
        findLine();
        toast("Adjusted timing   ·   Undo in Words");
    }
    function rowAt(rows, time) {
        let l = 0, h = rows.length;
        while (l < h) {
            let m = (l + h) >> 1;
            if (rows[m].t <= time)
                l = m + 1;
            else
                h = m;
        }
        if (!l)
            return -1;
        let row = rows[l - 1];
        return row.end >= 0 && time >= row.end ? -1 : l - 1;
    }
    function rowEnd(i) {
        return lines[i].end >= 0 ? Math.min(dur, cueTime(lines[i].end)) : i + 1 < lines.length ? Math.min(dur, cueTime(lines[i + 1].t)) : dur;
    }
    function replaceSecond(rows) {
        if (browseSecond) {
            selectedStart = selectedEnd = -1;
            clearHits();
            if (!rows.length) browseSecond = false;
        }
        secondDelay = 0;
        secondLines = rows;
        secondIndex = -1;
        corrections = corrections.filter(item => item.index !== -3);
        findLine();
    }
    function adjustTiming(second, step) {
        if (second ? !secondLines.length : (!lines.length || plainText)) return;
        const old = second ? secondDelay : lineDelay;
        const next = step === 0 ? 0 : old + step;
        if (next === old) return;
        corrections = corrections.slice(-49).concat([{index: second ? -3 : -1, delay: old}]);
        if (second) secondDelay = next;
        else {
            syncPoint = null;
            lineDelay = next;
        }
        findLine();
    }
    function findLine() {
        currentLine = plainText ? 0 : rowAt(lines, (pos - lineDelay + .00001) / cueRate);
        if (secondLines.length)
            secondIndex = rowAt(secondLines, pos - secondDelay);
    }
    function chooseLine(i, extend) {
        if (i < 0 || i >= transcriptRows.length)
            return;
        if (!extend || selectedStart < 0)
            selectedStart = i;
        selectedEnd = i;
        wordsView.follow = false;
    }
    function nextHit() { visitHit(1); }
    function visitHit(direction) {
        const q = search.text.trim();
        if (!q) return;
        if (phraseHits === null)
            phraseHits = desk.findPhrases(transcriptRows.map(row => row.line), q);
        const count = phraseHits.length;
        if (!count) return toast("No matching line");
        hitIndex = hitIndex < 0 ? (direction < 0 ? count-1 : 0) : (hitIndex + direction + count) % count;
        const hit = phraseHits[hitIndex];
        foundLine = hit[0];
        chooseLine(hit[0], false);
        selectedEnd = hit[1];
        if (!plainText) seek(transcriptTime(transcriptRows[foundLine].t));
        wordsView.positionViewAtIndex(foundLine, ListView.Center);
    }
    function passage(all) {
        let start = all ? 0 : firstLine, end = all ? transcriptRows.length - 1 : lastLine;
        if (start < 0)
            return "";
        return transcriptRows.slice(start, end + 1).map(row => (timestamps && !plainText ? "[" + lineEditor.stamp(transcriptTime(row.t)) + "] " : "") + row.line).join("\n");
    }
    function chosenSpan() {
        if (!canEdit || plainText)
            return null;
        let start = Math.max(0, transcriptTime(transcriptRows[firstLine].t)), end = transcriptEnd(lastLine);
        return end > start ? [start, end] : null;
    }
    function savePassage() {
        let span = chosenSpan();
        if (!span)
            return toast("Select timed lines first");
        let subset = transcriptRows.slice(firstLine, lastLine + 1).map((row, i) => ({
                    t: Math.max(0, transcriptTime(row.t) - span[0]),
                    end: transcriptEnd(i + firstLine) - span[0],
                    line: row.line
                }));
        studio.write("srt", track.title + " · Selection", subset, span[1] - span[0], 0);
    }
    function editLine(index) {
        if (browseSecond) return;
        if (index < 0 || index >= lines.length)
            return;
        mainDeck.pause();
        if (compare && linked)
            otherDeck.pause();
        let row = lines[index];
        lineEditor.showLine(index, row.line, cueTime(row.t), rowEnd(index), !plainText);
    }
    function undoWords() {
        if (!corrections.length)
            return;
        let previous = corrections[corrections.length - 1];
        corrections = corrections.slice(0, -1);
        if (previous.index !== -3) syncPoint = null;
        if (previous.index === -3) {
            secondDelay = previous.delay;
        } else if (previous.index < 0) {
            lineDelay = previous.delay;
            if (previous.index === -2)
                cueRate = previous.rate;
        } else {
            let next = lines.slice();
            next[previous.index] = previous.row;
            lines = next;
        }
        findLine();
    }
    CueEditor {
        id: lineEditor
        mediaTime: pos
        anchorSet: !!syncPoint
        onAnchor: index => anchorLine(index)
        onCommit: (index, words, start, end) => {
            if (index < 0 || index >= lines.length)
                return;
            let t = (start - lineDelay) / cueRate, stop = (end - lineDelay) / cueRate;
            if (!plainText) {
                if (end > dur || start < 0 || t < 0) {
                    lineEditor.error = "Keep both times inside this track.";
                    return;
                }
                if ((index > 0 && t < lines[index - 1].t) || (index + 1 < lines.length && t >= lines[index + 1].t)) {
                    lineEditor.error = "Keep the start between the neighbouring lines.";
                    return;
                }
            }
            let next = lines.slice();
            corrections = corrections.slice(-49).concat([
                {
                    index: index,
                    row: next[index]
                }
            ]);
            syncPoint = null;
            next[index] = plainText ? {
                t: 0,
                end: -1,
                plain: true,
                line: words
            } : {
                t: t,
                end: stop,
                line: words
            };
            lines = next;
            chooseLine(index, false);
            findLine();
            close();
        }
    }
    onPosChanged: {
        if (lines.length)
            findLine();
        if (mainDeck.playing && (skipping || pointB > 0 || trimming))
            Qt.callLater(r.checkPlaybackBounds);
    }
    function checkPlaybackBounds() {
        if (allowGaps) {
            if (listening.fastGap(pos)) {
                if (!normalRate) {
                    normalRate = mainDeck.playbackRate;
                    mainDeck.playbackRate = Math.min(4, normalRate * 2);
                }
                return;
            }
            restoreRate();
            let nextTime = listening.target(pos);
            if (nextTime > pos) {
                seek(Math.min(nextTime, dur));
                return;
            }
        }
        if (intervalLoop && pos >= pointB && mainDeck.playing) {
            seek(pointA);
            return;
        }
        if (joinedPreview && edit === "Cut" && mainDeck.playing) {
            let section = removals.find(span => pos >= span[0] && pos < span[1]);
            if (section) {
                if (section[1] >= dur) {
                    mainDeck.pause();
                    joinedPreview = false;
                    seek(0);
                } else seek(section[1]);
            }
        } else if (trimming && mainDeck.playing && pos >= hi - 20) {
            if (!rangeLoop) mainDeck.pause();
            seek(lo);
        }
    }
    Binding {
        target: mainSound
        property: "muted"
        value: headless || boostActive || (compare && gainA === 0)
    }
    Binding {
        target: otherSound
        property: "muted"
        value: headless || !compare || gainB === 0
    }
    Component.onCompleted: {
        mainDeck.videoOutput = video;
        otherDeck.videoOutput = videoB;
        refreshRecents();
    }
    Connections {
        target: studio
        ignoreUnknownSignals: true
        function onRecentsChanged() {
            r.refreshRecents();
        }
        function onRecentThumbReady(url, thumbUrl) {
            if (!url || !thumbUrl)
                return;
            let next = Object.assign({}, r.recentThumbs);
            next[url] = thumbUrl;
            r.recentThumbs = next;
        }
        function onCacheCleared() {
            r.recentThumbs = ({});
            if (r.idx < 0)
                r.refreshRecents();
        }
    }
    Connections {
        target: desk
        function onDetails(key, row) {
            let i = list.findIndex(t => t.url === key && !t.cueTracks);
            if (i >= 0 && list.length <= 500) {
                let q = list.slice();
                q[i] = Object.assign({}, row, {
                    artIndex: q[i].artIndex
                });
                list = q;
            }
        }
        function onEditOpened(first, state) {
            if (!desk.readable(first.url)) return toast("Couldn’t open this file");
            queue = false;
            if (mini) miniMode();
            let n = list.findIndex(item => item.url === first.url);
            if (n < 0) {
                n = list.length;
                list = list.concat([Object.assign({}, first, {artIndex: n % 4})]);
                bag = [];
            }
            selectTrack(n, true);
            pendingPlan = Object.assign({}, state, {deadline: Date.now() + 10000});
        }
        function onSessionOpened(first, secondUrl, state) {
            if (!desk.readable(first.url) || !desk.readable(secondUrl))
                return toast("Couldn’t open both videos");
            queue = false;
            if (mini) miniMode();
            let n = list.findIndex(item => item.url === first.url);
            if (n < 0) {
                n = list.length;
                list = list.concat([Object.assign({}, first, {artIndex: n % 4})]);
                bag = [];
            }
            selectTrack(n, true);
            r.second(secondUrl);
            restoringPair = state;
            Qt.callLater(r.finishRestore);
        }
        function onAdded(items) {
            if (!items.length)
                return;
            let n = list.length;
            list = list.concat(items.map((item, i) => Object.assign({}, item, {
                    artIndex: (n + i) % 4
                })));
            bag = [];
            if (!queue || idx < 0 || error)
                select(n);
            else
                toast("Added to queue");
        }
        function onSecondWords(rows) {
            replaceSecond(rows);
            toast("Second captions ready");
        }
        function onWords(rows) {
            desk.cancelSongText();
            resetWords();
            wordsView.follow = true;
            lines = rows;
            findLine();
            lyrics = true;
        }
        function onChaptersReady(rows) {
            showChapters(rows);
        }
        function onPalette(color) {
            albumColor = color;
        }
        function onPreview(path) {
            previewUrl = path;
        }
        function onEnhanced(url) {
            if (pendingEffect === "Equalizer")
                equalizer.settings = pendingSound;
            let processed = url.toString() !== original;
            effect = processed ? (pendingEffect || "Auto bass") : "Original";
            pendingEffect = "";
            if (processed || bass)
                changeSound(url, processed);
            else
                bassPending = false;
        }
        function onNotice(t) {
            if (t.startsWith("Could not") || t.startsWith("Sound previews"))
                bassPending = false;
            if (t === "Saving…")
                busy = true;
            else
                toast(t);
        }
        function onRecovered(source, copy, length, expected, streams) {
            if (source !== original) return;
            recoveredFile = copy;
            recoveredStatus = streams + " · " + clock(length);
            if (expected > length + 250) recoveredStatus += " · Missing tail " + clock(expected - length);
        }
        function onFinished(t) {
            busy = false;
            if (recoveredFile && t.startsWith("Saved to Recovered")) {
                toast("Open copy · " + recoveredStatus);
                return;
            }
            toast(t);
            if (t.startsWith("Saved"))
                closeEdit();
        }
        function onFrames(f) {
            sheet = f;
        }
    }
    Connections {
        target: mainDeck
        function onPlayingChanged() {
            if (mainDeck.playing)
                reversing = false;
            else if (idx >= 0)
                r.saveCurrentRecent();
        }
        function onDurationChanged() {
            if (idx >= 0 && mainDeck.duration > 0)
                r.saveCurrentRecent();
        }
        function onSourceChanged() {
            reversing = false;
            if (!swappingSound)
                resetBoostSafety();
        }
        function onMetaDataChanged() {
            if (!bass && music && !cover) {
                const embedded = desk.artwork();
                if (embedded) cover = embedded;
            }
        }
        function onErrorOccurred(e, s) {
            error = "Couldn’t play this file";
            wake();
        }
        function onSeekableChanged() { if (restoringPair) Qt.callLater(r.finishRestore); }
        function onHasVideoChanged() { if (restoringPair) Qt.callLater(r.finishRestore); }
        function onMediaStatusChanged() {
            if (restoringPair) Qt.callLater(r.finishRestore);
            if (mainDeck.mediaStatus === MediaPlayer.LoadedMedia && !bass && idx >= 0 && !track.music && mainDeck.hasAudio && !mainDeck.hasVideo && mainDeck.source.toString() === original) {
                let q = list.slice();
                q[idx] = Object.assign({}, q[idx], { music: true });
                list = q;
                loudness.select(original);
            }
            if ((mainDeck.mediaStatus === MediaPlayer.LoadedMedia || mainDeck.mediaStatus === MediaPlayer.BufferedMedia) && music && !cover)
                albumArt.request(original, true);
            if (seekLastCue && mainDeck.mediaStatus === MediaPlayer.LoadedMedia) {
                seekLastCue = false;
                soundResume = -1;
                const tracks = (track.cueTracks || []).filter(row => row.t < mainDeck.duration);
                if (tracks.length) mainDeck.position = tracks[tracks.length - 1].t;
            }
            if (soundResume >= 0 && mainDeck.mediaStatus === MediaPlayer.LoadedMedia) {
                let resumeAt = soundResume;
                soundResume = -1;
                mainDeck.position = resumeAt;
                if (mainDeck.duration > 0)
                    r.saveCurrentRecent(resumeAt);
            }
            if (mainDeck.mediaStatus === MediaPlayer.EndOfMedia) {
                if (!edit && !intervalLoop && !loop && mainDeck.duration > 0)
                    r.saveCurrentRecent(mainDeck.duration);
                joinedPreview = false;
                if (edit) {
                    seek(lo);
                    if (rangeLoop && trimming) Qt.callLater(() => { if (rangeLoop && trimming) mainDeck.play(); });
                    return;
                }
                if (intervalLoop && !compare) {
                    // Some backends stop before the final position change.
                    // Let the end transition finish before resuming this source.
                    const source = mainDeck.source.toString();
                    Qt.callLater(() => {
                        if (intervalLoop && !compare && mainDeck.source.toString() === source &&
                                mainDeck.mediaStatus === MediaPlayer.EndOfMedia) {
                            seek(pointA);
                            mainDeck.play();
                        }
                    });
                    return;
                }
                if (compare && linked) {
                    endOverlap("A");
                } else if (loop) {
                    seek(0);
                    mainDeck.play();
                } else if (!compare)
                    Qt.callLater(() => {
                        if (mainDeck.mediaStatus === MediaPlayer.EndOfMedia && !compare && !edit)
                            advance(true);
                    });
            }
        }
    }
    Connections {
        target: otherDeck
        function onErrorOccurred(e, s) {
            stopCompare();
            toast("Couldn’t open the second video");
        }
        function onSeekableChanged() { if (restoringPair) Qt.callLater(r.finishRestore); }
        function onHasVideoChanged() { if (restoringPair) Qt.callLater(r.finishRestore); }
        function onMediaStatusChanged() {
            if (restoringPair) Qt.callLater(r.finishRestore);
            if (otherDeck.mediaStatus === MediaPlayer.EndOfMedia && compare && linked) {
                endOverlap("B");
            }
        }
    }
    Timer {
        interval: 250
        running: compare && linked && mainDeck.playing
        repeat: true
        onTriggered: {
            let t = pos + delta;
            if (t >= 0 && t < otherDeck.duration && Math.abs(otherDeck.position - t) > 85) {
                otherDeck.position = t;
                otherDeck.play();
            }
        }
    }
    Timer {
        id: recentSyncTimer
        interval: 10000
        repeat: true
        running: idx >= 0 && mainDeck.playing && !error && !missingMedia && original.startsWith("file:")
        onTriggered: r.saveCurrentRecent()
    }
    readonly property bool videoPlayingActive: idx >= 0 && !music && !error && (mainDeck.playing || reversing)
    onVideoPlayingActiveChanged: {
        if (typeof keepAwake !== "undefined" && keepAwake)
            keepAwake.setActive(videoPlayingActive);
    }
    function syncNowPlaying() {
        if (typeof nowPlaying === "undefined" || !nowPlaying)
            return;
        if (idx < 0 || error) {
            nowPlaying.clear();
            return;
        }
        const art = cover || recentThumbs[original] || "";
        nowPlaying.update(
            track.title || track.filename || "",
            track.artist || "",
            track.album || "",
            art,
            mainDeck.duration > 0 ? mainDeck.duration : (track.duration || 0),
            pos,
            mainDeck.playbackRate || 1.0,
            mainDeck.playing || reversing,
            list.length > 1,
            list.length > 1 || pos > 3500
        );
    }
    onErrorChanged: syncNowPlaying()
    onCoverChanged: syncNowPlaying()
    Connections {
        target: typeof nowPlaying !== "undefined" ? nowPlaying : null
        function onPlayRequested() {
            if (idx >= 0 && !mainDeck.playing && !reversing)
                toggle();
        }
        function onPauseRequested() {
            if (idx >= 0 && (mainDeck.playing || reversing))
                toggle();
        }
        function onToggleRequested() {
            if (idx >= 0)
                toggle();
        }
        function onNextRequested() {
            if (list.length > 1)
                step(1);
        }
        function onPreviousRequested() {
            if (idx < 0)
                return;
            if (pos > 3500)
                seek(0);
            else if (list.length > 1)
                step(-1);
        }
        function onSeekRequested(ms) {
            if (idx >= 0 && mainDeck.seekable)
                seek(ms);
        }
    }
    Connections {
        target: mainDeck
        function onPlayingChanged() { r.syncNowPlaying(); }
        function onDurationChanged() { r.syncNowPlaying(); }
        function onPlaybackRateChanged() { r.syncNowPlaying(); }
    }
    Timer {
        interval: 5000
        repeat: true
        running: idx >= 0 && (mainDeck.playing || reversing) && !error
        onTriggered: r.syncNowPlaying()
    }
    Shortcut {
        sequence: "Ctrl+Shift+C"
        objectName: "shortcutCopyFrame"
        enabled: !extraPanel && idx >= 0 && !music && !error && !lineEditor.visible && !search.activeFocus && !filterText.activeFocus && !tools.visible
        onActivated: desk.copyFrame()
    }
    Timer {
        id: fade
        interval: 2100
        onTriggered: awake = false
    }
    Timer {
        id: timeout
        interval: 3800
        onTriggered: note = ""
    }
    HoverHandler {
        id: windowHover
        property point previous: Qt.point(-10, -10)
        onPointChanged: {
            let p = point.position;
            if (Math.abs(p.x - previous.x) + Math.abs(p.y - previous.y) > 1) {
                previous = p;
                r.wake();
            }
        }
        cursorShape: chrome.opacity === 0 ? Qt.BlankCursor : Qt.ArrowCursor
    }
    DropArea {
        anchors.fill: parent
        onDropped: drop => desk.drop(drop.urls)
    }
    Shortcut {
        sequence: r.keyBindings["Play or pause"]
        objectName: "shortcutPlay or pause"
        enabled: !extraPanel && idx >= 0 && !lineEditor.visible && !search.activeFocus && !filterText.activeFocus && !tools.visible
        onActivated: toggle()
    }
    Shortcut {
        sequence: r.keyBindings["Back 5 seconds"]
        objectName: "shortcutBack 5 seconds"
        enabled: !extraPanel && !lineEditor.visible && !search.activeFocus && !filterText.activeFocus && !tools.visible
        onActivated: seek(pos - 5000)
    }
    Shortcut {
        sequence: r.keyBindings["Forward 5 seconds"]
        objectName: "shortcutForward 5 seconds"
        enabled: !extraPanel && !lineEditor.visible && !search.activeFocus && !filterText.activeFocus && !tools.visible
        onActivated: seek(pos + 5000)
    }
    Shortcut {
        sequence: r.keyBindings["Previous frame"]
        objectName: "shortcutPrevious frame"
        enabled: !extraPanel && !lineEditor.visible && !search.activeFocus && !filterText.activeFocus && !tools.visible && !music
        onActivated: step(-1)
    }
    Shortcut {
        sequence: r.keyBindings["Next frame"]
        objectName: "shortcutNext frame"
        enabled: !extraPanel && !lineEditor.visible && !search.activeFocus && !filterText.activeFocus && !tools.visible && !music
        onActivated: step(1)
    }
    Shortcut {
        sequence: r.keyBindings["Set loop"]
        objectName: "shortcutSet loop"
        enabled: !extraPanel && idx >= 0 && !lineEditor.visible && !search.activeFocus && !filterText.activeFocus && !tools.visible
        onActivated: setRange()
    }
    Shortcut {
        sequence: r.keyBindings["Add bookmark"]
        objectName: "shortcutAdd bookmark"
        enabled: !extraPanel && idx >= 0 && !lineEditor.visible && !search.activeFocus && !filterText.activeFocus && !tools.visible
        onActivated: {
            addMarker();
            toast("Marked " + clock(pos));
        }
    }
    Shortcut {
        sequence: r.keyBindings["Full screen"]
        objectName: "shortcutFull screen"
        enabled: !extraPanel && !lineEditor.visible && !search.activeFocus && !filterText.activeFocus && !tools.visible
        onActivated: toggleFull()
    }
    Shortcut {
        sequence: r.keyBindings["Show queue"]
        objectName: "shortcutShow queue"
        enabled: !extraPanel && !lineEditor.visible && !search.activeFocus && !filterText.activeFocus && !tools.visible
        onActivated: if (!compare && !mini && !edit && idx >= 0)
            queue = !queue
    }
    Shortcut {
        enabled: !extraPanel && !lineEditor.visible
        sequences: [StandardKey.Open]
        onActivated: openMedia()
    }
    Shortcut {
        enabled: !extraPanel && !compareMenu.visible && !exportPair.visible && !mixMenu.visible && !lineEditor.visible && !infoPanel.visible && !batchPanel.visible
        sequence: "Escape"
        onActivated: {
            if (sleepOptions.visible) sleepOptions.close();
            else if (tools.visible && (tools.section || tools.advanced)) tools.back();
            else if (tools.visible) tools.close();
            else if (filtering && queue) {
                filtering = false;
                filterText.clear();
                r.forceActiveFocus();
            }
            else if (options.visible)
                options.close();
            else if (edit)
                closeEdit();
            else if (lyrics)
                lyrics = false;
            else if (queue)
                queue = false;
            else if (inspectedSide)
                inspectedSide = "";
            else if (compare)
                stopCompare();
            else if (full)
                toggleFull();
        }
    }
    function preciseClock(t) {
        let ms = Math.round(Math.max(0,t));
        return clock(ms) + "." + String(ms % 1000).padStart(3, "0");
    }
    function shortClock(t) {
        let tenths = Math.round(Math.max(0, t) / 100);
        return clock(Math.floor(tenths / 10) * 1000) + "." + String(tenths % 10);
    }
    function setEdgeFromPlayhead(isEnd) {
        if (!trimming || dur <= 0) return;
        const old = rangeState();
        const now = Math.max(0, Math.min(dur, Math.round(pos)));
        joinedPreview = false;
        if (isEnd) {
            const nextHi = Math.max(80, now);
            if (nextHi <= lo + 80)
                lo = Math.max(0, nextHi - 1000);
            hi = nextHi;
        } else {
            const nextLo = Math.min(Math.max(0, dur - 80), now);
            if (nextLo >= hi - 80)
                hi = Math.min(dur, nextLo + 1000);
            lo = nextLo;
        }
        rememberRange(old);
    }
    function clock(t) {
        let n = Math.floor(Math.max(t, 0) / 1000);
        return (n >= 3600 ? Math.floor(n / 3600) + ":" : "") + String(Math.floor(n / 60) % 60).padStart(2, "0") + ":" + String(n % 60).padStart(2, "0");
    }
    component LabelText: Text {
        textFormat: Text.PlainText
        color: "white"
        font.pixelSize: 14
        elide: Text.ElideRight
    }
    component Logo: Row {
        spacing: 10
        Row {
            rotation: 15
            spacing: 3
            height: 26
            Repeater {
                model: [12, 21, 26, 15]
                Rectangle {
                    required property int modelData
                    width: 3.5
                    height: modelData
                    radius: 2
                    color: "white"
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
        LabelText {
            text: "Rewave"
            font.weight: 600
            font.letterSpacing: -.8
            font.pixelSize: 20
        }
    }
    Connections {
        target: albumArt
        function onReady(key, location, tone, main) {
            if (main && key === original && location) {
                if (!cover) cover = location;
                if (tone) albumColor = tone;
            }
        }
    }
    component Cover: Rectangle {
        id: art
        property int number: 0
        property string url: ""
        property string media: list[number]?.url || ""
        property string actual: ""
        property string artSource: url || actual
        property bool movie: !!list[number] && !list[number].music
        readonly property bool wantsArt: visible && !!media && (movie ? queue : number !== idx)
        onMediaChanged: {
            actual = "";
            if (wantsArt)
                fetch.restart();
        }
        onWantsArtChanged: if (wantsArt) fetch.restart()
        Component.onCompleted: if (wantsArt)
            fetch.restart()
        Timer {
            id: fetch
            interval: 180
            onTriggered: if (art.wantsArt) {
                if (art.movie) desk.thumbnail(art.media);
                else albumArt.request(art.media, false);
            }
        }
        Connections {
            target: albumArt
            function onReady(key, location, tone, main) {
                if (!main && key === art.media) art.actual = location;
            }
        }
        Connections {
            target: desk
            function onThumb(key, url) {
                if (key === art.media)
                    art.actual = url;
            }
        }
        height: width
        radius: Math.min(15, width * .14)
        color: "#27212c"
        clip: true
        Rectangle {
            id: mask
            anchors.fill: parent
            radius: art.radius
            layer.enabled: art.visible && !!art.artSource && GraphicsInfo.api !== GraphicsInfo.Software
            visible: false
        }
        LabelText {
            visible: art.movie && artworkImage.status !== Image.Ready
            anchors.centerIn: parent
            width: parent.width - 4
            horizontalAlignment: Text.AlignHCenter
            property string code: list[art.number]?.episode || ""
            text: code ? code.slice(code.indexOf("E")) : list[art.number]?.kind || ""
            color: "#bcb6c5"
            font.pixelSize: 10
            font.weight: 600
        }
        Image {
            id: artworkImage
            anchors.fill: parent
            layer.enabled: art.visible && !!art.artSource && GraphicsInfo.api !== GraphicsInfo.Software
            layer.effect: MultiEffect {
                maskEnabled: true
                maskSource: mask
                maskThresholdMin: .5
                maskSpreadAtMin: 1
            }
            fillMode: Image.PreserveAspectCrop
            source: art.visible ? (art.artSource || (movie ? "" : "image://covers/" + (list[art.number]?.artIndex ?? (art.number % 4)))) : ""
            cache: !art.artSource
            sourceSize: Qt.size(Math.round(art.width * 2), Math.round(art.width * 2))
            asynchronous: !!art.artSource
        }
    }
    component Bar: Item {
        id: bar
        property real ratio: 0
        property bool previews: false
        Timer {
            id: hoverWait
            interval: 150
            onTriggered: if (bar.visible && bar.previews && zone.containsMouse && !zone.pressed)
                desk.request("preview", zone.mouseX / bar.width * dur)
        }
        Rectangle {
            visible: bar.previews && zone.containsMouse && !zone.pressed
            z: 5
            radius: 8
            color: "#ee151419"
            width: 148
            height: previewUrl ? 106 : 30
            y: -height - 4
            x: Math.max(0, Math.min(bar.width - width, zone.mouseX - width / 2))
            Image {
                source: bar.previews ? previewUrl : ""
                x: 4
                y: 4
                width: 140
                height: 78
                fillMode: Image.PreserveAspectFit
                cache: false
            }
            LabelText {
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height - 22
                text: clock(zone.mouseX / bar.width * dur)
                font.pixelSize: 11
            }
        }
        signal change(real part)
        height: 24
        Rectangle {
            width: parent.width
            height: zone.containsMouse ? 5 : 3
            radius: 3
            anchors.verticalCenter: parent.verticalCenter
            color: "#40ffffff"
            Rectangle {
                height: parent.height
                radius: 3
                color: "white"
                width: parent.width * Math.max(0, Math.min(1, bar.ratio))
                Rectangle {
                    visible: zone.containsMouse
                    width: 11
                    height: 11
                    radius: 6
                    color: "white"
                    anchors.verticalCenter: parent.verticalCenter
                    x: parent.width - 5
                }
            }
        }
        MouseArea {
            id: zone
            anchors.fill: parent
            hoverEnabled: true
            function update(m) {
                bar.change(Math.max(0, Math.min(1, m.x / width)));
            }
            function clearHover() {
                if (!bar.previews) return;
                hoverWait.stop();
                desk.request("preview", -1);
            }
            onExited: clearHover()
            onPressed: m => {
                clearHover();
                update(m);
            }
            onPositionChanged: m => {
                if (pressed)
                    update(m);
                else if (bar.previews) {
                    if (!hoverWait.running) clearHover();
                    hoverWait.restart();
                }
            }
        }
    }
    component Transport: Row {
        property bool single: false
        spacing: 6
        Btn {
            glyph: "M5 5 H8 V19 H5 Z M19 5 L8 12 L19 19 Z"
            filled: true
            visible: !parent.single
            hint: "Previous"
            onClicked: r.previous(false)
            anchors.verticalCenter: parent.verticalCenter
        }
        Btn {
            glyph: (mainDeck.playing || reversing) ? pauseIcon : playIcon
            filled: true
            sz: 25
            light: music
            width: music ? (mini ? 44 : 54) : 38
            height: width
            hint: "Play or pause"
            onClicked: r.toggle()
        }
        Btn {
            glyph: "M16 5 H19 V19 H16 Z M5 5 L16 12 L5 19 Z"
            filled: true
            visible: !parent.single
            hint: "Next"
            onClicked: next()
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    component Volume: Row {
        id: volRoot
        property bool compact: false
        readonly property bool boosted: volumeSetting > 1.0001
        readonly property real sliderPos: volumeToSlider(volumeSetting)
        readonly property color accent: boostColor(volumeSetting)
        spacing: compact ? 0 : 2
        Btn {
            glyph: volumeSetting > 0 ? "M3 9 H7 L12 5 V19 L7 15 H3 Z M16 8 Q20 12 16 16 M19 5 Q26 12 19 19" : "M3 9 H7 L12 5 V19 L7 15 H3 Z M16 9 L22 15 M22 9 L16 15"
            hint: volumeSetting ? "Mute" : "Unmute"
            ink: volRoot.boosted ? volRoot.accent : "white"
            onClicked: muteToggle()
        }
        Item {
            id: volTrack
            objectName: "volumeBar"
            width: volRoot.compact ? 72 : 84
            height: 24
            anchors.verticalCenter: parent.verticalCenter
            readonly property real splitX: width * .6
            readonly property real thumbX: width * volRoot.sliderPos
            readonly property bool activeHover: volZone.containsMouse || volZone.pressed
            Rectangle {
                objectName: "volumeTooltip"
                visible: volRoot.compact && volTrack.activeHover
                z: 8
                radius: 7
                color: "#ee151419"
                border.width: 1
                border.color: volRoot.boosted ? Qt.rgba(volRoot.accent.r, volRoot.accent.g, volRoot.accent.b, .45) : "#26ffffff"
                width: tipText.implicitWidth + 14
                height: 22
                y: -height - 6
                x: Math.max(-24, Math.min(volTrack.width - width + 12, volTrack.thumbX - width / 2))
                LabelText {
                    id: tipText
                    anchors.centerIn: parent
                    text: Math.round(volumeSetting * 100) + "%"
                    color: volRoot.boosted ? volRoot.accent : "white"
                    font.pixelSize: 11
                    font.weight: 600
                }
            }
            Rectangle {
                id: rail
                width: parent.width
                height: volTrack.activeHover ? 5 : 3
                radius: 3
                anchors.verticalCenter: parent.verticalCenter
                color: "#40ffffff"
                Rectangle {
                    x: volTrack.splitX
                    width: parent.width - x
                    height: parent.height
                    radius: 3
                    color: volRoot.boosted || volTrack.activeHover ? "#28ffb347" : "#18ffffff"
                }
                Rectangle {
                    height: parent.height
                    radius: 3
                    color: "white"
                    width: Math.min(volTrack.splitX, volTrack.thumbX)
                }
                Item {
                    visible: volRoot.boosted
                    x: volTrack.splitX
                    width: Math.max(0, volTrack.thumbX - volTrack.splitX)
                    height: parent.height
                    clip: true
                    Rectangle {
                        x: -3
                        width: volTrack.width - volTrack.splitX + 3
                        height: parent.height
                        radius: 3
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0.0; color: "#ffb347" }
                            GradientStop { position: 0.55; color: "#ff8847" }
                            GradientStop { position: 1.0; color: "#ff5e57" }
                        }
                    }
                }
                Rectangle {
                    objectName: "volumeDetent"
                    x: volTrack.splitX - width / 2
                    width: 1.5
                    height: volTrack.activeHover || volRoot.boosted ? 9 : 7
                    radius: 1
                    anchors.verticalCenter: parent.verticalCenter
                    color: volRoot.boosted ? "#d9ffffff" : volTrack.activeHover ? "#a6ffffff" : "#5cffffff"
                }
                Rectangle {
                    visible: volTrack.activeHover || volRoot.boosted
                    width: volTrack.activeHover ? 11 : 7
                    height: width
                    radius: width / 2
                    color: volRoot.boosted ? volRoot.accent : "white"
                    border.width: volRoot.boosted && volTrack.activeHover ? 1.5 : 0
                    border.color: "white"
                    anchors.verticalCenter: parent.verticalCenter
                    x: Math.max(-width / 2, Math.min(parent.width - width / 2, volTrack.thumbX - width / 2))
                }
            }
            MouseArea {
                id: volZone
                anchors.fill: parent
                hoverEnabled: true
                function update(m) {
                    volumeSetting = sliderToVolume(m.x / width, true);
                }
                onPressed: m => update(m)
                onPositionChanged: m => {
                    if (pressed)
                        update(m);
                }
                onDoubleClicked: volumeSetting = 1
                onWheel: wheel => {
                    const dy = wheel.pixelDelta.y ? wheel.pixelDelta.y / 900 : wheel.angleDelta.y / 2400;
                    if (!dy) return;
                    adjustVolumeStep(dy);
                    wheel.accepted = true;
                }
            }
        }
        Item {
            visible: !volRoot.compact && (volRoot.boosted || volTrack.activeHover)
            width: visible ? 8 : 0
            height: 1
        }
        Rectangle {
            objectName: "volumeBoostBadge"
            visible: !volRoot.compact && (volRoot.boosted || volTrack.activeHover)
            anchors.verticalCenter: parent.verticalCenter
            height: 19
            width: visible ? badgeLabel.implicitWidth + 10 : 0
            radius: 9
            color: volRoot.boosted
                ? Qt.rgba(volRoot.accent.r, volRoot.accent.g, volRoot.accent.b, badgeArea.containsMouse ? .28 : .17)
                : "#1effffff"
            border.width: 1
            border.color: volRoot.boosted
                ? Qt.rgba(volRoot.accent.r, volRoot.accent.g, volRoot.accent.b, .38)
                : "#2bffffff"
            LabelText {
                id: badgeLabel
                anchors.centerIn: parent
                text: Math.round(volumeSetting * 100) + "%"
                color: volRoot.boosted ? volRoot.accent : "#e6ffffff"
                font.pixelSize: 10
                font.weight: 600
            }
            MouseArea {
                id: badgeArea
                anchors.fill: parent
                hoverEnabled: true
                enabled: volRoot.boosted
                cursorShape: volRoot.boosted ? Qt.PointingHandCursor : Qt.ArrowCursor
                onClicked: volumeSetting = 1
            }
        }
    }
    component Timeline: RowLayout {
        property bool showTimes: true
        property bool videoSeek: false
        spacing: 12
        LabelText {
            visible: parent.showTimes
            text: clock(pos)
            font.pixelSize: 11
            opacity: .8
        }
        Bar {
            Layout.fillWidth: true
            previews: parent.videoSeek
            ratio: dur > 0 ? pos / dur : 0
            onChange: v => seek(v * dur)
            Loader {
                objectName: "loopBounds"
                active: pointA >= 0 && dur > 0 && !edit && !compare
                anchors.fill: parent
                sourceComponent: Item {
                    readonly property real startX: Math.min(width - 2, width * pointA / dur)
                    readonly property real endX: Math.min(width - 2, width * pointB / dur)
                    Rectangle {
                        visible: intervalLoop
                        x: parent.startX
                        width: Math.max(0, parent.endX - x)
                        anchors.verticalCenter: parent.verticalCenter
                        height: 9
                        radius: 2
                        color: "#35ffffff"
                    }
                    Repeater {
                        model: intervalLoop ? 2 : 1
                        Rectangle {
                            required property int index
                            x: index ? parent.endX : parent.startX
                            width: 2
                            height: 12
                            radius: 1
                            color: "white"
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }
            }
        }
        LabelText {
            visible: parent.showTimes
            text: clock(dur)
            font.pixelSize: 11
            opacity: .8
        }
    }
    Rectangle {
        anchors.fill: parent
        visible: music || idx < 0
        gradient: Gradient {
            GradientStop {
                position: 0
                color: idx < 0 ? "#101013" : Qt.darker(tint, 1.35)
            }
            GradientStop {
                position: .61
                color: Qt.darker(idx < 0 ? "#1d1d22" : tint, 2.8)
            }
            GradientStop {
                position: 1
                color: "#0d0b0d"
            }
        }
    }
    Item {
        id: stage
        Rectangle {
            anchors.fill: parent
            z: -1
            visible: music
            gradient: Gradient {
                GradientStop {
                    position: 0
                    color: Qt.darker(tint, 1.35)
                }
                GradientStop {
                    position: .61
                    color: Qt.darker(tint, 2.8)
                }
                GradientStop {
                    position: 1
                    color: "#0d0b0d"
                }
            }
        }
        Rectangle {
            objectName: "openingReview"
            visible: r.introStart >= 0 && !edit && !compare && !mini && !lyrics
            z: 12
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 115
            width: reviewActions.width + 20
            height: 46
            radius: 23
            color: "#ed1c1c20"
            border.color: "#33ffffff"
            Row {
                id: reviewActions
                anchors.centerIn: parent
                LabelText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: r.introStart < 0 ? "" : "  " + clock(introStart) + " – " + clock(introEnd) + "  "
                }
                Btn { text: "Start"; hint: "Preview start"; onClicked: r.previewIntro(false) }
                Btn { text: "End"; hint: "Preview end"; onClicked: r.previewIntro(true) }
                Btn { text: "Enable skip"; light: true; onClicked: r.finishIntro(true) }
                Btn { glyph: r.closeIcon; hint: "Dismiss"; onClicked: r.finishIntro(false) }
            }
        }
        width: sheetQueue ? r.width : r.width - panel
        height: r.height
        MouseArea {
            visible: macTitle
            z: 3
            x: inset
            width: compare ? Math.max(0, parent.width / 2 - 114 - inset) : Math.max(0, parent.width - x - ((idx < 0 || error) ? 0 : mini ? 76 : 300))
            height: 33
            onPressed: windowView.startSystemMove()
        }
        MouseArea {
            anchors.fill: parent
            z: 0
            acceptedButtons: Qt.RightButton
            visible: (idx < 0 || music) && !edit && !extraPanel
            onPressed: mouse => {
                if (mouse.button === Qt.RightButton) {
                    mouse.accepted = true;
                    r.openStageMenu(mouse.x, mouse.y);
                }
            }
        }
        Btn {
            visible: idx < 0 && !error && !extraPanel
            anchors.top: parent.top
            anchors.right: parent.right
            anchors.topMargin: 12
            anchors.rightMargin: 16
            z: 4
            glyph: "M5 12H5.01M12 12H12.01M19 12H19.01"
            hint: "More tools"
            opacity: hovered ? 1 : .55
            onClicked: openPanel("Connect")
        }
        Column {
            visible: (idx < 0 || error !== "") && !extraPanel
            anchors.centerIn: parent
            anchors.verticalCenterOffset: recentShelf.visible ? -(recentShelf.height * 0.5) : 0
            spacing: recentShelf.visible && r.height < 540 ? 16 : 24
            Behavior on anchors.verticalCenterOffset {
                enabled: !r.lessMotion
                NumberAnimation { duration: 220; easing.type: Easing.OutCubic }
            }
            Logo {
                anchors.horizontalCenter: parent.horizontalCenter
                scale: 1.5
            }
            LabelText {
                anchors.horizontalCenter: parent.horizontalCenter
                text: error || "Drop a video or song here"
                opacity: .65
            }
            Btn {
                anchors.horizontalCenter: parent.horizontalCenter
                light: true
                text: r.missingMedia && idx >= 0 ? "Locate file" : "Open files"
                height: 42
                width: 138
                onClicked: if (r.missingMedia && idx >= 0) r.replaceMissing(desk.pick("Locate file")); else openMedia()
            }
            Row {
                visible: r.idx >= 0 && !!r.error
                spacing: 8
                anchors.horizontalCenter: parent.horizontalCenter
                Btn {
                    objectName: "retryOriginal"
                    subtle: true
                    visible: r.idx >= 0 && !!r.error
                    enabled: !r.busy
                    text: "Retry"
                    onClicked: r.retryOriginal()
                }
                Btn {
                    objectName: "recoverLocal"
                    subtle: true
                    visible: r.idx >= 0 && !!r.error && !r.missingMedia && r.original.startsWith("file:")
                    enabled: !r.busy
                    text: r.recoveredFile ? "Open copy" : "Recover playable copy"
                    onClicked: r.recoveredFile ? r.openRecovered() : r.command("Recover playable copy")
                }
            }
        }
        Item {
            id: recentShelf
            objectName: "recentShelf"
            readonly property bool compact: r.height < 540
            visible: idx < 0 && error === "" && !extraPanel && recentList.length > 0
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            anchors.bottomMargin: compact ? 8 : 12
            height: compact ? 124 : 138
            z: 3
            Item {
                x: 24
                y: 0
                width: parent.width - 48
                height: 22
                LabelText {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Recent"
                    font.pixelSize: 12
                    font.weight: 600
                    font.letterSpacing: -.1
                    color: "#78ffffff"
                }
                Btn {
                    objectName: "clearRecents"
                    anchors.right: parent.right
                    anchors.rightMargin: -10
                    anchors.verticalCenter: parent.verticalCenter
                    height: 22
                    text: "Clear"
                    hint: "Clear recent media"
                    ink: hovered ? "#e6ffffff" : "#5cffffff"
                    onClicked: if (typeof studio.clearRecents === "function") studio.clearRecents()
                }
            }
            ListView {
                id: recentView
                objectName: "recentView"
                x: 0
                y: 28
                width: parent.width
                height: parent.height - 28
                orientation: ListView.Horizontal
                spacing: 12
                leftMargin: 24
                rightMargin: 24
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: idx < 0 ? r.recentList : []
                WheelHandler {
                    target: null
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: event => {
                        const minX = recentView.originX - recentView.leftMargin;
                        const maxX = Math.max(minX, recentView.originX + recentView.contentWidth + recentView.rightMargin - recentView.width);
                        if (maxX <= minX)
                            return;
                        const usePixel = Math.abs(event.pixelDelta.x) > 0 || Math.abs(event.pixelDelta.y) > 0;
                        const dx = usePixel
                            ? (Math.abs(event.pixelDelta.x) >= Math.abs(event.pixelDelta.y) ? event.pixelDelta.x : event.pixelDelta.y)
                            : (Math.abs(event.angleDelta.x) >= Math.abs(event.angleDelta.y) ? event.angleDelta.x : event.angleDelta.y) * 0.55;
                        recentView.contentX = Math.max(minX, Math.min(maxX, recentView.contentX - dx));
                        event.accepted = true;
                    }
                }
                delegate: Item {
                    id: recentCard
                    required property var modelData
                    required property int index
                    objectName: "recentCard" + index
                    readonly property bool isMusic: !!modelData.music
                    readonly property real pctValue: Math.max(0, Math.min(100, Number(modelData.pct) || 0))
                    readonly property string thumbSource: r.recentThumbs[modelData.url] || modelData.thumb || ""
                    width: recentShelf.compact ? 132 : 148
                    height: recentView.height
                    Accessible.role: Accessible.Button
                    Accessible.name: (modelData.filename || modelData.title || "") + (pctValue > 0 ? ", " + (pctValue >= 99 ? "Played" : Math.round(pctValue) + "%") : "")
                    HoverHandler {
                        id: cardHover
                    }
                    MouseArea {
                        id: cardClick
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: r.openRecent(recentCard.modelData)
                    }
                    Rectangle {
                        id: thumbBox
                        x: 0
                        y: 0
                        width: parent.width
                        height: recentShelf.compact ? 74 : 84
                        radius: 8
                        color: "#111115"
                        clip: true
                        Rectangle {
                            id: thumbMask
                            anchors.fill: parent
                            radius: 8
                            layer.enabled: recentShelf.visible && GraphicsInfo.api !== GraphicsInfo.Software
                            visible: false
                        }
                        Item {
                            id: thumbMedia
                            anchors.fill: parent
                            layer.enabled: recentShelf.visible && GraphicsInfo.api !== GraphicsInfo.Software
                            layer.effect: MultiEffect {
                                maskEnabled: true
                                maskSource: thumbMask
                                maskThresholdMin: .5
                                maskSpreadAtMin: 1
                            }
                            Image {
                                id: thumbImg
                                anchors.fill: parent
                                source: recentCard.thumbSource
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                smooth: true
                                cache: false
                                sourceSize: Qt.size(320, 180)
                                opacity: status === Image.Ready ? 1 : 0
                                Behavior on opacity {
                                    enabled: !r.lessMotion
                                    NumberAnimation { duration: 180 }
                                }
                            }
                            Rectangle {
                                visible: thumbImg.status !== Image.Ready
                                anchors.fill: parent
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: recentCard.isMusic ? "#1a1722" : "#15151b" }
                                    GradientStop { position: 1.0; color: "#0c0c10" }
                                }
                            }
                            Rectangle {
                                visible: recentCard.pctValue > 0 && thumbImg.status === Image.Ready
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 18
                                gradient: Gradient {
                                    GradientStop { position: 0.0; color: "#00000000" }
                                    GradientStop { position: 1.0; color: "#5e000000" }
                                }
                            }
                            Rectangle {
                                anchors.fill: parent
                                color: "#20000000"
                                opacity: cardHover.hovered && thumbImg.status === Image.Ready ? 1 : 0
                                Behavior on opacity {
                                    enabled: !r.lessMotion
                                    NumberAnimation { duration: 120 }
                                }
                            }
                            Rectangle {
                                visible: recentCard.pctValue > 0
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.bottom: parent.bottom
                                height: 2
                                color: "#36ffffff"
                                Rectangle {
                                    anchors.left: parent.left
                                    anchors.top: parent.top
                                    anchors.bottom: parent.bottom
                                    width: Math.max(3, parent.width * recentCard.pctValue / 100)
                                    color: "#ebffffff"
                                }
                            }
                        }
                        Rectangle {
                            visible: thumbImg.status !== Image.Ready
                            anchors.centerIn: parent
                            width: 26
                            height: 26
                            radius: 13
                            color: "#0effffff"
                            border.width: 1
                            border.color: "#18ffffff"
                            opacity: cardHover.hovered && !dismissHover.hovered ? 0 : 1
                            Behavior on opacity {
                                enabled: !r.lessMotion
                                NumberAnimation { duration: 120 }
                            }
                            Shape {
                                preferredRendererType: Shape.CurveRenderer
                                width: 24
                                height: 24
                                anchors.centerIn: parent
                                scale: 13 / 24
                                ShapePath {
                                    strokeWidth: 1.9
                                    capStyle: ShapePath.RoundCap
                                    joinStyle: ShapePath.RoundJoin
                                    strokeColor: "#b8ffffff"
                                    fillColor: "transparent"
                                    PathSvg {
                                        path: recentCard.isMusic
                                            ? "M9 18V6L20 4V16 M9 18A2.5 2.5 0 1 1 4 18A2.5 2.5 0 1 1 9 18 M20 16A2.5 2.5 0 1 1 15 16A2.5 2.5 0 1 1 20 16"
                                            : "M4.5 6H19.5Q21 6 21 7.5V16.5Q21 18 19.5 18H4.5Q3 18 3 16.5V7.5Q3 6 4.5 6 M10.2 9.4L15.2 12L10.2 14.6Z"
                                    }
                                }
                            }
                        }
                        Rectangle {
                            id: hoverPlayBadge
                            anchors.centerIn: parent
                            width: 24
                            height: 24
                            radius: 12
                            color: "#d9ffffff"
                            opacity: cardHover.hovered && !dismissHover.hovered ? 1 : 0
                            scale: cardHover.hovered && !dismissHover.hovered ? 1 : 0.88
                            Behavior on opacity {
                                enabled: !r.lessMotion
                                NumberAnimation { duration: 120 }
                            }
                            Behavior on scale {
                                enabled: !r.lessMotion
                                NumberAnimation { duration: 140; easing.type: Easing.OutCubic }
                            }
                            Shape {
                                preferredRendererType: Shape.CurveRenderer
                                width: 24
                                height: 24
                                anchors.centerIn: parent
                                anchors.horizontalCenterOffset: 0.7
                                scale: 10 / 24
                                ShapePath {
                                    strokeWidth: 0
                                    fillColor: "#141418"
                                    PathSvg { path: r.playIcon }
                                }
                            }
                        }
                        Rectangle {
                            id: pctPill
                            visible: !cardHover.hovered && recentCard.pctValue > 0
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.topMargin: 5
                            anchors.rightMargin: 5
                            height: 15
                            width: pctLabel.implicitWidth + 8
                            radius: 5
                            color: "#a80b0b0f"
                            LabelText {
                                id: pctLabel
                                anchors.centerIn: parent
                                text: recentCard.pctValue >= 99 ? "Played" : (Math.round(recentCard.pctValue) + "%")
                                font.pixelSize: 9
                                font.weight: 600
                                color: "#e0ffffff"
                            }
                        }
                        Rectangle {
                            id: dismissBtn
                            objectName: "dismissRecent" + recentCard.index
                            visible: cardHover.hovered
                            anchors.top: parent.top
                            anchors.right: parent.right
                            anchors.topMargin: 5
                            anchors.rightMargin: 5
                            width: 18
                            height: 18
                            radius: 9
                            color: dismissHover.hovered ? "#eb222229" : "#cc0e0e13"
                            border.width: 1
                            border.color: dismissHover.hovered ? "#4dffffff" : "#26ffffff"
                            z: 4
                            HoverHandler {
                                id: dismissHover
                            }
                            Shape {
                                preferredRendererType: Shape.CurveRenderer
                                width: 24
                                height: 24
                                anchors.centerIn: parent
                                scale: 8.5 / 24
                                ShapePath {
                                    strokeWidth: 2.5
                                    capStyle: ShapePath.RoundCap
                                    joinStyle: ShapePath.RoundJoin
                                    strokeColor: dismissHover.hovered ? "#ffffffff" : "#d9ffffff"
                                    fillColor: "transparent"
                                    PathSvg { path: r.closeIcon }
                                }
                            }
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -3
                                cursorShape: Qt.PointingHandCursor
                                onClicked: mouse => {
                                    mouse.accepted = true;
                                    if (typeof studio.removeRecent === "function")
                                        studio.removeRecent(recentCard.modelData.url);
                                }
                            }
                        }
                        Rectangle {
                            anchors.fill: parent
                            radius: thumbImg.status === Image.Ready && GraphicsInfo.api === GraphicsInfo.Software ? 0 : 8
                            color: "transparent"
                            border.width: 1
                            border.color: cardHover.hovered ? "#47ffffff" : "#18ffffff"
                            Behavior on border.color {
                                enabled: !r.lessMotion
                                ColorAnimation { duration: 120 }
                            }
                        }
                    }
                    LabelText {
                        x: 1
                        y: thumbBox.height + 6
                        width: parent.width - 2
                        text: recentCard.modelData.filename || recentCard.modelData.title || ""
                        font.pixelSize: 11
                        font.weight: 500
                        color: cardHover.hovered ? "#f5ffffff" : "#b8ffffff"
                        elide: Text.ElideRight
                        Behavior on color {
                            enabled: !r.lessMotion
                            ColorAnimation { duration: 120 }
                        }
                    }
                }
            }
            Rectangle {
                visible: recentView.contentX > recentView.originX - recentView.leftMargin + 2
                anchors.left: parent.left
                y: recentView.y
                width: 22
                height: recentView.height
                z: 2
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "#e60d0b0d" }
                    GradientStop { position: 1.0; color: "#000d0b0d" }
                }
            }
            Rectangle {
                visible: recentView.contentX < recentView.originX + recentView.contentWidth + recentView.rightMargin - recentView.width - 2
                anchors.right: parent.right
                y: recentView.y
                width: 22
                height: recentView.height
                z: 2
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.0; color: "#000d0b0d" }
                    GradientStop { position: 1.0; color: "#e60d0b0d" }
                }
            }
        }
        Item {
            id: screen
            visible: idx >= 0 && !music && !error
            anchors.top: parent.top
            width: parent.width - (lyrics ? side.width : 0)
            height: parent.height - (edit ? 138 : 0)
            Rectangle {
                anchors.fill: parent
                color: "black"
            }
            Item {
                id: aPanel
                objectName: "previewA"
                visible: inspectedSide !== "B"
                readonly property bool front: compare && swapped && !separateViews
                z: front ? .5 : 0
                width: front && layoutMode === "Wipe" ? parent.width * blend : video.width
                x: swapped && !inspectedSide && layoutMode === "Split" ? width : 0
                y: swapped && !inspectedSide && layoutMode === "Stack" ? height : 0
                opacity: front && layoutMode === "Overlay" ? blend : 1
                height: compare && !inspectedSide && layoutMode === "Stack" ? parent.height / 2 : parent.height
                clip: zoomA.factor > 1 || (front && layoutMode === "Wipe")
                VideoOutput {
                    id: video
                    x: picture.visible ? 0 : zoomA.dx
                    y: picture.visible ? 0 : zoomA.dy
                    scale: picture.visible ? 1 : zoomA.factor
                    width: compare && !inspectedSide && layoutMode === "Split" ? screen.width / 2 : screen.width
                    height: parent.height
                    fillMode: fill && !compare && !picture.visible ? VideoOutput.PreserveAspectCrop : VideoOutput.PreserveAspectFit
                    orientation: picture.visible ? 0 : rotationDegrees
                    mirrored: !picture.visible && mirror
                    clip: fill && !compare && !picture.visible
                    layer.enabled: looksPanel.applied && !compare && visible && GraphicsInfo.api !== GraphicsInfo.Software
                    layer.effect: MultiEffect {
                        brightness: looksPanel.lightness
                        contrast: looksPanel.contrast
                        saturation: looksPanel.saturation
                    }
                }
            }
            Item {
                id: bPanel
                objectName: "previewB"
                visible: compare && inspectedSide !== "A"
                width: !swapped && layoutMode === "Wipe" ? parent.width * blend : video.width
                x: !swapped && !inspectedSide && layoutMode === "Split" ? width : 0
                y: !swapped && !inspectedSide && layoutMode === "Stack" ? video.height : 0
                height: video.height
                clip: layoutMode === "Wipe" || zoomB.factor > 1
                opacity: !swapped && layoutMode === "Overlay" ? blend : 1
                VideoOutput {
                    id: videoB
                    scale: zoomB.factor
                    x: zoomB.dx
                    y: zoomB.dy
                    width: video.width
                    height: video.height
                }
            }
            Loader {
                id: differenceGPU
                objectName: "differenceGPU"
                anchors.fill: parent
                z: .75
                active: compare && layoutMode === "Difference" && GraphicsInfo.api !== GraphicsInfo.Software
                sourceComponent: ShaderEffect {
                    readonly property real scaleLimit: Math.min(1, 1920/Math.max(1,width), 1080/Math.max(1,height))
                    readonly property size sampleSize: Qt.size(Math.max(1,Math.round(width*scaleLimit)),
                                                              Math.max(1,Math.round(height*scaleLimit)))
                    id: deltaShader
                    property variant first: ShaderEffectSource {
                        textureSize: deltaShader.sampleSize
                        sourceItem: aPanel
                        hideSource: true
                        live: true
                    }
                    property variant second: ShaderEffectSource {
                        textureSize: deltaShader.sampleSize
                        sourceItem: bPanel
                        hideSource: true
                        live: true
                    }
                    fragmentShader: "difference.frag.qsb"
                }
            }
            Loader {
                id: differenceCPU
                objectName: "differenceCPU"
                anchors.fill: parent
                z: .8
                active: compare && layoutMode === "Difference" &&
                        (!differenceGPU.active || differenceGPU.item?.status === ShaderEffect.Error)
                sourceComponent: Image {
                    id: preview
                    objectName: "differencePreview"
                    cache: false
                    asynchronous: false
                    property int revision: 0
                    function rect(output, zoom) {
                        const c = output.contentRect;
                        const w = c.width * zoom.factor / Math.max(1, width);
                        const h = c.height * zoom.factor / Math.max(1, height);
                        return [(1-w)/2 + zoom.dx/Math.max(1,width), (1-h)/2 + zoom.dy/Math.max(1,height), w, h];
                    }
                    readonly property string geometryKey: rect(video, zoomA).concat(rect(videoB, zoomB)).join(",")
                    readonly property real ratio: Math.min(1, 960/Math.max(1,width), 540/Math.max(1,height))
                    sourceSize: Qt.size(Math.max(1, Math.round(width*ratio)), Math.max(1, Math.round(height*ratio)))
                    source: width && height ? "image://difference/" + revision + "/" + geometryKey : ""
                    Timer {
                        id: refresh
                        interval: 83
                        onTriggered: ++preview.revision
                    }
                    Connections {
                        target: video.videoSink
                        function onVideoFrameChanged() { if (!refresh.running) refresh.start(); }
                    }
                    Connections {
                        target: videoB.videoSink
                        function onVideoFrameChanged() { if (!refresh.running) refresh.start(); }
                    }
                }
            }
            Rectangle {
                visible: compare && layoutMode === "Wipe"
                width: 2
                color: "white"
                x: blend * screen.width
                y: 54 * chrome.opacity
                height: Math.max(0, screen.height - 118 * chrome.opacity)
                z: 1
                MouseArea {
                    anchors.fill: parent
                    anchors.margins: -10
                    cursorShape: Qt.SizeHorCursor
                    onPositionChanged: m => {
                        if (pressed)
                            blend = Math.max(.02, Math.min(.98, mapToItem(screen, m.x, m.y).x / screen.width));
                    }
                }
            }
            MouseArea {
                anchors.fill: parent
                id: gestures
                objectName: "pictureGestures"
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                property var dragZoom: null
                property var lastZoom: zoomA
                property point start
                property point offset
                property bool moved: false
                readonly property bool canZoom: !edit && !mini
                function targetAt(event) {
                    if (!compare)
                        return zoomA;
                    if (inspectedSide)
                        return inspectedSide === "A" ? zoomA : zoomB;
                    if (layoutMode === "Overlay" || layoutMode === "Difference")
                        return event.modifiers & Qt.ShiftModifier ? zoomB : zoomA;
                    if (layoutMode === "Wipe")
                        return (event.x < width * blend) !== swapped ? zoomB : zoomA;
                    const first = layoutMode === "Split" ? event.x < width / 2 : event.y < height / 2;
                    return first !== swapped ? zoomA : zoomB;
                }
                function syncZoom(target) {
                    lastZoom = target;
                    if (compare && linkZoom)
                        (target === zoomA ? zoomB : zoomA).copyFrom(target);
                }
                // Collect a burst into one decoder seek per 60 ms.
                Timer {
                    id: swipe
                    interval: 60
                    property real change: 0
                    property string sourceUrl
                    property bool second: false
                    function add(amount, useB) {
                        const url = (useB ? otherDeck : mainDeck).source.toString();
                        if (second !== useB || sourceUrl !== url) change = 0;
                        sourceUrl = url;
                        second = useB;
                        change += amount;
                        if (!running) start();
                    }
                    onTriggered: {
                        const amount = Math.round(change);
                        change = 0;
                        const player = second ? otherDeck : mainDeck;
                        if (!amount || !gestures.canZoom || !player.seekable ||
                            player.source.toString() !== sourceUrl) return;
                        if (second) {
                            if (compare && !linked) player.position = Math.max(0, Math.min(player.duration, player.position + amount));
                        } else r.seek(pos + amount);
                    }
                }
                onWheel: wheel => {
                    if (!canZoom) {
                        wheel.accepted = false;
                        return;
                    }
                    const target = targetAt(wheel);
                    const pixels = wheel.pixelDelta;
                    const horizontal = pixels.x || wheel.angleDelta.x;
                    const vertical = pixels.y || wheel.angleDelta.y;
                    if (wheel.modifiers & Qt.AltModifier) {
                        const gain = pixels.y ? pixels.y / 900 : wheel.angleDelta.y / 2400;
                        adjustVolumeStep(gain);
                        wake();
                        return;
                    }
                    if (Math.abs(horizontal) > Math.abs(vertical)) {
                        swipe.add(pixels.x ? pixels.x * 20 : wheel.angleDelta.x * 5000 / 120,
                                  compare && !linked && target === zoomB);
                        wake();
                        return;
                    }
                    const pane = target === zoomA ? aPanel : bPanel;
                    const steps = wheel.pixelDelta.y ? wheel.pixelDelta.y / 80 : wheel.angleDelta.y / 120;
                    if (!steps) return;
                    target.zoomAt(wheel.x - pane.x, wheel.y - pane.y, steps);
                    syncZoom(target);
                }
                onPressed: mouse => {
                    if (mouse.button === Qt.RightButton) {
                        pairClick.stop();
                        const pt = mapToItem(stage, mouse.x, mouse.y);
                        r.openStageMenu(pt.x, pt.y);
                        mouse.accepted = true;
                        return;
                    }
                    moved = false;
                    start = Qt.point(mouse.x, mouse.y);
                    if (videoPip)
                        return;
                    if (!canZoom)
                        return;
                    dragZoom = targetAt(mouse);
                    offset = Qt.point(dragZoom.dx, dragZoom.dy);
                }
                onPositionChanged: mouse => {
                    if (!pressed)
                        return;
                    const dx = mouse.x - start.x, dy = mouse.y - start.y;
                    if (videoPip) {
                        if (!moved && Math.abs(dx) + Math.abs(dy) >= Qt.styleHints.startDragDistance) {
                            moved = true;
                            pairClick.stop();
                            windowView.startSystemMove();
                        }
                        return;
                    }
                    if (!canZoom || !dragZoom || dragZoom.factor === 1)
                        return;
                    if (!moved && Math.abs(dx) + Math.abs(dy) < Qt.styleHints.startDragDistance)
                        return;
                    moved = true;
                    pairClick.stop();
                    dragZoom.moveTo(offset.x + dx, offset.y + dy);
                    syncZoom(dragZoom);
                }
                onReleased: dragZoom = null
                onCanceled: dragZoom = null
                // Defer single-click toggle so double-click can change fullscreen or framing without flipping playback.
                Timer {
                    id: pairClick
                    interval: Qt.styleHints.mouseDoubleClickInterval
                    onTriggered: if (screen.visible && !extraPanel) r.toggle()
                }
                onClicked: mouse => {
                    if (mouse.button === Qt.RightButton) return;
                    if (moved) return;
                    pairClick.restart();
                }
                onDoubleClicked: mouse => {
                    if (mouse.button === Qt.RightButton) return;
                    pairClick.stop();
                    if (videoPip) {
                        miniMode();
                        return;
                    }
                    if (!separateViews) {
                        toggleFull();
                        return;
                    }
                    const first = layoutMode === "Split" ? mouse.x < width / 2 : mouse.y < height / 2;
                    inspectedSide = inspectedSide ? "" : (first !== swapped ? "A" : "B");
                }
                cursorShape: moved && pressed ? Qt.ClosedHandCursor : chrome.opacity === 0 ? Qt.BlankCursor : Qt.ArrowCursor
            }
            Item {
                id: picture
                x: video.contentRect.x
                y: video.contentRect.y
                width: video.contentRect.width
                height: video.contentRect.height
                visible: edit === "Crop" || (trimming && rangeCrop && !music && !exportFlac)
                clip: true
                objectName: "cropPicture"
                // Qt exposes pre-rotation source dimensions but displays the oriented frame.
                readonly property bool swappedAxes: (width > height) !== (video.sourceRect.width > video.sourceRect.height)
                readonly property int pixelWidth: swappedAxes ? video.sourceRect.height : video.sourceRect.width
                readonly property int pixelHeight: swappedAxes ? video.sourceRect.width : video.sourceRect.height
                // Keep the selected source region stable through window and display changes.
                Repeater {
                    model: 4
                    Rectangle {
                        required property int index
                        color: "#82000000"
                        x: index === 3 ? crop.x + crop.width : 0
                        y: index === 0 ? 0 : index === 1 ? crop.y + crop.height : crop.y
                        width: index < 2 ? picture.width : index === 2 ? crop.x : Math.max(0,picture.width - x)
                        height: index === 0 ? crop.y : index === 1 ? Math.max(0,picture.height - y) : crop.height
                    }
                }
                MouseArea {
                    id: cropDraw
                    objectName: "cropDraw"
                    anchors.fill: parent
                    cursorShape: Qt.CrossCursor
                    property point anchorPt
                    property bool drawing: false
                    onPressed: m => {
                        if (!picture.width || !picture.height) return;
                        crop.beginDrag();
                        anchorPt = Qt.point(Math.max(0, Math.min(1, m.x / picture.width)),
                                            Math.max(0, Math.min(1, m.y / picture.height)));
                        drawing = false;
                    }
                    onPositionChanged: m => {
                        if (!pressed || !picture.width || !picture.height) return;
                        const cx = Math.max(0, Math.min(1, m.x / picture.width));
                        const cy = Math.max(0, Math.min(1, m.y / picture.height));
                        if (!drawing && Math.abs(cx - anchorPt.x) * picture.width < 6 && Math.abs(cy - anchorPt.y) * picture.height < 6)
                            return;
                        drawing = true;
                        const minW = Math.min(1, 32 / picture.width);
                        const minH = Math.min(1, 32 / picture.height);
                        let x0 = Math.min(anchorPt.x, cx), y0 = Math.min(anchorPt.y, cy);
                        let w = Math.max(minW, Math.abs(cx - anchorPt.x));
                        let h = Math.max(minH, Math.abs(cy - anchorPt.y));
                        if (x0 + w > 1) x0 = Math.max(0, 1 - w);
                        if (y0 + h > 1) y0 = Math.max(0, 1 - h);
                        crop.area = Qt.rect(x0, y0, w, h);
                        crop.preset = -1;
                    }
                    onReleased: {
                        crop.endDrag(!drawing);
                        drawing = false;
                    }
                    onCanceled: {
                        crop.endDrag(true);
                        drawing = false;
                    }
                }
                Rectangle {
                    id: crop
                    objectName: "cropBox"
                    property rect area: Qt.rect(.1, .1, .8, .8)
                    property real preset: -1
                    property var before: null
                    function beginDrag() { before = r.rangeState(); }
                    function endDrag(cancelled) {
                        if (!before) return;
                        if (cancelled) {
                            area = before.area;
                            preset = before.preset;
                        } else r.rememberRange(before);
                        before = null;
                    }
                    function resizeCorner(index, px, py) {
                        if (!before || !picture.width || !picture.height) return;
                        const a = before.area;
                        const left = index % 2 === 0, top = index < 2;
                        const fixedX = left ? a.x+a.width : a.x;
                        const fixedY = top ? a.y+a.height : a.y;
                        const w = Math.min(left ? fixedX : 1-fixedX,
                            Math.max(40/picture.width, left ? fixedX-px : px-fixedX));
                        const h = Math.min(top ? fixedY : 1-fixedY,
                            Math.max(40/picture.height, top ? fixedY-py : py-fixedY));
                        area = Qt.rect(left ? fixedX-w : fixedX, top ? fixedY-h : fixedY, w, h);
                        preset = -1;
                    }
                    function resizeEdge(edge, value) {
                        if (!before || !picture.width || !picture.height) return;
                        const a = before.area;
                        const minW = Math.min(1, 32 / picture.width);
                        const minH = Math.min(1, 32 / picture.height);
                        const v = Math.max(0, Math.min(1, value));
                        if (edge === 0) {
                            const right = a.x + a.width;
                            const nx = Math.min(right - minW, v);
                            area = Qt.rect(nx, a.y, right - nx, a.height);
                        } else if (edge === 1) {
                            const nw = Math.max(minW, v - a.x);
                            area = Qt.rect(a.x, a.y, Math.min(1 - a.x, nw), a.height);
                        } else if (edge === 2) {
                            const bottom = a.y + a.height;
                            const ny = Math.min(bottom - minH, v);
                            area = Qt.rect(a.x, ny, a.width, bottom - ny);
                        } else {
                            const nh = Math.max(minH, v - a.y);
                            area = Qt.rect(a.x, a.y, a.width, Math.min(1 - a.y, nh));
                        }
                        preset = -1;
                    }
                    x: area.x * picture.width
                    y: area.y * picture.height
                    width: area.width * picture.width
                    height: area.height * picture.height
                    color: "transparent"
                    border.color: "#f2ffffff"
                    border.width: 1.5
                    Repeater {
                        model: 4
                        Rectangle {
                            required property int index
                            visible: crop.before !== null
                            color: "#55ffffff"
                            width: index < 2 ? 1 : parent.width
                            height: index < 2 ? parent.height : 1
                            x: index < 2 ? parent.width*(index+1)/3 : 0
                            y: index < 2 ? 0 : parent.height*(index-1)/3
                        }
                    }
                    Rectangle {
                        visible: crop.before !== null && picture.pixelWidth > 0 && picture.pixelHeight > 0
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: crop.y > 30 ? -28 : 10
                        height: 22
                        width: cropDimLabel.implicitWidth + 14
                        radius: 6
                        color: "#cc101014"
                        border.width: 1
                        border.color: "#28ffffff"
                        z: 5
                        LabelText {
                            id: cropDimLabel
                            anchors.centerIn: parent
                            font.pixelSize: 11
                            font.weight: 600
                            color: "white"
                            text: {
                                let w = Math.floor(picture.pixelWidth * crop.area.width / 2 + .000001) * 2;
                                let h = Math.floor(picture.pixelHeight * crop.area.height / 2 + .000001) * 2;
                                return w > 0 && h > 0 ? (w + " × " + h) : "";
                            }
                        }
                    }
                    MouseArea {
                        id: cropMove
                        anchors.fill: parent
                        readonly property bool fullFrame: crop.area.width >= 0.999 && crop.area.height >= 0.999
                        cursorShape: fullFrame ? Qt.CrossCursor : (pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor)
                        property point origin
                        property point drawAnchor
                        property bool redrawing: false
                        onPressed: m => {
                            crop.beginDrag();
                            origin = Qt.point(m.x, m.y);
                            const pt = mapToItem(picture, m.x, m.y);
                            drawAnchor = Qt.point(Math.max(0, Math.min(1, pt.x / Math.max(1, picture.width))),
                                                  Math.max(0, Math.min(1, pt.y / Math.max(1, picture.height))));
                            redrawing = false;
                        }
                        onReleased: crop.endDrag(fullFrame && !redrawing)
                        onCanceled: crop.endDrag(true)
                        onDoubleClicked: {
                            r.chooseCrop(0);
                        }
                        onPositionChanged: m => {
                            if (!pressed || !picture.width || !picture.height) return;
                            let pt = mapToItem(picture, m.x, m.y);
                            if (fullFrame || redrawing) {
                                const cx = Math.max(0, Math.min(1, pt.x / picture.width));
                                const cy = Math.max(0, Math.min(1, pt.y / picture.height));
                                if (!redrawing && Math.abs(cx - drawAnchor.x) * picture.width < 6 && Math.abs(cy - drawAnchor.y) * picture.height < 6)
                                    return;
                                redrawing = true;
                                const minW = Math.min(1, 32 / picture.width);
                                const minH = Math.min(1, 32 / picture.height);
                                let x0 = Math.min(drawAnchor.x, cx), y0 = Math.min(drawAnchor.y, cy);
                                let w = Math.max(minW, Math.abs(cx - drawAnchor.x));
                                let h = Math.max(minH, Math.abs(cy - drawAnchor.y));
                                if (x0 + w > 1) x0 = Math.max(0, 1 - w);
                                if (y0 + h > 1) y0 = Math.max(0, 1 - h);
                                crop.area = Qt.rect(x0, y0, w, h);
                                crop.preset = -1;
                                return;
                            }
                            let a = crop.area;
                            crop.area = Qt.rect(Math.max(0, Math.min(1-a.width, (pt.x-origin.x)/picture.width)),
                                                Math.max(0, Math.min(1-a.height, (pt.y-origin.y)/picture.height)),
                                                a.width, a.height);
                        }
                    }
                    // 4 generous side edge handles (0: left, 1: right, 2: top, 3: bottom)
                    Repeater {
                        model: 4
                        Item {
                            required property int index
                            readonly property bool verticalEdge: index < 2
                            x: index === 0 ? -11 : index === 1 ? crop.width - 11 : 18
                            y: index === 2 ? -11 : index === 3 ? crop.height - 11 : 18
                            width: verticalEdge ? 22 : Math.max(0, crop.width - 36)
                            height: verticalEdge ? Math.max(0, crop.height - 36) : 22
                            z: 2
                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.verticalEdge ? 4 : Math.min(30, Math.max(12, parent.width * 0.45))
                                height: parent.verticalEdge ? Math.min(30, Math.max(12, parent.height * 0.45)) : 4
                                radius: 2
                                color: edgeMouse.containsMouse || edgeMouse.pressed ? "white" : "#d9ffffff"
                                border.width: 0.75
                                border.color: "#55000000"
                                visible: parent.verticalEdge ? parent.height >= 14 : parent.width >= 14
                            }
                            MouseArea {
                                id: edgeMouse
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: parent.verticalEdge ? Qt.SizeHorCursor : Qt.SizeVerCursor
                                onPressed: crop.beginDrag()
                                onPositionChanged: m => {
                                    if (!pressed || !picture.width || !picture.height) return;
                                    const pt = mapToItem(picture, m.x, m.y);
                                    crop.resizeEdge(index, parent.verticalEdge ? pt.x / picture.width : pt.y / picture.height);
                                }
                                onReleased: crop.endDrag(false)
                                onCanceled: crop.endDrag(true)
                            }
                        }
                    }
                    // 4 Apple Photos-style corner L-brackets with wide grab targets
                    Repeater {
                        model: 4
                        Item {
                            required property int index
                            readonly property bool isRight: index % 2 === 1
                            readonly property bool isBottom: index >= 2
                            width: 20
                            height: 20
                            x: isRight ? crop.width - width + 2 : -2
                            y: isBottom ? crop.height - height + 2 : -2
                            z: 3
                            Rectangle {
                                x: parent.isRight ? parent.width - 18 : 0
                                y: parent.isBottom ? parent.height - 3.5 : 0
                                width: 18
                                height: 3.5
                                radius: 1.75
                                color: "white"
                                border.width: 0.6
                                border.color: "#55000000"
                            }
                            Rectangle {
                                x: parent.isRight ? parent.width - 3.5 : 0
                                y: parent.isBottom ? parent.height - 18 : 0
                                width: 3.5
                                height: 18
                                radius: 1.75
                                color: "white"
                                border.width: 0.6
                                border.color: "#55000000"
                            }
                            MouseArea {
                                anchors.fill: parent
                                anchors.margins: -6
                                cursorShape: index === 0 || index === 3 ? Qt.SizeFDiagCursor : Qt.SizeBDiagCursor
                                property point offset
                                onPressed: m => {
                                    crop.beginDrag();
                                    offset = Qt.point((parent.isRight ? width - 2 : 2) - m.x,
                                                      (parent.isBottom ? height - 2 : 2) - m.y);
                                }
                                onPositionChanged: m => {
                                    if (!pressed || !picture.width || !picture.height) return;
                                    const pt = mapToItem(picture, m.x + offset.x, m.y + offset.y);
                                    crop.resizeCorner(index, pt.x / picture.width, pt.y / picture.height);
                                }
                                onReleased: crop.endDrag(false)
                                onCanceled: crop.endDrag(true)
                            }
                        }
                    }
                }
            }
            Column {
                objectName: "captionOverlay"
                visible: !lyrics && !plainText && !edit && !mini && (currentLine >= 0 || secondIndex >= 0)
                width: parent.width * .9
                anchors.horizontalCenter: parent.horizontalCenter
                readonly property int marginTop: chrome.opacity > .1 ? 64 : 28
                readonly property int lower: Math.max(0, parent.height - height - (chrome.opacity > .1 ? 108 : 38))
                y: captions.placement === 0 ? Math.min(marginTop, lower) : captions.placement === 1 ? Math.min(lower, (parent.height - height)/2) : lower
                spacing: 5
                Repeater {
                    model: 2
                    LabelText {
                        required property int index
                        width: parent.width
                        wrapMode: Text.Wrap
                        horizontalAlignment: Text.AlignHCenter
                        visible: !!text
                        text: index === 0 ? lines[currentLine]?.line || "" : secondLines[secondIndex]?.line || ""
                        font.pixelSize: captions.pixels - index * 3
                        font.family: captions.face
                        elide: Text.ElideNone
                        topPadding: 3
                        bottomPadding: 3
                        Rectangle {
                            anchors.centerIn: parent
                            width: parent.contentWidth + 18
                            height: parent.height
                            radius: 6
                            z: -1
                            color: captions.shade
                        }
                        color: index === 0 ? "white" : "#ffdeb9"
                        style: Text.Outline
                        styleColor: "black"
                    }
                }
            }
        }
        Item {
            id: compactMusic
            objectName: "compactMusic"
            opacity: extraPanel ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: lessMotion ? 0 : 150 } }
            visible: music && mini && !error && opacity > 0
            anchors.fill: parent
            Cover {
                id: compactArt
                x: 23
                y: 39
                width: Math.min(86, compactMusic.height - 158)
                number: Math.max(0, idx)
                url: cover
            }
            Column {
                x: compactArt.x + compactArt.width + 16
                y: compactArt.y + (compactArt.height - height) / 2
                width: compactMusic.width - x - 65
                spacing: 5
                LabelText { width: parent.width; text: playingTitle; font.pixelSize: 19; font.weight: 600 }
                LabelText { width: parent.width; text: playingArtist; opacity: .66; font.pixelSize: 13 }
            }
            Timeline {
                x: 24
                width: parent.width - 48
                y: (compactArt.y + compactArt.height + compactButtons.y - height) / 2
            }
            Transport {
                id: compactButtons
                objectName: "compactButtons"
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 15
                opacity: toastPill.visible ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: lessMotion ? 0 : 120 } }
            }
        }
        Item {
            id: album
            opacity: extraPanel ? 0 : 1
            Behavior on opacity { NumberAnimation { duration: lessMotion ? 0 : 150 } }
            visible: music && !error && !mini && opacity > 0
            width: parent.width - (lyrics ? side.width : 0)
            height: parent.height - (edit ? 130 : 0)
            property real size: Math.min(width * (lyrics ? .78 : .45), Math.max(90, Math.min(height * .44, height - 306)))
            Column {
                anchors.centerIn: parent
                spacing: 12
                Item {
                    width: album.size
                    height: width
                    anchors.horizontalCenter: parent.horizontalCenter
                    Repeater {
                        model: !album.visible || waveMode || lyrics || list.length < 3 || !list[(idx + 1) % list.length]?.music || !list[(idx + list.length - 1) % list.length]?.music ? 0 : 2
                        Cover {
                            required property int index
                            number: (idx + (index ? 1 : -1) + list.length) % list.length
                            width: album.size * .81
                            x: index ? album.size * .9 : -width * .87
                            anchors.verticalCenter: parent.verticalCenter
                            opacity: .62
                            rotation: index ? -2 : 2
                            MouseArea {
                                anchors.fill: parent
                                onClicked: select(parent.number)
                            }
                        }
                    }
                    Repeater {
                        model: waveActive ? 2 : 0
                        Item {
                            required property int index
                            property bool leftSide: index === 0
                            width: Math.min(350, (album.width - album.size) * .4)
                            height: album.size * .52
                            anchors.verticalCenter: parent.verticalCenter
                            x: leftSide ? -width - 18 : album.size + 18
                            Repeater {
                                model: 36
                                Rectangle {
                                    required property int index
                                    property real taper: 1 - index / 36
                                    property real stride: parent.width / 36
                                    x: (parent.leftSide ? 35 - index : index) * stride
                                    width: Math.max(2, stride * .48)
                                    height: width + (envelope[index] || 0) * taper * parent.height
                                    anchors.verticalCenter: parent.verticalCenter
                                    radius: width / 2
                                    color: "white"
                                    opacity: .08 + .66 * taper
                                }
                            }
                        }
                    }
                    Cover {
                        width: album.size
                        number: Math.max(0, idx)
                        url: cover
                    }
                }
                Item {
                    width: 1
                    height: 4
                }
                LabelText {
                    width: album.width * .85
                    horizontalAlignment: Text.AlignHCenter
                    text: playingTitle
                    font.pixelSize: 26
                    font.weight: 600
                    font.letterSpacing: -.7
                }
                LabelText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: playingArtist
                    opacity: .6
                    font.pixelSize: 12
                }
                Timeline {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(410, album.width * .83)
                }
                Row {
                    anchors.horizontalCenter: parent.horizontalCenter
                    spacing: 12
                    Btn {
                        anchors.verticalCenter: parent.verticalCenter
                        glyph: "M3 6 C12 6 12 18 21 18 M3 18 Q7 18 9 15 M15 9 Q17 6 21 6 M18 3 L21 6 L18 9 M18 15 L21 18 L18 21"
                        active: shuffle
                        hint: "Shuffle"
                        onClicked: shuffle = !shuffle
                    }
                    Transport {}
                    Btn {
                        anchors.verticalCenter: parent.verticalCenter
                        glyph: "M4 11 V9 Q4 6 7 6 H20 L17 3 M20 6 L17 9 M20 13 V15 Q20 18 17 18 H4 L7 21 M4 18 L7 15"
                        active: loop
                        hint: "Repeat"
                        onClicked: loop = !loop
                    }
                }
            }
        }
        Item {
            id: chrome
            objectName: "controls"
            visible: idx >= 0 && !error && !edit && !extraPanel
            anchors.fill: parent
            opacity: videoPip ? (pipControlsVisible ? 1 : 0) : (music || awake || (!mainDeck.playing && !reversing) || options.visible || tools.visible || stageMenu.visible || compareMenu.visible || exportPair.visible || mixMenu.visible || !!remainingSide || lyrics ? 1 : 0)
            enabled: opacity > .1
            Behavior on opacity {
                NumberAnimation {
                    duration: videoPip ? 150 : 210
                }
            }
            Rectangle {
                visible: !music && !videoPip
                width: parent.width
                height: compare ? 90 : 98
                gradient: Gradient {
                    GradientStop {
                        position: 0
                        color: "#cf000000"
                    }
                    GradientStop {
                        position: compare ? .48 : .30
                        color: "#88000000"
                    }
                    GradientStop {
                        position: 1
                        color: "transparent"
                    }
                }
            }
            Logo {
                x: macTitle ? inset + 12 : 28
                y: 14
                visible: music && stage.width > 605 && !mini
            }
            LabelText {
                x: macTitle ? inset + 10 : 26
                y: 17
                width: Math.max(0, parent.width - (mini ? 70 : 235) - x)
                visible: !music && !compare && !minimalVideo && !mini
                text: track.episode && track.episode !== track.title ? track.episode + "   " + track.title : track.title
                font.weight: 550
                font.pixelSize: 16
            }
            Row {
                anchors.right: parent.right
                anchors.rightMargin: 20
                visible: !compare && (!tools.visible || tools.y > 50)
                y: 9
                Btn {
                    glyph: "M3 7V5A2 2 0 0 1 5 3H10L13 6H19A2 2 0 0 1 21 8V17A2 2 0 0 1 19 19H5A2 2 0 0 1 3 17Z M3 10H21"
                    hint: "Open files"
                    visible: !minimalVideo && !mini && (!compare || stage.width > 700)
                    onClicked: openMedia()
                }
                Btn {
                    visible: !minimalVideo && !mini && (!compare || stage.width > 640)
                    text: music ? "Lyrics" : "Transcript"
                    active: lyrics
                    onClicked: {
                        lyrics = !lyrics;
                        if (lyrics)
                            stopCompare();
                    }
                }
                Btn {
                    glyph: queueIcon
                    active: queue
                    hint: "Queue"
                    onClicked: queue = !queue
                    visible: !minimalVideo && !mini && !compare && (!music || queue || lyrics)
                }
                Btn {
                    glyph: mini ? "M3 9V4H9 M15 4H21V9 M21 15V20H15 M9 20H3V15" : "M5 12a1.6 1.6 0 1 0 .01 0 M12 12a1.6 1.6 0 1 0 .01 0 M19 12a1.6 1.6 0 1 0 .01 0"
                    filled: !mini
                    sz: 24
                    hint: mini ? "Return to player" : "More"
                    active: options.visible
                    onClicked: mini ? miniMode() : options.open()
                }
            }
            Btn {
                objectName: "returnToPair"
                visible: !!inspectedSide && chrome.opacity > 0
                anchors.horizontalCenter: parent.horizontalCenter
                y: 12
                width: 155
                rowStyle: true
                glyph: "M14 6L8 12L14 18"
                text: "Back to pair"
                shortcutText: inspectedSide
                hint: "Back to pair (Esc)"
                background: Rectangle {
                    radius: height / 2
                    color: parent.hovered ? "#cf39393b" : "#aa161619"
                    border.color: parent.visualFocus ? "white" : "#30ffffff"
                }
                onClicked: inspectedSide = ""
            }
            GlassSelector {
                objectName: "compareLayouts"
                visible: compare && !inspectedSide && chrome.opacity > 0
                anchors.horizontalCenter: parent.horizontalCenter
                y: 10
                backdrop: screen
                selection: layoutMode
                reducedMotion: lessMotion
                onPicked: mode => layoutMode = mode
            }
            LabelText {
                visible: compare && layoutMode === "Difference"
                anchors.horizontalCenter: parent.horizontalCenter
                y: 55
                text: "Display RGB difference"
                font.pixelSize: 11
                style: Text.Outline
                styleColor: "#98000000"
            }
            Bar {
                visible: compare && layoutMode === "Overlay"
                anchors.horizontalCenter: parent.horizontalCenter
                width: 146
                y: 51
                ratio: blend
                onChange: v => blend = v
            }
            Row {
                visible: compare
                anchors.right: parent.right
                anchors.rightMargin: 12
                y: 11
                Btn {
                    visible: stage.width > 470
                    hint: "Full screen"
                    glyph: "M4 9V5H9 M15 5H20V9 M20 15V19H15 M9 19H4V15"
                    onClicked: r.toggleFull()
                }
                Btn {
                    objectName: "compareMore"
                    hint: "Comparison options"
                    glyph: "M5 10a2 2 0 1 0 .01 0 M12 10a2 2 0 1 0 .01 0 M19 10a2 2 0 1 0 .01 0"
                    filled: true
                    active: compareMenu.visible
                    onClicked: compareMenu.open()
                }
                Btn {
                    hint: "End comparison"
                    glyph: closeIcon
                    onClicked: r.stopCompare()
                }
            }
            Popup {
                id: mixMenu
                objectName: "mixMenu"
                x: parent.width - width - 16
                y: compareMenu.y
                width: compareMenu.width
                focus: true
                padding: 10
                background: PanelSurface { host: mixMenu; radius: 18 }
                contentItem: Column {
                    spacing: 6
                    Btn {
                        width: parent.width
                        rowStyle: true
                        text: "Sound"
                        glyph: "M15 6L9 12L15 18"
                        hint: "Back to comparison"
                        onClicked: { mixMenu.close(); compareMenu.open() }
                    }
                    Segments {
                        objectName: "soundMode"
                        width: parent.width
                        labels: ["A", "B", "Mix", "Off"]
                        selected: labels.indexOf(pairMode)
                        onPicked: choice => pairMode = labels[choice]
                    }
                    Repeater {
                        model: pairMode === "Mix" ? 2 : 0
                        RowLayout {
                            required property int index
                            width: parent.width
                            height: 32
                            LabelText {
                                text: parent.index ? "B" : "A"
                                font.pixelSize: 12
                                leftPadding: 8
                            }
                            Bar {
                                property bool secondSide: !!parent.index
                                objectName: secondSide ? "levelB" : "levelA"
                                Layout.fillWidth: true
                                ratio: secondSide ? mixB : mixA
                                onChange: v => {
                                    if (secondSide) {
                                        mixA = Math.min(mixA, 1 - v);
                                        mixB = v;
                                    } else {
                                        mixB = Math.min(mixB, 1 - v);
                                        mixA = v;
                                    }
                                }
                            }
                            LabelText {
                                Layout.preferredWidth: 41
                                horizontalAlignment: Text.AlignRight
                                font.pixelSize: 12
                                text: Math.round(100 * (parent.index ? gainB : gainA)) + "%"
                            }
                        }
                    }
                }
            }
            Popup {
                id: exportPair
                objectName: "pairExport"
                width: Math.min(328, parent.width - 24)
                x: parent.width - width - 12
                y: compareMenu.y
                padding: 12
                focus: true
                property int outputIndex: 0
                property int sizeIndex: 0
                property int cropIndex: 0
                property bool both: false
                readonly property string outputView: ["Pair", "A", "B", "Difference"][outputIndex]
                readonly property int viewHeight: [360, 720, 1080][sizeIndex]
                readonly property string dimensions: (viewHeight * 16 / 9 * (outputIndex === 0 && layoutMode === "Split" ? 2 : 1))
                    + " × " + (viewHeight * (outputIndex === 0 && layoutMode === "Stack" ? 2 : 1))
                readonly property bool offerA: zoomA.factor > 1 && outputIndex !== 2
                readonly property bool offerB: zoomB.factor > 1 && outputIndex !== 1
                readonly property var choices: ["None"].concat(offerA ? ["A"] : [], offerB ? ["B"] : [])
                readonly property string cropSide: choices[cropIndex] || "None"
                onOpened: {
                    outputIndex = layoutMode === "Difference" ? 3 : 0;
                    cropIndex = 0;
                    both = false;
                }
                function save() {
                    const selected = cropSide === "A" ? zoomA.visibleCrop() : cropSide === "B" ? zoomB.visibleCrop() : [];
                    if (cropSide !== "None" && !selected.length)
                        return r.toast("Wait for the picture to load");
                    const apply = both && (outputIndex === 0 || outputIndex === 3);
                    desk.savePair(outputView, viewHeight, apply || cropSide === "A" ? selected : [],
                                  apply || cropSide === "B" ? selected : []);
                    close();
                }
                background: PanelSurface { host: exportPair; radius: 18 }
                contentItem: Column {
                    spacing: 8
                    Btn {
                        width: parent.width
                        rowStyle: true
                        text: "Export video"
                        glyph: "M15 6L9 12L15 18"
                        hint: "Back to comparison"
                        shortcutText: exportPair.dimensions
                        onClicked: { exportPair.close(); compareMenu.open() }
                    }
                    Segments {
                        objectName: "pairView"
                        width: parent.width
                        readonly property int startIndex: layoutMode === "Difference" ? 1 : 0
                        labels: ["Pair", "A", "B", "Diff"].slice(startIndex)
                        selected: exportPair.outputIndex - startIndex
                        onPicked: i => {
                            exportPair.outputIndex = i + startIndex;
                            exportPair.cropIndex = 0;
                            exportPair.both = false;
                        }
                    }
                    Segments {
                        objectName: "pairSize"
                        width: parent.width
                        labels: ["360p", "720p", "1080p"]
                        selected: exportPair.sizeIndex
                        onPicked: i => exportPair.sizeIndex = i
                    }
                    RowLayout {
                        width: parent.width
                        visible: exportPair.choices.length > 1
                        LabelText { text: "Crop to zoom"; font.pixelSize: 13; leftPadding: 8 }
                        Segments {
                            objectName: "pairCrop"
                            Layout.fillWidth: true
                            labels: exportPair.choices
                            selected: exportPair.cropIndex
                            onPicked: i => { exportPair.cropIndex = i; exportPair.both = false }
                        }
                    }
                    Btn {
                        objectName: "applyBoth"
                        visible: exportPair.cropSide !== "None" && (exportPair.outputIndex === 0 || exportPair.outputIndex === 3)
                        width: parent.width
                        rowStyle: true
                        text: "Apply to both"
                        shortcutText: exportPair.both ? "On" : "Off"
                        onClicked: exportPair.both = !exportPair.both
                    }
                    RowLayout {
                        width: parent.width
                        LabelText {
                            objectName: "pairExportAudio"
                            Layout.fillWidth: true
                            leftPadding: 8
                            font.pixelSize: 12
                            opacity: .8
                            text: (pairSilent ? "Silent" : pairMode === "Mix" ? "Mix" : "Audio " + pairMode) + "  ·  " + r.clock(overlapSpan)
                        }
                        Btn {
                            objectName: "savePairVideo"
                            light: true
                            enabled: overlapSpan > 0 && !busy
                            text: ["Save pair", "Save A", "Save B", "Save difference"][exportPair.outputIndex]
                            onClicked: exportPair.save()
                        }
                    }
                }
            }
            Popup {
                id: compareMenu
                objectName: "compareMenu"
                width: 226
                x: parent.width - width - 16
                y: 50
                focus: true
                padding: 8
                background: PanelSurface { host: compareMenu; radius: 18 }
                contentItem: Column {
                    Btn {
                        width: parent.width
                        rowStyle: true
                        glyph: "M3 10V14M7 6V18M12 3V21M17 6V18M21 10V14"
                        text: "Auto match"
                        onClicked: { compareMenu.close(); matchPanel.open() }
                    }
                    Btn {
                        objectName: "swapSides"
                        width: parent.width
                        rowStyle: true
                        text: "Swap sides"
                        glyph: "M4 8H20L16 4 M20 16H4L8 20"
                        shortcutText: swapped ? "B · A" : "A · B"
                        onClicked: { swapped = !swapped; inspectedSide = ""; compareMenu.close(); }
                    }
                    Repeater {
                        model: ["A", "B"]
                        Row {
                            required property string modelData
                            LabelText {
                                width: 117
                                leftPadding: 12
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Frame " + parent.modelData
                                font.pixelSize: 13
                            }
                            Btn {
                                hint: parent.modelData + " back one frame"
                                glyph: "M15 6L9 12L15 18"
                                onClicked: r.nudge(parent.modelData, -1)
                            }
                            Btn {
                                hint: parent.modelData + " forward one frame"
                                glyph: "M9 6L15 12L9 18"
                                onClicked: r.nudge(parent.modelData, 1)
                            }
                        }
                    }
                    Rectangle { width: parent.width; height: 1; color: "#16ffffff" }
                    Row {
                        Btn {
                            objectName: "linkZoom"
                            width: 166
                            rowStyle: true
                            text: "Link zoom"
                            shortcutText: linkZoom ? "On" : "Off"
                            glyph: "M16 10a6 6 0 1 1 -12 0a6 6 0 1 1 12 0 M15 15L21 21"
                            onClicked: {
                                linkZoom = !linkZoom;
                                if (linkZoom)
                                    gestures.syncZoom(gestures.lastZoom);
                            }
                        }
                        Btn {
                            objectName: "resetZoom"
                            hint: "Reset both views"
                            enabled: zoomA.factor > 1 || zoomB.factor > 1
                            glyph: "M4 5V11H10 M4 11a8 8 0 1 1 2 7"
                            onClicked: r.resetZoom()
                        }
                    }
                    Row {
                        Volume { width: 112; compact: true }
                        Btn {
                            objectName: "soundMenu"
                            hint: "Comparison sound"
                            active: pairMode === "Mix" || pairMode === "Off"
                            glyph: "M4 8H8M12 8H20M8 5V11 M4 16H14M18 16H20M16 13V19"
                            onClicked: { compareMenu.close(); mixMenu.open() }
                        }
                        Btn {
                            text: r.selectedRate + "×"
                            onClicked: {
                                let rates = [.25, .5, .75, 1, 1.25, 1.5, 2, 3, 4];
                                r.setRate(rates[(rates.indexOf(r.selectedRate)+1)%rates.length]);
                            }
                        }
                    }
                    Rectangle { width: parent.width; height: 1; color: "#16ffffff" }
                    Btn {
                        width: parent.width
                        rowStyle: true
                        glyph: "M6 4H18V21L12 16L6 21Z"
                        objectName: "saveSession"
                        text: "Save session"
                        enabled: !restoringPair && mainDeck.hasVideo && otherDeck.hasVideo
                        onClicked: { compareMenu.close(); r.saveSession() }
                    }
                    Btn {
                        width: parent.width
                        rowStyle: true
                        glyph: "M4 14V20H20V14 M12 3V15 M7 10L12 15L17 10"
                        objectName: "exportPairMenu"
                        text: "Export video"
                        drill: true
                        enabled: !restoringPair && mainDeck.hasVideo && otherDeck.hasVideo
                        onClicked: { compareMenu.close(); exportPair.open() }
                    }
                    Btn {
                        width: parent.width
                        rowStyle: true
                        glyph: "M4 6H20 M4 12H20 M4 18H14"
                        text: "More tools"
                        onClicked: { compareMenu.close(); options.open() }
                    }
                }
            }
            Rectangle {
                visible: compare && linked && !!remainingSide
                anchors.horizontalCenter: parent.horizontalCenter
                y: parent.height - 185
                radius: 23
                color: "#ed252529"
                border.color: "#33ffffff"
                width: endOptions.width + 12
                height: 46
                Row {
                    id: endOptions
                    anchors.centerIn: parent
                    spacing: 6
                    Btn {
                        text: "Replay both"
                        subtle: true
                        onClicked: replayPair()
                    }
                    Btn {
                        visible: remainingSide !== "None"
                        text: "Continue " + remainingSide
                        light: true
                        onClicked: continueLonger()
                    }
                }
            }
            Item {
                visible: compare
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.margins: stage.width < 650 ? 8 : 22
                anchors.bottom: parent.bottom
                anchors.bottomMargin: 17
                z: 2
                height: 36
                Btn {
                    anchors.verticalCenter: parent.verticalCenter
                    x: linked ? parent.width - width : (parent.width - width) / 2
                    objectName: "linkPair"
                    active: linked
                    hint: linked ? "Unlink playback" : "Link at current frames"
                    ToolTip.visible: hovered && chrome.enabled
                    ToolTip.delay: 550
                    ToolTip.text: hint
                    glyph: linked ? "M10 8H7A4 4 0 0 0 7 16H10 M14 8H17A4 4 0 0 1 17 16H14 M8 12H16" : "M8 8H6A4 4 0 0 0 6 16H8 M16 8H18A4 4 0 0 1 18 16H16 M10 5L14 19"
                    onClicked: linked ? linked = false : r.matchHere()
                }
                RowLayout {
                    anchors.fill: parent
                    anchors.rightMargin: linked ? 42 : 0
                    layoutDirection: swapped && !linked ? Qt.RightToLeft : Qt.LeftToRight
                    spacing: linked ? 6 : 48
                    Repeater {
                        model: 2
                        RowLayout {
                            id: lane
                            required property int index
                            Layout.fillWidth: !linked || !index
                            Layout.preferredWidth: linked && index ? 36 : 1
                            spacing: 6
                            readonly property bool selected: (index ? gainB : gainA) > 0
                            readonly property var player: index ? otherDeck : mainDeck
                            Btn {
                                objectName: lane.index ? "playB" : "playA"
                                visible: !linked || !lane.index
                                hint: (lane.player.playing ? "Pause " : "Play ") + (linked ? "both" : lane.index ? "B" : "A")
                                filled: true
                                glyph: lane.player.playing ? pauseIcon : playIcon
                                sz: 22
                                onClicked: lane.index ? (otherDeck.playing ? otherDeck.pause() : otherDeck.play()) : r.toggle()
                            }
                            LabelText {
                                objectName: lane.index ? "timeB" : "timeA"
                                visible: stage.width >= 540 && (!linked || !lane.index)
                                Layout.preferredWidth: linked ? 94 : 53
                                text: linked ? (matchElapsed < 0 ? "−" : "") + r.preciseClock(Math.abs(matchElapsed)) : r.clock(lane.player.position)
                                font.pixelSize: 12
                                opacity: .8
                            }
                            Bar {
                                Layout.fillWidth: true
                                objectName: lane.index ? "seekB" : "seekA"
                                visible: !linked || !lane.index
                                ratio: linked ? (pos - overlapStart) / Math.max(1, overlapSpan) : lane.player.position / Math.max(1,lane.player.duration)
                                onChange: v => {
                                    if (linked) r.seek(overlapStart + v * overlapSpan);
                                    else if (!lane.index) r.seek(v * dur);
                                    else otherDeck.position = v * otherDeck.duration;
                                }
                                Rectangle {
                                    visible: linked && matchOrigin > overlapStart && matchOrigin < overlapEnd
                                    x: (matchOrigin - overlapStart) / Math.max(1, overlapSpan) * parent.width - 1
                                    anchors.verticalCenter: parent.verticalCenter
                                    width: 2
                                    height: 11
                                    radius: 1
                                    color: "#d0ffffff"
                                }
                            }
                            Btn {
                                objectName: lane.index ? "audioB" : "audioA"
                                hint: lane.index ? "Listen to B" : "Listen to A"
                                ink: lane.selected ? "white" : "#94ffffff"
                                text: linked ? (lane.index ? "B" : "A") : ""
                                width: 36
                                active: linked && lane.selected
                                glyph: linked ? "" : lane.selected ? "M3 9H7L12 5V19L7 15H3Z M16 8Q20 12 16 16 M19 5Q26 12 19 19" : "M3 9H7L12 5V19L7 15H3Z M16 9L22 15M22 9L16 15"
                                onClicked: pairMode = lane.index ? "B" : "A"
                            }
                        }
                    }
                }
            }
            Rectangle {
                visible: !music
                width: screen.width
                height: videoPip ? 56 : compare ? 94 : inlineVideo ? 100 : 152
                anchors.bottom: parent.bottom
                gradient: Gradient {
                    GradientStop {
                        position: 0
                        color: "transparent"
                    }
                    GradientStop {
                        position: compare ? .42 : .55
                        color: videoPip ? "#55000000" : "#85000000"
                    }
                    GradientStop {
                        position: 1
                        color: videoPip ? "#a8000000" : "#d9000000"
                    }
                }
            }
            Item {
                visible: !music && !compare
                width: screen.width
                objectName: "videoControlsBar"
                height: videoPip ? 46 : inlineVideo ? 54 : 84
                anchors.bottom: parent.bottom
                opacity: mini && toastPill.visible ? 0 : 1
                Behavior on opacity { NumberAnimation { duration: lessMotion ? 0 : 120 } }
                Timeline {
                    objectName: "videoTimeline"
                    videoSeek: true
                    showTimes: !minimalVideo && !videoPip && width >= 220
                    x: (videoPip || inlineVideo) ? videoTransport.x + videoTransport.width + 10 : 24
                    y: videoPip ? 8 : inlineVideo ? 12 : 0
                    width: Math.max(1, videoPip ? parent.width - x - 16 : inlineVideo ? videoActions.x - x - 10 : parent.width - 48)
                }
                Volume {
                    objectName: "videoVolume"
                    visible: !inlineVideo && !videoPip
                    x: 15
                    y: 29
                }
                Transport {
                    id: videoTransport
                    objectName: "videoTransport"
                    single: minimalVideo || videoPip || screen.width < 540
                    x: (videoPip || inlineVideo) ? 10 : (parent.width - width) / 2
                    y: videoPip ? 2 : inlineVideo ? 5 : 28
                }
                Row {
                    id: videoActions
                    objectName: "videoActions"
                    visible: !videoPip
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    y: inlineVideo ? 6 : 29
                    Btn {
                        visible: inlineVideo && !minimalVideo && screen.width >= 320
                        hint: volumeSetting ? "Mute" : "Unmute"
                        glyph: volumeSetting ? "M3 9H7L12 5V19L7 15H3Z M16 8Q20 12 16 16" : "M3 9H7L12 5V19L7 15H3Z M16 9L22 15M22 9L16 15"
                        onClicked: muteToggle()
                    }
                    Btn {
                        visible: !minimalVideo && screen.width >= 440
                        text: r.selectedRate + "×"
                        onClicked: {
                            let v = [.25, .5, .75, 1, 1.25, 1.5, 2, 3, 4];
                            r.setRate(v[(v.indexOf(r.selectedRate) + 1) % v.length]);
                        }
                    }
                    Btn {
                        text: "CC"
                        visible: !minimalVideo && screen.width >= 380 && mainDeck.subtitleTracks.length > 0
                        active: mainDeck.activeSubtitleTrack >= 0
                        hint: "Subtitle tracks"
                        onClicked: trackPanel.showTracks(true)
                    }
                    Btn {
                        objectName: "pipButton"
                        glyph: "M21 10V6Q21 4 19 4H5Q3 4 3 6V17Q3 19 5 19H8 M11 12H21V20H11Z"
                        visible: !mini && !minimalVideo
                        hint: "Picture-in-Picture (P)"
                        onClicked: miniMode()
                    }
                    Btn {
                        glyph: "M3 9 V4 H9 M15 4 H21 V9 M21 15 V20 H15 M9 20 H3 V15"
                        visible: !mini && !minimalVideo
                        hint: "Full screen"
                        onClicked: toggleFull()
                    }
                }
            }
            Volume {
                visible: music && !mini && !edit
                x: 24
                y: parent.height - 54
            }
            Btn {
                anchors.right: parent.right
                anchors.rightMargin: 20
                y: parent.height - 54
                glyph: queueIcon
                hint: "Queue"
                visible: music && !mini && !queue && !edit && !lyrics
                onClicked: queue = !queue
            }
        }
        Item {
            id: side
            visible: lyrics
            z: -0.1
            anchors.right: parent.right
            width: stage.width * (music ? .56 : .49)
            y: 74
            height: parent.height - 145
            Rectangle {
                visible: !music
                x: 0
                y: -side.y
                width: parent.width
                height: stage.height - (edit ? 138 : 0)
                gradient: Gradient {
                    GradientStop {
                        position: 0
                        color: Qt.tint("#17161b", Qt.alpha(tint, .08))
                    }
                    GradientStop {
                        position: 1
                        color: Qt.tint("#100f13", Qt.alpha(tint, .04))
                    }
                }
                Rectangle {
                    width: 1
                    height: parent.height
                    color: "#14ffffff"
                }
            }
            Column {
                id: emptySide
                anchors.centerIn: parent
                width: Math.min(parent.width - 40, 280)
                spacing: 0
                visible: !lines.length
                Rectangle {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: 44
                    height: 44
                    radius: 22
                    color: "#10ffffff"
                    border.width: 1
                    border.color: "#1cffffff"
                    Shape {
                        preferredRendererType: Shape.CurveRenderer
                        width: 24
                        height: 24
                        anchors.centerIn: parent
                        scale: 20 / 24
                        ShapePath {
                            strokeWidth: 1.8
                            capStyle: ShapePath.RoundCap
                            joinStyle: ShapePath.RoundJoin
                            strokeColor: "#e6ffffff"
                            fillColor: "transparent"
                            PathSvg {
                                path: "M5 4.5H19Q21.5 4.5 21.5 7V15Q21.5 17.5 19 17.5H10.5L6.5 20.5V17.5H5Q2.5 17.5 2.5 15V7Q2.5 4.5 5 4.5 M7 9.5H17 M7 13H13.5"
                            }
                        }
                    }
                }
                Item {
                    width: 1
                    height: side.height < 350 ? 10 : 14
                }
                LabelText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: music ? "No lyrics loaded" : "No transcript yet"
                    font.pixelSize: 17
                    font.weight: 600
                    font.letterSpacing: -.2
                }
                Item {
                    width: 1
                    height: 6
                }
                LabelText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                    lineHeight: 1.32
                    font.pixelSize: 13
                    color: "#99ffffff"
                    text: music ? "Open a timed lyrics file or transcribe this track offline." : "Generate synced subtitles offline on this Mac, or open an SRT/VTT file."
                }
                Item {
                    width: 1
                    height: side.height < 350 ? 16 : 22
                }
                Column {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: Math.min(parent.width, 204)
                    spacing: 8
                    Btn {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width
                        light: true
                        text: music ? "Open timed lyrics" : "Transcribe offline"
                        onClicked: {
                            if (music) {
                                let u = desk.pick("Load text");
                                if (u)
                                    desk.load(u);
                            } else {
                                tool("Transcript");
                            }
                        }
                    }
                    Btn {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width
                        subtle: true
                        text: music ? "Transcribe offline" : "Open subtitles"
                        onClicked: {
                            if (music) {
                                tool("Transcript");
                            } else {
                                let u = desk.pick("Load text");
                                if (u)
                                    desk.load(u);
                            }
                        }
                    }
                    Btn {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width
                        subtle: true
                        visible: !music
                        text: "Find subtitles"
                        onClicked: lookupPanel.open()
                    }
                    Btn {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: parent.width
                        subtle: true
                        visible: !music && mainDeck.subtitleTracks.length > 0
                        text: "Read embedded subtitles"
                        onClicked: desk.request("captions", 0)
                    }
                }
            }
            TextField {
                id: search
                visible: lines.length > 0
                x: music ? 0 : 18
                width: parent.width - (music ? 30 : 38) - (trackToggle.visible ? trackToggle.width + 4 : 0)
                placeholderText: "Find a line"
                placeholderTextColor: "#99ffffff"
                color: "white"
                background: Rectangle {
                    radius: 9
                    color: "#14ffffff"
                }
                objectName: "wordSearch"
                onTextChanged: r.clearHits()
                onAccepted: r.nextHit()
                Keys.priority: Keys.BeforeItem
                Keys.onPressed: event => {
                    if ((event.key === Qt.Key_Return || event.key === Qt.Key_Enter) &&
                            (event.modifiers & Qt.ShiftModifier)) {
                        event.accepted = true;
                        r.visitHit(-1);
                    }
                }
                rightPadding: hitCount.visible ? hitCount.width + 20 : 10
                LabelText {
                    id: hitCount
                    visible: r.hitIndex >= 0 && parent.width > 160
                    anchors.right: parent.right
                    anchors.rightMargin: 10
                    anchors.verticalCenter: parent.verticalCenter
                    opacity: .7
                    font.pixelSize: 12
                    text: visible ? (r.hitIndex + 1) + " / " + r.phraseHits.length : ""
                }
            }
            Btn {
                id: trackToggle
                objectName: "transcriptTrack"
                visible: search.visible && !plainText && secondLines.length > 0
                anchors.left: search.right
                anchors.leftMargin: 4
                anchors.verticalCenter: search.verticalCenter
                text: browseSecond ? "Second" : "Main"
                hint: browseSecond ? "Search main captions" : "Search second captions"
                active: browseSecond
                onClicked: {
                    browseSecond = !browseSecond;
                    search.forceActiveFocus();
                }
            }
            ListView {
                id: wordsView
                objectName: "wordsView"
                x: music ? 0 : 12
                width: parent.width - (music ? 26 : 32)
                y: 46
                height: parent.height - 90
                clip: true
                spacing: music ? 22 : 14
                model: transcriptRows
                property bool follow: true
                onMovementStarted: follow = false
                currentIndex: follow ? transcriptIndex : -1
                preferredHighlightBegin: height * .38
                preferredHighlightEnd: height * .54
                highlightRangeMode: ListView.ApplyRange
                highlightMoveDuration: lessMotion ? 0 : 300
                delegate: Rectangle {
                    id: cue
                    required property var modelData
                    required property int index
                    property int alternate: browseSecond ?
                        (transcriptIndex === index ? currentLine : rowAt(lines, ((transcriptTime(modelData.t) + transcriptEnd(index))/2 - lineDelay) / cueRate)) :
                        secondLines.length ? (transcriptIndex === index ? secondIndex : rowAt(secondLines, (cueTime(modelData.t) + rowEnd(index)) / 2 - secondDelay)) : -1
                    readonly property real edge: Math.min(y + height - wordsView.contentY, wordsView.contentY + wordsView.height - y)
                    opacity: music && !plainText && height < wordsView.height / 2 ? Math.min(1, Math.max(0, edge / Math.min(height, 48))) : 1
                    property bool chosen: selectedStart >= 0 && index >= firstLine && index <= lastLine
                    width: wordsView.width
                    height: cueContent.height + 12
                    radius: 10
                    color: chosen ? "#1cffffff" : hover.hovered ? "#10ffffff" : "transparent"
                    HoverHandler {
                        id: hover
                    }
                    Column {
                        id: cueContent
                        x: 9
                        y: 6
                        width: parent.width - 18
                        spacing: 5
                        LabelText {
                            visible: !music && !plainText
                            text: clock(transcriptTime(cue.modelData.t))
                            font.pixelSize: 11
                            opacity: .55
                        }
                        LabelText {
                            width: parent.width
                            wrapMode: Text.Wrap
                            id: lyricLine
                            Loader {
                                id: wordMap
                                objectName: "wordMap" + cue.index
                                anchors.fill: parent
                                visible: false
                                active: !browseSecond && !!cue.modelData.words
                                sourceComponent: TextEdit {
                                    readOnly: true
                                    textFormat: TextEdit.PlainText
                                    text: cue.modelData.line
                                    font: lyricLine.font
                                    wrapMode: TextEdit.Wrap
                                }
                            }
                            readonly property bool highlighting: !browseSecond && !!cue.modelData.words && transcriptIndex === cue.index && !lessMotion
                            readonly property int wordIndex: highlighting ? r.lyricIndex(cue.modelData.words, pos) : -1
                            textFormat: highlighting ? Text.StyledText : Text.PlainText
                            text: highlighting ? r.lyricText(cue.modelData.words, wordIndex) : cue.modelData.line
                            font.pixelSize: music ? Math.min(34, stage.width * .032) : 17
                            font.weight: music ? 650 : 500
                            font.letterSpacing: music ? -.7 : 0
                            opacity: transcriptIndex === cue.index || cue.chosen ? 1 : music ? .4 : .65
                            Behavior on opacity {
                                NumberAnimation {
                                    duration: lessMotion ? 0 : 220
                                }
                            }
                        }
                        LabelText {
                            visible: !!text
                            text: (browseSecond ? lines : secondLines)[cue.alternate]?.line || ""
                            width: parent.width
                            wrapMode: Text.Wrap
                            font.pixelSize: 16
                            color: "#ffdeb9"
                            opacity: transcriptIndex === cue.index ? 1 : .7
                        }
                    }
                    MouseArea {
                        id: cueMouse
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onPressAndHold: chooseLine(cue.index, false)
                        onClicked: mouse => {
                            if (mouse.button === Qt.RightButton) {
                                editLine(cue.index);
                                return;
                            }
                            if (!browseSecond && cue.modelData.words && (mouse.modifiers & Qt.AltModifier)) {
                                if (!wordMap.item) return;
                                const point = wordMap.item.mapFromItem(cueMouse, mouse.x, mouse.y);
                                if (point.y >= 0 && point.y < lyricLine.height)
                                    r.clipWord(cue.index, wordMap.item.positionAt(point.x, point.y));
                                return;
                            }
                            if (mouse.modifiers & Qt.ShiftModifier) {
                                if (selectedStart < 0 && transcriptIndex >= 0)
                                    selectedStart = transcriptIndex;
                                chooseLine(cue.index, true);
                                return;
                            }
                            if (plainText) {
                                editLine(cue.index);
                                return;
                            }
                            selectedStart = selectedEnd = -1;
                            wordsView.follow = true;
                            seek(transcriptTime(cue.modelData.t));
                            mainDeck.play();
                            if (compare && linked)
                                otherDeck.play();
                        }
                    }
                }
            }
            Row {
                visible: lines.length > 0
                x: music ? 0 : 12
                anchors.bottom: parent.bottom
                Btn {
                    text: wordsView.follow ? "Copy all" : "Follow"
                    onClicked: {
                        if (!wordsView.follow) {
                            selectedStart = selectedEnd = -1;
                            wordsView.follow = true;
                            wordsView.positionViewAtIndex(Math.max(0, transcriptIndex), ListView.Center);
                        } else
                            desk.copy(passage(true));
                    }
                }
                Btn {
                    text: firstLine === lastLine ? "Copy line" : "Copy range"
                    enabled: canEdit
                    onClicked: desk.copy(passage(false))
                }
                Btn {
                    glyph: "M4 16L16 4L20 8L8 20H4Z M14 6L18 10"
                    visible: !browseSecond
                    hint: "Edit line"
                    sz: 17
                    onClicked: editLine(canEdit ? firstLine : 0)
                }
                Btn {
                    visible: !plainText
                    glyph: "M8 6A3 3 0 1 1 2 6A3 3 0 1 1 8 6 M8 18A3 3 0 1 1 2 18A3 3 0 1 1 8 18 M7.5 7.5L21 20 M7.5 16.5L21 4"
                    hint: "Clip selection"
                    sz: 17
                    enabled: canEdit
                    onClicked: command("Clip sentence")
                }
                Btn {
                    glyph: "M4 12H20 M12 4V20"
                    hint: "Load text"
                    sz: 17
                    onClicked: command("Load text")
                }
            }
        }
        Rectangle {
            visible: edit !== ""
            width: parent.width
            height: 138
            anchors.bottom: parent.bottom
            gradient: Gradient {
                GradientStop { position: 0; color: Qt.tint("#1d1e24",Qt.alpha(r.tint,.23)) }
                GradientStop { position: 1; color: "#0e0e12" }
            }
            Rectangle { width: parent.width; height: 1; color: "#18ffffff" }
            Row {
                x: 18
                y: 12
                spacing: 6
                Btn {
                    glyph: closeIcon
                    hint: "Cancel"
                    onClicked: closeEdit()
                }
                LabelText {
                    visible: r.width >= 920 || !trimming
                    text: edit === "Cut" ? "Cut" : edit === "Clip" ? "Clip a moment" : edit
                    anchors.verticalCenter: parent.verticalCenter
                    font.weight: 600
                }
                Btn {
                    objectName: "saveEditPlan"
                    glyph: "M5.5 4.5Q5.5 3 7 3H14L18.5 7.5V19.5Q18.5 21 17 21H7Q5.5 21 5.5 19.5Z M14 3V7.5H18.5 M12 10.5V17 M9.5 14.5L12 17L14.5 14.5"
                    hint: "Save clip draft"
                    onClicked: r.savePlan()
                }
                Btn {
                    objectName: "cropSelection"
                    visible: !exportFlac && !music && (edit === "Clip" || edit === "Cut")
                    glyph: "M6 3V18H21 M3 6H18V21"
                    active: rangeCrop
                    hint: "Crop selection"
                    onClicked: r.toggleCrop(false)
                }
                Btn {
                    visible: trimming
                    glyph: (mainDeck.playing || reversing) ? pauseIcon : playIcon
                    filled: true
                    hint: "Preview selection"
                    onClicked: { joinedPreview = false; r.toggle(); }
                }
                Btn {
                    objectName: "cropSettings"
                    visible: edit === "Crop"
                    text: "Adjust"
                    hint: "Position, rotation and flip"
                    onClicked: rangePanel.showCrop(crop.area,picture.pixelWidth,picture.pixelHeight)
                }
                Btn {
                    objectName: "setStartHere"
                    visible: trimming
                    subtle: true
                    text: r.width >= 820 ? "Start here" : "Start"
                    ink: "#a6ebcd"
                    hint: "Set clip start to current playhead (I)"
                    onClicked: r.setEdgeFromPlayhead(false)
                }
                Btn {
                    objectName: "setEndHere"
                    visible: trimming
                    subtle: true
                    text: r.width >= 820 ? "End here" : "End"
                    ink: "#ffb3ae"
                    hint: "Set clip end to current playhead (O)"
                    onClicked: r.setEdgeFromPlayhead(true)
                }
                Btn {
                    objectName: "rangeTimes"
                    visible: trimming
                    subtle: true
                    text: shortClock(lo) + " – " + shortClock(hi)
                    hint: edit === "Clip" || edit === "Cut" ? "Fine-tune timing & export options" : "Edit start and end"
                    active: rangePanel.visible || exportFlac || exportTurn !== 0 || exportFlip !== 0 || exportTilt !== 0 || exportFade !== 0
                    onClicked: rangePanel.showRange(lo, hi, edit, exportSpeed, exportGain, exportTurn, exportFade, exportFlac, exportCues.length > 0)
                }
                Btn {
                    visible: trimming && edit !== "Cut" && edit !== "Frames"
                    hint: "Loop selection"
                    active: rangeLoop
                    glyph: "M3 11V9Q3 6 6 6H20L17 3 M20 6L17 9 M21 13V15Q21 18 18 18H4L7 21 M4 18L7 15"
                    onClicked: rangeLoop = !rangeLoop
                }
            }
            Row {
                visible: trimming || edit === "Crop"
                anchors.right: parent.right
                anchors.rightMargin: edit === "Crop" ? 210 : edit === "Frames" ? 244 : edit === "GIF" ? 168 : 96
                y: 12
                Btn {
                    objectName: "addCut"
                    visible: edit === "Cut"
                    text: r.width >= 920 ? "Add cut" : ""
                    hint: "Add cut"
                    glyph: text ? "" : "M5 12H19 M12 5V19"
                    enabled: savedDuration > 0 && !cuts.some(span => span[0] === lo && span[1] === hi)
                    onClicked: r.addCut()
                }
                Btn {
                    glyph: "M9 5L3 11L9 17 M4 11H15Q21 11 21 18"
                    hint: "Undo"
                    enabled: rangeUndo.length > 0
                    onClicked: restoreRange(false)
                }
                Btn {
                    glyph: "M15 5L21 11L15 17 M20 11H9Q3 11 3 18"
                    hint: "Redo"
                    enabled: rangeRedo.length > 0
                    onClicked: restoreRange(true)
                }
                Btn {
                    visible: edit === "Cut"
                    text: r.width >= 920 ? "Preview" : ""
                    glyph: text ? "" : "M3 4H21V20H3Z M10 8L16 12L10 16Z"
                    enabled: savedDuration > 0
                    hint: "Preview with cuts removed"
                    onClicked: {
                        joinedPreview = true;
                        seek(removals.length && removals[0][0] === 0 ? removals[0][1] : 0);
                        mainDeck.play();
                    }
                }
            }
            LabelText {
                visible: trimming
                anchors.left: parent.left
                anchors.leftMargin: 30
                y: 118
                font.pixelSize: 11
                opacity: .82
                text: (exportFlac ? "FLAC · " : edit === "Cut" ? "After cuts · " : "Clip length · ") + shortClock(savedDuration / exportSpeed) + (exportSpeed !== 1 ? " · " + exportSpeed + "×" : "") + (exportGain === 0 ? " · Muted" : exportGain === .5 ? " · 50%" : "")
            }
            LabelText {
                visible: trimming && edit !== "Frames"
                anchors.right: parent.right
                anchors.rightMargin: 30
                y: 118
                font.pixelSize: 11
                opacity: .62
                text: "Playhead · " + shortClock(pos)
            }
            Row {
                visible: edit === "Frames" || edit === "GIF"
                anchors.right: parent.right
                anchors.rightMargin: 100
                y: 12
                enabled: !rangeSaving
                Btn {
                    text: "Crop"
                    active: rangeCrop
                    onClicked: r.toggleCrop(true)
                }
                Btn {
                    visible: edit === "Frames"
                    text: rangeFormat
                    hint: "Switch PNG or JPG"
                    onClicked: rangeFormat = rangeFormat === "PNG" ? "JPG" : "PNG"
                }
            }
            Btn {
                visible: edit === "Crop"
                subtle: true
                anchors.right: parent.right
                anchors.rightMargin: 98
                y: 12
                text: "Save still"
                enabled: !busy && !rangeSaving
                onClicked: saveCroppedStill()
            }
            Btn {
                anchors.right: parent.right
                anchors.rightMargin: 18
                y: 12
                text: "Save"
                light: true
                enabled: !busy && !rangeSaving && (!trimming || savedDuration > 0)
                onClicked: saveEdit()
            }
            LabelText {
                visible: edit === "Frames"
                anchors.right: parent.right
                anchors.rightMargin: 18
                y: 119
                opacity: .55
                font.pixelSize: 10
                text: "Up to 600 frames"
            }
            Row {
                visible: edit === "Crop"
                x: 24
                y: 66
                spacing: 12
                Segments {
                    objectName: "cropRatio"
                    width: Math.min(440, stage.width - 240)
                    labels: ["Freeform", "Full", "16:9", "9:16", "4:5", "1:1"]
                    readonly property var ratios: [-1, 0, 16/9, 9/16, 4/5, 1]
                    selected: Math.max(0, ratios.indexOf(crop.preset))
                    onPicked: choice => r.chooseCrop(ratios[choice])
                }
                Btn {
                    glyph: mainDeck.playing || reversing ? pauseIcon : playIcon
                    hint: mainDeck.playing || reversing ? "Pause" : "Play"
                    filled: true
                    onClicked: r.toggle()
                }
                LabelText {
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: 13
                    opacity: .78
                    objectName: "cropOutputSize"
                    text: {
                        if (edit !== "Crop") return "";
                        let w = Math.floor(picture.pixelWidth * crop.area.width / 2 + .000001)*2;
                        let h = Math.floor(picture.pixelHeight * crop.area.height / 2 + .000001)*2;
                        if (!w || !h) return "";
                        if (exportTurn % 180) [w,h] = [h,w];
                        const angle = Math.abs(exportTilt)*Math.PI/180;
                        const scale = Math.cos(angle)+Math.sin(angle)*Math.max(w/h,h/w);
                        return 2*Math.floor(w/scale/2) + " × " + 2*Math.floor(h/scale/2);
                    }
                }
            }
            LabelText {
                visible: edit === "Crop"
                x: 26
                y: 112
                font.pixelSize: 11
                opacity: .56
                text: "Drag anywhere on the video to draw a crop, or grab any edge or corner · Double-click to reset"
            }
            Rectangle {
                id: strip
                visible: trimming
                x: 30
                y: 62
                height: 52
                width: parent.width - 60
                color: "#333138"
                property int dragKind: -1 // -1 none, 0 start, 1 end, 2 playhead
                property real dragTime: 0
                Image {
                    anchors.fill: parent
                    source: sheet
                    cache: false
                }
                Rectangle {
                    width: lo / dur * parent.width
                    height: parent.height
                    color: "#aa000000"
                }
                Rectangle {
                    x: hi / dur * parent.width
                    width: parent.width - x
                    height: parent.height
                    color: "#aa000000"
                }
                Rectangle {
                    x: lo / dur * parent.width
                    width: Math.max(0, (hi-lo) / dur * parent.width)
                    height: parent.height
                    color: "transparent"
                    border.width: 1.5
                    border.color: "#e0ffffff"
                }
                Repeater {
                    model: cuts
                    Rectangle {
                        required property var modelData
                        x: modelData[0] / dur * strip.width
                        width: (modelData[1] - modelData[0]) / dur * strip.width
                        height: strip.height
                        color: "#88e45449"
                    }
                }
                Item {
                    x: Math.max(0, Math.min(parent.width, pos / Math.max(1, dur) * parent.width)) - 5
                    y: -3
                    width: 10
                    height: parent.height + 6
                    z: 2
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 3
                        width: 2
                        height: parent.height - 6
                        color: "white"
                    }
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 0
                        width: 8
                        height: 6
                        radius: 3
                        color: "white"
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onPressed: m => {
                        mainDeck.pause();
                        joinedPreview = false;
                        let t = Math.max(0, Math.min(dur, m.x / width * dur));
                        strip.dragKind = 2;
                        strip.dragTime = t;
                        seek(t);
                    }
                    onPositionChanged: m => {
                        if (pressed) {
                            let t = Math.max(0, Math.min(dur, m.x / width * dur));
                            strip.dragTime = t;
                            seek(t);
                        }
                    }
                    onReleased: strip.dragKind = -1
                    onCanceled: strip.dragKind = -1
                }
                Repeater {
                    model: 2
                    Rectangle {
                        required property int index
                        x: (index ? hi : lo) / dur * strip.width - (index ? 0 : 16)
                        width: 16
                        height: 60
                        y: -4
                        z: 3
                        radius: 5
                        color: index ? "#ff7772" : "#40d594"
                        Rectangle {
                            width: 2
                            height: 14
                            radius: 1
                            color: "#88000000"
                            anchors.centerIn: parent
                        }
                        MouseArea {
                            anchors.fill: parent
                            cursorShape: Qt.SizeHorCursor
                            property var before
                            onPressed: {
                                mainDeck.pause();
                                joinedPreview = false;
                                before = rangeState();
                                strip.dragKind = parent.index;
                                strip.dragTime = parent.index ? hi : lo;
                            }
                            onReleased: {
                                strip.dragKind = -1;
                                if (before) rememberRange(before);
                            }
                            onCanceled: strip.dragKind = -1
                            onPositionChanged: m => {
                                if (pressed) {
                                    let t = mapToItem(strip, m.x, m.y).x / strip.width * dur;
                                    if (parent.index)
                                        hi = Math.max(lo + 80, Math.min(dur, t));
                                    else
                                        lo = Math.max(0, Math.min(hi - 80, t));
                                    strip.dragTime = parent.index ? hi : lo;
                                    seek(strip.dragTime);
                                }
                            }
                        }
                    }
                }
                Rectangle {
                    visible: strip.dragKind >= 0
                    z: 6
                    y: -36
                    width: dragReadout.implicitWidth + 18
                    height: 26
                    radius: 13
                    x: Math.max(0, Math.min(strip.width - width, (strip.dragTime / Math.max(1, dur)) * strip.width - width / 2))
                    color: "#f218181d"
                    border.color: strip.dragKind === 0 ? "#9940d594" : strip.dragKind === 1 ? "#99ff7772" : "#55ffffff"
                    LabelText {
                        id: dragReadout
                        anchors.centerIn: parent
                        font.pixelSize: 12
                        font.weight: 600
                        color: strip.dragKind === 0 ? "#a6ebcd" : strip.dragKind === 1 ? "#ffb3ae" : "white"
                        text: (strip.dragKind === 0 ? "Start · " : strip.dragKind === 1 ? "End · " : "") + shortClock(strip.dragTime)
                    }
                }
            }
        }
        Popup {
            id: options
            objectName: "options"
            width: 238
            x: parent.width - width - 19
            y: 52
            padding: 6
            focus: true
            enter: Transition {
                NumberAnimation {
                    property: "opacity"
                    from: 0
                    to: 1
                    duration: lessMotion ? 0 : 105
                }
            }
            background: PanelSurface { host: options; radius: 17 }
            contentItem: Column {
                Action {
                    text: music ? "Sound" : "Picture"
                    glyph: music ? "M4 9V15 M8 5V19 M12 2V22 M16 6V18 M20 9V15" : "M4 4H20Q22 4 22 6V16Q22 18 20 18H4Q2 18 2 16V6Q2 4 4 4Z M8 21H16"
                    drill: true
                    onClicked: openPanel(music ? "Sound" : "Picture")
                }
                Action {
                    visible: !music
                    text: "Compare videos"
                    glyph: "M4 4H20Q22 4 22 6V18Q22 20 20 20H4Q2 20 2 18V6Q2 4 4 4Z M12 4V20"
                    onClicked: {
                        options.close();
                        command("Compare videos");
                    }
                }
                Action {
                    text: "Connect"
                    glyph: tools.icons[6]
                    drill: true
                    onClicked: openPanel("Connect")
                }
                Action {
                    text: "Playback"
                    glyph: "M4 7H12 M16 7H20 M4 17H8 M12 17H20 M16 7A2 2 0 1 1 12 7A2 2 0 1 1 16 7 M12 17A2 2 0 1 1 8 17A2 2 0 1 1 12 17"
                    drill: true
                    onClicked: openPanel("Playback")
                }
                Action {
                    visible: mainDeck.audioTracks.length > 1 || mainDeck.subtitleTracks.length > 0
                    text: "Tracks"
                    glyph: "M3 15V12A9 9 0 0 1 21 12V15 M3 14H7V20H4Q3 20 3 19Z M21 14H17V20H20Q21 20 21 19Z"
                    onClicked: {
                        options.close();
                        trackPanel.showTracks(false);
                    }
                }
                Rule {}
                Action {
                    text: "Clip a moment"
                    glyph: "M8 6A3 3 0 1 1 2 6A3 3 0 1 1 8 6 M8 18A3 3 0 1 1 2 18A3 3 0 1 1 8 18 M7.5 7.5L21 20 M7.5 16.5L21 4"
                    shortcutText: r.keyLabel("Clip start") + "   " + r.keyLabel("Clip end")
                    onClicked: {
                        options.close();
                        tool("Clip");
                    }
                }
                Action {
                    text: "Edit and export"
                    glyph: "M7 8H5Q3 8 3 10V19Q3 21 5 21H19Q21 21 21 19V10Q21 8 19 8H17 M12 15V2 M7.5 6.5L12 2L16.5 6.5"
                    drill: true
                    onClicked: openPanel("Save")
                }
                Rule {}
                Action {
                    text: pointA < 0 ? "Start loop here" : pointB < 0 ? "End loop here" : "Clear loop"
                    glyph: "M3 11V9Q3 6 6 6H20L17 3 M20 6L17 9 M21 13V15Q21 18 18 18H4L7 21 M4 18L7 15"
                    shortcutText: r.keyLabel("Set loop")
                    onClicked: {
                        options.close();
                        setRange();
                    }
                }
                Action {
                    text: "Add bookmark"
                    glyph: "M5 21V5Q5 3 7 3H17Q19 3 19 5V21L12 16Z"
                    shortcutText: r.keyLabel("Add bookmark")
                    onClicked: {
                        addMarker();
                        toast("Marked " + clock(pos));
                        options.close();
                    }
                }
                Action {
                    visible: marks.length > 0
                    text: "Next bookmark"
                    glyph: "M6 5L16 12L6 19Z M19 5V19"
                    onClicked: {
                        seek(marks.map(item => item.ms).sort((a,b) => a-b).find(v => v > pos + 250) ?? Math.min(...marks.map(item => item.ms)));
                        options.close();
                    }
                }
                Action {
                    text: "Picture-in-Picture"
                    shortcutText: r.keyLabel("Mini player")
                    glyph: "M21 10V6Q21 4 19 4H5Q3 4 3 6V17Q3 19 5 19H8 M11 12H21V20H11Z"
                    onClicked: {
                        options.close();
                        miniMode();
                    }
                }
            }
        }
        Popup {
            id: stageMenu
            objectName: "stageContextMenu"
            property real menuX: 16
            property real menuY: 16
            width: options.width
            x: Math.max(12, Math.min(stage.width - width - 12, menuX))
            y: Math.max(12, Math.min(stage.height - height - 12, menuY))
            padding: 6
            focus: true
            closePolicy: Popup.CloseOnEscape | Popup.CloseOnPressOutside
            enter: Transition {
                NumberAnimation {
                    property: "opacity"
                    from: 0
                    to: 1
                    duration: lessMotion ? 0 : 90
                }
            }
            background: PanelSurface { host: stageMenu; radius: 15 }
            contentItem: Column {
                Action {
                    visible: idx >= 0 && !error
                    text: (mainDeck.playing || reversing) ? "Pause" : "Play"
                    glyph: (mainDeck.playing || reversing) ? pauseIcon : playIcon
                    shortcutText: r.keyLabel("Play or pause")
                    onClicked: { stageMenu.close(); r.toggle(); }
                }
                Action {
                    visible: idx >= 0 && !error
                    text: mini ? "Exit Picture-in-Picture" : "Picture-in-Picture"
                    glyph: mini ? "M3 9V4H9 M15 4H21V9 M21 15V20H15 M9 20H3V15" : "M21 10V6Q21 4 19 4H5Q3 4 3 6V17Q3 19 5 19H8 M11 12H21V20H11Z"
                    shortcutText: r.keyLabel("Mini player")
                    onClicked: { stageMenu.close(); miniMode(); }
                }
                Action {
                    visible: idx >= 0 && !error && !music && !mini
                    text: full ? "Exit full screen" : "Full screen"
                    glyph: "M3 9 V4 H9 M15 4 H21 V9 M21 15 V20 H15 M9 20 H3 V15"
                    shortcutText: r.keyLabel("Full screen")
                    onClicked: { stageMenu.close(); toggleFull(); }
                }
                Rule { visible: idx >= 0 && !error }
                Action {
                    visible: idx >= 0 && !error
                    text: "Clip a moment"
                    glyph: "M8 6A3 3 0 1 1 2 6A3 3 0 1 1 8 6 M8 18A3 3 0 1 1 2 18A3 3 0 1 1 8 18 M7.5 7.5L21 20 M7.5 16.5L21 4"
                    onClicked: { stageMenu.close(); tool("Clip"); }
                }
                Action {
                    visible: idx >= 0 && !error && !music
                    text: "Crop"
                    glyph: "M6 3V18H21 M3 6H18V21"
                    onClicked: { stageMenu.close(); tool("Crop"); }
                }
                Action {
                    visible: idx >= 0 && !error && !music
                    text: "Copy frame"
                    glyph: "M9 9H19V19H9Z M5 15H4Q3 15 3 14V4Q3 3 4 3H14Q15 3 15 4V5"
                    shortcutText: "⇧⌘C"
                    onClicked: { stageMenu.close(); desk.copyFrame(); }
                }
                Action {
                    visible: idx >= 0 && !error
                    text: "Add bookmark"
                    glyph: "M5 21V5Q5 3 7 3H17Q19 3 19 5V21L12 16Z"
                    shortcutText: r.keyLabel("Add bookmark")
                    onClicked: {
                        addMarker();
                        toast("Marked " + clock(pos));
                        stageMenu.close();
                    }
                }
                Rule { visible: idx >= 0 && !error && !mini }
                Action {
                    visible: idx >= 0 && !error && !mini
                    text: music ? "Lyrics" : "Transcript"
                    glyph: tools.icons[4]
                    onClicked: {
                        stageMenu.close();
                        lyrics = !lyrics;
                        if (lyrics) stopCompare();
                    }
                }
                Action {
                    visible: idx >= 0 && !error && !mini
                    text: "Queue"
                    glyph: queueIcon
                    shortcutText: r.keyLabel("Show queue")
                    onClicked: { stageMenu.close(); queue = !queue; }
                }
                Action {
                    visible: idx >= 0 && !error && !mini && (mainDeck.audioTracks.length > 1 || mainDeck.subtitleTracks.length > 0)
                    text: "Tracks"
                    glyph: "M3 15V12A9 9 0 0 1 21 12V15 M3 14H7V20H4Q3 20 3 19Z M21 14H17V20H20Q21 20 21 19Z"
                    onClicked: { stageMenu.close(); trackPanel.showTracks(false); }
                }
                Action {
                    visible: idx < 0
                    text: "Open files"
                    glyph: "M3 7V5A2 2 0 0 1 5 3H10L13 6H19A2 2 0 0 1 21 8V17A2 2 0 0 1 19 19H5A2 2 0 0 1 3 17Z M3 10H21"
                    shortcutText: "⌘O"
                    onClicked: { stageMenu.close(); openMedia(); }
                }
                Action {
                    visible: idx < 0
                    text: "Open stream"
                    glyph: tools.icons[6]
                    onClicked: { stageMenu.close(); command("Open stream"); }
                }
                Action {
                    visible: idx < 0
                    text: "Favourites"
                    glyph: heartIcon
                    onClicked: { stageMenu.close(); command("Favourites"); }
                }
                Rule {}
                Action {
                    text: "More tools"
                    glyph: "M4 6H20 M4 12H20 M4 18H14"
                    drill: true
                    onClicked: { stageMenu.close(); openPanel(idx < 0 ? "Connect" : music ? "Sound" : "Playback"); }
                }
            }
        }
    }
    component Action: Btn {
        width: options.width - 12
        height: 34
        rowStyle: true
        ink: "#f5f3f4"
        sz: 17.5
    }
    component Rule: Item {
        width: options.width - 12
        height: 11
        Rectangle {
            x: 10
            width: parent.width - 20
            height: 1
            y: 5
            color: "#19ffffff"
        }
    }
    Rectangle {
        visible: sheetQueue
        anchors.fill: parent
        color: "#63000000"
        MouseArea {
            anchors.fill: parent
            onClicked: queue = false
        }
    }
    Rectangle {
        id: drawer
        objectName: "queueDrawer"
        visible: queue
        x: r.width - panel
        width: panel
        MouseArea {
            anchors.fill: parent
        }
        Behavior on x {
            enabled: queue && !lessMotion && windowView.visible
            NumberAnimation {
                duration: 155
                easing.type: Easing.OutCubic
            }
        }
        height: r.height
        property int pad: width < 310 ? 16 : 22
        property bool compact: height < 565
        property int headerY: compact ? 150 : 181
        property int coverSize: compact ? 48 : 58
        property int artY: compact ? 57 : 72
        gradient: Gradient {
            GradientStop {
                position: 0
                color: Qt.tint("#1c191c", Qt.alpha(tint, music ? .31 : .12))
            }
            GradientStop {
                position: 1
                color: Qt.tint("#121114", Qt.alpha(tint, music ? .15 : .05))
            }
        }
        Rectangle {
            width: 1
            height: parent.height
            color: "#0effffff"
        }
        LabelText {
            x: drawer.pad
            y: drawer.compact ? 16 : 20
            text: "Queue"
            font.pixelSize: 18
            font.weight: 600
            font.letterSpacing: -.45
        }
        Btn {
            anchors.right: parent.right
            anchors.rightMargin: drawer.pad + 28
            y: drawer.compact ? 9 : 13
            glyph: heartIcon
            sz: 17
            hint: "Favourites"
            onClicked: favouritesPanel.open()
        }
        Btn {
            anchors.right: parent.right
            anchors.rightMargin: drawer.pad - 10
            y: drawer.compact ? 9 : 13
            glyph: closeIcon
            sz: 17
            hint: "Close queue"
            onClicked: queue = false
        }
        Cover {
            x: drawer.pad
            y: drawer.artY
            width: drawer.coverSize
            number: Math.max(0, idx)
            url: cover
        }
        Column {
            x: drawer.pad + drawer.coverSize + 13
            y: drawer.artY + (drawer.coverSize - height) / 2
            width: panel - x - drawer.pad - 28
            spacing: 4
            LabelText {
                width: parent.width
                text: playingTitle
                font.weight: 600
                font.pixelSize: 15
            }
            LabelText {
                width: parent.width
                text: playingArtist
                font.pixelSize: 12
                opacity: .6
            }
        }
        Btn {
            id: nowControl
            anchors.right: parent.right
            anchors.rightMargin: drawer.pad - 9
            y: drawer.artY + (drawer.coverSize - height) / 2
            property bool meter: mainDeck.playing && !hovered && !visualFocus
            glyph: meter ? "" : (mainDeck.playing || reversing) ? pauseIcon : playIcon
            Row {
                visible: nowControl.meter
                anchors.centerIn: parent
                spacing: 2
                height: 18
                Repeater {
                    model: 4
                    Rectangle {
                        required property int index
                        width: 2.4
                        height: [6, 14, 10, 5][index]
                        radius: 1.2
                        anchors.verticalCenter: parent.verticalCenter
                        color: "#ffd9b8"
                        SequentialAnimation on scale {
                            running: drawer.visible && nowControl.meter && !lessMotion
                            loops: Animation.Infinite
                            NumberAnimation {
                                to: 0.48
                                duration: 180 + index * 51
                            }
                            NumberAnimation {
                                to: 1
                                duration: 210 + index * 32
                            }
                        }
                    }
                }
            }
            hint: (mainDeck.playing || reversing) ? "Pause" : "Play"
            filled: true
            sz: 15
            onClicked: r.toggle()
        }
        Timeline {
            x: drawer.pad
            y: drawer.artY + drawer.coverSize + 8
            width: panel - 2 * drawer.pad
        }
        Row {
            id: queueTabs
            visible: !filtering
            x: drawer.pad - 10
            y: drawer.headerY
            readonly property real maxTotal: Math.max(0, panel - 2 * drawer.pad - 21)
            Btn {
                id: upNextTab
                text: "Up next  ·  " + upcoming + (queuedTime && (idx === 0 || panel >= 340) ? "  ·  " + clock(queuedTime) : "")
                ink: !showingEarlier ? "#eeffffff" : "#87ffffff"
                width: Math.min(Math.max(36, upNextLabel.implicitWidth), Math.max(36, queueTabs.maxTotal - (earlierTab.visible ? earlierTab.width : 0)))
                contentItem: LabelText {
                    id: upNextLabel
                    text: upNextTab.text
                    color: upNextTab.ink
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    leftPadding: 13
                    rightPadding: 13
                }
                onClicked: {
                    earlier = false;
                    up.positionViewAtBeginning();
                }
            }
            Btn {
                id: earlierTab
                visible: idx > 0
                text: "Earlier  ·  " + idx
                ink: showingEarlier ? "#eeffffff" : "#87ffffff"
                width: Math.min(Math.max(36, earlierLabel.implicitWidth), Math.max(36, Math.floor(queueTabs.maxTotal * 0.44)))
                contentItem: LabelText {
                    id: earlierLabel
                    text: earlierTab.text
                    color: earlierTab.ink
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                    leftPadding: 13
                    rightPadding: 13
                }
                onClicked: {
                    earlier = true;
                    up.positionViewAtBeginning();
                }
            }
        }
        TextField {
            id: filterText
            objectName: "queueFilter"
            visible: filtering
            x: drawer.pad
            y: drawer.headerY + 2
            height: 32
            leftPadding: 10
            width: Math.max(0, panel - 2 * drawer.pad - 32)
            color: "white"
            placeholderText: "Find in queue"
            placeholderTextColor: "#88ffffff"
            background: Rectangle {
                radius: 9
                color: "#15ffffff"
            }
            Keys.onEscapePressed: {
                filtering = false;
                clear();
                r.forceActiveFocus();
            }
            onAccepted: if (up.count)
                select(up.sourceIndex(0))
        }
        Btn {
            anchors.right: parent.right
            anchors.rightMargin: drawer.pad - 9
            y: drawer.headerY
            glyph: filtering ? closeIcon : "M17 10A7 7 0 1 1 3 10A7 7 0 1 1 17 10 M15 15L21 21"
            hint: filtering ? "Close search" : "Find in queue"
            sz: 17
            onClicked: {
                filtering = !filtering;
                filterText.clear();
                if (filtering)
                    filterText.forceActiveFocus();
                else
                    r.forceActiveFocus();
            }
        }
        Item {
            id: emptyQueue
            visible: up.count === 0
            readonly property bool showCta: !filtering && list.length <= 1
            x: drawer.pad
            y: up.y
            width: panel - 2 * drawer.pad
            height: Math.max(0, parent.height - y - (showCta ? 18 : 58))
            Column {
                anchors.centerIn: parent
                width: Math.min(parent.width - 12, 232)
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
                                path: filtering ? "M17 10A7 7 0 1 1 3 10A7 7 0 1 1 17 10 M15 15L21 21" : r.queueIcon
                            }
                        }
                    }
                }
                Item {
                    width: 1
                    height: drawer.compact ? 9 : 12
                }
                LabelText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    text: filtering ? "No matches" : "Nothing else queued"
                    font.pixelSize: 15
                    font.weight: 600
                    font.letterSpacing: -.2
                }
                Item {
                    width: 1
                    height: 5
                }
                LabelText {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    elide: Text.ElideNone
                    lineHeight: 1.32
                    font.pixelSize: 12
                    color: "#94ffffff"
                    text: filtering ? "Try another title, artist, or filename." : "Drop files anywhere or add tracks to play next."
                }
                Item {
                    visible: emptyQueue.showCta
                    width: 1
                    height: drawer.compact ? 14 : 18
                }
                Btn {
                    visible: emptyQueue.showCta
                    anchors.horizontalCenter: parent.horizontalCenter
                    subtle: true
                    text: "Add files"
                    onClicked: openMedia()
                }
            }
        }
        ListView {
            id: up
            objectName: "upcoming"
            activeFocusOnTab: count > 0
            function shiftRow(direction) {
                let dest = currentIndex + direction;
                if (filtering || currentIndex < 0 || dest < 0 || dest >= count)
                    return;
                r.move(sourceIndex(currentIndex), sourceIndex(dest));
                currentIndex = dest;
                positionViewAtIndex(dest, ListView.Contain);
            }
            Keys.priority: Keys.BeforeItem
            Keys.onPressed: event => {
                if (event.modifiers & Qt.ShiftModifier && (event.key === Qt.Key_Up || event.key === Qt.Key_Down)) {
                    shiftRow(event.key === Qt.Key_Up ? -1 : 1);
                    event.accepted = true;
                } else if (event.key === Qt.Key_Return && currentIndex >= 0) {
                    r.select(sourceIndex(currentIndex));
                    event.accepted = true;
                }
            }
            x: drawer.pad - 7
            y: drawer.headerY + 42
            width: panel - 2 * x
            height: Math.max(0, parent.height - y - 58)
            clip: true
            model: !queue ? 0 : matches ? matches.length : filtering ? Math.max(0, list.length - 1) : showingEarlier ? idx : upcoming
            property int rowHeight: drawer.compact ? 54 : 60
            property int dragging: -1
            property int landing: -1
            property real pointer: 0
            function sourceIndex(i) {
                if (matches)
                    return matches[i] ?? -1;
                if (filtering)
                    return i < idx ? i : i + 1;
                return showingEarlier ? i : idx + 1 + i;
            }
            function updateDrop() {
                landing = Math.max(0, Math.min(count - 1, Math.floor((pointer + contentY - originY) / rowHeight)));
            }
            function cancelDrag() {
                dragging = landing = -1;
            }
            onCountChanged: cancelDrag()
            onVisibleChanged: cancelDrag()
            Timer {
                interval: 32
                repeat: true
                running: up.dragging >= 0 && (up.pointer < 18 || up.pointer > up.height - 18)
                onTriggered: {
                    up.contentY = Math.max(up.originY, Math.min(up.originY + up.contentHeight - up.height, up.contentY + (up.pointer < 18 ? -7 : 7)));
                    up.updateDrop();
                }
            }
            ScrollBar.vertical: ScrollBar {
                width: 4
            }
            delegate: Rectangle {
                id: entry
                border.width: up.activeFocus && ListView.isCurrentItem ? 1 : 0
                border.color: "#6affffff"
                Accessible.name: [itemData.title, itemData.caption].filter(Boolean).join(", ")
                Accessible.role: Accessible.ListItem
                required property int index
                property int n: up.sourceIndex(index)
                property var itemData: list[n] || ({})
                property bool actions: hot.hovered && up.dragging < 0
                width: up.width
                height: up.rowHeight
                color: up.dragging === index ? "#22ffffff" : actions ? "#10ffffff" : "transparent"
                radius: 10
                HoverHandler {
                    id: hot
                }
                Rectangle {
                    visible: up.dragging >= 0 && up.landing === entry.index && entry.index !== up.dragging
                    height: 2
                    radius: 1
                    width: parent.width
                    y: up.landing > up.dragging ? parent.height - 2 : 0
                    color: "#ccffffff"
                }
                Cover {
                    x: 7
                    anchors.verticalCenter: parent.verticalCenter
                    width: drawer.compact ? 38 : 42
                    number: entry.n
                }
                Column {
                    x: drawer.compact ? 56 : 61
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - x - (entry.actions ? 96 : 71)
                    spacing: 4
                    LabelText {
                        width: parent.width
                        text: entry.itemData.title || ""
                        font.weight: 500
                        font.pixelSize: 13
                    }
                    LabelText {
                        width: parent.width
                        text: entry.itemData.caption || entry.itemData.artist || entry.itemData.kind || ""
                        font.pixelSize: 11
                        opacity: .56
                    }
                }
                MouseArea {
                    id: dragArea
                    anchors.fill: parent
                    preventStealing: true
                    property real start: 0
                    property bool moved: false
                    cursorShape: up.dragging === entry.index ? Qt.ClosedHandCursor : Qt.PointingHandCursor
                    onPressed: m => {
                        start = mapToItem(up, m.x, m.y).y;
                        moved = false;
                    }
                    onPositionChanged: m => {
                        if (!pressed)
                            return;
                        let y = mapToItem(up, m.x, m.y).y;
                        if (Math.abs(y - start) > 5)
                            moved = true;
                        if (!moved || filtering)
                            return;
                        up.pointer = y;
                        up.dragging = entry.index;
                        up.updateDrop();
                    }
                    onCanceled: up.cancelDrag()
                    onReleased: {
                        let to = up.landing, from = entry.n, reorder = up.dragging === entry.index;
                        up.cancelDrag();
                        if (reorder && to >= 0)
                            move(from, up.sourceIndex(to));
                        else if (!moved && from >= 0)
                            select(from);
                    }
                }
                LabelText {
                    visible: !entry.actions && !!entry.itemData.duration
                    text: clock(entry.itemData.duration || 0)
                    anchors.right: parent.right
                    anchors.rightMargin: filtering ? 7 : 26
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: 11
                    opacity: .59
                }
                Grid {
                    visible: !filtering
                    columns: 2
                    spacing: 2.5
                    anchors.right: parent.right
                    anchors.rightMargin: 7
                    anchors.verticalCenter: parent.verticalCenter
                    Repeater {
                        model: 6
                        Rectangle {
                            width: 2
                            height: 2
                            radius: 1
                            color: "#70ffffff"
                        }
                    }
                }
                Row {
                    visible: entry.actions
                    anchors.right: parent.right
                    anchors.rightMargin: filtering ? 0 : 19
                    anchors.verticalCenter: parent.verticalCenter
                    Btn {
                        visible: entry.n !== idx + 1
                        glyph: "M5 15L12 8L19 15"
                        hint: "Play next"
                        sz: 16
                        onClicked: {
                            let i = entry.n;
                            move(i, i < idx ? idx : idx + 1);
                        }
                    }
                    Btn {
                        glyph: closeIcon
                        sz: 15
                        hint: "Remove"
                        onClicked: r.removeQueued(entry.n)
                    }
                }
            }
        }
        Btn {
            visible: !(up.count === 0 && !filtering && list.length <= 1)
            x: drawer.pad - 11
            y: parent.height - 49
            text: "+  Add files"
            onClicked: openMedia()
        }
        Btn {
            anchors.right: parent.right
            anchors.rightMargin: drawer.pad - 11
            y: parent.height - 49
            text: "Clear"
            ink: "#abffffff"
            visible: list.length > 1
            onClicked: {
                let keep = track;
                idx = 0;
                list = [keep];
                heard = new Set(shuffle ? [keep.url] : []);
                bag = [];
                removed = null;
                filtering = false;
                filterText.clear();
            }
        }
    }
    Btn {
        id: toastPill
        anchors.horizontalCenter: parent.horizontalCenter
        y: mini ? r.height - height - 16 : r.height - (edit ? 190 : 146)
        height: mini ? 32 : 36
        width: Math.min(Math.max(36, toastLabel.implicitWidth), Math.max(36, r.width - 24))
        visible: rangeSaving || busy || note !== "" || bassPending
        light: true
        text: rangeSaving ? "Saving frames…   Cancel" : busy ? "Saving…   Cancel" : bassPending ? "Preparing sound…   Cancel" : note
        contentItem: LabelText {
            id: toastLabel
            text: toastPill.text
            color: toastPill.ink
            font.pixelSize: mini ? 12 : 13
            font.weight: Font.Medium
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            leftPadding: mini ? 11 : 13
            rightPadding: mini ? 11 : 13
        }
        onClicked: {
            if (rangeSaving)
                markers.cancel();
            else if (busy)
                desk.cancel();
            else if (bassPending) {
                desk.cancelSound();
                pendingEffect = "";
                bassPending = false;
            } else if (note.startsWith("Open copy · ") && recoveredFile) {
                openRecovered();
            } else if (note.startsWith("Removed")) {
                command("Undo removal");
                note = "";
            } else if (note.startsWith("Saved to ") || note.startsWith("Saved in "))
                desk.reveal();
            else
                note = "";
        }
    }
}
