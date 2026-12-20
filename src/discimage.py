# SPDX-License-Identifier: GPL-3.0-or-later
"""Explicit title selection in local, unprotected disc images."""
from pathlib import Path
import re, shutil, tempfile
from PySide6.QtCore import QThread, Slot, Signal
from PySide6.QtWidgets import QApplication, QFileDialog


def size_label(size):
    if size < 1000000:
        return f"{size/1000:.1f} KB"
    if size < 1000000000:
        return f"{size/1e6:.1f} MB"
    return f"{size/1e9:.2f} GB"


def inventory(disc):
    # Only inspect standard video directories. Never extract arbitrary paths.
    for key in (["udf_path"] if disc.has_udf() else []) + ["iso_path"]:
        groups = {}

        def names(where):
            rows = {}
            for item in disc.list_children(**{key: where}):
                if item is None:
                    continue
                name = item.file_identifier().decode("ascii", "replace")
                if name not in (".", "..") and "/" not in name:
                    rows[name.upper().split(";")[0]] = name
            return rows

        root = names("/")
        if {"AACS", "BDSVM", "AACS2"} & root.keys():
            raise ValueError("Choose an unprotected disc")
        if "VIDEO_TS" in root:
            base = "/" + root["VIDEO_TS"]
            pattern = r"VTS_(\d{2})_[1-9]\.VOB"
            ext = ".vob"
        elif "BDMV" in root:
            base = "/" + root["BDMV"]
            children = names(base)
            if "STREAM" not in children:
                continue
            base += "/" + children["STREAM"]
            pattern = r"(\d{5})\.M2TS"
            ext = ".m2ts"
        else:
            continue
        for name, raw in sorted(names(base).items()):
            match = re.fullmatch(pattern, name)
            if not match:
                continue
            where = base + "/" + raw
            rec = disc.get_record(**{key: where})
            if not rec.is_file():
                continue
            length = rec.get_data_length()
            if length > 0:
                groups.setdefault(match[1], []).append((key, where, length))
        if groups:
            return sorted(
                [
                    (sum(p[2] for p in parts), code, ext, parts)
                    for code, parts in groups.items()
                ],
                key=lambda row: -row[0],
            )
    raise ValueError("No supported video titles in this image")


class DiscImage(QThread):
    listing = Signal("QStringList")
    status = Signal(str)
    loaded = Signal(str)

    def __init__(self, desk):
        super().__init__()
        self.desk = desk
        self.selection = []
        self.index = -1
        self.ready = None
        self.extracted = []
        self.finished.connect(self.deliver)

    @Slot()
    def pick(self):
        if QApplication.platformName() == "offscreen" or self.isRunning():
            return
        path, _ = QFileDialog.getOpenFileName(
            None, "Open unprotected disc image", "", "Disc images (*.iso *.ISO)"
        )
        if path:
            self.scan(path)

    def scan(self, path):
        if self.isRunning():
            return
        self.path = Path(path)
        self.index = -1
        self.selection = []
        self.ready = None
        self.listing.emit([])
        self.status.emit("Reading disc titles…")
        self.start(QThread.LowPriority)

    @Slot(int)
    def select(self, index):
        if not self.isRunning() and 0 <= index < len(self.selection):
            self.index = index
            self.ready = None
            self.start(QThread.LowPriority)

    def cleanup(self, keep=None):
        remaining = []
        for folder in self.extracted:
            if folder == keep:
                remaining.append(folder)
            else:
                shutil.rmtree(folder, ignore_errors=True)
        self.extracted = remaining

    @Slot()
    def clear(self):
        self.cleanup()

    @Slot()
    def deliver(self):
        if self.ready:
            selected = self.ready
            self.ready = None
            previous = self.extracted
            self.extracted = [selected.parent]
            self.loaded.emit(str(selected))
            self.desk.openPaths([selected])
            for folder in previous:
                if folder != selected.parent:
                    shutil.rmtree(folder, ignore_errors=True)
        elif self.index < 0 and self.selection:
            self.listing.emit(
                [
                    f"{'Title' if ext=='.vob' else 'Stream'} {code}   ·   {len(parts)} {'part' if len(parts)==1 else 'parts'}   ·   {size_label(size)}"
                    for size, code, ext, parts in self.selection
                ]
            )

    def run(self):
        disc = folder = None
        try:
            import pycdlib

            stat = self.path.stat()
            identity = (stat.st_dev, stat.st_ino, stat.st_size, stat.st_mtime_ns)
            disc = pycdlib.PyCdlib()
            disc.open(str(self.path))
            if self.isInterruptionRequested():
                raise InterruptedError
            if self.index < 0:
                self.identity = identity
                self.selection = inventory(disc)
                self.status.emit("Select one title to prepare a temporary copy.")
                return
            if identity != self.identity:
                raise ValueError("The image changed. Open it again.")
            size, code, ext, parts = self.selection[self.index]
            if shutil.disk_usage(self.desk.temp.name).free < size + 128000000:
                raise ValueError("Not enough temporary space")
            folder = Path(tempfile.mkdtemp(dir=self.desk.temp.name))
            dest = folder / ("Title " + code + ext)
            progress = -1
            with dest.open("xb") as out:
                for key, where, length in parts:
                    with disc.open_file_from_iso(**{key: where}) as stream:
                        left = length
                        while left:
                            if self.isInterruptionRequested():
                                raise InterruptedError
                            data = stream.read(min(left, 1024 * 1024))
                            if not data:
                                raise ValueError("Incomplete disc title")
                            left -= len(data)
                            out.write(data)
                            current = out.tell() * 100 // size
                            if current != progress:
                                progress = current
                                self.status.emit(
                                    f"Preparing title {code}   ·   {current}%"
                                )
            if self.isInterruptionRequested():
                raise InterruptedError
            self.ready = dest
        except InterruptedError:
            self.status.emit("Canceled")
        except ImportError:
            self.status.emit("Install pycdlib to open images")
        except ValueError as exc:
            self.status.emit(str(exc)[:80])
        except Exception:
            self.status.emit("Could not read this disc image")
        finally:
            if folder and not self.ready:
                shutil.rmtree(folder, ignore_errors=True)
            if disc:
                try:
                    disc.close()
                except Exception:
                    pass

    @Slot()
    def cancel(self):
        self.requestInterruption()

    def shutdown(self):
        self.cancel()
        self.wait()
        if self.ready:
            shutil.rmtree(self.ready.parent, ignore_errors=True)
            self.ready = None
        self.cleanup()
