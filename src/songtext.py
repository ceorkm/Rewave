# SPDX-License-Identifier: GPL-3.0-or-later
"""Read a single song's embedded lyrics only when its lyrics panel opens."""
from itertools import groupby

import mutagen
import mutagen.mp4
from PySide6.QtCore import QObject, QThreadPool, Qt, QUrl, Signal, Slot
from captionlinks import source
from timedtext import cues, parse_text


def synced_rows(frame, info):
    if frame.type != 1 or frame.format not in (1, 2) or len(frame.text) > 30000:
        return []
    if sum(len(fragment) for fragment, _ in frame.text) > 1_000_000:
        return []
    numerator = denominator = 1
    if frame.format == 1:
        version = getattr(info, "version", None)
        layer = getattr(info, "layer", None)
        rate = getattr(info, "sample_rate", 0)
        if version not in (1, 2, 2.5) or layer not in (1, 2, 3) or not rate:
            return []
        samples = 384 if layer == 1 else 576 if layer == 3 and version != 1 else 1152
        numerator, denominator = samples * 1000, rate

    # Round absolute frame positions once, even for variable bitrate recordings.
    fragments = []
    grouped = False
    for stamp, items in groupby(sorted(frame.text, key=lambda v: v[1]), key=lambda v: v[1]):
        time = (stamp * numerator + denominator // 2) // denominator
        if not 0 <= time <= 2**31 - 1:
            continue
        text = "".join(item[0] for item in items).replace("\r\n", "\n").replace("\r", "\n")
        if fragments and (text.startswith("\n") or fragments[-1]["line"].endswith("\n")):
            grouped = True
        fragments.append(dict(t=time, line=text))
    if not grouped:
        for part in fragments:
            part["end"] = -1
            part["line"] = part["line"].strip("\n")
        return fragments

    # Explicit line breaks separate runs of individually timed syllables.
    rows, parts = [], []

    def finish():
        if not parts:
            return
        row = dict(t=parts[0]["t"], end=-1, line="".join(p["line"] for p in parts))
        if len(parts) > 1:
            row["words"] = parts.copy()
        rows.append(row)
        parts.clear()

    for part in fragments:
        text = part["line"]
        if text.startswith("\n") or not text or len(parts) >= 512:
            finish()
        if text.strip("\n") or not text:
            parts.append(dict(t=part["t"], line=text.strip("\n")))
        if text.endswith("\n") or not text:
            finish()
    finish()
    return rows


def embedded(path):
    try:
        song = mutagen.File(path)
        tags = getattr(song, "tags", None)
        if not tags:
            return []
        if hasattr(tags, "getall"):
            for frame in sorted(tags.getall("SYLT"), key=lambda f: f.format != 2):
                rows = synced_rows(frame, getattr(song, "info", None))
                if rows:
                    return rows
            values = [tag.text for tag in tags.getall("USLT")]
        else:
            values = []
            keys = (
                ("©lyr",)
                if isinstance(tags, mutagen.mp4.MP4Tags)
                else ("syncedlyrics", "lyrics", "unsyncedlyrics")
            )
            for key in keys:
                values.extend(tags.get(key, []))
        plain = []
        for text in values:
            if not isinstance(text, str) or len(text) > 1_000_000:
                continue
            text = text.replace("\r\n", "\n").replace("\r", "\n")
            rows = parse_text(text, ".txt", True)
            if rows and not rows[0].get("plain"):
                return rows
            if rows and not plain:
                plain = rows
        return plain
    except (mutagen.MutagenError, OSError, ValueError, TypeError, OverflowError):
        return []


def matching_lyrics(path, temporary, cancelled):
    """Prefer actual timings. Only probe the six exact candidate paths."""
    plain = None
    for suffix in (".lrc", ".srt", ".vtt", ".ass", ".ssa", ".txt"):
        if cancelled():
            return [], None
        candidate = path.with_suffix(suffix)
        try:
            if not candidate.is_file():
                continue
            link = source(QUrl.fromLocalFile(str(candidate)), "auto", temporary)
            rows = cues(candidate, allow_plain=True)
        except (OSError, ValueError, OverflowError, RuntimeError):
            continue
        if rows:
            if not rows[0].get("plain"):
                return rows, link
            plain = rows, link
    if cancelled():
        return [], None
    rows = embedded(path)
    if plain and (not rows or rows[0].get("plain")):
        return plain
    return rows, None


class SongText(QObject):
    result = Signal(int, object)

    def __init__(self, parent):
        super().__init__(parent)
        self.pool = QThreadPool(self)
        self.pool.setMaxThreadCount(1)
        self.pool.setExpiryTimeout(1500)
        self.generation = 0
        self.result.connect(self.deliver, Qt.QueuedConnection)

    def request(self, path):
        self.cancel()
        generation = self.generation
        temporary = self.parent().temp.name

        def lookup():
            result = matching_lyrics(path, temporary, lambda: generation != self.generation)
            if generation == self.generation:
                self.result.emit(generation, result)

        self.pool.start(lookup)

    def cancel(self):
        self.generation += 1
        self.pool.clear()

    @Slot(int, object)
    def deliver(self, generation, result):
        rows, link = result
        if rows and generation == self.generation:
            self.parent().words.emit(rows)
            self.parent().captionFiles[0] = link

    def shutdown(self):
        self.cancel()
        self.pool.waitForDone()
