# SPDX-License-Identifier: GPL-3.0-or-later
"""Extract original album artwork across audio formats and render fallback tiles."""
import base64
import struct
import subprocess
import threading
import uuid
from pathlib import Path
import mutagen
from mutagen.flac import Picture
from PySide6.QtCore import (
    QBuffer,
    QIODevice,
    QObject,
    QPointF,
    QRectF,
    QSize,
    Qt,
    QThreadPool,
    QUrl,
    Signal,
    Slot,
)
from PySide6.QtGui import (
    QColor,
    QImage,
    QImageReader,
    QLinearGradient,
    QPainter,
    QPainterPath,
    QPen,
)
from PySide6.QtQuick import QQuickImageProvider
from tools_bin import find_tool

_IMAGE_EXTS = (".jpg", ".jpeg", ".png", ".webp")
_DECODE_FORMATS = (b"png", b"jpeg", b"webp", b"bmp", b"gif", b"tiff")
_FOLDER_STEMS = (
    "cover",
    "folder",
    "front",
    "album",
    "artwork",
    "albumart",
    "albumartlarge",
    "albumartsmall",
    "front_cover",
    "cover_art",
    "thumb",
)
_MAX_ART_BYTES = 24 * 1024 * 1024
_MAX_ART_PIXELS = 36_000_000


class Covers(QQuickImageProvider):
    """Minimal dark frosted placeholder tile used only when a track has no cover art."""

    def __init__(self, source=None):
        super().__init__(QQuickImageProvider.Image)
        self.source = str(source) if source else ""

    def requestImage(self, key, size, requested):
        if key not in ("0", "1", "2", "3"):
            return QImage()
        want = requested.width() if requested.width() > 0 else requested.height()
        side = max(32, min(1024, want)) if want > 0 else 512
        size.setWidth(side)
        size.setHeight(side)
        output = QImage(QSize(side, side), QImage.Format_ARGB32_Premultiplied)
        output.fill(0)
        painter = QPainter(output)
        try:
            painter.setRenderHints(
                QPainter.Antialiasing | QPainter.SmoothPixmapTransform
            )
            bounds = QRectF(0, 0, side, side)
            radius = min(30.0, side * 0.14)
            clip = QPainterPath()
            clip.addRoundedRect(bounds, radius, radius)
            painter.setClipPath(clip)

            grad = QLinearGradient(0, 0, side, side)
            grad.setColorAt(0.0, QColor("#25232c"))
            grad.setColorAt(0.55, QColor("#18171d"))
            grad.setColorAt(1.0, QColor("#111015"))
            painter.fillRect(bounds, grad)

            # Subtle inner hairline border
            border_pen = QPen(QColor(255, 255, 255, 28))
            border_pen.setWidthF(max(1.0, side * 0.004))
            painter.setPen(border_pen)
            painter.setBrush(Qt.NoBrush)
            painter.drawRoundedRect(bounds.adjusted(0.75, 0.75, -0.75, -0.75), radius, radius)

            # Centered minimalist vector musical note (drawn opaque onto temp layer so zero overlap seams)
            note_layer = QImage(QSize(side, side), QImage.Format_ARGB32_Premultiplied)
            note_layer.fill(0)
            np = QPainter(note_layer)
            try:
                np.setRenderHints(QPainter.Antialiasing | QPainter.SmoothPixmapTransform)
                s = side * 0.34
                cx = side * 0.5
                cy = side * 0.5
                stem_w = max(2.0, side * 0.036)
                white = QColor("#ffffff")
                pen = QPen(white, stem_w, Qt.SolidLine, Qt.RoundCap, Qt.RoundJoin)
                np.setPen(pen)
                np.setBrush(Qt.NoBrush)

                left_x = cx - s * 0.20
                right_x = cx + s * 0.32
                top_left_y = cy - s * 0.32
                top_right_y = cy - s * 0.42
                bot_left_y = cy + s * 0.28
                bot_right_y = cy + s * 0.18

                path = QPainterPath()
                path.moveTo(left_x, bot_left_y)
                path.lineTo(left_x, top_left_y)
                path.lineTo(right_x, top_right_y)
                path.lineTo(right_x, bot_right_y)
                np.drawPath(path)

                np.setPen(Qt.NoPen)
                np.setBrush(white)
                rx = s * 0.165
                ry = s * 0.125
                np.drawEllipse(QPointF(left_x - rx * 0.55, bot_left_y + ry * 0.15), rx, ry)
                np.drawEllipse(QPointF(right_x - rx * 0.55, bot_right_y + ry * 0.15), rx, ry)
            finally:
                np.end()
            painter.save()
            painter.setOpacity(0.42)
            painter.drawImage(0, 0, note_layer)
            painter.restore()
        finally:
            painter.end()
        return output


