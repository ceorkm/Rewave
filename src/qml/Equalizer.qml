import QtQuick
import QtQuick.Controls

Popup {
    id: eq
    objectName: "equalizer"
    property var settings: studio.preset(0)
    property var draft: ({})
    property int band: 5
    property bool fine: false
    property string message: ""
    property bool available: true
    signal applySettings(var values)
    width: Math.min(560, parent.width - 24)
    height: 428
    padding: 22
    modal: true
    focus: true
    x: (parent.width - width) / 2
    y: (parent.height - height) / 2
    Overlay.modal: Rectangle { color: "#56000000" }
    background: PanelSurface { host: eq }
    onAboutToShow: {
        draft = settings;
        fine = false;
        message = "";
    }
    function change(key, value) {
        let update = Object.assign({}, draft);
        update[key] = value;
        draft = update;
        message = "";
    }
    function setBand(key, i, v) {
        let values = draft[key].slice();
        values[i] = v;
        change(key, values);
    }
    function preset(slot, save) {
        if (save) {
            message = studio.savePreset(slot, draft) ? "Saved to " + slot : "Couldn’t save";
        } else {
            let state = studio.preset(slot);
            if (state.levels) {
                draft = state;
                message = "Preset " + slot;
            } else
                message = "Empty preset";
        }
    }
    function apply() {
        if (!available)
            return;
        close();
        applySettings(draft);
    }
    function hz(n) {
        return n >= 1000 ? (Math.round(n / 10) / 100) + "k" : String(n);
    }
    component Caption: Text {
        font.pixelSize: 12
        color: "#b9ffffff"
        textFormat: Text.PlainText
        verticalAlignment: Text.AlignVCenter
    }
    component Rail: Slider {
        id: rail
        implicitWidth: 38
        implicitHeight: 28
        snapMode: Slider.SnapAlways
        stepSize: 1
        padding: 0
        background: Rectangle {
            x: rail.vertical ? (rail.width - 3) / 2 : 0
            y: rail.vertical ? 0 : (rail.height - 3) / 2
            width: rail.vertical ? 3 : rail.width
            height: rail.vertical ? rail.height : 3
            radius: 2
            color: "#29ffffff"
            Rectangle {
                color: "#efb28e"
                x: rail.vertical ? 0 : Math.min(.5, rail.visualPosition) * parent.width
                y: rail.vertical ? Math.min(.5, rail.visualPosition) * parent.height : 0
                width: rail.vertical ? 3 : Math.abs(.5 - rail.visualPosition) * parent.width
                height: rail.vertical ? Math.abs(.5 - rail.visualPosition) * parent.height : 3
                radius: 2
            }
        }
        handle: Rectangle {
            width: 13
            height: 13
            radius: 7
            color: rail.pressed || rail.visualFocus ? "#ffc19c" : "#f7f6f5"
            x: (rail.vertical ? .5 : rail.visualPosition) * (rail.width - width)
            y: (rail.vertical ? rail.visualPosition : .5) * (rail.height - height)
        }
    }
    contentItem: Item {
        Caption {
            text: "Equalizer"
            font.pixelSize: 19
            font.weight: 600
            color: "white"
            height: 34
        }
        Btn {
            anchors.right: dismiss.left
            anchors.rightMargin: 6
            subtle: true
            text: eq.fine ? "Sound" : "Tune bands"
            onClicked: eq.fine = !eq.fine
        }
        Btn {
            id: dismiss
            anchors.right: parent.right
            glyph: "M5 5L19 19M5 19L19 5"
            hint: "Cancel"
            sz: 16
            onClicked: eq.close()
        }
        Rectangle {
            width: parent.width - 48
            x: 24
            y: 130
            height: 1
            color: "#13ffffff"
        }
        Row {
            width: parent.width
            y: 52
            Repeater {
                model: eq.draft.levels ? 10 : 0
                Column {
                    required property int index
                    width: parent.width / 10
                    spacing: 9
                    Caption {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: (level.value > 0 ? "+" : "") + level.value
                        color: level.value ? "#ffc19c" : "#88ffffff"
                    }
                    Rail {
                        id: level
                        orientation: Qt.Vertical
                        value: eq.draft.levels[index]
                        from: -9
                        to: 9
                        height: 108
                        anchors.horizontalCenter: parent.horizontalCenter
                        Accessible.name: eq.draft.centers[index] + " Hz gain"
                        onMoved: {
                            eq.band = index;
                            eq.setBand("levels", index, Math.round(value));
                        }
                    }
                    Btn {
                        width: parent.width
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: eq.hz(eq.draft.centers[index])
                        height: 26
                        hint: "Tune band " + (index + 1)
                        active: eq.fine && eq.band === index
                        onClicked: {
                            eq.band = index;
                            eq.fine = true;
                        }
                    }
                }
            }
        }
        Row {
            visible: !eq.fine
            y: 241
            spacing: 16
            Column {
                width: 146
                spacing: 7
                Caption {
                    text: "Pitch   " + (pitch.value > 0 ? "+" : "") + pitch.value + " semitones"
                }
                Rail {
                    id: pitch
                    Accessible.name: "Pitch in semitones"
                    width: parent.width
                    from: -12
                    to: 12
                    value: eq.draft.pitch ?? 0
                    onMoved: eq.change("pitch", Math.round(value))
                }
            }
            Column {
                width: 146
                spacing: 7
                Caption {
                    text: "Balance   " + (balance.value === 0 ? "Center" : Math.abs(balance.value) + "% " + (balance.value < 0 ? "left" : "right"))
                }
                Rail {
                    id: balance
                    Accessible.name: "Stereo balance"
                    width: parent.width
                    from: -100
                    to: 100
                    stepSize: 5
                    value: eq.draft.balance ?? 0
                    onMoved: eq.change("balance", Math.round(value))
                }
            }
            Column {
                width: 174
                Caption {
                    text: "Channels"
                    leftPadding: 12
                }
                Btn {
                    property var modes: ["Original", "Stereo", "Mono", "Swap", "Left", "Right"]
                    property var labels: ["Original", "Stereo mix", "Mono", "Swap left and right", "Left in both ears", "Right in both ears"]
                    text: labels[Math.max(0, modes.indexOf(eq.draft.route))]
                    rowStyle: true
                    drill: true
                    width: parent.width
                    onClicked: eq.change("route", modes[(modes.indexOf(eq.draft.route) + 1) % modes.length])
                }
            }
        }
        Row {
            y: 241
            visible: eq.fine
            spacing: 28
            Column {
                spacing: 7
                Caption {
                    text: "Band " + (eq.band + 1) + "     " + (eq.draft.centers?.[eq.band] ?? 0) + " Hz"
                }
                Rail {
                    width: 230
                    Accessible.name: "Center frequency"
                    from: 0
                    to: 1000
                    value: Math.log((eq.draft.centers?.[eq.band] ?? 20) / 20) / Math.log(1000) * 1000
                    onMoved: eq.setBand("centers", eq.band, Math.round(20 * Math.pow(1000, value / 1000)))
                }
            }
            Column {
                spacing: 7
                Caption {
                    text: "Width     Q " + (eq.draft.widths?.[eq.band] ?? 1).toFixed(2)
                }
                Rail {
                    width: 230
                    Accessible.name: "Bandwidth Q"
                    from: .25
                    to: 5
                    stepSize: .05
                    value: eq.draft.widths?.[eq.band] ?? 1
                    onMoved: eq.setBand("widths", eq.band, Number(value.toFixed(2)))
                }
            }
        }
        Rectangle {
            width: parent.width
            height: 1
            y: 315
            color: "#16ffffff"
        }
        Row {
            id: presetsRow
            y: 340
            spacing: 3
            Caption {
                text: "Presets"
                height: 36
                rightPadding: 7
            }
            Repeater {
                model: 3
                Btn {
                    required property int index
                    width: 32
                    text: String(index + 1)
                    hint: (saving.checked ? "Save preset " : "Load preset ") + text
                    onClicked: {
                        eq.preset(index + 1, saving.checked);
                        saving.checked = false;
                    }
                }
            }
            Btn {
                id: saving
                checkable: true
                subtle: true
                active: checked
                text: checked ? "Cancel" : "Save to…"
            }
        }
        Caption {
            anchors.left: presetsRow.right
            anchors.leftMargin: 12
            anchors.right: actionsRow.left
            anchors.rightMargin: 12
            y: 340
            height: 36
            elide: Text.ElideRight
            text: saving.checked ? "Choose a slot" : eq.message
        }
        Row {
            id: actionsRow
            anchors.right: parent.right
            spacing: 8
            y: 340
            Btn {
                subtle: true
                text: "Reset"
                onClicked: {
                    eq.draft = studio.preset(0);
                    eq.message = "";
                }
            }
            Btn {
                text: "Apply"
                light: true
                enabled: eq.available
                onClicked: eq.apply()
            }
        }
    }
    onClosed: saving.checked = false
}
