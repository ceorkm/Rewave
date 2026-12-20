import QtQuick
import QtQuick.Controls
Popup {
    id: panel
    objectName: "lookupPanel"
    property bool online: false
    property bool busy: false
    property string message: ""
    width: Math.min(470,parent.width-36)
    height: Math.min(parent.height - 24, Math.max(216, lookupNote.y + lookupNote.implicitHeight + 52) + (results.count ? Math.min(144, results.count * 36) + 12 : 0))
    x:(parent.width-width)/2; y:(parent.height-height)/2
    padding:22; modal:true; focus:true
    function reset() { lookup.shutdown(); results.model=null; busy=false; message=""; }
    onAboutToShow: { online=false; query.text=r.track.title || ""; reset(); }
    onClosed: reset()
    Connections {
        target:lookup
        function onFound(names){results.model=names;if(!panel.online)panel.message=names.length?"Select a caption file.":"No matching files."}
        function onMessage(value,active){panel.message=value;panel.busy=active}
        function onSelected(){panel.close()}
    }
    Overlay.modal: Rectangle { color: "#56000000" }
    background: PanelSurface { host: panel }
    contentItem:Item {
        Text { text:"Find subtitles"; font.pixelSize: 19; font.weight:600; color:"white" }
        Btn { anchors.right:parent.right; y:-6; glyph:"M5 5L19 19M5 19L19 5"; hint:"Close";onClicked:panel.close() }
        Segments {
            y: 40
            width: parent.width
            labels: ["Local folder", "Internet Archive"]
            selected: panel.online ? 1 : 0
            onPicked: choice => {
                panel.reset();
                panel.online = choice === 1;
                query.text = panel.online ? "" : r.track.title || "";
                query.forceActiveFocus();
            }
        }
        Row {
            y:92; spacing:8; width:parent.width
            TextField {
                id:query; width:parent.width-searchButton.width-parent.spacing; height:36; leftPadding:12; rightPadding:12; anchors.verticalCenter:parent.verticalCenter; placeholderText:panel.online?"Enter a public film title":"Title or language"; selectByMouse:true
                color:"white"; placeholderTextColor:"#999999"
                background:Rectangle{color:"#37000000"; border.color:query.activeFocus ? "#83ffffff" : "#17ffffff"; radius:10}
                onTextEdited:panel.reset()
                onAccepted:if(searchButton.enabled)searchButton.clicked()
            }
            Btn { id:searchButton; height:36; anchors.verticalCenter:parent.verticalCenter; text:panel.busy?"Cancel":panel.online?"Search online":"Search folder"; light:true; width:Math.min(146, parent.width*.48); enabled:panel.busy||!!query.text.trim()
                onClicked:if(panel.busy)panel.reset();else if(panel.online)lookup.online(query.text);else lookup.choose(query.text)
            }
        }
        Text {
            id: lookupNote
            y:140; width:parent.width; wrapMode:Text.Wrap; lineHeight:1.2; font.pixelSize:13; color:"#c1bfc5"
            text:panel.message || (panel.online?"Search sends the title you enter to archive.org. Only load captions you have permission to use.":"Search stays on this device.")
        }
        ListView {
            id:results; y: lookupNote.y + lookupNote.implicitHeight + 12; width:parent.width; height:Math.min(144,count*36); clip:true
            ScrollBar.vertical:ScrollBar{}
            delegate:ItemDelegate {
                required property string modelData
                required property int index
                width: results.width; height:36
                contentItem:Text{text:parent.modelData; textFormat:Text.PlainText; color:"white";elide:Text.ElideMiddle}
                background:Rectangle{radius:8;color:parent.hovered?"#20ffffff":"transparent"}
                onClicked:lookup.use(index)
            }
        }
    }
}
