# SPDX-License-Identifier: GPL-3.0-or-later
"""Explicit RSS/Atom reads and one selected episode at a time."""
from pathlib import Path
import episodechapters
import os, json, tempfile, subprocess, re
from urllib.parse import urljoin
from xml.etree import ElementTree as ET
from PySide6.QtCore import QThread, Signal, Slot, QUrl, Qt
from PySide6.QtWidgets import QFileDialog, QApplication

LIMIT = 4 * 1024 * 1024
TYPES = {
    "audio/mpeg": "mp3",
    "audio/mp3": "mp3",
    "audio/mp4": "m4a",
    "audio/x-m4a": "m4a",
    "audio/ogg": "ogg",
    "audio/aac": "aac",
    "audio/flac": "flac",
    "audio/wav": "wav",
    "video/mp4": "mp4",
    "video/webm": "webm",
    "video/quicktime": "mov",
}


def link(value):
    if (
        not value
        or len(value) > 8192
        or "\\" in value
        or any(ord(c) < 33 for c in value)
    ):
        return ""
    u = QUrl(value, QUrl.StrictMode)
    if (
        not u.isValid()
        or u.scheme() not in ("http", "https")
        or not u.host()
        or "@" in u.authority()
        or u.hasFragment()
        or u.port() == 0
    ):
        return ""
    return bytes(u.toEncoded()).decode("ascii")


def parse(raw, base=""):
    if (
        len(raw) > LIMIT
        or b"\0" in raw
        or b"<!ENTITY" in raw.upper()
        or b"<!DOCTYPE" in raw.upper()
    ):
        raise ValueError
    root = ET.fromstring(raw)

    def tag(node):
        return node.tag.rsplit("}", 1)[-1]

    def title(node):
        return next(
            (
                " ".join("".join(c.itertext()).split())[:180]
                for c in node
                if tag(c) == "title"
            ),
            "",
        )

    channel = next((n for n in root if tag(n) == "channel"), root)
    name = title(channel)
    rows = {}
    for entry in channel:
        if tag(entry) not in ("item", "entry"):
            continue
        for c in entry:
            if tag(c) == "enclosure":
                src = c.get("url")
            elif tag(c) == "link" and c.get("rel") == "enclosure":
                src = c.get("href")
            else:
                continue
            if not src:
                continue
            address = link(urljoin(base, src.strip()))
            if not address:
                continue
            ext = TYPES.get(
                c.get("type", "").split(";")[0].lower(),
                Path(QUrl(address).path()).suffix.lower()[1:],
            )
            if ext not in TYPES.values():
                continue
            rows.setdefault(
                address,
                dict(
                    title=title(entry) or f"Episode {len(rows)+1}",
                    artist=name,
                    chapters=episodechapters.embedded(entry),
                    url=address,
                    ext=ext,
                    host=QUrl(address).host(),
                ),
            )
            break
        if len(rows) >= 500:
            break
    return list(rows.values())


class Redirect(Exception):
    pass


