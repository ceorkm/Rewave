import QtQuick
import QtQuick.Controls

Popup {
    id: panel
    objectName: "sharingPanel"
    property string link: ""
    property string message: ""
    property string mode: "Remote"
    property var addresses: []
    property int addressIndex: 0
    width: Math.min(460, parent.width - 36)
    property bool casting: mode === "TV"
    height: Math.min(parent.height - 24, casting ? 418 : 356)
    x: (parent.width - width) / 2
    y: (parent.height - height) / 2
    padding: 24
    modal: true
    focus: true
    onAboutToShow: if (!link) { addresses = sharing.addresses(); addressIndex = 0; message = ""; }
    Connections {
        target: sharing
        function onChanged(url, text) { panel.link = url; panel.message = text; }
        function onAction(action) {
            if (action === "toggle") r.toggle();
            else r.seek(r.pos + (action === "forward" ? 10000 : -10000));
        }
    }
    Overlay.modal: Rectangle { color: "#56000000" }
    background: PanelSurface { host: panel }
    component Caption: Text { color: "#f7f6f9"; textFormat: Text.PlainText; wrapMode: Text.Wrap; font.pixelSize: 13 }
    contentItem: Item {
        Caption { text: "Share on Wi-Fi"; font.pixelSize: 19; font.weight: 600 }
        Btn { anchors.right: parent.right; y: -6; glyph: "M5 5L19 19M5 19L19 5"; hint: "Close"; onClicked: panel.close() }
        Segments {
            y: 48
            width: parent.width
            labels: ["Remote", "Send file", "Receive", "Browser", "TV"]
            selected: labels.indexOf(panel.mode)
            enabled: !panel.link
            onPicked: choice => panel.mode = labels[choice]
        }
        Caption {
            id: modeDesc
            y: 100
            width: parent.width
            lineHeight: 1.2
            text: panel.mode === "Remote" ? "Control playback from one device for 10 minutes." : panel.mode === "Send file" ? "Send the current original once. The link expires after 10 minutes." : panel.mode === "Receive" ? "Receive one file up to 2 GB in Downloads / Rewave / Transfers. The link expires after 10 minutes." : panel.casting ? "Send the original to a DLNA TV using its AVTransport control URL. Direct playback only." : "Open the original in a compatible browser for up to 3 hours."
        }
        Caption {
            id: trustWarn
            anchors.top: modeDesc.bottom
            anchors.topMargin: 10
            width: parent.width
            opacity: .68
            lineHeight: 1.2
            text: "Use a trusted network only. The link is unencrypted. The first device to open it gets access."
        }
        Item {
            id: networkArea
            anchors.top: trustWarn.bottom
            anchors.topMargin: 14
            width: parent.width
            height: 36
            Btn {
                visible: !panel.link && panel.addresses.length > 1
                subtle: true
                text: (panel.addresses[panel.addressIndex] || "") + "  ⌄"
                hint: "Switch network address"
                onClicked: panel.addressIndex = (panel.addressIndex + 1) % panel.addresses.length
            }
            Caption {
                visible: !panel.link && panel.addresses.length <= 1
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                opacity: .72
                text: panel.addresses[0] || "No private network"
            }
            Caption {
                visible: !!panel.link
                anchors.verticalCenter: parent.verticalCenter
                width: parent.width
                elide: Text.ElideMiddle
                wrapMode: Text.NoWrap
                text: panel.casting ? "Access limited to this TV" : panel.link
                font.pixelSize: 12
            }
        }
        TextField {
            id: tvAddress
            anchors.top: networkArea.bottom
            anchors.topMargin: 10
            width: parent.width
            height: 38
            visible: panel.casting
            enabled: !panel.link
            selectByMouse: true
            leftPadding: 12
            rightPadding: 12
            placeholderText: "http://192.168.1.20:1400/MediaRenderer/AVTransport/Control"
            color: "white"
            placeholderTextColor: "#9d9ba4"
            font.pixelSize: 12
            background: Rectangle {
                radius: 10
                color: "#38000000"
                border.width: 1
                border.color: tvAddress.activeFocus ? "#80ffffff" : "#1affffff"
            }
            onAccepted: if (startSharing.enabled && !panel.link) startSharing.clicked()
        }
        Caption {
            anchors.left: parent.left
            anchors.right: shareActions.left
            anchors.rightMargin: 12
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 9
            elide: Text.ElideRight
            wrapMode: Text.NoWrap
            text: panel.message
            opacity: .75
        }
        Row {
            id: shareActions
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            spacing: 8
            Btn { visible: !!panel.link && !panel.casting; subtle: true; text: "Copy link"; onClicked: desk.copy(panel.link) }
            Btn {
                id: startSharing
                light: true
                enabled: !!panel.link || (panel.addresses.length > 0 && (r.idx >= 0 || panel.mode==="Receive"))
                text: panel.link ? "Stop" : (r.idx < 0 && panel.mode!=="Receive" ? "Open media first" : "Start")
                onClicked: {
                    if (panel.link) sharing.stop();
                    else if (panel.casting) sharing.cast(panel.addresses[panel.addressIndex],tvAddress.text.trim(),r.original);
                    else sharing.start(panel.addresses[panel.addressIndex],panel.mode==="Browser"?"Play in browser":panel.mode,r.original);
                }
            }
        }
    }
}
