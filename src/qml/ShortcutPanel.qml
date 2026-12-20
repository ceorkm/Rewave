// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: panel
    objectName: "shortcutPanel"
    required property var bindings
    signal saved(var updated)
    property var draft: ({})
    property string recording: ""
    property string feedback: ""
    readonly property var actions: keyMap.actions()
    width: Math.min(388, parent.width - 28)
    height: Math.min(464, parent.height - 32)
    x: (parent.width - width) / 2
    y: (parent.height - height) / 2
    padding: 14
    modal: true
    focus: true
    Overlay.modal: Rectangle { color: "#56000000" }
    closePolicy: Popup.CloseOnPressOutside | (recording ? 0 : Popup.CloseOnEscape)
    background: PanelSurface { host: panel; radius: 20 }
    onOpened: {
        draft = Object.assign({}, bindings);
        feedback = recording = "";
        rows.positionViewAtBeginning();
    }
    onClosed: recording = ""
    function assign(seq) {
        if (!recording || !seq) return;
        const other = actions.find(action => action !== recording && draft[action] === seq);
        if (other) {
            feedback = "Used by " + other;
            return;
        }
        const next = Object.assign({}, draft);
        next[recording] = seq;
        feedback = keyMap.check(next);
        if (!feedback) {
            draft = next;
            recording = "";
        }
    }
    function importFrom(url) {
        const next = keyMap.readProfile(url);
        if (Object.keys(next).length) {
            draft = next;
            feedback = "Imported. Save to apply.";
        } else feedback = "Couldn’t read this shortcut profile";
    }
    contentItem: ColumnLayout {
        id: body
        objectName: "shortcutKeys"
        spacing: 5
        Keys.onShortcutOverride: event => { if (panel.recording) event.accepted = true; }
        Keys.onPressed: event => {
            if (!panel.recording) return;
            event.accepted = true;
            if (event.isAutoRepeat) return;
            if (event.key === Qt.Key_Escape) {
                panel.feedback = panel.recording = "";
                return;
            }
            panel.assign(keyMap.capture(event.key, event.modifiers));
        }
        RowLayout {
            Layout.fillWidth: true
            Label {
                Layout.fillWidth: true
                leftPadding: 9
                text: "Keyboard shortcuts"
                font.pixelSize: 17
                font.weight: Font.DemiBold
                color: "white"
            }
            Btn {
                hint: "Close"
                glyph: "M6 6L18 18 M6 18L18 6"
                onClicked: panel.close()
            }
        }
        ListView {
            id: rows
            Layout.fillWidth: true
            Layout.fillHeight: true
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            model: panel.actions
            ScrollBar.vertical: ScrollBar {}
            delegate: Btn {
                required property string modelData
                objectName: "bind" + modelData
                width: rows.width - 6
                height: 34
                rowStyle: true
                text: modelData
                active: panel.recording === modelData
                shortcutText: active ? "Press keys…" : keyMap.display(panel.draft[modelData] || "")
                onClicked: {
                    panel.feedback = "";
                    panel.recording = active ? "" : modelData;
                    body.forceActiveFocus();
                }
            }
        }
        Label {
            visible: !!text
            Layout.fillWidth: true
            leftPadding: 8
            wrapMode: Text.WordWrap
            font.pixelSize: 12
            color: "#d9ffffff"
            text: panel.feedback
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Btn {
                subtle: true
                text: "Reset"
                objectName: "resetKeys"
                onClicked: {
                    panel.recording = panel.feedback = "";
                    panel.draft = keyMap.defaults();
                }
            }
            Btn {
                subtle: true
                text: "Import"
                onClicked: {
                    panel.recording = "";
                    const url = desk.pick("Import shortcuts");
                    if (url) panel.importFrom(url);
                }
            }
            Btn {
                subtle: true
                text: "Export"
                objectName: "exportKeys"
                onClicked: {
                    panel.recording = "";
                    panel.feedback = keyMap.exportProfile(panel.draft) || "Saved to Profiles";
                }
            }
            Item { Layout.fillWidth: true }
            Btn {
                light: true
                text: "Save"
                objectName: "applyKeys"
                enabled: !panel.recording
                onClicked: {
                    panel.feedback = keyMap.apply(panel.draft);
                    if (!panel.feedback) {
                        panel.saved(panel.draft);
                        panel.close();
                    }
                }
            }
        }
    }
}
