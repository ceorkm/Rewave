# SPDX-License-Identifier: GPL-3.0-or-later
"""One worker, one local caption file in memory at a time."""
import re
from pathlib import Path
from PySide6.QtCore import QThread, Signal, Slot, Qt
from PySide6.QtWidgets import QApplication, QFileDialog
from studio import write_timed
from threading import Event
from timedtext import cues

FORMATS = ("srt", "vtt", "txt", "csv")


def convert(path, base, ext, stop, next_names=None):
    if ext not in FORMATS or path.suffix.lower() not in (".srt", ".vtt", ".lrc", ".ass", ".ssa"):
        return "Unsupported format"
    if not path.is_file():
        return "File missing"
    rows = cues(path)
    if not rows or not any(row["line"] for row in rows):
        return "No timed words"
    if sum(len(row["line"]) for row in rows) > 8000000:
        return "Too much text"
    if stop():
        return "Canceled"
    # The last LRC cue has no media clock to supply its endpoint.
    end = rows[-1]["t"] + 4000 if rows[-1]["end"] < 0 else 0
    base.mkdir(parents=True, exist_ok=True)
    stem = re.sub(r'[/\\:*?"<>|\x00-\x1f]', "_", path.stem)[:60] or "Rewave"
    # Repeated episode names in different folders should not cause quadratic
    # file-open attempts. Exclusive creation still handles external collisions.
    first = next_names.get(stem, 1) if next_names is not None else 1
    for i in range(first, first + 10000):
        if stop():
            return "Canceled"
        target = base / (stem + ("" if i == 1 else f" ({i})") + "." + ext)
        try:
            out = target.open("x", encoding="utf-8", newline="")
        except FileExistsError:
            continue
        keep = False
        try:
            with out:
                count = write_timed(out, rows, ext, end, 0, stop)
            if count is None or stop():
                return "Canceled"
            if not count:
                return "No timed words"
            keep = True
            if next_names is not None:
                next_names[stem] = i + 1
            return target
        finally:
            if not keep:
                target.unlink(missing_ok=True)
    return "Name conflict"


class CaptionBatch(QThread):
    selection = Signal("QStringList")
    status = Signal(int, str, str)
    _progress = Signal(int, int, str, str)

    def __init__(self, desk):
        super().__init__()
        self.desk = desk
        self.files = []
        self.pending = []
        self.ext = ""
        self.active = False
        self.last = None
        self.stop = Event()
        self._generation = 0
        self._clear_after = False
        self._job = None
        self._result = None
        self._progress.connect(self._deliver, Qt.QueuedConnection)
        self.finished.connect(self.complete)

    @Slot(int, int, str, str)
    def _deliver(self, generation, index, state, name):
        if generation == self._generation:
            self.status.emit(index, state, name)

    @Slot()
    def complete(self):
        self.active = False
        result, self._result = self._result, None
        if self._clear_after or not result or result[0] != self._generation:
            self._clear_after = False
            self.files = []
            self.pending = []
            self.ext = ""
            self.last = None
            return
        _, retry, last = result
        self.pending = retry
        self.last = last
        if self.last:
            self.desk.last = self.last

    @Slot()
    def clear(self):
        self._generation += 1
        if self.active:
            self._clear_after = True
            self.cancel()
            self.files = []
            self.pending = []
            self.ext = ""
            self.last = None
            self.selection.emit([])
            return
        self._clear_after = False
        self.choose([])

    @Slot()
    def pick(self):
        if self.active or QApplication.platformName() == "offscreen":
            return
        paths, _ = QFileDialog.getOpenFileNames(
            None, "Choose timed text", "", "Timed text (*.srt *.vtt *.lrc *.ass *.ssa)"
        )
        if paths:
            self.choose(paths)

    def choose(self, paths):
        if self.active:
            return
        self.files = list(dict.fromkeys(Path(p) for p in paths))
        self.pending = list(range(len(self.files)))
        self.ext = ""
        self.selection.emit([p.name for p in self.files])

    @Slot()
    def resetFormat(self):
        if not self.active:
            self.ext = ""

    @Slot(str)
    def export(self, ext):
        if self.active or ext not in FORMATS or not self.files:
            return
        if ext != self.ext:
            self.pending = list(range(len(self.files)))
        if not self.pending:
            return
        self.ext = ext
        self.base = self.desk.folder / (
            "Subtitles" if ext in ("srt", "vtt") else "Transcripts"
        )
        self._clear_after = False
        self._generation += 1
        self._job = (
            self._generation,
            list(self.files),
            list(self.pending),
            self.base,
            self.ext,
        )
        self._result = None
        self.last = None
        self.stop.clear()
        self.active = True
        self.start(QThread.LowPriority)

    def run(self):
        job = self._job
        if not job:
            return
        generation, files, pending, base, ext = job
        retry = []
        last = None
        next_names = {}
        for n, i in enumerate(pending):
            if self.stop.is_set():
                retry.extend(pending[n:])
                break
            self._progress.emit(generation, i, "Reading", "")
            try:
                result = convert(
                    files[i], base, ext, self.stop.is_set, next_names
                )
            except OSError:
                result = "File access failed"
            except (ValueError, OverflowError):
                result = "Check timestamps or size"
            if isinstance(result, Path):
                last = result
                self._progress.emit(generation, i, "Saved", result.name)
            else:
                retry.append(i)
                self._progress.emit(generation, i, result, "")
        self._result = (generation, retry, last)

    @Slot()
    def cancel(self):
        self.stop.set()

    def shutdown(self):
        self.cancel()
        self.wait()
