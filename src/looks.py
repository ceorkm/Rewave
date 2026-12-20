# SPDX-License-Identifier: GPL-3.0-or-later
import json, hashlib
from pathlib import Path
from PySide6.QtCore import QObject, Slot, Signal, QSettings
from PySide6.QtWidgets import QApplication, QFileDialog


def validate(data):
    if not isinstance(data, dict) or set(data) != {
        "brightness",
        "contrast",
        "saturation",
    }:
        raise ValueError
    if any(type(n) not in (float, int) or not -1 <= n <= 1 for n in data.values()):
        raise ValueError
    return data


DEFAULT = dict(brightness=0, contrast=0, saturation=0)


class Looks(QObject):
    updated = Signal("QVariantMap")

    def __init__(self, desk):
        super().__init__()
        self.desk = desk
        self.settings = QSettings("Rewave", "Player")

    def key(self):
        from PySide6.QtGui import QGuiApplication

        w = QGuiApplication.focusWindow()
        s = (w.screen() if w else None) or QGuiApplication.primaryScreen()
        if s is None:
            return "picture/v1/default"
        return (
            "picture/v1/"
            + hashlib.sha256(
                repr((s.name(), s.manufacturer(), s.model(), s.serialNumber())).encode()
            ).hexdigest()
        )

    @Slot()
    def load(self):
        raw = self.settings.value(self.key(), "")
        if not raw:
            self.updated.emit(DEFAULT)
            self.desk.notice.emit("No saved settings for this display")
            return
        try:
            self.updated.emit(validate(json.loads(raw)))
            self.desk.notice.emit("Loaded display settings")
        except (TypeError, ValueError, RecursionError):
            self.updated.emit(DEFAULT)
            self.desk.notice.emit("No saved settings for this display")

    @Slot("QVariantMap")
    def save(self, values):
        try:
            clean = validate(values)
        except (TypeError, ValueError):
            self.desk.notice.emit("Invalid picture settings")
            return
        self.settings.setValue(self.key(), json.dumps(clean))
        self.settings.sync()
        self.desk.notice.emit(
            "Saved for this display"
            if self.settings.status() == QSettings.NoError
            else "Could not save display settings"
        )

    @Slot()
    def preset(self):
        if QApplication.platformName() == "offscreen":
            return
        name, _ = QFileDialog.getOpenFileName(
            None, "Open picture preset", "", "Picture settings (*.json)"
        )
        if name:
            self.read(Path(name))

    def read(self, path):
        try:
            with path.open("rb") as f:
                raw = f.read(4097)
            if len(raw) > 4096:
                raise ValueError
            self.updated.emit(validate(json.loads(raw)))
        except (ValueError, OSError, RecursionError):
            self.updated.emit(DEFAULT)
            self.desk.notice.emit("Invalid preset. Original picture restored.")

    def shutdown(self):
        pass