def _parse_asf_picture(raw):
    """Extract raw image bytes from an ASF WM/Picture binary payload."""
    if not isinstance(raw, (bytes, bytearray)) or len(raw) < 10:
        return None
    pic_type, data_len = struct.unpack_from("<BI", raw, 0)
    pos = 5
    # Skip null-terminated UTF-16LE MIME type and description strings
    for _ in range(2):
        while pos + 1 < len(raw):
            if raw[pos] == 0 and raw[pos + 1] == 0:
                pos += 2
                break
            pos += 2
        else:
            return None
    if pos + data_len <= len(raw) and data_len > 0:
        return pic_type, bytes(raw[pos : pos + data_len])
    if pos < len(raw):
        return pic_type, bytes(raw[pos:])
    return None


def _ffmpeg_embedded(path):
    """Fallback cover extraction via bundled ffmpeg for MKA, WebM, CAF, etc."""
    ffmpeg = find_tool("ffmpeg")
    if not ffmpeg:
        return None
    try:
        res = subprocess.run(
            [
                ffmpeg,
                "-nostdin",
                "-v",
                "error",
                "-protocol_whitelist",
                "file,pipe",
                "-i",
                str(path),
                "-an",
                "-sn",
                "-map",
                "0:v:0",
                "-frames:v",
                "1",
                "-f",
                "image2pipe",
                "-vcodec",
                "mjpeg",
                "pipe:1",
            ],
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=4,
        )
        if res.returncode == 0 and 0 < len(res.stdout) <= _MAX_ART_BYTES:
            return res.stdout
    except (OSError, subprocess.SubprocessError):
        pass
    return None


def _ffmpeg_decode_bytes(raw, side):
    """Transcode exotic embedded image bytes (e.g., AVIF/HEIC) to JPEG via bundled ffmpeg."""
    ffmpeg = find_tool("ffmpeg")
    if not ffmpeg:
        return QImage()
    try:
        res = subprocess.run(
            [
                ffmpeg,
                "-nostdin",
                "-v",
                "error",
                "-f",
                "image2pipe",
                "-i",
                "pipe:0",
                "-frames:v",
                "1",
                "-vf",
                f"scale='min({side},iw)':'min({side},ih)':force_original_aspect_ratio=decrease",
                "-f",
                "image2pipe",
                "-vcodec",
                "mjpeg",
                "pipe:1",
            ],
            input=raw,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=4,
        )
        if res.returncode == 0 and res.stdout:
            img = QImage()
            if img.loadFromData(res.stdout, "JPEG"):
                return img
    except (OSError, subprocess.SubprocessError):
        pass
    return QImage()


