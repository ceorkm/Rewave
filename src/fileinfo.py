# SPDX-License-Identifier: GPL-3.0-or-later
"""Read one local original on request. Never fetch external artwork or links."""
import json
import re
from base64 import b64encode
from pathlib import Path
from fractions import Fraction
from PySide6.QtCore import QObject, QProcess, QTimer, QUrl, Signal, Slot

FIELDS = (
    "format=duration,size:format_tags=title,artist,album,genre,date,year,"
    "director,cast,actors,rating,description,synopsis,show,episode_id,composer:"
    "stream=index,codec_type,codec_name,width,height,avg_frame_rate,channels,sample_rate,bits_per_raw_sample,bits_per_sample,"
    "color_transfer,color_primaries,pix_fmt:"
    "stream_disposition=attached_pic:stream_tags=language,title"
)
LIMIT = 256 * 1024


def clean(value):
    return " ".join(str(value or "").split())[:1024]


HDR = {"smpte2084": "HDR PQ", "arib-std-b67": "HDR HLG"}
FRAME_TRANSFER = {"ST2084": "HDR PQ", "STD_B67": "HDR HLG", "BT709": "BT.709",
                  "BT601": "BT.601", "Linear": "Linear", "Gamma22": "Gamma 2.2",
                  "Gamma28": "Gamma 2.8"}


def playback_rows(stream, frame, refresh):
    """Snapshot frame metadata without mapping pixels or attaching a video tap."""
    rows = []
    hdr = HDR.get(stream.get("color_transfer"))
    transfer = None
    if frame is not None and frame.isValid():
        fmt = frame.surfaceFormat()
        transfer = FRAME_TRANSFER.get(fmt.colorTransfer().name.removeprefix("ColorTransfer_"))
        storage = "Texture" if frame.handleType().name == "RhiTextureHandle" else "Memory"
        pixel = fmt.pixelFormat().name.removeprefix("Format_")
        rows.append(dict(label="Current frame", value="  ·  ".join(
            filter(None, [pixel, transfer, storage]))))
    if hdr or transfer in HDR.values():
        text = "HDR output unconfirmed"
        if hdr and transfer and transfer != hdr:
            text = "Frame differs from source  ·  " + text
        rows.append(dict(label="Display", value=text))
    if refresh and 1 <= refresh <= 2000:
        try:
            rate = float(Fraction(stream.get("avg_frame_rate", "0")))
        except (ValueError, ZeroDivisionError, TypeError, OverflowError):
            rate = 0
        summary = f"{refresh:.2f}".rstrip("0").rstrip(".") + " Hz"
        if refresh + 0.5 < rate < 10000:
            summary += "  ·  Below source frame rate"
        rows.append(dict(label="Refresh rate", value=summary))
    return rows


