# SPDX-License-Identifier: GPL-3.0-or-later
"""Bounded software preview of the absolute difference in display RGB."""
from math import isfinite
from PySide6.QtCore import QRectF, Qt, QSize
from PySide6.QtGui import QImage, QPainter
from PySide6.QtQuick import QQuickImageProvider


class Difference(QQuickImageProvider):
    def __init__(self, decks):
        super().__init__(QQuickImageProvider.Image)
        self.decks = decks
        self.draws = 0

    def requestImage(self, key, size, requested):
        # QML supplies each video item's scaled content rect in viewport units.
        sides = requested.boundedTo(QSize(960, 540))
        if sides.isEmpty():
            return QImage()
        size.setWidth(sides.width())
        size.setHeight(sides.height())
        canvas = QImage(sides, QImage.Format_RGB32)
        canvas.fill(Qt.black)
        try:
            params = [float(v) for v in key.split("/")[-1].split(",")]
        except ValueError:
            return canvas
        if len(params) != 8 or not all(isfinite(v) for v in params):
            return canvas
        painter = QPainter(canvas)
        try:
            painter.setRenderHint(QPainter.SmoothPixmapTransform)
            for index, deck in enumerate(self.decks):
                sink = deck.videoSink()
                if not sink or not sink.videoFrame().isValid():
                    painter.fillRect(canvas.rect(), Qt.black)
                    return canvas
                picture = sink.videoFrame().toImage()
                if picture.isNull():
                    painter.fillRect(canvas.rect(), Qt.black)
                    return canvas
                x, y, w, h = params[index*4:index*4+4]
                target = QRectF(x*sides.width(), y*sides.height(), w*sides.width(), h*sides.height())
                if index:
                    painter.setCompositionMode(QPainter.CompositionMode_Difference)
                painter.drawImage(target, picture)
                del picture
            self.draws += 1
        finally:
            painter.end()
        return canvas