# Only inspect files requested by visible player, queue, and recent items.
def embedded(path):
    try:
        song = mutagen.File(path)
        if song is not None:
            # 1. FLAC / OggFLAC native pictures
            frames = getattr(song, "pictures", None)
            tags = getattr(song, "tags", None)
            if frames:
                return next((pic.data for pic in frames if getattr(pic, "type", 0) == 3), frames[0].data)

            if tags is not None:
                # 2. ID3v2.3/2.4 APIC & ID3v2.2 PIC (MP3, WAV, AIFF, DSF, TTA)
                if hasattr(tags, "getall"):
                    apics = tags.getall("APIC") or tags.getall("PIC")
                    if apics:
                        return next((pic.data for pic in apics if getattr(pic, "type", 0) == 3), apics[0].data)

                # 3. MP4 / M4A / M4B / ALAC covr atom
                if "covr" in tags and tags["covr"]:
                    return bytes(tags["covr"][0])

                # 4. Ogg Vorbis / Opus / Speex METADATA_BLOCK_PICTURE
                mbp = tags.get("metadata_block_picture") or tags.get("METADATA_BLOCK_PICTURE")
                if mbp:
                    pics = []
                    for entry in mbp:
                        try:
                            pic = Picture(base64.b64decode(entry))
                            if pic.data:
                                pics.append(pic)
                        except (ValueError, TypeError, mutagen.MutagenError):
                            continue
                    if pics:
                        return next((p.data for p in pics if p.type == 3), pics[0].data)

                # 5. WMA / ASF WM/Picture
                if "WM/Picture" in tags and tags["WM/Picture"]:
                    asf_pics = []
                    for attr in tags["WM/Picture"]:
                        parsed = _parse_asf_picture(getattr(attr, "value", attr))
                        if parsed:
                            asf_pics.append(parsed)
                    if asf_pics:
                        return next((d for t, d in asf_pics if t == 3), asf_pics[0][1])

                # 6. APEv2 Cover Art (WavPack .wv, APE, MPC)
                for key in ("Cover Art (Front)", "cover art (front)"):
                    if key in tags:
                        raw = bytes(tags[key])
                        sep = raw.find(b"\x00")
                        if sep >= 0 and sep + 1 < len(raw):
                            return raw[sep + 1 :]
                for key in list(tags.keys()):
                    if isinstance(key, str) and key.lower().startswith("cover art"):
                        raw = bytes(tags[key])
                        sep = raw.find(b"\x00")
                        if sep >= 0 and sep + 1 < len(raw):
                            return raw[sep + 1 :]
    except (OSError, ValueError, IndexError, TypeError, AttributeError, mutagen.MutagenError):
        pass

    # 7. Universal fallback via bundled ffmpeg (MKA, WebM, CAF, unusual containers)
    return _ffmpeg_embedded(path)


def decode(source, side):
    if isinstance(source, bytes):
        if not 0 < len(source) <= _MAX_ART_BYTES:
            return QImage()
        buffer = QBuffer()
        buffer.setData(source)
        buffer.open(QIODevice.ReadOnly)
        reader = QImageReader(buffer)
        fmt = bytes(reader.format()).lower()
        if fmt not in _DECODE_FORMATS:
            return _ffmpeg_decode_bytes(source, side)
    else:
        if source.is_symlink() or not source.is_file() or not 0 < source.stat().st_size <= _MAX_ART_BYTES:
            return QImage()
        reader = QImageReader(str(source))
        fmt = bytes(reader.format()).lower()
        if fmt not in _DECODE_FORMATS:
            return QImage()
    size = reader.size()
    if size.isEmpty() or size.width() * size.height() > _MAX_ART_PIXELS:
        return QImage()
    if max(size.width(), size.height()) > side:
        reader.setScaledSize(size.scaled(side, side, Qt.KeepAspectRatio))
    reader.setAutoTransform(True)
    return reader.read()


