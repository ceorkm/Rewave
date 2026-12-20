# SPDX-License-Identifier: GPL-3.0-or-later
"""A bounded rolling envelope from the active deck's decoded buffers."""
from math import sqrt, isfinite
from array import array
import sys
from PySide6.QtCore import QObject, Signal, Slot, QTimer, QProcess, QUrl
from PySide6.QtMultimedia import QAudioBufferOutput, QAudioFormat

FORMATS = {
    QAudioFormat.UInt8: ("B", 128, 128),
    QAudioFormat.Int16: ("h", 0, 32768),
    QAudioFormat.Int32: ("i", 0, 2147483648),
    QAudioFormat.Float: ("f", 0, 1),
}


def peak(buf):
    spec = FORMATS.get(buf.format().sampleFormat())
    if not spec or not buf.sampleCount():
        return 0.0
    code, zero, scale = spec
    samples = buf.constData().cast(code)
    # Keep a bounded sample across the buffer, including every channel.
    channels = max(1, buf.format().channelCount())
    step = max(1, buf.frameCount() // 128) * channels
    top = 0
    for i in range(channels):
        lane = samples[i::step]
        if len(lane):
            top = max(top, max(lane) - zero, zero - min(lane))
    return min(1.0, top / scale) if isfinite(top) else 0.0


def cue_peaks(data):
    samples = array("h", data)
    if sys.byteorder != "little":
        samples.byteswap()
    n = len(samples)
    bins = min(n, 150)
    peaks = []
    for i in range(bins):
        span = samples[i*n//bins:(i+1)*n//bins]
        peaks.append(sqrt(max(-min(span), max(span))/32768))
    return peaks


def suggest_edges(peaks, left, right, start, end):
    """Find nearby sustained activity with quiet margins on both sides."""
    if not (10 <= len(peaks) <= 150 and 0 <= left <= start < end <= right
            and right-left <= 12001):
        return []
    step = (right-left) / len(peaks)
    ordered = sorted(peaks)
    floor = ordered[len(peaks)//10]
    high = ordered[-max(3, len(peaks)//20)]
    if high < max(.09, floor * 1.8):
        return []
    threshold = floor + .32 * (high-floor)
    # Ignore brief clicks and bridge short gaps between syllables.
    runs = []
    index = 0
    while index < len(peaks):
        if peaks[index] < threshold:
            index += 1
            continue
        first = index
        while index < len(peaks) and peaks[index] >= threshold:
            index += 1
        if index-first < 2 or (index-first)*step < 55:
            continue
        if runs and (first-runs[-1][1])*step <= 180:
            runs[-1][1] = index
        else:
            runs.append([first, index])
    candidates = []
    for first, last in runs:
        if first * step < 80 or (len(peaks)-last)*step < 80:
            continue
        a, b = round(left + first*step), round(left + last*step)
        if b-a < 160 or max(abs(a-start), abs(b-end)) > 650:
            continue
        if min(end,b)-max(start,a) < .4 * min(end-start,b-a):
            continue
        candidates.append((abs(a-start)+abs(b-end), a, b))
    candidates.sort()
    if not candidates or (len(candidates)>1 and candidates[1][0]-candidates[0][0] < 150):
        return []
    return list(candidates[0][1:])


class Waveform(QObject):
    updated = Signal("QVariantList")
    inspected = Signal("QVariantList")

    cueReady = Signal("QVariantList", float, float)

    def __init__(self, deck, ffmpeg=None):
        super().__init__()
        self.deck = deck
        self.ffmpeg = ffmpeg
        self.preview = None
        deck.sourceChanged.connect(self.invalidateCue)
        deck.activeTracksChanged.connect(self.invalidateCue)
        self.tap = QAudioBufferOutput(self)
        self.tap.audioBufferReceived.connect(self.consume)
        self.active = False
        self.inspecting = False
        self._consumers = {}
        self.timeout = QTimer(self)
        self.timeout.setSingleShot(True)
        self.timeout.timeout.connect(self.stopInspection)
        deck.sourceChanged.connect(self.stopInspection)
        self.reset()
        deck.sourceChanged.connect(self.reset)

    @Slot("QVariantList", float, float, float, float, result="QVariantList")
    def suggestEdges(self, peaks, left, right, start, end):
        return suggest_edges(peaks, left, right, start, end)

    cueInvalidated = Signal()

    @Slot()
    def invalidateCue(self):
        self.cancelCue()
        self.cueInvalidated.emit()

    @Slot()
    def cancelCue(self):
        old, self.preview = self.preview, None
        if old:
            old.kill()

    @Slot(QUrl, float, float)
    def cue(self, url, start, end):
        self.cancelCue()
        track = self.deck.activeAudioTrack()
        duration = self.deck.duration()
        if (not self.ffmpeg or not url.isLocalFile() or url.authority() or track < 0
                or not 0 <= start < end <= duration or end-start > 12000):
            self.cueReady.emit([], 0, 0)
            return
        left = max(0, start-min(1500, (12000-(end-start))/2))
        right = min(duration, end+1500, left+12000)
        job = self.preview = QProcess(self)
        job.setStandardErrorFile(QProcess.nullDevice())
        timeout = QTimer(job)
        timeout.setSingleShot(True)
        timeout.timeout.connect(job.kill)

        def done(code, *_):
            timeout.stop()
            job.deleteLater()
            if job is not self.preview:
                return
            self.preview = None
            data = bytes(job.read(192001))
            if code or len(data) % 2 or not 0 < len(data) <= 192000:
                self.cueReady.emit([], 0, 0)
                return
            self.cueReady.emit(cue_peaks(data), left, min(duration, left + len(data)/16))

        job.finished.connect(done)
        job.errorOccurred.connect(lambda e: done(1) if e == QProcess.FailedToStart else None)
        timeout.start(6000)
        job.start(self.ffmpeg, [
            "-nostdin", "-v", "error", "-threads", "1", "-protocol_whitelist", "file,pipe",
            "-ss", f"{left/1000:.6f}", "-i", url.toLocalFile(), "-t", f"{(right-left)/1000:.6f}",
            "-map", f"0:a:{track}", "-vn", "-sn", "-ac", "1", "-ar", "8000",
            "-af", "aresample=8000:first_pts=0", "-f", "s16le", "pipe:1"
        ])

    def shutdown(self):
        self.cancelCue()
        for job in self.findChildren(QProcess):
            if job.state() != QProcess.NotRunning:
                job.kill()
                job.waitForFinished(1000)

    @Slot()
    def reset(self):
        self.history = [0.0] * 36
        self.elapsed = self.high = 0
        self.last = None
        if self.active:
            self.updated.emit(self.history)

    def _syncTap(self):
        want = self.active or self.inspecting or bool(self._consumers)
        current = self.deck.audioBufferOutput()
        if want and current is not self.tap:
            self.deck.setAudioBufferOutput(self.tap)
        elif not want and current is self.tap:
            self.deck.setAudioBufferOutput(None)

    def setConsumer(self, key, callback):
        if callback is None:
            self._consumers.pop(key, None)
        else:
            self._consumers[key] = callback
        self._syncTap()

    @Slot(bool)
    def enable(self, on):
        if self.active == on:
            return
        self.active = on
        self._syncTap()
        self.reset()

    @Slot()
    def inspect(self):
        if not self.deck.hasAudio():
            return
        device = self.deck.audioOutput().device()
        if not device.isNull():
            rate = device.preferredFormat().sampleRate()
            self.inspected.emit(
                [
                    dict(
                        label="Output",
                        value=f"{device.description()}  ·  {rate/1000:g} kHz preferred",
                    )
                ]
            )
        if not self.deck.isPlaying():
            return
        self.inspecting = True
        self.timeout.start(2000)
        self._syncTap()

    @Slot()
    def stopInspection(self):
        self.timeout.stop()
        self.inspecting = False
        self._syncTap()

    def consume(self, buf):
        if self._consumers:
            for callback in tuple(self._consumers.values()):
                callback(buf)
        if self.inspecting and buf.isValid() and buf.frameCount():
            fmt = buf.format()
            sample = {
                QAudioFormat.UInt8: "8-bit",
                QAudioFormat.Int16: "16-bit",
                QAudioFormat.Int32: "32-bit",
                QAudioFormat.Float: "32-bit float",
            }.get(fmt.sampleFormat(), "")
            self.inspecting = False
            self.timeout.start(0)
            self.inspected.emit(
                [
                    dict(
                        label="Decoded",
                        value=f"PCM  ·  {fmt.sampleRate()/1000:g} kHz  ·  {sample}  ·  {fmt.channelCount()} ch",
                    )
                ]
            )
        if not self.active or not self.deck.isPlaying() or not buf.isValid():
            return
        start = buf.startTime()
        if start >= 0 and self.last is not None and abs(start - self.last) > 120000:
            self.reset()
        self.last = start + buf.duration() if start >= 0 else None
        self.high = max(self.high, peak(buf))
        self.elapsed += buf.duration()
        if self.elapsed >= 50000:
            self.elapsed %= 50000
            self.history = [sqrt(self.high)] + self.history[:-1]
            self.high = 0
            self.updated.emit(self.history)