class Podcasts(QThread):
    redirect = Signal(str)
    _completed = Signal(int, str, object)
    pending = None

    @Slot(result=bool)
    def follow(self):
        if self.isRunning() or not self.pending:
            return False
        kind, value = self.pending
        self.pending = None
        self.generation += 1
        self.task = (self.generation, kind, value)
        self.start(QThread.LowPriority)
        return True

    feed = Signal("QVariantList")
    status = Signal(str)
    saved = Signal(str, str, str)

    def __init__(self, desk, exe):
        super().__init__(desk)
        self.desk = desk
        self.exe = exe
        self.rows = []
        self.task = None
        self.pending = None
        self.last = None
        self.generation = 0
        self.feed.connect(self.set_rows)
        self.saved.connect(self.remember)
        self._completed.connect(self._deliver, Qt.QueuedConnection)

    @Slot(int, str, object)
    def _deliver(self, generation, event, payload):
        if generation != self.generation:
            return
        if event == "feed":
            self.feed.emit(payload)
        elif event == "status":
            self.status.emit(payload)
        elif event == "saved":
            self.saved.emit(*payload)
        elif event == "redirect":
            pending, authority = payload
            self.pending = pending
            self.redirect.emit(authority)

    @Slot("QVariantList")
    def set_rows(self, rows):
        self.rows = rows

    @Slot(str, str, str)
    def remember(self, path, title, artist):
        self.desk.last = Path(path)
        self.last = (path, title, artist)

    @Slot()
    def play(self):
        if not getattr(self, "last", None):
            return
        path, title, artist = self.last
        if Path(path).is_file():
            row = self.desk.item(path, False)
            row.update(title=title, artist=artist)
            self.desk.added.emit([row])

    @Slot()
    def clear(self):
        self.generation += 1
        self.rows = []
        self.last = None
        self.task = self.pending = None
        if self.isRunning():
            self.requestInterruption()

    @Slot(result=bool)
    def choose(self):
        if QApplication.platformName() == "offscreen" or self.isRunning():
            return False
        path, _ = QFileDialog.getOpenFileName(
            None, "Open podcast feed", "", "Feeds (*.xml *.rss *.atom)"
        )
        return self.local(path) if path else False

    def local(self, path):
        if self.isRunning():
            return False
        self.pending = None
        self.feed.emit([])
        self.generation += 1
        self.task = (self.generation, "local", Path(path))
        self.start(QThread.LowPriority)
        return True

    @Slot(str, result=bool)
    def read(self, address):
        url = link(address.strip())
        if self.isRunning() or not url:
            return False
        self.pending = None
        self.feed.emit([])
        self.generation += 1
        self.task = (self.generation, "feed", url)
        self.start(QThread.LowPriority)
        return True

    @Slot(int, result=bool)
    def download(self, index):
        if self.isRunning() or not 0 <= index < len(self.rows):
            return False
        self.pending = None
        self.generation += 1
        self.task = (self.generation, "episode", self.rows[index].copy())
        self.folder = self.desk.folder / "Offline"
        self.probe = self.exe("ffprobe")
        self.start(QThread.LowPriority)
        return True

    @Slot()
    def cancel(self):
        self.requestInterruption()

    def shutdown(self):
        self.cancel()
        self.wait()

    def check(self):
        if self.isInterruptionRequested():
            raise InterruptedError

    def fetch(self, url, out, limit):
        import http.client

        for _ in range(6):
            self.check()
            u = QUrl(url)
            secure = u.scheme() == "https"
            cls = http.client.HTTPSConnection if secure else http.client.HTTPConnection
            connection = cls(u.host(), u.port(443 if secure else 80), timeout=8)
            try:
                path = u.path(QUrl.FullyEncoded) or "/"
                if u.hasQuery():
                    path += "?" + u.query(QUrl.FullyEncoded)
                connection.request(
                    "GET",
                    path,
                    headers={"User-Agent": "Rewave/1", "Accept-Encoding": "identity"},
                )
                response = connection.getresponse()
                if response.status in (301, 302, 303, 307, 308):
                    location = response.getheader("Location")
                    if not location:
                        raise ValueError
                    url = link(urljoin(url, location))
                    if not url or (secure and not url.startswith("https:")):
                        raise ValueError
                    next_url = QUrl(url)
                    if next_url.host() != u.host() or next_url.port() != u.port():
                        raise Redirect(url)
                    continue
                if response.status != 200:
                    raise ValueError
                size = int(response.getheader("Content-Length", "-1"))
                if size > limit:
                    raise ValueError
                total = 0
                while True:
                    self.check()
                    data = response.read1(65536)
                    if not data:
                        break
                    total += len(data)
                    if total > limit:
                        raise ValueError
                    out.write(data)
                if not total or (size >= 0 and size != total):
                    raise ValueError
                return url
            finally:
                connection.close()
        raise ValueError

    def save(self, row):
        if not self.probe:
            raise ValueError
        self.folder.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=self.folder, prefix=".episode-") as tmp:
            path = Path(tmp) / ("episode." + row["ext"])
            with path.open("xb") as f:
                self.fetch(row["url"], f, 2**31)
            self.check()
            raw = subprocess.check_output(
                [
                    self.probe,
                    "-v",
                    "error",
                    "-protocol_whitelist",
                    "file",
                    "-format_whitelist",
                    "mp3,mov,ogg,aac,flac,wav,matroska",
                    "-show_entries",
                    "stream=codec_type:format=duration",
                    "-of",
                    "json",
                    str(path),
                ],
                stderr=subprocess.DEVNULL,
                timeout=10,
            )
            info = json.loads(raw)
            if (
                not any(t.get("codec_type") == "audio" for t in info["streams"])
                or not float(info["format"]["duration"]) > 0
            ):
                raise ValueError
            self.check()
            name = (
                re.sub(r'[/\\:*?"<>|\x00-\x1f]', "_", row["title"]).strip(". ")[:52]
                or "Episode"
            )
            for n in range(1, 10001):
                dest = self.folder / (
                    name + ("" if n == 1 else f" ({n})") + path.suffix
                )
                chapter_path = episodechapters.sidecar(dest)
                if chapter_path.exists() or chapter_path.is_symlink():
                    continue
                try:
                    os.link(path, dest)
                except FileExistsError:
                    continue
                except OSError:
                    try:
                        f = dest.open("xb")
                    except FileExistsError:
                        continue
                    try:
                        with f, path.open("rb") as src:
                            while data := src.read(65536):
                                self.check()
                                f.write(data)
                    except OSError:
                        dest.unlink(missing_ok=True)
                        raise
                try:
                    self.check()
                    episodechapters.write(
                        dest,
                        row["chapters"],
                        round(1000 * float(info["format"]["duration"])),
                    )
                except FileExistsError:
                    dest.unlink(missing_ok=True)
                    continue
                except (OSError, ValueError, OverflowError):
                    dest.unlink(missing_ok=True)
                    raise
                return str(dest), row["title"], row["artist"]
            raise OSError

    def run(self):
        import io

        task = self.task
        if not task:
            return
        generation, kind, value = task
        try:
            if kind == "episode":
                saved_item = self.save(value)
                self._completed.emit(generation, "saved", saved_item)
                self._completed.emit(generation, "status", "Saved to Offline")
                return
            if kind == "local":
                with value.open("rb") as f:
                    rows = parse(f.read(LIMIT + 1))
            else:
                buf = io.BytesIO()
                base = self.fetch(value, buf, LIMIT)
                rows = parse(buf.getvalue(), base)
            self.check()
            self._completed.emit(generation, "feed", rows)
            self._completed.emit(
                generation, "status", "" if rows else "No playable episodes"
            )
        except Redirect as redirected:
            url = str(redirected)
            pending = (kind, dict(value, url=url) if kind == "episode" else url)
            self._completed.emit(
                generation, "redirect", (pending, QUrl(url).authority())
            )
        except InterruptedError:
            self._completed.emit(generation, "status", "Canceled")
        except Exception:
            self._completed.emit(
                generation,
                "status",
                "Couldn’t save this episode"
                if kind == "episode"
                else "Couldn’t read this feed",
            )
