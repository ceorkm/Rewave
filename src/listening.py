# SPDX-License-Identifier: GPL-3.0-or-later
"""Explicit, per-source playback aids. No work while disabled."""
from pathlib import Path
import bisect
import re
from PySide6.QtCore import QObject, QProcess, Signal, Slot, QTimer, QUrl
from PySide6.QtMultimedia import QMediaDevices, QAudioDevice


def named_ranges(rows):
    names = {
        "intro",
        "opening",
        "opening credits",
        "opening titles",
        "opening theme",
        "outro",
        "end credits",
        "closing credits",
        "credits",
        "ending theme",
    }
    return sorted(
        (int(c["t"]), int(c["end"]))
        for c in rows
        if c["title"].strip().casefold() in names and 0 <= c["t"] < c["end"]
    )


def frame_signatures(raw):
    # One horizontal difference hash per half-second. Never retain source frames.
    return [sum(1 << i for i in range(64)
                if frame[i+i//8] > frame[i+i//8+1])
            for frame in (raw[n:n+72] for n in range(0, len(raw), 72))]


def common_opening(first, second):
    best = 15
    result = None
    # Compare aligned runs without allocating a frame-by-frame matrix.
    for shift in range(16-len(second), len(first)-15):
        run = 0
        distinct = set()
        for i in range(max(0, shift), min(len(first), len(second)+shift)):
            if (first[i] ^ second[i-shift]).bit_count() > 5 or (
                    first[i] in (0, 2**64-1) and second[i-shift] in (0, 2**64-1)):

                run = 0
                distinct.clear()
                continue
            run += 1
            if len(distinct) < 8:
                distinct.add(first[i])
            if run > best and len(distinct) >= 8:
                best = run
                result = ((i-run+1)*500, (i+1)*500)
    return result


class Listening(QObject):
    suggestion = Signal(int, int)
    outputSelected = Signal(str)
    outputLost = Signal()
    outputsUpdated = Signal("QVariantList")
    available = Signal("QVariantList")
    changed = Signal(bool)
    notice = Signal(str)

    def __init__(self, deck, outputs, ffmpeg):
        super().__init__()
        self.deck, self.outputs, self.ffmpeg = deck, outputs, ffmpeg
        self.process = None
        self.candidate = None
        self.matches = {}
        self.spans = []
        self.undo_at = None
        self.selected = ""
        self.monitor = None
        deck.sourceChanged.connect(self.reset)
        deck.activeTracksChanged.connect(self.trackChanged)
        self.track = None
        self.accelerate = False

    def trackChanged(self):
        if self.track is not None and self.track != self.deck.activeAudioTrack():
            self.reset()

    def currentOutputs(self):
        if self.monitor is None:
            self.monitor = QMediaDevices(self)
            self.monitor.audioOutputsChanged.connect(self.refreshOutputs)
        return {bytes(d.id()).hex(): d for d in self.monitor.audioOutputs() if d.id()}

    @staticmethod
    def outputRows(devices):
        return [dict(key="", title="System default")] + [
            dict(key=k, title=d.description()) for k, d in devices.items()
        ]

    @Slot()
    def devicesList(self):
        self.available.emit(self.outputRows(self.currentOutputs()))

    def route(self, key, device):
        self.selected = key
        for output in self.outputs:
            output.setDevice(device)
        self.outputSelected.emit(key)

    @Slot()
    def refreshOutputs(self):
        devices = self.currentOutputs()
        if self.selected and self.selected not in devices:
            self.outputLost.emit()
            self.route("", QAudioDevice())
            self.notice.emit("Output disconnected · System default")
        self.outputsUpdated.emit(self.outputRows(devices))

    @Slot(str)
    def choose(self, key):
        device = self.currentOutputs().get(key) if key else QAudioDevice()
        if device is None:
            return self.notice.emit("Output disconnected")
        self.route(key, device)
        self.notice.emit(device.description() if key else "Following system output")

    @Slot()
    def reset(self):
        self.matches.clear()
        self.candidate = None
        self.suggestion.emit(-1, -1)
        self.track = None
        self.accelerate = False
        p, self.process = self.process, None
        if p is not None:
            p.kill()
            p.waitForFinished(500)
            p.deleteLater()
        self.spans = []
        self.undo_at = None
        self.changed.emit(False)

    @Slot("QVariantList")
    def chapters(self, rows):
        self.reset()
        self.spans = named_ranges(rows)
        self.changed.emit(bool(self.spans))
        self.notice.emit(
            f"{len(self.spans)} sections to skip"
            if self.spans
            else "No named intro or credits"
        )

    @Slot(QUrl)
    def matchOpening(self, other):
        self.matchEpisode(other, False)

    @Slot(QUrl, bool)
    def matchEpisode(self, other, ending):
        first = self.deck.source().toLocalFile()
        second = other.toLocalFile()
        if not second:
            return
        if (not first or not self.ffmpeg or not self.deck.hasVideo() or
                not self.deck.isSeekable() or not Path(second).is_file() or
                Path(first).resolve() == Path(second).resolve()):
            return self.notice.emit("Choose a different local episode")
        duration = self.deck.duration()
        if duration < 9000:
            return self.notice.emit("Choose a longer episode")
        accepted = self.matches.copy()
        previous_skip = self.undo_at if accepted else None
        self.reset()
        self.undo_at = previous_skip
        self.matches = accepted
        self.spans = sorted(accepted.values())
        self.ending = ending
        # Start on a half-second boundary so sample offsets stay on the source clock.
        offset = max(0, duration - 180000, duration // 2) // 500 * 500 if ending else 0
        self.changed.emit(True)
        self.notice.emit("Comparing endings…" if ending else "Comparing openings…")

        def scan(path, previous=None):
            p = self.process = QProcess(self)
            timer = QTimer(p)
            timer.setSingleShot(True)
            timer.timeout.connect(p.kill)
            p.setStandardErrorFile(QProcess.nullDevice())

            def done(code, *_):
                if p is not self.process:
                    return
                timer.stop()
                self.process = None
                raw = bytes(p.readAllStandardOutput())
                p.deleteLater()
                if code or not raw or len(raw) % 72:
                    self.changed.emit(bool(self.spans))
                    return self.notice.emit("Couldn’t compare these videos")
                fingerprints = frame_signatures(raw)
                if previous is None:
                    scan(second, fingerprints)
                    return
                match = common_opening(previous, fingerprints)
                self.changed.emit(bool(self.spans))
                if not match or (not ending and match[1] >= duration - 500):
                    return self.notice.emit("No distinct shared ending found" if ending else "No distinct shared opening found")
                start, end = offset + match[0], min(duration, offset + match[1])
                if any(start < hi and end > lo for side, (lo, hi) in self.matches.items() if side != ending):
                    return self.notice.emit("This section already overlaps a skip")
                self.candidate = (start, end)
                self.suggestion.emit(start, end)

            p.finished.connect(done)
            p.errorOccurred.connect(lambda e: done(1) if e == QProcess.FailedToStart else None)
            timer.start(45000)
            seek = []
            if ending:
                seek = ["-ss", f"{offset / 1000:.3f}"] if previous is None else ["-sseof", "-180"]
            p.start(self.ffmpeg, [
                "-nostdin", "-v", "error", "-protocol_whitelist", "file,pipe",
                "-threads", "1", *seek, "-t", "180", "-i", path, "-map", "0:V:0",
                "-an", "-sn", "-filter_threads", "1", "-vf", "fps=2,scale=9:8:flags=area,format=gray",
                "-frames:v", "360", "-threads", "1", "-f", "rawvideo", "pipe:1"
            ])

        scan(first)

    @Slot()
    def dismissOpening(self):
        self.candidate = None
        self.suggestion.emit(-1, -1)

    @Slot()
    def acceptOpening(self):
        if self.candidate:
            old = self.matches.get(self.ending)
            if old and self.undo_at is not None and old[0] <= self.undo_at < old[1]:
                self.undo_at = None
            self.matches[self.ending] = self.candidate
            self.spans = sorted(self.matches.values())
            self.dismissOpening()
            self.changed.emit(True)

    @Slot(int)
    @Slot(int, bool)
    def quiet(self, db, accelerate=False):
        self.reset()
        path = self.deck.source().toLocalFile()
        if not path or db not in (-35, -45, -55) or not self.ffmpeg:
            return self.notice.emit("Choose a local recording and install FFmpeg")
        if self.deck.activeAudioTrack() < 0:
            return self.notice.emit("Choose a sound track first")
        self.accelerate = accelerate
        self.track = self.deck.activeAudioTrack()
        p = self.process = QProcess(self)
        timer = QTimer(p)
        timer.setSingleShot(True)
        timer.timeout.connect(p.kill)
        start = None
        ranges = []

        def drain():
            nonlocal start
            while p.canReadLine():
                line = bytes(p.readLine())
                match = re.match(rb"^\[(?:Parsed_)?silencedetect[^]]*\]\s+silence_(start|end): ([0-9.eE+-]+)", line)
                if not match:
                    continue
                try:
                    ms = round(float(match[2]) * 1000)
                except (OverflowError, ValueError):
                    continue
                if match[1] == b"start":
                    start = ms
                elif start is not None and ms - start >= 800:
                    ranges.append((start + 120, ms - 160))
                    start = None

        def done(code, *_):
            if self.process is not p:
                return
            timer.stop()
            drain()
            self.process = None
            p.deleteLater()
            if code:
                self.changed.emit(False)
                return self.notice.emit("Couldn’t analyse audio")
            duration = self.deck.duration()
            if (
                duration
                and sum(end - start + 280 for start, end in ranges) >= duration * 0.98
            ):
                self.reset()
                return self.notice.emit(
                    "Almost all audio is quiet. Try a lower threshold."
                )
            self.spans = sorted(ranges)
            self.changed.emit(bool(ranges))
            action = "speed up" if accelerate else "skip"
            self.notice.emit(
                f"{len(ranges)} quiet gaps to {action}" if ranges else "No long gaps found"
            )

        p.setProcessChannelMode(QProcess.MergedChannels)
        p.readyRead.connect(drain)
        p.finished.connect(done)
        p.errorOccurred.connect(
            lambda e: done(1) if e == QProcess.FailedToStart else None
        )
        self.changed.emit(True)
        self.notice.emit("Finding quiet gaps…")
        timer.start(max(60000, min(300000, round(self.deck.duration() * 0.05))))
        p.start(
            self.ffmpeg,
            [
                "-nostdin",
                "-hide_banner",
                "-nostats",
                "-protocol_whitelist",
                "file,pipe",
                "-threads",
                "1",
                "-i",
                path,
                "-map",
                f"0:a:{self.track}",
                "-vn",
                "-filter_threads",
                "1",
                "-af",
                f"silencedetect=noise={db}dB:d=0.8",
                "-f",
                "null",
                "-",
            ],
        )

    @Slot(float, result=bool)
    def fastGap(self, pos):
        if not self.accelerate:
            return False
        i = bisect.bisect_right(self.spans, (pos, float("inf"))) - 1
        if i < 0 or pos >= self.spans[i][1] - 40:
            return False
        self.undo_at = self.spans[i][0]
        return True

    @Slot(float, result=float)
    def target(self, pos):
        if self.accelerate:
            return -1
        i = bisect.bisect_right(self.spans, (pos, float("inf"))) - 1
        if i >= 0 and pos < self.spans[i][1] - 40:
            self.undo_at = pos
            return self.spans[i][1]
        return -1

    @Slot(result=float)
    def undo(self):
        if self.undo_at is None:
            self.notice.emit("Nothing skipped yet")
            return -1
        pos = self.undo_at
        if self.matches:
            self.matches = {key: span for key, span in self.matches.items()
                            if not span[0] <= pos < span[1]}
            self.spans = sorted(self.matches.values())
            self.undo_at = None
            self.changed.emit(bool(self.spans))
        else:
            self.reset()
        return pos
