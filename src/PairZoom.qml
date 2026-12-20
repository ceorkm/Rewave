// SPDX-License-Identifier: GPL-3.0-or-later
import QtQuick

// Normalized offsets survive window resizing and temporary solo inspection.
// Only transform the existing scene items. No extra video buffers or timers.
QtObject {
    required property Item output
    property real factor: 1
    property real horizontal: 0
    property real vertical: 0
    readonly property real imageWidth: factor === 1 ? 0 : output.contentRect.width * factor
    readonly property real imageHeight: factor === 1 ? 0 : output.contentRect.height * factor
    readonly property real dx: bound(horizontal * imageWidth, imageWidth, output.width)
    readonly property real dy: bound(vertical * imageHeight, imageHeight, output.height)

    function bound(value, size, viewport) {
        const limit = Math.max(0, (size - viewport) / 2);
        return Math.max(-limit, Math.min(limit, value));
    }
    // Visible portion of the source, excluding any letterbox bars.
    function visibleCrop() {
        if (factor === 1 || !imageWidth || !imageHeight)
            return [];
        const w = Math.min(1, output.width / imageWidth);
        const h = Math.min(1, output.height / imageHeight);
        return [Math.max(0, (1-w)/2 - dx/imageWidth),
                Math.max(0, (1-h)/2 - dy/imageHeight), w, h];
    }
    function reset() {
        horizontal = vertical = 0;
        factor = 1;
    }
    function copyFrom(source) {
        factor = source.factor;
        horizontal = source.horizontal;
        vertical = source.vertical;
    }
    function moveTo(x, y) {
        horizontal = imageWidth ? bound(x, imageWidth, output.width) / imageWidth : 0;
        vertical = imageHeight ? bound(y, imageHeight, output.height) / imageHeight : 0;
    }
    function zoomAt(x, y, steps) {
        const next = Math.min(8, Math.max(1, factor * Math.pow(1.25, steps)));
        if (next <= 1.00001) {
            reset();
            return;
        }
        const ratio = next / factor;
        const targetX = dx * ratio + (x - output.width / 2) * (1 - ratio);
        const targetY = dy * ratio + (y - output.height / 2) * (1 - ratio);
        factor = next;
        moveTo(targetX, targetY);
    }
}
