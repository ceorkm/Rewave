// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Shapes
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: panel
    objectName: "podcastPanel"
    property var episodes: []
    property string note: ""
    property bool busy: false
    property bool saved: false
    property bool redirected: false
    readonly property bool emptyFeed: !episodes.length && !busy && !note
    modal: true
    focus: true
    Overlay.modal: Rectangle { color: "#56000000" }
    padding: 18
    width: Math.min(448, parent.width-28)
    height: Math.min(parent.height - 28, emptyFeed ? 318 : 142 + Math.min(300, episodes.length * 56) + (busy || note ? 48 : 0))
    x: (parent.width-width)/2
    y: (parent.height-height)/2
    closePolicy: busy ? Popup.NoAutoClose : Popup.CloseOnEscape | Popup.CloseOnPressOutside
    background: PanelSurface { host: panel; radius: 20 }
    onClosed: {
        podcasts.clear();
        address.clear();
        episodes = [];
        redirected = false;
        saved = false;
        note = "";
    }
    function start(ok, message) {
        redirected = false;
        saved = false;
        busy = ok;
        note = ok ? message : "Check the feed address";
    }
    Connections {
        target: podcasts
        function onFeed(rows) { panel.episodes = rows; }
        function onRedirect(host) {
            panel.redirected = true;
            panel.note = "Continue to " + host + "?";
        }
        function onStatus(text) { panel.note = text; }
        function onSaved() { panel.saved = true; }
        function onFinished() { panel.busy = false; }
    }
    contentItem: ColumnLayout {
        spacing: 8
        RowLayout {
            Label {
                Layout.fillWidth: true
                text: "Podcasts"
                font.pixelSize: 17
                font.weight: Font.DemiBold
                color: "white"
                leftPadding: 6
            }
            Btn {
                visible: !panel.emptyFeed
                hint: "Open feed file"
                glyph: "M3 6Q3 4 5 4H10L13 7H19Q21 7 21 9V18Q21 20 19 20H5Q3 20 3 18Z M3 10H21"
                enabled: !panel.busy
                onClicked: if (podcasts.choose()) panel.start(true, "Reading…")
            }
            Btn {
                hint: "Close"
                enabled: !panel.busy
                glyph: "M6 6L18 18 M6 18L18 6"
                onClicked: panel.close()
            }
        }
        RowLayout {
            TextField {
                id: address
                objectName: "feedAddress"
                Layout.fillWidth: true
                Layout.preferredHeight: 38
                placeholderText: "Paste an RSS or Atom link"
                Accessible.name: "Podcast feed address"
                enabled: !panel.busy
                color: "white"
                placeholderTextColor: "#99ffffff"
                selectByMouse: true
                leftPadding: 12
                maximumLength: 8192
                background: Rectangle { radius: 10; color: "#55000000"; border.color: parent.activeFocus ? "#66ffffff" : "#14ffffff" }
                onAccepted: if (openFeed.enabled) openFeed.click()
            }
            Btn {
                id: openFeed
                objectName: "openFeed"
                enabled: !panel.busy && !!address.text.trim()
                text: "Open"
                light: true
                onClicked: panel.start(podcasts.read(address.text), "Reading…")
            }
        }
        Item {
            visible: panel.emptyFeed
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.topMargin: 8
            Column {
                anchors.centerIn: parent
                width: Math.min(parent.width - 20, 304)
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
                                path: "M7.5 16.5A6.5 6.5 0 1 1 16.5 16.5 M9.5 14A3.5 3.5 0 1 1 14.5 14 M12 12V20 M10 20H14"
                            }
                        }
                    }
                }
                Item { width: 1; height: 11 }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    color: "white"
                    font.pixelSize: 15
                    font.weight: Font.DemiBold
                    font.letterSpacing: -.2
                    textFormat: Text.PlainText
                    text: "No feed loaded"
                }
                Item { width: 1; height: 5 }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    lineHeight: 1.32
                    font.pixelSize: 13
                    color: "#99ffffff"
                    textFormat: Text.PlainText
                    text: "Paste an RSS or Atom link above, or open a local feed file to save episodes offline."
                }
                Item { width: 1; height: 14 }
                Btn {
                    anchors.horizontalCenter: parent.horizontalCenter
                    subtle: true
                    text: "Open feed file"
                    enabled: !panel.busy
                    onClicked: if (podcasts.choose()) panel.start(true, "Reading…")
                }
            }
        }
        ListView {
            visible: panel.episodes.length > 0
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            model: panel.episodes
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            delegate: Rectangle {
                required property var modelData
                required property int index
                height: 56
                width: ListView.view.width - 8
                radius: 9
                color: episodeHover.hovered ? "#12ffffff" : "transparent"
                HoverHandler { id: episodeHover }
                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: 8
                    anchors.rightMargin: 4
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 2
                        Label {
                            Layout.fillWidth: true
                            text: modelData.title
                            textFormat: Text.PlainText
                            font.pixelSize: 14
                            color: "white"
                            elide: Text.ElideRight
                        }
                        Label {
                            Layout.fillWidth: true
                            text: [modelData.artist,modelData.host].filter(Boolean).join("  ·  ")
                            textFormat: Text.PlainText
                            color: "#acffffff"
                            elide: Text.ElideRight
                            font.pixelSize: 12
                        }
                    }
                    Btn {
                        hint: "Download " + modelData.title
                        glyph: "M12 3V15 M7 10L12 15L17 10 M4 16V20H20V16"
                        enabled: !panel.busy
                        onClicked: panel.start(podcasts.download(index), "Downloading…")
                    }
                }
            }
        }
        RowLayout {
            visible: !!panel.note || panel.busy
            Label {
                Layout.fillWidth: true
                text: panel.note
                textFormat: Text.PlainText
                color: "#ccffffff"
                elide: Text.ElideRight
                font.pixelSize: 13
            }
            Btn { subtle: true; text: "Continue"; visible: panel.redirected && !panel.busy; onClicked: panel.start(podcasts.follow(), "Loading…") }
            Btn { subtle: true; text: "Cancel"; visible: panel.busy; onClicked: podcasts.cancel() }
            Btn { text: "Play"; visible: panel.saved && !panel.busy; light: true; onClicked: { r.queue = false; podcasts.play(); panel.close(); } }
        }
    }
}