def describe(path, data):
    fmt = data.get("format", {})
    tags = {k.lower(): clean(v) for k, v in fmt.get("tags", {}).items()}
    rows = []

    def add(label, value):
        if value:
            rows.append(dict(label=label, value=value))

    title = tags.get("title") or path.stem
    summary = [
        path.suffix[1:].upper(),
        (tags.get("date") or tags.get("year", ""))[:4],
        tags.get("genre"),
    ]
    try:
        seconds = int(float(fmt["duration"]))
        if seconds > 0:
            hours, rem = divmod(seconds, 3600)
            summary.append(
                (f"{hours}h " if hours else "")
                + (f"{rem//60}m" if seconds >= 60 else f"{rem}s")
            )
    except (KeyError, ValueError, OverflowError, TypeError):
        pass
    for key in ("show", "episode_id", "artist", "album", "composer", "director"):
        add("Episode" if key == "episode_id" else key.title(), tags.get(key))
    add("Cast", tags.get("cast") or tags.get("actors"))
    add("Rating", tags.get("rating"))
    add("About", tags.get("synopsis") or tags.get("description"))
    for s in data.get("streams", [])[:64]:
        kind = s.get("codec_type")
        if s.get("disposition", {}).get("attached_pic") or kind not in (
            "video",
            "audio",
            "subtitle",
        ):
            continue
        parts = [clean(s.get("codec_name")).upper()]
        if kind == "video":
            if s.get("width") and s.get("height"):
                parts.append(f"{s['width']} × {s['height']}")
            try:
                fps = float(Fraction(s.get("avg_frame_rate", "0")))
                if 0 < fps < 10000:
                    parts.append(f"{fps:.3f}".rstrip("0").rstrip(".") + " fps")
            except (ValueError, ZeroDivisionError, TypeError, OverflowError):
                pass
            transfer = s.get("color_transfer")
            if transfer in HDR:
                parts.append(HDR[transfer])
            primaries = {"bt2020":"BT.2020", "bt709":"BT.709", "smpte432":"Display P3"}.get(s.get("color_primaries"))
            if primaries:
                parts.append(primaries)
            depth = clean(s.get("bits_per_raw_sample"))
            if depth in ("", "0", "N/A"):
                match = re.search(r"p0?(10|12|14|16)(?:le|be)$", clean(s.get("pix_fmt")))
                depth = match[1] if match else ""
            if depth in ("8","10","12","14","16"):
                parts.append(depth + "-bit")
        if kind == "audio":
            n = s.get("channels")
            if n:
                parts.append({1: "Mono", 2: "Stereo"}.get(n, f"{n} channels"))
            rate = clean(s.get("sample_rate"))
            if rate.isdigit() and len(rate) < 8:
                if parts[0].startswith("DSD_"):
                    parts.append(f"DSD · {int(rate)*8/1000000:g} MHz")
                else:
                    parts.append(f"{int(rate)/1000:g} kHz")
            depth = clean(s.get("bits_per_raw_sample") or s.get("bits_per_sample"))
            if depth.isdigit() and len(depth) <= 2 and 1 <= int(depth) <= 64:
                parts.append(f"{depth}-bit")
        st = s.get("tags", {})
        lang = clean(st.get("language"))
        if lang and lang != "und":
            parts.append(lang.upper())
        if st.get("title"):
            parts.append(clean(st["title"]))
        if kind in ("audio", "video") and type(s.get("index")) is int and s["index"] >= 0:
            rows.append(dict(label=kind.title(), value="  ·  ".join(filter(None, parts)) or "Unknown codec",
                             stream=s["index"]))
        else:
            add(kind.title(), "  ·  ".join(filter(None, parts)))
    add("File", path.name)
    size = clean(fmt.get("size"))
    if size.isdigit() and len(size) < 22:
        n = int(size)
        add(
            "Size",
            f"{n/1e9:.2f} GB"
            if n >= 1e9
            else f"{n/1e6:.2f} MB"
            if n >= 1e6
            else f"{n/1000:.1f} KB",
        )
    return dict(title=title, summary="  ·  ".join(filter(None, summary)), rows=rows)


