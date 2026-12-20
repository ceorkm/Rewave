# SPDX-License-Identifier: GPL-3.0-or-later
"""Opt-in continuous listening copy. No parallel playback decoders."""
import shutil, uuid
from mutagen.flac import FLAC
from mutagen import MutagenError
from pathlib import Path
from PySide6.QtCore import QObject, QProcess, QTimer, Signal, Slot, QUrl


def binary(name):
    from tools_bin import find_tool
    return find_tool(name) or ""


def mix(paths, fade):
    if not 2 <= len(paths) <= 24 or fade not in (0, 1, 3, 5):
        raise ValueError
    args = ["-nostdin", "-v", "error", "-filter_complex_threads", "1"]
    chain = []
    for i, p in enumerate(paths):
        args += ["-threads", "1", "-protocol_whitelist", "file,pipe", "-i", str(p)]
        chain.append(
            f"[{i}:a:0]aresample=48000,aformat=sample_fmts=fltp:channel_layouts=stereo,asetpts=N/SR/TB[a{i}]"
        )
    for i in range(1, len(paths)):
        fx = f"acrossfade=d={fade}" if fade else "concat=n=2:v=0:a=1"
        chain.append(f"[{'m' if i>1 else 'a'}{i-1}][a{i}]{fx}[m{i}]")
    return args + [
        "-filter_complex",
        ";".join(chain),
        "-map",
        f"[m{len(paths)-1}]",
        "-threads",
        "1",
        "-c:a",
        "flac",
        "-n",
    ]


class Continuous(QObject):
    message = Signal(str, bool)
    ready = Signal(QUrl)

    def __init__(self, desk):
        super().__init__()
        self.desk = desk
        self.job = None
        self.file = None

    @Slot("QStringList", int)
    def prepare(self, urls, fade):
        self.cancel()
        if not all(QUrl(u).isLocalFile() for u in urls):
            return self.message.emit("Choose local songs", False)
        paths = [Path(QUrl(u).toLocalFile()) for u in urls]
        if not all(p.is_file() for p in paths):
            return self.message.emit("Choose local songs", False)
        probe_bin = binary("ffprobe")
        if not probe_bin or not binary("ffmpeg"):
            return self.message.emit("Install FFmpeg and FFprobe to prepare a mix", False)
        try:
            args = mix(paths, fade)
        except ValueError:
            return self.message.emit("Choose 2 to 24 songs", False)
        self.message.emit("Checking track lengths…", True)
        p = self.job = QProcess(self)
        p.setStandardErrorFile(QProcess.nullDevice())
        timer = QTimer(p)
        timer.setSingleShot(True)
        timer.timeout.connect(p.kill)
        durations = []

        def probe():
            timer.start(10000)
            p.start(
                probe_bin,
                [
                    "-v",
                    "error",
                    "-protocol_whitelist",
                    "file,pipe",
                    "-show_entries",
                    "format=duration",
                    "-of",
                    "csv=p=0",
                    str(paths[len(durations)]),
                ],
            )

        def measured(code):
            timer.stop()
            if self.job is not p:
                p.deleteLater()
                return
            try:
                duration = float(bytes(p.readAllStandardOutput()))
            except ValueError:
                duration = 0
            if (
                code
                or not fade < duration <= 14400
                or sum(durations) + duration > 14400
            ):
                p.deleteLater()
                self.job = None
                self.message.emit(
                    "Use a shorter fade or check track lengths (4 h limit).", False
                )
                return
            durations.append(duration)
            if len(durations) < len(paths):
                probe()
                return
            p.deleteLater()
            self.render(args, sum(durations) - fade * (len(paths) - 1))

        p.finished.connect(measured)
        p.errorOccurred.connect(
            lambda err: measured(1) if err == QProcess.FailedToStart else None
        )
        probe()

    def render(self, args, expected):
        ffmpeg_bin = binary("ffmpeg")
        if not ffmpeg_bin:
            self.job = None
            return self.message.emit("Install FFmpeg and FFprobe to prepare a mix", False)
        dest = Path(self.desk.temp.name) / (uuid.uuid4().hex + ".mix")
        p = self.job = QProcess(self)
        p.setStandardErrorFile(QProcess.nullDevice())
        timer = QTimer(p)
        timer.setSingleShot(True)
        timer.timeout.connect(p.kill)

        def done(code):
            timer.stop()
            p.deleteLater()
            try:
                length = FLAC(dest).info.length
            except (OSError, MutagenError, ValueError):
                length = 0
            if p is not self.job or code or length <= 0 or abs(length - expected) > 0.5:
                dest.unlink(missing_ok=True)
                if p is self.job:
                    self.job = None
                    self.message.emit("Could not prepare these tracks", False)
                return
            self.file = dest
            self.job = None
            self.message.emit("Continuous mix ready", False)
            self.ready.emit(QUrl.fromLocalFile(str(dest)))

        p.finished.connect(done)
        p.errorOccurred.connect(
            lambda e: done(1) if e == QProcess.FailedToStart else None
        )
        self.message.emit("Preparing a temporary mix…", True)
        timer.start(max(120000, min(600000, round(expected * 100))))
        p.start(
            ffmpeg_bin,
            args + ["-f", "flac", str(dest)],
        )

    @Slot()
    def cancel(self):
        if self.job:
            p, self.job = self.job, None
            p.kill()
        if self.file:
            try:
                self.file.unlink(missing_ok=True)
            except OSError:
                pass
            self.file = None
        self.message.emit("", False)

    def shutdown(self):
        self.cancel()
        for p in self.findChildren(QProcess):
            if p.state() != QProcess.NotRunning:
                p.waitForFinished(2000)
