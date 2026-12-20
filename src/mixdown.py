# SPDX-License-Identifier: GPL-3.0-or-later
"""Bounded, selected-track mixes. No decoding until an explicit save."""
import json, math, re
from pathlib import Path
from PySide6.QtCore import QObject, Slot, Signal, QProcess, QTimer, QUrl, QLocale


def seconds(value):
    if type(value) not in (int, float) or not math.isfinite(value):
        raise ValueError("Enter a number")
    return round(value, 3)


def graph(settings, duration, video, original, mix):
    duration = seconds(duration)
    if duration <= 0 or video < 0 or (mix and original < 0):
        raise ValueError("Choose a video with sound" if mix else "Choose a video")
    index = settings.get("track", 0)
    if type(index) != int or index < 0:
        raise ValueError("Choose an audio track")
    language = settings.get("language", "und")
    if not re.fullmatch("[a-z]{3}", language):
        raise ValueError("Choose a language")
    delay = seconds(settings.get("delay", 0))
    if not -86400 <= delay < min(duration, 86401):
        raise ValueError("Move the track inside the video")

    def layer(tag, name, level_default, shift, length):
        level = seconds(settings.get(name + "Level", level_default))
        start = seconds(settings.get(name + "In", 0))
        end = seconds(settings.get(name + "Out", 0))
        if not 0 <= level <= 100 or not 0 <= start <= 3600 or not 0 <= end <= 3600:
            raise ValueError("Check levels and fades")
        trim = max(0, -shift)
        available = round(min(length - trim, duration - max(0, shift)), 3)
        if available <= 0:
            raise ValueError("Move the track inside the video")
        if start + end > available + 0.0001:
            raise ValueError("Shorten the fades")
        chain = [
            "aresample=48000",
            "aformat=sample_fmts=fltp:channel_layouts=stereo",
            "asetpts=PTS-STARTPTS",
            f"atrim=start={trim}:duration={available}",
            "asetpts=PTS-STARTPTS",
            f"volume={level/100:.5f}",
        ]
        if start:
            chain.append(f"afade=t=in:st=0:d={start}")
        if end:
            chain.append(f"afade=t=out:st={available-end:.3f}:d={end}")
        if shift > 2:
            # Avoid allocating a delay line proportional to a long offset.
            return (
                f"anullsrc=cl=stereo:r=48000:d={shift}[lead];"
                + f"[{tag}]"
                + ",".join(chain)
                + f"[segment];[lead][segment]concat=n=2:v=0:a=1[{name}]"
            )
        if shift > 0:
            chain.append(f"adelay={round(shift*1000)}:all=1")
        return f"[{tag}]" + ",".join(chain) + f"[{name}]"

    length = seconds(settings.get("length", duration + max(0, -delay)))
    chains = [layer(f"1:a:{index}", "added", 50 if mix else 100, delay, length)]
    if mix:
        chains.append(layer(f"0:a:{original}", "source", 50, 0, duration))
        chains.append(
            f"[source]apad=whole_dur={duration},atrim=duration={duration}[source_pad];"
            "[source_pad][added]amix=inputs=2:normalize=0:duration=first,"
            f"alimiter=limit=0.98:level=false:latency=1,apad=whole_dur={duration},atrim=duration={duration}[out]"
        )
    else:
        chains.append(
            f"[added]apad=whole_dur={duration},atrim=duration={duration}[out]"
        )
    return [
        "-filter_complex_threads",
        "2",
        "-filter_complex",
        ";".join(chains),
        "-map",
        f"0:v:{video}",
        "-map",
        "[out]",
        "-metadata:s:a:0",
        f"language={language}",
        "-t",
        str(duration),
    ]


class Mixdown(QObject):
    ready = Signal("QVariantList")
    failed = Signal(str)

    def __init__(self, desk, deck, exe):
        super().__init__(desk)
        self.desk = desk
        self.deck = deck
        self.exe = exe
        self.job = None
        self.tracks = []
        deck.sourceChanged.connect(self.cancel)

    @Slot()
    def cancel(self):
        self.tracks = []
        self.file = None
        if self.job:
            job, self.job = self.job, None
            job.kill()

    @Slot(QUrl)
    def inspect(self, url):
        self.cancel()
        if not url.isLocalFile() or not self.exe("ffprobe"):
            self.failed.emit("Choose a local audio file and install ffprobe")
            return
        self.file = Path(url.toLocalFile())
        proc = self.job = QProcess(self)
        timeout = QTimer(proc)
        timeout.setSingleShot(True)
        timeout.timeout.connect(proc.kill)
        timeout.start(10000)
        proc.setStandardErrorFile(QProcess.nullDevice())

        def finish(code):
            timeout.stop()
            proc.deleteLater()
            if proc is not self.job:
                return
            self.job = None
            try:
                if code:
                    raise ValueError
                data = json.loads(bytes(proc.readAllStandardOutput()))
                rows = []
                for i, item in enumerate(data["streams"][:128]):
                    tags = item.get("tags", {})
                    lang = tags.get("language", "und").lower()
                    if not re.fullmatch("[a-z]{3}", lang):
                        lang = "und"
                    name = (
                        QLocale.languageToString(QLocale.codeToLanguage(lang))
                        if lang != "und"
                        else ""
                    )
                    label = (
                        " · ".join(
                            dict.fromkeys(
                                filter(None, [name, tags.get("title", "")[:80]])
                            )
                        )
                        or self.file.name
                    )
                    length = seconds(
                        float(item.get("duration", data["format"].get("duration", 0)))
                    )
                    if length > 0:
                        rows.append(
                            dict(track=i, label=label, language=lang, length=length)
                        )
                if not rows:
                    raise ValueError
                self.tracks = rows
                self.ready.emit(rows)
            except (ValueError, TypeError, KeyError, OverflowError):
                self.failed.emit("Choose a file with a timed audio track")

        proc.finished.connect(finish)
        proc.errorOccurred.connect(
            lambda err: finish(1) if err == QProcess.FailedToStart else None
        )
        proc.start(
            self.exe("ffprobe"),
            [
                "-v",
                "error",
                "-protocol_whitelist",
                "file,pipe",
                "-select_streams",
                "a",
                "-show_entries",
                "stream=duration:stream_tags=language,title:format=duration",
                "-of",
                "json",
                str(self.file),
            ],
        )

    @Slot(bool, int, "QVariantMap", result=bool)
    def save(self, mix, index, values):
        if not 0 <= index < len(self.tracks) or self.desk.job:
            self.failed.emit("Choose a track and finish any active export")
            return False
        settings = dict(values)
        settings.update(self.tracks[index])
        settings["file"] = QUrl.fromLocalFile(str(self.file)).toString()
        try:
            graph(
                settings,
                self.deck.duration() / 1000,
                self.deck.activeVideoTrack(),
                self.deck.activeAudioTrack(),
                mix,
            )
        except ValueError as exc:
            self.failed.emit(str(exc))
            return False
        self.desk.save(
            "Mix" if mix else "Replace",
            0,
            self.deck.duration(),
            0,
            0,
            1,
            1,
            sound_plan=settings,
        )
        if not self.desk.job:
            self.failed.emit("Couldn’t start the export")
            return False
        return True

    def shutdown(self):
        job = self.job
        self.cancel()
        if job:
            job.waitForFinished(1000)
