# SPDX-License-Identifier: GPL-3.0-or-later
"""Bounded, user-initiated comparison of two local media sources."""
from array import array
from fractions import Fraction
import json
import re
import sys

from PySide6.QtCore import QObject, QProcess, QThread, QTimer, Signal, Slot

# One sample per millisecond after FFmpeg low-pass resampling.
WINDOW = 20000
MIN_ACTIVE = 1000


def signature(raw):
    samples = array("h")
    samples.frombytes(raw[: min(len(raw), WINDOW * 2) & ~1])
    if sys.byteorder != "little":
        samples.byteswap()
    if not samples:
        return 0, 0, 0
    rms = (sum(v * v for v in samples) / len(samples)) ** 0.5
    cutoff = max(12, rms * 0.22)
    # Pack into little-endian bitsets. Both silence and near-zero crossings
    # are masked so coincident pauses do not count as matching sound.
    used = bytearray((len(samples) + 7) // 8)
    signs = bytearray(len(used))
    for i, v in enumerate(samples):
        if abs(v) >= cutoff:
            used[i // 8] |= 1 << (i % 8)
            if v > 0:
                signs[i // 8] |= 1 << (i % 8)
    return int.from_bytes(used, "little"), int.from_bytes(signs, "little"), len(samples)


def sound_offset(first, second, cancelled=lambda: False):
    """Return B time minus A time in ms, or None if there is no unique match."""
    a, b = signature(first), signature(second)
    required = max(MIN_ACTIVE, min(a[0].bit_count(), b[0].bit_count()) // 4)
    if min(a[0].bit_count(), b[0].bit_count()) < required:
        return None
    peaks = []
    for (mask, sign, _), (source, values, length), direction in ((a, b, 1), (b, a, -1)):
        for lag in range(0 if direction == 1 else 1, length - required + 1):
            if lag % 128 == 0 and cancelled():
                return None
            active = mask & (source >> lag)
            n = active.bit_count()
            if n < required:
                continue
            wrong = ((sign ^ (values >> lag)) & active).bit_count()
            correlation = abs(1 - 2 * wrong / n)
            if correlation > 0.48:
                peaks.append((correlation, lag * direction))
    if not peaks:
        return None
    score, offset = max(peaks)
    if score < 0.67 or any(v > score - 0.14 and abs(i - offset) > 8 for v, i in peaks):
        return None
    return offset


def timecode_clock(data):
    """Read a single consistent SMPTE start, including NTSC drop-frame labels."""
    stream = data["streams"][0]
    values = {
        str(value)
        for src in (stream, data.get("format", {}))
        for key, value in src.get("tags", {}).items()
        if key.casefold() == "timecode"
    }
    if len(values) != 1:
        raise ValueError
    m = re.fullmatch(r"(\d\d):(\d\d):(\d\d)([:;])(\d\d)", values.pop())
    if not m:
        raise ValueError
    h, minute, s, frame = map(int, (m[1], m[2], m[3], m[5]))
    rate = Fraction(stream.get("r_frame_rate", "0"))
    nominal = round(rate)
    if h >= 24 or minute >= 60 or s >= 60 or not 1 <= nominal <= 99 or frame >= nominal:
        raise ValueError
    total_minutes = h * 60 + minute
    count = (total_minutes * 60 + s) * nominal + frame
    day_frames = 86400 * nominal
    if m[4] == ";":
        if rate not in (Fraction(30000, 1001), Fraction(60000, 1001)):
            raise ValueError
        drop = 2 if nominal == 30 else 4
        if minute % 10 and not s and frame < drop:
            raise ValueError
        count -= drop * (total_minutes - total_minutes // 10)
        day_frames -= drop * (1440 - 144)
    return 1000 * count / rate, 1000 * day_frames / rate


def timecode(data):
    return timecode_clock(data)[0]


def timecode_offset(a, b, duration_a, duration_b):
    """Resolve a wrapping SMPTE clock only if exactly one alignment overlaps."""
    first, period = timecode_clock(a)
    second, other_period = timecode_clock(b)
    if period != other_period or min(duration_a, duration_b) <= 0:
        raise ValueError("Incompatible timecode clocks")
    delta = first - second
    # Solve -duration_a < delta + n * period < duration_b without scanning days.
    earliest = (-duration_a - delta) // period + 1
    latest = -((delta - duration_b) // period) - 1
    if latest > earliest:
        raise ValueError("Ambiguous timecode alignment")
    if latest < earliest:
        return None
    return round(delta + earliest * period)


class Correlator(QThread):
    def __init__(self, samples, parent):
        super().__init__(parent)
        self.samples = samples
        self.offset = None

    def run(self):
        self.offset = sound_offset(*self.samples, self.isInterruptionRequested)


class Matcher(QObject):
    proposal = Signal(int, str)
    message = Signal(str)
    busy = Signal(bool)
    invalidated = Signal()

    def __init__(self, a, b, exe):
        super().__init__()
        self.decks = (a, b)
        self.exe = exe
        self.worker = None
        self.proc = None
        self.buffers = []
        self.timeout = QTimer(self)
        self.timeout.setSingleShot(True)
        self.timeout.timeout.connect(lambda: self.fail("Matching timed out"))
        for deck in self.decks:
            deck.sourceChanged.connect(self.invalidate)
            deck.activeTracksChanged.connect(self.invalidate)

    @Slot()
    def invalidate(self):
        self.cancel()
        self.invalidated.emit()

    @Slot()
    def cancel(self):
        self.timeout.stop()
        task, self.proc = self.proc, None
        if task:
            task.kill()
        if self.worker:
            self.worker.requestInterruption()
            self.worker = None
        self.buffers = []
        self.busy.emit(False)

    def shutdown(self):
        self.cancel()
        for task in self.findChildren(QProcess):
            if task.state() != QProcess.NotRunning:
                task.kill()
                task.waitForFinished(1000)
        for worker in self.findChildren(Correlator):
            worker.requestInterruption()
            worker.wait()

    def fail(self, reason):
        self.cancel()
        self.message.emit(reason)

    @Slot(str)
    def start(self, mode):
        self.cancel()
        if mode not in ("Sound", "Timecode"):
            return
        self.mode = mode
        self.program = self.exe("ffmpeg" if mode == "Sound" else "ffprobe")
        if not self.program:
            return self.fail("Install FFmpeg and FFprobe to match videos")
        if not all(d.source().isLocalFile() and d.duration() > 0 for d in self.decks):
            return self.fail("Load both local videos first")
        if mode == "Sound" and any(d.activeAudioTrack() < 0 for d in self.decks):
            return self.fail("Both videos need an audio track")
        self.busy.emit(True)
        self.timeout.start(25000)
        self.extract()

    def extract(self):
        deck = self.decks[len(self.buffers)]
        path = deck.source().toLocalFile()
        args = ["-v", "error", "-protocol_whitelist", "file,pipe"]
        if self.mode == "Sound":
            args += [
                "-nostdin",
                "-threads",
                "1",
                "-i",
                path,
                "-map",
                f"0:a:{deck.activeAudioTrack()}",
                "-vn",
                "-sn",
                "-dn",
                "-t",
                str(WINDOW / 1000),
                "-filter_threads",
                "1",
                "-af",
                "aresample=1000:first_pts=0,highpass=f=65",
                "-ac",
                "1",
                "-f",
                "s16le",
                "pipe:1",
            ]
        else:
            args += [
                "-select_streams",
                f"v:{max(0,deck.activeVideoTrack())}",
                "-show_entries",
                "stream=r_frame_rate:stream_tags=timecode:format_tags=timecode",
                "-of",
                "json",
                path,
            ]
        p = self.proc = QProcess(self)
        p.setStandardErrorFile(QProcess.nullDevice())

        def done(code, *_):
            p.deleteLater()
            if self.proc is not p:
                return
            self.proc = None
            raw = bytes(p.readAllStandardOutput())
            if code or not raw or len(raw) > 65536:
                return self.fail("Couldn’t read both sources")
            self.buffers.append(raw)
            if len(self.buffers) == 1:
                return self.extract()
            if self.mode == "Timecode":
                try:
                    offset = timecode_offset(
                        json.loads(self.buffers[0]), json.loads(self.buffers[1]),
                        self.decks[0].duration(), self.decks[1].duration(),
                    )
                except (
                    IndexError,
                    KeyError,
                    ValueError,
                    ZeroDivisionError,
                    TypeError,
                    AttributeError,
                ):
                    return self.fail(
                        "No reliable timecode pair. Try sound or link manually."
                    )
                if offset is None:
                    return self.fail("These videos don’t overlap at that offset")
                return self.finish(offset)
            worker = self.worker = Correlator(tuple(self.buffers), self)
            self.buffers = []

            def complete():
                worker.deleteLater()
                if worker is self.worker:
                    self.worker = None
                    self.finish(worker.offset)

            worker.finished.connect(complete)
            worker.start(QThread.LowPriority)

        p.finished.connect(done)
        p.errorOccurred.connect(
            lambda err: done(1) if err == QProcess.FailedToStart else None
        )
        p.start(self.program, args)

    def finish(self, offset):
        self.cancel()
        if offset is None:
            return self.message.emit(
                "No clear sound match. Try timecode or link manually."
            )
        if (
            not -self.decks[0].duration() < offset < self.decks[1].duration()
            or abs(offset) > 2147483647
        ):
            return self.message.emit("These videos don’t overlap at that offset")
        self.proposal.emit(offset, self.mode)
