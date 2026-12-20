# SPDX-License-Identifier: GPL-3.0-or-later
"""On-demand presentation timestamps for frame stepping, without decoding video."""
from bisect import bisect_left, bisect_right
from collections import deque

from PySide6.QtCore import QObject, QProcess, QTimer, Slot, Signal
from PySide6.QtMultimedia import QMediaMetaData


def stamps(data):
    pts = set()
    origin = 0
    for row in data.splitlines():
        fields = row.split(b"|")
        if len(fields) < 2:
            continue
        try:
            us = round(float(fields[1]) * 1000000)
        except (ValueError, OverflowError):
            continue
        if fields[0] == b"format":
            origin = us
        elif fields[0] == b"packet":
            pts.add(us)
    # Seek into the frame, never into the last fraction of the preceding one.
    return sorted({(t - origin + 999) // 1000 for t in pts if t >= origin})


def adjacent(times, position, direction):
    # A pause between timestamps still displays the preceding frame.
    i = bisect_right(times, position) - (0 if direction > 0 else 2)
    return times[i] if 0 <= i < len(times) else None


def nearest(times, position):
    i = bisect_left(times, position)
    return min(
        times[max(0, i - 1) : i + 1], key=lambda t: abs(t - position), default=position
    )


class FrameSteps(QObject):
    ready = Signal(str, int, int, bool)
    reverseReady = Signal(int, int)

    def __init__(self, a, b, exe):
        super().__init__()
        self.decks = (a, b)
        self.repairs = [PausedSeek(deck, exe, self) for deck in self.decks]
        self.probe = exe("ffprobe")
        self.pending = deque()
        self.windows = {}
        self.job = None
        self.timer = QTimer(self)
        self.timer.setSingleShot(True)
        self.timer.timeout.connect(self.timeout)
        for deck in self.decks:
            deck.sourceChanged.connect(self.clear)
            deck.activeTracksChanged.connect(self.clear)
            deck.playingChanged.connect(self.cancel)

    @Slot(bool)
    def checkSeek(self, second):
        self.repairs[int(second)].arm()

    def clear(self):
        self.cancel()
        self.windows.clear()

    @Slot()
    def cancel(self):
        self.pending.clear()
        self.timer.stop()
        if self.job:
            job, self.job = self.job, None
            job.kill()

    def shutdown(self):
        job = self.job
        self.clear()
        for repair in self.repairs:
            current = repair.job
            repair.stop()
            if current:
                current.waitForFinished(1000)
        if job:
            job.waitForFinished(1000)

    def timeout(self):
        if self.job:
            self.job.kill()

    @Slot(str, int, bool, bool, int)
    def request(self, side, direction, nudge, linked, delta):
        if len(self.pending) >= 32:
            return
        self.pending.append((side, direction, nudge, linked, delta))
        if len(self.pending) == 1:
            self.begin()

    @Slot(int)
    def reverse(self, fallback):
        """Use one bounded packet window for successive backwards seeks."""
        deck = self.decks[0]
        current = deck.position()
        self.cancel()

        def previous(times):
            if deck.position() != current or deck.isPlaying():
                return
            index = bisect_right(times, current) - 1
            if index >= 1:
                stamp = times[index - 1]
                target = min(stamp + int(stamp > 0), current - 1)
                interval = times[index] - stamp
            elif times and times[0] == 0:
                target, interval = 0, fallback
            else:
                target, interval = max(0, current - fallback), fallback
            self.reverseReady.emit(target, max(16, min(interval, 60000)))

        cached = self.windows.get(0)
        if cached and cached[0] <= current <= cached[-1] + 1 and bisect_right(cached, current) >= 2:
            previous(cached)
        else:
            self.read(0, current, previous)

    def begin(self):
        side, direction, nudge, linked, delta = self.pending[0]
        index = int(side == "B")
        deck = self.decks[index]
        self.positions = tuple(d.position() for d in self.decks)
        current = self.positions[index]

        def step(times):
            target = adjacent(times, current, direction)
            if target is None:
                fps = deck.metaData().value(QMediaMetaData.VideoFrameRate) or 25
                target = current + direction * max(1, round(1000 / fps))
                if times:
                    target = current
            target = max(0, min(target, max(0, deck.duration() - 1)))
            if not linked or nudge:
                self.finish(target, -1)
                return
            offset = -delta if index else delta
            limit = self.decks[1 - index].duration()
            if not 0 <= target + offset < limit:
                self.finish(current, self.positions[1 - index])
                return
            self.read(
                1 - index,
                target + offset,
                lambda other: self.finish(target, nearest(other, target + offset)),
            )

        self.read(index, current, step)

    def finish(self, target, partner):
        side, _, nudge, _, _ = self.pending[0]
        index = int(side == "B")
        if self.positions[index] != self.decks[index].position() or (
            (partner >= 0 or nudge)
            and self.positions[1 - index] != self.decks[1 - index].position()
        ):
            self.cancel()
            return
        self.pending.popleft()

        def inset(which, stamp):
            # Exact boundaries sometimes decode the preceding frame on Qt.
            times = self.windows.get(which, ())
            i = bisect_left(times, stamp)
            if stamp > 0 and i < len(times) and times[i] == stamp:
                return min(stamp + 1, self.decks[which].duration() - 1)
            return stamp

        self.ready.emit(side, inset(index, target), inset(1 - index, partner), nudge)
        if self.pending:
            self.begin()

    def read(self, index, position, callback):
        deck = self.decks[index]
        path = deck.source().toLocalFile()
        if not self.probe or not path or deck.activeVideoTrack() < 0:
            callback([])
            return
        times = self.windows.get(index, [])
        if (
            times
            and (times[0] == 0 or bisect_right(times, position) >= 2)
            and position < times[-1]
        ):
            callback(times)
            return
        start = max(0, position - 1500)
        job = self.job = QProcess(self)
        job.setStandardErrorFile(QProcess.nullDevice())

        def done(code):
            job.deleteLater()
            if self.job is not job:
                return
            self.timer.stop()
            self.job = None
            times = stamps(bytes(job.readAllStandardOutput())) if code == 0 else []
            if times and times[0] <= position + 1 and times[-1] >= position - 1:
                self.windows[index] = times
            elif times and position > times[-1] and position < deck.duration() - 100:
                times = []
            callback(times)

        job.finished.connect(lambda code, status: done(code))
        job.errorOccurred.connect(
            lambda error: done(-1) if error == QProcess.FailedToStart else None
        )
        # Bound memory even for malformed files with excessive packet counts.
        job.readyReadStandardOutput.connect(
            lambda: job.kill() if job.bytesAvailable() > 524288 else None
        )
        self.timer.start(2500)
        job.start(
            self.probe,
            [
                "-v",
                "error",
                "-protocol_whitelist",
                "file,pipe",
                "-select_streams",
                f"v:{deck.activeVideoTrack()}",
                "-read_intervals",
                f"{start / 1000:.3f}%{position / 1000 + 2.5:.3f}",
                "-show_entries",
                "packet=pts_time:format=start_time",
                "-of",
                "compact=p=1:nk=1",
                path,
            ],
        )


class PausedSeek(QObject):
    """Recover leading frames omitted by a random seek to an open GOP."""

    def __init__(self, deck, exe, parent):
        super().__init__(parent)
        self.deck = deck
        self.ffmpeg = exe("ffmpeg")
        self.timer = QTimer(self)
        self.timer.setSingleShot(True)
        self.timer.timeout.connect(self.verify)
        self.job = None
        for signal in (
            deck.playingChanged,
            deck.sourceChanged,
            deck.activeTracksChanged,
            deck.positionChanged,
        ):
            signal.connect(self.stop)

    def stop(self):
        self.timer.stop()
        if self.job:
            job, self.job = self.job, None
            job.kill()

    def arm(self):
        player = self.deck
        self.stop()
        if (
            not self.ffmpeg
            or player.isPlaying()
            or not player.source().isLocalFile()
            or player.activeVideoTrack() < 0
            or not player.videoSink()
        ):
            return
        self.target = player.position()
        self.timer.start(65)

    def verify(self):
        import re
        from PySide6.QtGui import QImage
        from PySide6.QtMultimedia import QVideoFrame

        player = self.deck
        sink = player.videoSink()
        if not sink or player.isPlaying() or player.position() != self.target:
            return
        old = sink.videoFrame()
        fps = player.metaData().value(QMediaMetaData.VideoFrameRate)
        if not old.isValid() or not fps or not 1 <= fps <= 240:
            return
        # Restrict retries to nearby forward overshoots on SDR material.
        ahead = old.startTime() / 1000 - self.target
        if not 1000 / fps < ahead < 500 or old.width() * old.height() > 3840 * 2160:
            return
        if old.surfaceFormat().colorTransfer().name in (
            "ColorTransfer_ST2084",
            "ColorTransfer_STD_B67",
        ):
            return
        start = max(0, self.target - 1000) / 1000
        target = self.target / 1000
        threshold = max(0, target - start - 0.95 / fps)
        job = self.job = QProcess(self)
        watchdog = QTimer(job)
        watchdog.setSingleShot(True)
        watchdog.timeout.connect(job.kill)

        def finish(code):
            watchdog.stop()
            job.deleteLater()
            if self.job is not job:
                return
            self.job = None
            if (
                code
                or player.isPlaying()
                or player.position() != self.target
                or player.videoSink() != sink
                or sink.videoFrame().startTime() != old.startTime()
            ):
                return
            stamp = re.search(
                rb"\[Parsed_showinfo_[^\]]+\]\s+n:\s*0\s+pts:\s*[-0-9]+\s+pts_time:([0-9.]+)\s",
                bytes(job.readAllStandardError()),
            )
            if not stamp:
                return
            actual = start + float(stamp[1])
            if abs(actual - target) > 1 / fps:
                return
            image = QImage.fromData(job.readAllStandardOutput(), "PNG")
            if image.isNull() or image.size() != old.size():
                return
            replacement = QVideoFrame(image)
            replacement.setStartTime(round(actual * 1e6))
            replacement.setEndTime(round((actual + 1 / fps) * 1e6))
            sink.setVideoFrame(replacement)

        job.finished.connect(finish)
        job.errorOccurred.connect(
            lambda error: finish(1) if error == QProcess.FailedToStart else None
        )
        watchdog.start(2000)
        job.start(
            self.ffmpeg,
            [
                "-nostdin",
                "-hide_banner",
                "-nostats",
                "-threads",
                "2",
                "-ss",
                str(start),
                "-protocol_whitelist",
                "file,pipe",
                "-i",
                player.source().toLocalFile(),
                "-map",
                f"0:v:{player.activeVideoTrack()}",
                "-filter_threads",
                "1",
                "-vf",
                f"select='gte(t,{threshold:.9f})',showinfo",
                "-frames:v",
                "1",
                "-threads",
                "1",
                "-c:v",
                "png",
                "-compression_level",
                "1",
                "-f",
                "image2pipe",
                "pipe:1",
            ],
        )
