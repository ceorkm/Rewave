// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: panel
    objectName: "rangePanel"
    required property var parser
    required property real duration
    property string message: ""
    property bool canRemove: false
    property bool primaryAvailable: false
    property bool secondaryAvailable: false
    property bool hasSavedText: false
    property string textChoice: "Off"
    readonly property var textChoices: ["Off"].concat(hasSavedText ? ["Saved"] : [],
        primaryAvailable ? ["Main"] : [], secondaryAvailable ? ["Second"] : [])
    property bool video: true
    property bool flac: false
    readonly property bool includePicture: video && !flac
    property bool sound: true
    property real speed: 1
    property int turn: 0
    property int flip: 0
    property real tilt: 0
    property bool geometry: false
    property bool cropMode: false
    property bool optionsTab: false
    property int sourceWidth: 0
    property int sourceHeight: 0
    signal cropAccepted(rect area)

    function formatShort(ms) {
        const clamped = Math.max(0, Math.round(ms));
        const totalSeconds = clamped / 1000;
        if (totalSeconds < 60)
            return totalSeconds.toFixed(totalSeconds < 10 ? 2 : 1) + " s";
        const mins = Math.floor(totalSeconds / 60);
        const rem = (totalSeconds - mins * 60).toFixed(1).padStart(4, "0");
        return mins + ":" + rem;
    }

    function parsedStart() {
        return parser ? parser.parse(fromText) : -1;
    }

    function parsedEnd() {
        return parser ? parser.parse(toText) : -1;
    }

    function nudge(isEnd, deltaMs) {
        const cur = isEnd ? parsedEnd() : parsedStart();
        const fallback = isEnd ? duration : 0;
        const base = cur >= 0 ? cur : fallback;
        const other = isEnd ? parsedStart() : parsedEnd();
        let next = Math.max(0, Math.min(duration, Math.round(base + deltaMs)));
        if (isEnd && other >= 0)
            next = Math.max(other + 80, next);
        else if (!isEnd && other >= 0)
            next = Math.min(other - 80, next);
        next = Math.max(0, Math.min(duration, next));
        if (isEnd)
            toText = parser.stamp(next);
        else
            fromText = parser.stamp(next);
        message = "";
        if (typeof r !== "undefined" && r.seek) {
            mainDeck.pause();
            r.seek(next);
        }
    }

    function setToPlayhead(isEnd) {
        const now = Math.max(0, Math.min(duration, Math.round(r.pos)));
        if (isEnd) {
            const s = parsedStart();
            if (s >= 0 && now <= s + 80) {
                const movedStart = Math.max(0, now - 1000);
                if (now > movedStart) fromText = parser.stamp(movedStart);
            }
            toText = parser.stamp(Math.max(80, now));
        } else {
            const e = parsedEnd();
            if (e >= 0 && now >= e - 80) {
                const movedEnd = Math.min(duration, now + 1000);
                if (movedEnd > now) toText = parser.stamp(movedEnd);
            }
            fromText = parser.stamp(Math.min(Math.max(0, duration - 80), now));
        }
        message = "";
    }

    function showCrop(area, w, h) {
        if (w < 2 || h < 2) return;
        cropMode = geometry = true;
        optionsTab = false;
        canRemove = flac = false;
        sourceWidth = w;
        sourceHeight = h;
        turn = r.exportTurn;
        flip = r.exportFlip;
        tilt = r.exportTilt;
        message = "";
        const pixels = [area.x*w, area.y*h, area.width*w, area.height*h];
        for (let i=0; i<4; ++i)
            dimensions.itemAt(i).text = String(Math.floor(pixels[i]/2 + .000001)*2);
        open();
        dimensions.itemAt(0).forceActiveFocus();
    }

    property real fadeSeconds: 0
    property real gain: 1
    property bool remove: false
    property alias fromText: fromTime.text
    property alias toText: toTime.text
    signal accepted(real start, real finish, bool cutting)
    readonly property bool hasCustomOptions: flac || speed !== 1 || gain !== 1 || turn !== 0 || flip !== 0 || tilt !== 0 || fadeSeconds !== 0 || textChoice !== "Off"

    width: Math.min(parent.width - 28, panel.cropMode ? 390 : panel.optionsTab || panel.geometry ? 412 : 488)
    height: Math.min(parent.height - 16, layout.implicitHeight + 34)
    padding: 18
    x: (parent.width - width) / 2
    y: Math.max(8, Math.min(parent.height - height - 8, (parent.height - height) / 2))
    focus: true
    modal: true
    Overlay.modal: Rectangle { color: "#56000000" }
    background: PanelSurface { host: panel; radius: 20 }

    function showRange(start, end, mode, rate, level, rotation, fade, audioCopy, hasCues) {
        cropMode = false;
        optionsTab = false;
        hasSavedText = !!hasCues;
        textChoice = hasSavedText ? "Saved" : "Off";
        flac = audioCopy ?? false;
        turn = rotation ?? 0;
        flip = r.exportFlip;
        tilt = r.exportTilt;
        geometry = false;
        fadeSeconds = fade ?? 0;
        speed = rate ?? 1;
        gain = level ?? 1;
        fromText = parser.stamp(start);
        toText = parser.stamp(end);
        canRemove = mode === "Clip" || mode === "Cut";
        remove = mode === "Cut";
        message = "";
        open();
    }

    function submit() {
        if (cropMode) {
            const [x,y,w,h] = [0,1,2,3].map(i => {
                const v = dimensions.itemAt(i).text.trim();
                return /^\d+$/.test(v) ? Number(v) : -1;
            });
            if ([x,y,w,h].some(v => v < 0 || v%2) || !w || !h ||
                    x+w > sourceWidth || y+h > sourceHeight) {
                message = "Use even pixels inside " + sourceWidth + " × " + sourceHeight + ".";
                return;
            }
            cropAccepted(Qt.rect(x/sourceWidth,y/sourceHeight,w/sourceWidth,h/sourceHeight));
            close();
            return;
        }
        const first = parser.parse(fromText);
        const last = parser.parse(toText);
        if (first < 0 || last <= first || last > duration) {
            message = "Choose a start and a later end within the file.";
            return;
        }
        accepted(first, last, remove);
        close();
    }

    component TimeField: TextField {
        Layout.fillWidth: true
        Layout.preferredHeight: 36
        font.pixelSize: 14
        selectByMouse: true
        color: "white"
        horizontalAlignment: TextInput.AlignHCenter
        maximumLength: 18
        background: Rectangle {
            radius: 9
            color: "#38000000"
            border.width: 1
            border.color: parent.activeFocus ? "#88ffffff" : "#1affffff"
        }
        onAccepted: panel.submit()
    }

    component NudgeBtn: Btn {
        Layout.fillWidth: true
        Layout.preferredWidth: 44
        implicitWidth: 40
        implicitHeight: 28
        height: 28
        subtle: true
    }

    contentItem: ColumnLayout {
        id: layout
        spacing: 10
        RowLayout {
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                leftPadding: 2
                text: panel.cropMode ? "Crop picture" : panel.geometry ? "Flip and tilt" : panel.optionsTab ? "Export options" : "Clip timing"
                color: "white"
                font.pixelSize: 17
                font.weight: Font.DemiBold
                elide: Text.ElideRight
            }
            Btn {
                Layout.rightMargin: -4
                hint: "Close"
                glyph: r.closeIcon
                sz: 16
                onClicked: panel.close()
            }
        }
        Segments {
            objectName: "rangeSectionTabs"
            Layout.fillWidth: true
            visible: !panel.cropMode && panel.canRemove && !panel.geometry
            labels: ["Timing", panel.hasCustomOptions ? "Export options •" : "Export options"]
            selected: panel.optionsTab ? 1 : 0
            onPicked: index => panel.optionsTab = index === 1
        }
        Segments {
            objectName: "rangeMode"
            Layout.fillWidth: true
            visible: !panel.cropMode && panel.canRemove && !panel.optionsTab && !panel.geometry
            labels: ["Keep selection", "Remove selection"]
            selected: panel.remove ? 1 : 0
            onPicked: index => panel.remove = index === 1
        }
        RowLayout {
            visible: panel.cropMode
            Layout.fillWidth: true
            Repeater {
                model: ["Left","Top","Width","Height"]
                ColumnLayout {
                    required property string modelData
                    Layout.fillWidth: true
                    Layout.preferredWidth: 74
                    Label { text: parent.modelData; font.pixelSize: 12; color: "#cbcad0" }
                }
            }
        }
        RowLayout {
            visible: panel.cropMode
            Layout.fillWidth: true
            Repeater {
                id: dimensions
                model: 4
                TimeField {
                    required property int index
                    objectName: "cropPixel" + index
                    Layout.preferredWidth: 74
                    maximumLength: 6
                    Accessible.name: ["Left","Top","Width","Height"][index]
                }
            }
        }

        // TIMING TAB — Side-by-side Start & End cards with 1-click playhead & step nudges
        ColumnLayout {
            visible: !panel.cropMode && !panel.optionsTab && !panel.geometry
            Layout.fillWidth: true
            spacing: 8

            GridLayout {
                Layout.fillWidth: true
                columns: 2
                columnSpacing: 10

                // START CARD
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: startCol.implicitHeight + 18
                    radius: 13
                    color: "#0effffff"
                    border.color: "#1affffff"
                    ColumnLayout {
                        id: startCol
                        anchors.fill: parent
                        anchors.margins: 9
                        spacing: 7
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Rectangle { width: 7; height: 7; radius: 4; color: "#40d594" }
                            Label {
                                text: "Start"
                                color: "#a6ebcd"
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                Layout.fillWidth: true
                            }
                            Btn {
                                objectName: "setStartNow"
                                implicitHeight: 24
                                height: 24
                                subtle: true
                                text: "Now"
                                hint: "Set start to current playhead (" + r.shortClock(r.pos) + ")"
                                onClicked: panel.setToPlayhead(false)
                            }
                        }
                        TimeField { id: fromTime; Accessible.name: "Start" }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            NudgeBtn { text: "−1s"; hint: "Earlier by 1 second"; onClicked: panel.nudge(false, -1000) }
                            NudgeBtn { text: "−.1"; hint: "Earlier by 0.1 second"; onClicked: panel.nudge(false, -100) }
                            NudgeBtn { text: "+.1"; hint: "Later by 0.1 second"; onClicked: panel.nudge(false, 100) }
                            NudgeBtn { text: "+1s"; hint: "Later by 1 second"; onClicked: panel.nudge(false, 1000) }
                        }
                    }
                }

                // END CARD
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: endCol.implicitHeight + 18
                    radius: 13
                    color: "#0effffff"
                    border.color: "#1affffff"
                    ColumnLayout {
                        id: endCol
                        anchors.fill: parent
                        anchors.margins: 9
                        spacing: 7
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 6
                            Rectangle { width: 7; height: 7; radius: 4; color: "#ff7772" }
                            Label {
                                text: "End"
                                color: "#ffb3ae"
                                font.pixelSize: 13
                                font.weight: Font.Medium
                                Layout.fillWidth: true
                            }
                            Btn {
                                objectName: "setEndNow"
                                implicitHeight: 24
                                height: 24
                                subtle: true
                                text: "Now"
                                hint: "Set end to current playhead (" + r.shortClock(r.pos) + ")"
                                onClicked: panel.setToPlayhead(true)
                            }
                        }
                        TimeField { id: toTime; Accessible.name: "End" }
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 4
                            NudgeBtn { text: "−1s"; hint: "Earlier by 1 second"; onClicked: panel.nudge(true, -1000) }
                            NudgeBtn { text: "−.1"; hint: "Earlier by 0.1 second"; onClicked: panel.nudge(true, -100) }
                            NudgeBtn { text: "+.1"; hint: "Later by 0.1 second"; onClicked: panel.nudge(true, 100) }
                            NudgeBtn { text: "+1s"; hint: "Later by 1 second"; onClicked: panel.nudge(true, 1000) }
                        }
                    }
                }
            }

            // LIVE DURATION SUMMARY
            RowLayout {
                Layout.fillWidth: true
                Layout.leftMargin: 4
                Layout.rightMargin: 4
                Label {
                    text: {
                        const s = panel.parsedStart();
                        const e = panel.parsedEnd();
                        if (s < 0 || e < 0 || e <= s || e > panel.duration)
                            return "End must be after Start";
                        return (panel.remove ? "Removing " : "Clip length: ") + panel.formatShort(e - s);
                    }
                    color: (panel.parsedStart() >= 0 && panel.parsedEnd() > panel.parsedStart() && panel.parsedEnd() <= panel.duration) ? "#d8d6dd" : "#ffb3ae"
                    font.pixelSize: 13
                    font.weight: Font.Medium
                    Layout.fillWidth: true
                }
                Label {
                    text: "Playhead " + r.shortClock(r.pos) + "  ·  Total " + panel.formatShort(panel.duration)
                    color: "#88ffffff"
                    font.pixelSize: 12
                }
            }
        }

        // EXPORT OPTIONS TAB
        RowLayout {
            visible: panel.optionsTab && !panel.geometry && panel.canRemove && (panel.sound || panel.flac)
            Label { text: "Save as"; color: "#cbcad0"; font.pixelSize: 12; Layout.preferredWidth: 66 }
            Segments {
                objectName: "exportKind"
                Layout.fillWidth: true
                labels: [panel.video ? "Video" : "M4A", "Audio · FLAC"]
                selected: panel.flac ? 1 : 0
                onPicked: index => {
                    panel.flac = index === 1;
                    if (panel.flac && panel.gain === 0) panel.gain = 1;
                }
            }
        }
        RowLayout {
            visible: panel.optionsTab && panel.canRemove && !panel.geometry
            Label { text: "Speed"; color: "#cbcad0"; font.pixelSize: 12; Layout.preferredWidth: 66 }
            Segments {
                objectName: "exportRate"
                Accessible.name: "Export speed"
                property var rates: [.5, .75, 1, 1.25, 1.5, 2]
                Layout.fillWidth: true
                labels: rates.map(rate => rate + "×")
                selected: rates.indexOf(panel.speed)
                onPicked: index => panel.speed = rates[index]
            }
        }
        RowLayout {
            visible: panel.optionsTab && !panel.geometry && panel.canRemove && panel.sound
            Label { text: "Volume"; color: "#cbcad0"; font.pixelSize: 12; Layout.preferredWidth: 66 }
            Segments {
                objectName: "exportLevel"
                Layout.fillWidth: true
                labels: panel.includePicture ? ["Mute", "50%", "100%"] : ["50%", "100%"]
                selected: panel.gain * 2 - (panel.includePicture ? 0 : 1)
                onPicked: index => panel.gain = (index + (panel.includePicture ? 0 : 1)) / 2
            }
        }
        RowLayout {
            visible: panel.cropMode || (panel.optionsTab && panel.canRemove && panel.includePicture)
            Label { text: "Rotate"; color: "#cbcad0"; font.pixelSize: 12; Layout.preferredWidth: 66 }
            Segments {
                objectName: "exportRotation"
                Layout.fillWidth: true
                labels: ["0°", "90°", "180°", "270°"]
                selected: panel.turn / 90
                onPicked: index => panel.turn = index * 90
            }
        }
        RowLayout {
            visible: panel.geometry
            Label { text: "Flip"; color: "#cbcad0"; font.pixelSize: 12; Layout.preferredWidth: 66 }
            Segments {
                objectName: "exportFlip"
                Layout.fillWidth: true
                labels: ["Off", "Horizontal", "Vertical"]
                selected: panel.flip
                onPicked: index => panel.flip = index
            }
        }
        RowLayout {
            visible: panel.geometry
            Label { text: "Straighten"; color: "#cbcad0"; font.pixelSize: 12; Layout.preferredWidth: 66 }
            Slider {
                id: tiltSlider
                objectName: "exportTilt"
                Accessible.name: "Straighten in degrees"
                Layout.fillWidth: true
                implicitHeight: 28
                padding: 0
                from: -10; to: 10; stepSize: .1
                value: panel.tilt
                onMoved: panel.tilt = Math.round(value*10)/10
                background: Rectangle {
                    y: (tiltSlider.height - 3) / 2
                    width: tiltSlider.width
                    height: 3
                    radius: 2
                    color: "#29ffffff"
                    Rectangle {
                        x: (parent.width - 1) / 2
                        y: -2
                        width: 1
                        height: 7
                        color: "#40ffffff"
                    }
                    Rectangle {
                        color: "#efb28e"
                        x: Math.min(.5, tiltSlider.visualPosition) * parent.width
                        width: Math.abs(.5 - tiltSlider.visualPosition) * parent.width
                        height: 3
                        radius: 2
                    }
                }
                handle: Rectangle {
                    width: 12
                    height: 12
                    radius: 6
                    color: tiltSlider.pressed || tiltSlider.visualFocus ? "#ffc19c" : "#f7f6f5"
                    x: tiltSlider.visualPosition * (tiltSlider.width - width)
                    y: (tiltSlider.height - height) / 2
                }
            }
            Btn {
                text: panel.tilt.toFixed(1) + "°"
                hint: "Reset angle"
                onClicked: panel.tilt = 0
            }
        }
        Label {
            visible: panel.geometry && panel.tilt !== 0
            text: "Edges will be trimmed to keep the picture level."
            color: "#cbcad0"; font.pixelSize: 12
        }
        RowLayout {
            visible: panel.optionsTab && panel.canRemove && !panel.geometry
            Label { text: "Fade ends"; color: "#cbcad0"; font.pixelSize: 12; Layout.preferredWidth: 66 }
            Segments {
                objectName: "exportFades"
                property var seconds: [0, .25, .5, 1]
                Layout.fillWidth: true
                labels: ["Off", ".25 s", ".5 s", "1 s"]
                selected: seconds.indexOf(panel.fadeSeconds)
                onPicked: index => panel.fadeSeconds = seconds[index]
            }
        }
        RowLayout {
            visible: panel.optionsTab && !panel.geometry && panel.canRemove && panel.includePicture && panel.textChoices.length > 1
            Label { text: "Subtitles"; color: "#cbcad0"; font.pixelSize: 12; Layout.preferredWidth: 66 }
            Segments {
                objectName: "exportText"
                Layout.fillWidth: true
                labels: panel.textChoices
                selected: Math.max(0, labels.indexOf(panel.textChoice))
                onPicked: index => panel.textChoice = labels[index]
            }
        }
        Label {
            visible: !!text
            text: panel.message
            Layout.fillWidth: true
            wrapMode: Text.WordWrap
            color: "#ffb3ae"
            font.pixelSize: 12
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 8
            Btn { subtle: true; text: "Cancel"; onClicked: panel.close() }
            Item { Layout.fillWidth: true }
            Btn {
                objectName: "geometryOptions"
                visible: panel.canRemove && panel.includePicture && (panel.optionsTab || panel.geometry)
                subtle: true
                text: panel.geometry ? "Back" : "Flip & tilt"
                onClicked: {
                    panel.geometry = !panel.geometry;
                    if (panel.geometry) panel.optionsTab = true;
                }
            }
            Btn {
                visible: panel.cropMode
                subtle: true
                text: "Reset"
                onClicked: {
                    for (let i=0; i<4; ++i)
                        dimensions.itemAt(i).text = String(i<2 ? 0 : 2*Math.floor((i===2 ? panel.sourceWidth : panel.sourceHeight)/2));
                    panel.turn = panel.flip = panel.tilt = 0;
                    panel.message = "";
                }
            }
            Btn { text: "Apply"; light: true; onClicked: panel.submit() }
        }
    }
}
