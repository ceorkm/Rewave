# SPDX-License-Identifier: GPL-3.0-or-later
"""User-directed playlist rules and nondestructive tag edits."""
import re, shutil, tempfile
from pathlib import Path
import mutagen
from mutagen.flac import FLAC, Picture
from mutagen.mp4 import MP4, MP4Cover
from mutagen.id3 import ID3, APIC
from PySide6.QtCore import QThread, Slot, Signal, QUrl
from PySide6.QtWidgets import QApplication, QFileDialog
from PySide6.QtGui import QImageReader


FIELDS = ("artist", "album", "genre", "title")


def inspect_song(path):
    meta = mutagen.File(str(path), easy=True)
    if meta is None:
        raise ValueError

    def get(k):
        try:
            return str(meta.get(k, [""])[0])[:512]
        except (TypeError, KeyError, IndexError):
            return ""

    def number(k):
        m = re.match(r"[0-9]{1,6}", get(k))
        return int(m[0]) if m else 0

    return dict(
        title=get("title") or path.stem,
        artist=get("artist"),
        album=get("album"),
        genre=get("genre"),
        disc=number("discnumber"),
        trackNo=number("tracknumber"),
        duration=round(meta.info.length * 1000),
    )


def artwork(path):
    if path.stat().st_size > 8_000_000:
        raise ValueError("Cover exceeds 8 MB")
    reader = QImageReader(str(path))
    size = reader.size()
    fmt = bytes(reader.format())
    if (
        not size.isValid()
        or size.width() * size.height() > 16000000
        or fmt not in (b"jpeg", b"png")
        or reader.read().isNull()
    ):
        raise ValueError("Choose a smaller JPEG or PNG")
    return path.read_bytes(), "image/" + fmt.decode()


def put_cover(path, cover):
    data, mime = cover
    file = mutagen.File(str(path))
    if isinstance(file, FLAC):
        pic = Picture()
        pic.type = 3
        pic.mime = mime
        pic.data = data
        old = [x for x in file.pictures if x.type != 3]
        file.clear_pictures()
        file.add_picture(pic)
        for x in old:
            file.add_picture(x)
    elif isinstance(file, MP4):
        file["covr"] = [
            MP4Cover(
                data,
                imageformat=MP4Cover.FORMAT_PNG
                if mime == "image/png"
                else MP4Cover.FORMAT_JPEG,
            )
        ]
    elif isinstance(file.tags, ID3):
        old = [x for x in file.tags.getall("APIC") if x.type != 3]
        file.tags.setall(
            "APIC", old + [APIC(encoding=3, type=3, mime=mime, desc="Front", data=data)]
        )
    else:
        raise ValueError("Cover editing requires FLAC, MP3 or M4A")
    file.save()


class Collection(QThread):
    indexed = Signal("QVariantList")
    message = Signal(str)
    written = Signal(str)

    def __init__(self, desk):
        super().__init__()
        self.desk = desk
        self.written.connect(self.complete)

    @Slot(str)
    def complete(self, path):
        self.desk.last = Path(path)

    @Slot(result=str)
    def pickCover(self):
        if QApplication.platformName() == "offscreen":
            return ""
        path, _ = QFileDialog.getOpenFileName(
            None, "Choose a cover", "", "Pictures (*.jpg *.jpeg *.png)"
        )
        return QUrl.fromLocalFile(path).toString() if path else ""

    @Slot("QVariantList")
    def scan(self, rows):
        if self.isRunning():
            return
        self.items = rows
        self.edit = False
        self.start(QThread.LowPriority)

    @Slot("QVariantList", "QVariantMap", str)
    def write(self, rows, changes, cover):
        if self.isRunning() or not rows:
            return
        self.changes = {
            k: v.strip()[:200]
            for k, v in changes.items()
            if k in FIELDS and isinstance(v, str) and v.strip()
        }
        self.cover = QUrl(cover).toLocalFile() if cover else ""
        if not self.changes and not self.cover:
            return self.message.emit("Choose a change first.")
        self.items = rows
        self.edit = True
        self.start(QThread.LowPriority)

    def check(self):
        if self.isInterruptionRequested():
            raise InterruptedError

    def run(self):
        folder = None
        try:
            if not self.edit:
                result = []
                # Repeated queue entries share tags only during this scan.
                from functools import lru_cache

                @lru_cache(maxsize=256)
                def metadata(url):
                    return inspect_song(Path(QUrl(url).toLocalFile()))

                for i, row in enumerate(self.items):
                    self.check()
                    url = row.get("url", "")
                    if not row.get("music") or not QUrl(url).isLocalFile():
                        continue
                    if i % 50 == 0:
                        self.message.emit(f"Reading {i+1} of {len(self.items)}")
                    try:
                        row.update(metadata(url))
                    except (
                        OSError,
                        ValueError,
                        TypeError,
                        mutagen.MutagenError,
                        AttributeError,
                    ):
                        pass
                    row["index"] = i
                    result.append(row)
                self.indexed.emit(result)
                self.message.emit("" if result else "Queue some local songs first.")
                return
            cover = artwork(Path(self.cover)) if self.cover else None
            base = self.desk.folder / "Edits"
            base.mkdir(parents=True, exist_ok=True)
            folder = Path(tempfile.mkdtemp(dir=base, prefix=".tags-"))
            for i, row in enumerate(self.items, 1):
                self.check()
                self.message.emit(f"Saving {i} of {len(self.items)}")
                src = Path(QUrl(row["url"]).toLocalFile())
                if src.suffix.lower() not in (
                    ".mp3",
                    ".flac",
                    ".ogg",
                    ".opus",
                    ".m4a",
                    ".m4b",
                ):
                    raise ValueError("Unsupported tag format: " + src.suffix)
                name = f"{i:03} - {src.stem[:48]}{src.suffix}"
                dst = folder / name
                with src.open("rb") as inp, dst.open("xb") as out:
                    while chunk := inp.read(512 * 1024):
                        self.check()
                        out.write(chunk)
                audio = mutagen.File(str(dst), easy=True)
                if audio is None:
                    raise ValueError("Unreadable song")
                if audio.tags is None:
                    audio.add_tags()
                for k, v in self.changes.items():
                    audio[k] = [v]
                audio.save()
                if cover:
                    put_cover(dst, cover)
                saved = inspect_song(dst)
                if any(saved[k] != v for k, v in self.changes.items()):
                    raise ValueError("Tag verification failed")
            self.check()
            target = base / ("Tagged " + folder.name[6:])
            folder.rename(target)
            folder = None
            self.written.emit(str(target / name))
            self.message.emit("Saved in Downloads / Rewave / Edits")
        except InterruptedError:
            self.message.emit("Canceled")
        except (
            ValueError,
            TypeError,
            AttributeError,
            KeyError,
            OSError,
            mutagen.MutagenError,
        ) as e:
            self.message.emit(
                str(e)[:75]
                if isinstance(e, ValueError)
                else "Could not save copies. Check file formats and storage."
            )
        finally:
            self.items = []
            if folder:
                shutil.rmtree(folder, ignore_errors=True)

    @Slot()
    def cancel(self):
        self.requestInterruption()

    def shutdown(self):
        self.cancel()
        self.wait()
