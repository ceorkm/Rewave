import QtQuick

Rectangle {
    id: strip
    required property var labels
    required property int selected
    signal picked(int choice)
    height: 36
    radius: 11
    color: "#42000000"
    Row {
        anchors.centerIn: parent
        Repeater {
            model: strip.labels
            Btn {
                required property int index
                required property string modelData
                objectName: strip.objectName + index
                text: modelData
                width: (strip.width - 6) / strip.labels.length
                height: strip.height - 6
                ink: index === strip.selected ? "white" : hovered ? "#eceaf0" : "#a8a6ad"
                background: Rectangle {
                    radius: 8
                    color: parent.index === strip.selected ? "#3cffffff" : parent.hovered ? "#10ffffff" : "transparent"
                    border.width: parent.visualFocus || parent.index === strip.selected ? 1 : 0
                    border.color: parent.visualFocus ? "white" : parent.index === strip.selected ? "#38ffffff" : "transparent"
                }
                onClicked: strip.picked(index)
            }
        }
    }
}