def _sidecar_cover(path, side):
    """Look for track-named sidecar artwork (<stem>.jpg/png/webp) and common folder artwork."""
    parent = path.parent
    stem_lower = path.stem.lower()
    # Direct exact track-name match first (e.g. Song.mp3 + Song.jpg / Song.webp)
    for ext in _IMAGE_EXTS:
        candidate = parent / (path.stem + ext)
        try:
            if candidate.is_file():
                image = decode(candidate, side)
                if not image.isNull():
                    return image
        except OSError:
            continue
    # Case-insensitive folder scan (prioritize track stem, then standard cover names)
    try:
        entries = list(parent.iterdir())
    except OSError:
        return QImage()
    by_stem = {}
    for entry in entries:
        try:
            if entry.is_symlink() or not entry.is_file():
                continue
        except OSError:
            continue
        if entry.suffix.lower() in _IMAGE_EXTS:
            by_stem.setdefault(entry.stem.lower(), entry)
    for target in (stem_lower, *_FOLDER_STEMS):
        found = by_stem.get(target)
        if found is not None:
            try:
                image = decode(found, side)
                if not image.isNull():
                    return image
            except OSError:
                continue
    return QImage()


def local_cover(path, side):
    path = Path(path)
    if not path.is_file():
        return QImage()
    data = embedded(path)
    if data:
        image = decode(data, side)
        if not image.isNull():
            return image
    return _sidecar_cover(path, side)


class AlbumArt(QObject):
    ready = Signal(str, str, str, bool)
    done = Signal(int, object, str, str)

    def __init__(self, desk):
        super().__init__(desk)
        self.pool = QThreadPool(self)
        self.pool.setMaxThreadCount(1)
        self.pool.setExpiryTimeout(1500)
        self.generation = 0
        self.pending = {}
        self.active = None
        self.cache = {}
        self.done.connect(self.finish, Qt.QueuedConnection)

    @Slot(str, bool)
    def request(self, url, main):
        target = QUrl(url)
        if not target.isLocalFile() or target.authority() or not target.toLocalFile():
            return
        key = (url, main)
        if key in self.cache:
            location, tone = self.cache[key]
            self.ready.emit(url, location, tone, main)
            return
        if main:
            self.pending = {k: v for k, v in self.pending.items() if not k[1]}
        if self.active == key and self.active_generation == self.generation:
            return
        self.pending[key] = target.toLocalFile()
        while len(self.pending) > 24:
            self.pending.pop(next(k for k in self.pending if not k[1]))
        self.pump()

    def pump(self):
        if self.active or not self.pending:
            return
        key = self.active = max(self.pending, key=lambda k: k[1])
        path = Path(self.pending.pop(key))
        generation = self.active_generation = self.generation
        dest = Path(self.parent().temp.name) / ("thumb-" + uuid.uuid4().hex + ".jpg")

        def worker():
            location = tone = ""
            try:
                image = local_cover(path, 960 if key[1] else 160)
                if not image.isNull() and image.save(str(dest), "JPEG", 90):
                    location = str(dest)
                    if key[1]:
                        color = image.scaled(
                            1, 1, Qt.IgnoreAspectRatio, Qt.SmoothTransformation
                        ).pixelColor(0, 0)
                        color.setHsv(
                            max(0, color.hsvHue()),
                            min(185, color.hsvSaturation()),
                            min(130, max(65, color.value())),
                        )
                        tone = color.name()
            except (OSError, ValueError, RuntimeError, OverflowError):
                location = tone = ""
            finally:
                self.done.emit(generation, key, location, tone)

        self.pool.start(worker)

    @Slot(int, object, str, str)
    def finish(self, generation, key, path, tone):
        self.active = None
        if generation != self.generation:
            if path:
                Path(path).unlink(missing_ok=True)
        else:
            location = QUrl.fromLocalFile(path).toString() if path else ""
            self.cache[key] = (location, tone)
            limit = 4 if key[1] else 64
            group = [k for k in self.cache if k[1] == key[1]]
            if len(group) > limit:
                old, _ = self.cache.pop(group[0])
                if old:
                    Path(QUrl(old).toLocalFile()).unlink(missing_ok=True)
            self.ready.emit(key[0], location, tone, key[1])
        self.pump()

    @Slot()
    def clear(self):
        self.generation += 1
        self.pending.clear()
        self.cache.clear()

    def shutdown(self):
        self.clear()
        self.pool.waitForDone()
