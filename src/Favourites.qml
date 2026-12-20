// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Shapes
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: panel
    objectName: "favouritesPanel"
    property var saved: []
    property var recent: []
    property bool history: false
    property alias search: query.text
    property string note: ""
    readonly property bool hasItems: (history ? recent.length : saved.length) > 0
    readonly property bool centeredEmpty: !hasItems && !query.text && !note
    readonly property var matches: {
        const term = query.text.trim().toLowerCase();
        const items = history ? recent : saved;
        if (!visible || !term) return items;
        return items.filter(row => [row.title, row.artist, row.album, row.filename].join(" ").toLowerCase().includes(term));
    }
    function refresh() {
        saved = studio.favourites();
        recent = studio.recentItems();
        if (!recent.length) history = false;
    }
    function toggle(row) {
        if (studio.toggleFavourite(row)) {
            refresh();
            note = "";
        } else note = "Couldn’t update favourites";
    }
    function play(row) {
        if (!row) return;
        let i = r.list.findIndex(item => item.url === row.url);
        if (i < 0) {
            i = r.list.length;
            r.list = r.list.concat([Object.assign({},row,{artIndex:i % 4})]);
            r.bag = [];
        }
        close();
        r.queue = false;
        if (i !== r.idx || r.error) r.select(i);
        else if (!mainDeck.playing) mainDeck.play();
    }
    onAboutToShow: {
        refresh();
        history = !saved.length && !!recent.length;
        note = "";
    }
    onOpened: if (query.visible) query.forceActiveFocus()
    onClosed: {
        saved = recent = [];
        search = "";
        history = false;
    }
    modal: true
    focus: true
    Overlay.modal: Rectangle { color: "#56000000" }
    width: Math.min(408, parent.width-28)
    height: Math.min(parent.height - 28, hasItems ? 158 + Math.max(150, Math.min(290, Math.max(saved.length, recent.length) * 48)) : (r.idx >= 0 && !r.error ? 288 : 246) + (note ? 24 : 0))
    x: (parent.width-width)/2
    y: (parent.height-height)/2
    padding: 16
    background: PanelSurface { host: panel; radius: 20 }
    contentItem: ColumnLayout {
        spacing: 7
        RowLayout {
            Label {
                Layout.fillWidth: true
                leftPadding: 6
                text: "Favourites"
                visible: !panel.recent.length
                color: "white"
                font.pixelSize: 17
                font.weight: Font.DemiBold
            }
            Segments {
                visible: !!panel.recent.length
                labels: ["Favourites", "Recent"]
                Layout.fillWidth: true
                Layout.preferredHeight: 36
                selected: panel.history ? 1 : 0
                onPicked: index => { panel.history = index === 1; panel.note = ""; }
            }
            Btn { hint: "Close"; glyph: r.closeIcon; onClicked: panel.close() }
        }
        TextField {
            id: query
            visible: panel.hasItems || query.text.length > 0
            Layout.fillWidth: true
            Layout.preferredHeight: 36
            leftPadding: 12
            color: "white"
            placeholderTextColor: "#a6ffffff"
            placeholderText: panel.history ? "Search recent files" : "Search favourites"
            Accessible.name: placeholderText
            background: Rectangle { radius: 9; color: "#46000000"; border.color: parent.activeFocus ? "#55ffffff" : "#14ffffff" }
            onAccepted: if (panel.matches.length) panel.play(panel.matches[0])
        }
        ListView {
            id: files
            Layout.fillWidth: true
            Layout.fillHeight: true
            model: panel.matches
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            onModelChanged: positionViewAtBeginning()
            ScrollBar.vertical: ScrollBar {}
            Column {
                anchors.centerIn: parent
                visible: !files.count
                width: Math.min(parent.width - 24, 276)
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
                                path: query.text ? "M17 10A7 7 0 1 1 3 10A7 7 0 1 1 17 10 M15 15L21 21" : r.heartIcon
                            }
                        }
                    }
                }
                Item { width: 1; height: 12 }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter
                    width: parent.width
                    horizontalAlignment: Text.AlignHCenter
                    color: "white"
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                    font.letterSpacing: -.2
                    textFormat: Text.PlainText
                    text: query.text ? "No matches" : panel.history ? "No recent files" : "No favourites yet"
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
                    text: query.text ? "Try a different title, artist, or filename." : "Keep videos and songs you return to often one click away."
                }
            }
            delegate: RowLayout {
                required property var modelData
                height: 48
                width: files.width - 6
                spacing: 3
                AbstractButton {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    Accessible.name: "Play " + modelData.title
                    background: Rectangle { radius: 9; color: parent.hovered ? "#16ffffff" : "transparent"; border.color: parent.visualFocus ? "white" : "transparent" }
                    contentItem: Column {
                        topPadding: 6
                        spacing: 2
                        Label {
                            width: parent.width
                            text: modelData.title
                            textFormat: Text.PlainText
                            font.pixelSize: 14
                            color: "white"
                            leftPadding: 7
                            elide: Text.ElideRight
                        }
                        Label {
                            width: parent.width
                            leftPadding: 7
                            text: [modelData.artist, modelData.album, modelData.kind, modelData.position ? r.clock(modelData.position) : ""].filter(Boolean).join("  ·  ")
                            textFormat: Text.PlainText
                            font.pixelSize: 12
                            color: "#acffffff"
                            elide: Text.ElideRight
                        }
                    }
                    onClicked: panel.play(modelData)
                }
                Btn {
                    visible: !panel.history
                    hint: "Remove " + modelData.title + " from favourites"
                    glyph: r.heartIcon
                    filled: true
                    ink: "#ffd9ba"
                    sz: 16
                    onClicked: panel.toggle(modelData)
                }
            }
        }
        RowLayout {
            visible: !!panel.note || (!panel.history && !!panel.matches.length) || (r.idx >= 0 && !r.error)
            Layout.bottomMargin: panel.centeredEmpty ? 6 : 0
            Item {
                visible: panel.centeredEmpty
                Layout.fillWidth: true
            }
            Label {
                visible: !panel.centeredEmpty
                Layout.fillWidth: true
                color: "#bdffffff"
                font.pixelSize: 12
                elide: Text.ElideRight
                text: panel.note
            }
            Btn {
                visible: !panel.history && !!panel.matches.length
                subtle: true
                text: "Save playlist"
                onClicked: {
                    studio.write("m3u8", "Favourites", panel.matches, 0, 0);
                    panel.close();
                }
            }
            Btn {
                objectName: "toggleFavourite"
                visible: r.idx >= 0 && !r.error
                readonly property bool marked: panel.saved.some(row => row.url === r.original)
                light: !marked
                text: marked ? "Remove current" : "Add current"
                onClicked: { panel.toggle(r.track); panel.history = false; }
            }
            Item {
                visible: panel.centeredEmpty
                Layout.fillWidth: true
            }
        }
    }
}
