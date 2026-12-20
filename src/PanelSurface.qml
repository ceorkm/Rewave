// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

Rectangle {
    id: surface
    // Qt Quick popups render in the window overlay, outside the sampled stage.
    property var host
    property bool glass: true
    property bool solidBlack: false
    radius: solidBlack ? 0 : 24
    color: solidBlack ? "black" : "#fc14151b"
    Loader {
        id: frost
        anchors.fill: parent
        active: !!surface.host && surface.host.visible && surface.glass && !surface.solidBlack
                && r.idx >= 0 && GraphicsInfo.api !== GraphicsInfo.Software
        sourceComponent: ShaderEffect {
            property vector2d extent: Qt.vector2d(width, height)
            property real corner: surface.radius
            property variant source: ShaderEffectSource {
                sourceItem: r.music ? stage : screen
                sourceRect: Qt.rect(surface.host.x, surface.host.y, surface.width, surface.height)
                textureSize: Qt.size(Math.max(16, Math.ceil(surface.width / 5)), Math.max(16, Math.ceil(surface.height / 5)))
                smooth: true
                live: true
            }
            fragmentShader: "tools.frag.qsb"
        }
    }
    Rectangle {
        visible: !surface.solidBlack
        anchors.fill: parent
        radius: surface.radius
        border.color: "#29ffffff"
        gradient: Gradient {
            GradientStop {
                position: 0
                color: r.music || r.appearance[0] !== 0 ? Qt.tint("#19ffffff", Qt.alpha(r.tint, frost.active ? .13 : .29)) : "#19ffffff"
            }
            GradientStop { position: .45; color: "#06ffffff" }
            GradientStop { position: 1; color: "#3a040812" }
        }
    }
}
