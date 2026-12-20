# SPDX-License-Identifier: GPL-3.0-or-later
"""Portable local shortcuts, with no system-wide event hook."""
import json
from pathlib import Path
from PySide6.QtCore import QObject, Slot, QUrl, QSettings, Qt
from PySide6.QtGui import QKeySequence

DEFAULTS = {
    "Play or pause": "Space",
    "Back 5 seconds": "Left",
    "Forward 5 seconds": "Right",
    "Previous frame": ",",
    "Next frame": ".",
    "Set loop": "L",
    "Add bookmark": "M",
    "Full screen": "F",
    "Show queue": "Q",
    "Clip start": "I",
    "Clip end": "O",
    "Mini player": "P",
    "Tools": "T",
    "File info": "Ctrl+I",
}
SETTING = "controls/shortcuts-v1"
RESERVED = {
    "Ctrl+O",
    "Ctrl+Q",
    "Ctrl+W",
    "Ctrl+V",
    "Ctrl+C",
    "Ctrl+X",
    "Ctrl+A",
    "Ctrl+Z",
    "Ctrl+Y",
    "Alt+F4",
    "Ctrl+M",
    "Ctrl+H",
    "Ctrl+Space",
}
ALLOWED = (
    set("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789,.")
    | {"Up", "Down", "Left", "Right", "Space"}
    | {f"F{i}" for i in range(1, 13)}
)


def validate(keys):
    if not isinstance(keys, dict) or keys.keys() != DEFAULTS.keys():
        raise ValueError("Invalid shortcut profile")
    used = {}
    for action, seq in keys.items():
        if (
            not isinstance(seq, str)
            or len(seq) > 48
            or seq.split("+")[-1] not in ALLOWED
        ):
            raise ValueError(
                "Choose a letter, digit, arrow, function key, Space, comma or period"
            )
        sequence = QKeySequence.fromString(seq)
        if sequence.count() != 1 or sequence.toString() != seq or seq in RESERVED:
            raise ValueError("That shortcut is reserved")
        if seq in used:
            raise ValueError("Already assigned to " + used[seq])
        used[seq] = action
    return keys


class KeyMap(QObject):
    def __init__(self, studio):
        super().__init__(studio)
        self.studio = studio

    @Slot(result="QVariantList")
    def actions(self):
        return list(DEFAULTS)

    @Slot(result="QVariantMap")
    def defaults(self):
        return DEFAULTS.copy()

    @Slot(result="QVariantMap")
    def current(self):
        try:
            return validate(json.loads(self.studio.settings.value(SETTING, "{}")))
        except (TypeError, ValueError, RecursionError):
            return self.defaults()

    @Slot(str, result=str)
    def display(self, seq):
        return QKeySequence(seq).toString(QKeySequence.NativeText)

    @Slot(int, int, result=str)
    def capture(self, key, modifiers):
        if key in (Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta):
            return ""
        return QKeySequence(key | (modifiers & 0x1E000000)).toString()

    @Slot("QVariantMap", result=str)
    def check(self, keys):
        try:
            validate(keys)
            return ""
        except ValueError as exc:
            return str(exc)

    @Slot("QVariantMap", result=str)
    def apply(self, keys):
        try:
            data = json.dumps(validate(keys))
        except ValueError as exc:
            return str(exc)
        settings = self.studio.settings
        settings.setValue(SETTING, data)
        settings.sync()
        return (
            "" if settings.status() == QSettings.NoError else "Couldn’t save shortcuts"
        )

    @Slot("QVariantMap", result=str)
    def exportProfile(self, keys):
        try:
            data = json.dumps(dict(version=1, shortcuts=validate(keys)), indent=2)
        except ValueError as exc:
            return str(exc)
        return (
            ""
            if self.studio.writeLocal("Profiles", "Shortcuts", "json", data)
            else "Couldn’t export shortcuts"
        )

    @Slot(QUrl, result="QVariantMap")
    def readProfile(self, url):
        try:
            if not url.isLocalFile():
                return {}
            with Path(url.toLocalFile()).open("rb") as stream:
                data = stream.read(8193)
            if len(data) > 8192:
                return {}
            obj = json.loads(data)
            return validate(obj["shortcuts"]) if obj["version"] == 1 else {}
        except (KeyError, ValueError, OSError, TypeError, RecursionError):
            return {}
