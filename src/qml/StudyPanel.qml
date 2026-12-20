// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

Popup {
    id: panel
    objectName: "studyPanel"
    width: Math.min(392, parent.width - 32)
    height: Math.min(parent.height - 28, form.implicitHeight + 32)
    x: (parent.width-width)/2
    y: (parent.height-height)/2
    padding: 16
    focus: true
    modal: true
    Overlay.modal: Rectangle { color: "#56000000" }
    property bool saving: false
    property var passage
    property string message: ""
    property alias term: word.text
    property alias definition: meaning.text
    signal exported(string message)
    closePolicy: saving ? Popup.NoAutoClose : Popup.CloseOnPressOutside | Popup.CloseOnEscape
    background: PanelSurface { host: panel; radius: 20 }
    function prepare(data) {
        passage = data;
        term = definition = message = "";
        open();
        word.forceActiveFocus();
    }
    function submit() {
        if (!passage || saving) return;
        saving = studyCards.save(passage.url, term, definition, passage.text, passage.start, passage.end, passage.sound, passage.still);
        if (!saving) message = "Check your selection and try again";
    }
    Connections {
        target: studyCards
        function onDone(path, status) {
            panel.saving = false;
            if (path) {
                panel.close();
                panel.exported(status);
            } else panel.message = status;
        }
    }
    component Entry: TextField {
        Layout.fillWidth: true
        Layout.preferredHeight: 40
        color: "white"
        placeholderTextColor: "#aaffffff"
        Accessible.name: placeholderText
        selectByMouse: true
        enabled: !panel.saving
        font.pixelSize: 14
        leftPadding: 12
        background: Rectangle {
            radius: 9
            color: "#48000000"
            border.color: parent.activeFocus ? "#78ffffff" : "transparent"
        }
    }
    contentItem: ColumnLayout {
        id: form
        spacing: 10
        RowLayout {
            Label {
                Layout.fillWidth: true
                text: "Study card"
                color: "white"
                font.pixelSize: 17
                font.weight: Font.DemiBold
            }
            Btn {
                hint: "Close"
                enabled: !panel.saving
                glyph: "M6 6L18 18 M6 18L18 6"
                onClicked: panel.close()
            }
        }
        Label {
            Layout.fillWidth: true
            text: panel.passage?.text || ""
            textFormat: Text.PlainText
            wrapMode: Text.Wrap
            maximumLineCount: 4
            elide: Text.ElideRight
            color: "#ceffffff"
            font.pixelSize: 15
        }
        RowLayout {
            Entry {
                id: word
                placeholderText: "Word or phrase"
                maximumLength: 128
                onAccepted: meaning.forceActiveFocus()
            }
            Btn {
                text: "Look up"
                hint: "Look up in a local glossary"
                subtle: true
                enabled: !!panel.term.trim() && !panel.saving
                onClicked: {
                    let result = studyCards.lookup(panel.term);
                    if (result) panel.definition = result;
                    panel.message = result ? "" : "No definition loaded";
                }
            }
        }
        Entry {
            id: meaning
            placeholderText: "Meaning"
            maximumLength: 2048
            onAccepted: if (!panel.saving && panel.term.trim() && panel.definition.trim()) panel.submit()
        }
        RowLayout {
            Label {
                Layout.fillWidth: true
                text: panel.message
                wrapMode: Text.Wrap
                font.pixelSize: 12
                color: "#cdffffff"
            }
            Btn {
                text: panel.saving ? "Cancel" : "Save card"
                light: true
                enabled: panel.saving || (!!panel.term.trim() && !!panel.definition.trim())
                onClicked: panel.saving ? studyCards.cancel() : panel.submit()
            }
        }
    }
}
