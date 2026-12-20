// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: panel
    objectName: "joinPanel"
    width: Math.min(448, parent.width - 32)
    height: Math.min(parent.height - 44, 155 + 46 * Math.max(2, Math.min(6, clips.count)))
    x: (parent.width - width) / 2
    y: (parent.height - height) / 2
    padding: 18
    modal: true
    focus: true
    Overlay.modal: Rectangle { color: "#56000000" }
    property bool working: false
    property string status: ""
    property bool saved: false
    readonly property int count: clips.count
    closePolicy: working ? Popup.NoAutoClose : Popup.CloseOnEscape | Popup.CloseOnPressOutside
    background: PanelSurface { host: panel; radius: 20 }
    ListModel { id: clips }
    function begin(title, url) {
        clips.clear();
        append([{name: title, url: url}]);
        open();
    }
    function reset() { saved = false; status = ""; }
    function append(items) {
        if (working) return;
        reset();
        if (items.length + clips.count > 24) {
            status = "Choose up to 24 videos";
            return;
        }
        for (let item of items) clips.append({label: item.name, sourceUrl: item.url});
    }
    function move(from, to) {
        if (working || to < 0 || to >= clips.count || from === to) return;
        clips.move(from, to, 1);
        list.positionViewAtIndex(to, ListView.Contain);
        reset();
    }
    function save() {
        if (working) return;
        const urls = [];
        for (let i = 0; i < clips.count; ++i) urls.push(clips.get(i).sourceUrl);
        working = joinVideo.join(urls);
    }
    Connections {
        target: joinVideo
        function onAdded(items) { panel.append(items); }
        function onUpdate(message) { panel.status = message; }
        function onDone(path, message) {
            panel.status = message;
            panel.saved = !!path;
            panel.working = false;
        }
    }
    contentItem: ColumnLayout {
        spacing: 8
        RowLayout {
            Layout.fillWidth: true
            Label {
                text: "Join videos"
                font.pixelSize: 18
                font.weight: Font.DemiBold
                color: "white"
                Layout.fillWidth: true
                leftPadding: 6
            }
            Btn {
                glyph: "M6 6L18 18 M6 18L18 6"
                hint: "Close"
                enabled: !panel.working
                onClicked: panel.close()
            }
        }
        ListView {
            id: list
            Layout.fillHeight: true
            Layout.fillWidth: true
            clip: true
            model: clips
            boundsBehavior: Flickable.StopAtBounds
            ScrollBar.vertical: ScrollBar {}
            delegate: RowLayout {
                id: clip
                required property int index
                required property string label
                height: 46
                width: list.width - 6
                spacing: 0
                Label {
                    text: clip.index + 1
                    font.pixelSize: 12
                    Layout.preferredWidth: 32
                    horizontalAlignment: Text.AlignHCenter
                    color: "#90ffffff"
                }
                Label {
                    text: clip.label
                    textFormat: Text.PlainText
                    elide: Text.ElideMiddle
                    Layout.fillWidth: true
                    color: "white"
                    font.pixelSize: 13
                }
                Btn {
                    objectName: "joinUp" + clip.index
                    enabled: clip.index > 0 && !panel.working
                    glyph: "M6 15L12 9L18 15"
                    hint: "Move up"
                    onClicked: panel.move(clip.index, clip.index - 1)
                }
                Btn {
                    enabled: clip.index < clips.count - 1 && !panel.working
                    glyph: "M6 9L12 15L18 9"
                    hint: "Move down"
                    onClicked: panel.move(clip.index, clip.index + 1)
                }
                Btn {
                    enabled: !panel.working
                    glyph: "M5 12H19"
                    hint: "Remove from join"
                    onClicked: { clips.remove(clip.index); panel.reset(); }
                }
            }
        }
        Label {
            text: panel.status
            font.pixelSize: 12
            leftPadding: 6
            color: "#bcffffff"
            Layout.fillWidth: true
            elide: Text.ElideRight
        }
        RowLayout {
            Layout.fillWidth: true
            Btn {
                subtle: true
                text: "Add videos"
                enabled: !panel.working && clips.count < 24
                onClicked: joinVideo.pick()
            }
            Item { Layout.fillWidth: true }
            Btn {
                objectName: "joinSave"
                text: panel.working ? "Cancel" : panel.saved ? "Show in folder" : "Join videos"
                enabled: panel.working || clips.count > 1
                light: !panel.working
                onClicked: {
                    if (panel.working) joinVideo.cancel();
                    else if (panel.saved) desk.reveal();
                    else panel.save();
                }
            }
        }
    }
}