class FileDetails(QObject):
    ready = Signal("QVariantMap")
    checked = Signal("QVariantList")

    def __init__(self, exe, deck=None, view=None):
        super().__init__()
        self.deck = deck
        self.view = view
        self.exe = exe
        self.job = None

    @Slot()
    def cancel(self):
        old, self.job = self.job, None
        if old:
            old.kill()

    @Slot(QUrl, bool)
    def read(self, url, need_art=True):
        self.cancel()
        if not url.isLocalFile():
            self.ready.emit(dict(title="Choose a local file", rows=[]))
            return
        path = Path(url.toLocalFile())
        program = self.exe("ffprobe")
        if not program or not path.is_file():
            self.ready.emit(describe(path, {}))
            return

        def parsed(raw):
            try:
                data = json.loads(raw)
                result = describe(path, data)
                if self.deck and self.deck.source() == url and self.deck.hasVideo():
                    videos = [s for s in data.get("streams", [])[:64] if s.get("codec_type") == "video"
                              and not s.get("disposition", {}).get("attached_pic")]
                    index = self.deck.activeVideoTrack()
                    if 0 <= index < len(videos):
                        sink = self.deck.videoSink()
                        screen = self.view.screen() if self.view and self.view.isVisible() else None
                        result["rows"].extend(playback_rows(videos[index],
                            sink.videoFrame() if sink else None, screen.refreshRate() if screen else None))
                if need_art:
                    for track in data.get("streams", [])[:64]:
                        if (
                            track.get("disposition", {}).get("attached_pic")
                            and track.get("codec_name") in ("mjpeg", "png")
                            and 0
                            < track.get("width", 0) * track.get("height", 0)
                            <= 16000000
                            and isinstance(track.get("index"), int)
                            and self.exe("ffmpeg")
                        ):
                            self.thumbnail(path, track["index"], result)
                            return
            except (ValueError, TypeError, AttributeError, RecursionError):
                result = describe(path, {})
            self.ready.emit(result)

        self.run(program, ["-show_entries", FIELDS, "-of", "json", str(path)], parsed)

    @Slot(QUrl, "QVariantList")
    def checkStreams(self, url, rows):
        """Sample each local stream in isolation. No playback or encoding."""
        self.cancel()
        program = self.exe("ffprobe")
        path = Path(url.toLocalFile())
        pending = [row for row in rows[:96] if isinstance(row, dict) and
                   type(row.get("stream")) is int and 0 <= row["stream"] < 65536]
        if not program or not url.isLocalFile() or not path.is_file() or not pending:
            self.checked.emit([])
            return

        def sample():
            if not pending:
                self.checked.emit(rows)
                return
            row = pending.pop(0)
            index = row["stream"]

            def finish(raw):
                try:
                    stream = json.loads(raw)["streams"][0]
                    decoded = stream["index"] == index and int(stream["nb_read_frames"]) > 0
                except (ValueError, TypeError, IndexError, KeyError, RecursionError):
                    decoded = False
                status = "Sample decoded" if decoded else "No sample decoded"
                row["value"] += f"  ·  #{index} {status}"
                sample()

            self.run(program, [
                "-threads", "1", "-select_streams", str(index), "-read_intervals", "%+1",
                "-count_frames", "-show_entries", "stream=index,nb_read_frames",
                "-of", "json", str(path),
            ], finish)

        sample()

    def thumbnail(self, path, index, result):
        def image(raw):
            if raw.startswith(b"\xff\xd8") and raw.endswith(b"\xff\xd9"):
                result["art"] = "data:image/jpeg;base64," + b64encode(raw).decode(
                    "ascii"
                )
            self.ready.emit(result)

        self.run(
            self.exe("ffmpeg"),
            [
                "-nostdin",
                "-threads",
                "1",
                "-i",
                str(path),
                "-map",
                f"0:{index}",
                "-frames:v",
                "1",
                "-vf",
                "scale=200:264:force_original_aspect_ratio=decrease",
                "-threads",
                "1",
                "-c:v",
                "mjpeg",
                "-f",
                "image2pipe",
                "pipe:1",
            ],
            image,
        )

    def run(self, program, args, callback):
        job = self.job = QProcess(self)
        job.setStandardErrorFile(QProcess.nullDevice())
        timer = QTimer(job)
        timer.setSingleShot(True)
        timer.timeout.connect(job.kill)

        def limit():
            if job.bytesAvailable() > LIMIT:
                job.kill()

        def done(code):
            timer.stop()
            job.deleteLater()
            if job is not self.job:
                return
            self.job = None
            raw = bytes(job.read(LIMIT + 1))
            callback(raw if not code and len(raw) <= LIMIT else b"")

        job.readyReadStandardOutput.connect(limit)
        job.finished.connect(done)
        job.errorOccurred.connect(
            lambda e: done(1) if e == QProcess.FailedToStart else None
        )
        timer.start(6000)
        job.start(program, ["-v", "error", "-protocol_whitelist", "file,pipe", *args])

    def shutdown(self):
        self.cancel()
        for job in self.findChildren(QProcess):
            if job.state() != QProcess.NotRunning:
                job.kill()
                job.waitForFinished(1000)
