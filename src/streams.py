# SPDX-License-Identifier: GPL-3.0-or-later
"""User-selected public HTTP media. No remote directory or station discovery."""
from bisect import bisect_right
from datetime import datetime, timezone
from pathlib import Path
import os, re, shutil, uuid, xml.etree.ElementTree as ET
from PySide6.QtCore import QObject, QProcess, QTimer, QUrl, Signal, Slot, Qt
from PySide6.QtWidgets import QApplication, QFileDialog


def public_link(text):
    text = text.strip()
    if len(text) > 4096 or "\\" in text or any(ord(c) < 33 for c in text):
        return ""
    link = QUrl(text, QUrl.StrictMode)
    if (
        not link.isValid()
        or not link.host()
        or link.scheme() not in ("http", "https")
        or link.hasQuery()
        or link.hasFragment()
        or "@" in link.authority()
        or link.port() == 0
    ):
        return ""
    return bytes(link.toEncoded()).decode("ascii")


def stations(raw):
    pending = channel = ""
    found = {}
    for line in raw.splitlines():
        line = line.strip()
        if not line:
            continue
        if line.startswith("#EXT-X-"):
            return []
        if line.startswith("#EXTINF:"):
            pending = line.partition(",")[2].strip()
            tag = re.search(r'tvg-id="([^"]+)"', line)
            channel = tag[1] if tag else ""
        elif not line.startswith("#"):
            link = public_link(line)
            if link:
                found[link] = dict(
                    title=(pending or QUrl(link).host())[:110],
                    link=link,
                    channel=channel,
                )
            pending = channel = ""
            if len(found) >= 5000:
                break
    return list(found.values())


def schedule(raw, allowed=None):
    if "<!ENTITY" in raw.upper():
        raise ValueError
    by_channel = {}
    for show in ET.fromstring(raw).iterfind("programme"):
        channel = show.get("channel")
        if not channel or (allowed is not None and channel not in allowed):
            continue
        try:
            start, stop = [
                datetime.strptime(show.attrib[k], "%Y%m%d%H%M%S %z").timestamp()
                for k in ("start", "stop")
            ]
        except (ValueError, KeyError, OverflowError, OSError):
            continue
        title = (show.findtext("title") or "").strip()[:120]
        if title and start < stop:
            by_channel.setdefault(channel, {})[start] = (stop, title)
    return {channel: (sorted(events), events) for channel, events in by_channel.items()}


def guide_at(schedule_data, timestamp):
    listings = {}
    change = float("inf")
    for channel, (starts, events) in schedule_data.items():
        i = bisect_right(starts, timestamp)
        current = following = ""
        if i:
            stop, title = events[starts[i-1]]
            if timestamp < stop:
                current = title
                change = min(change, stop)
        if i < len(starts):
            following = events[starts[i]][1]
            change = min(change, starts[i])
        if current or following:
            listings[channel] = {"now": current, "next": following}
    return listings, change


def guide(raw, now):
    listings, _ = guide_at(schedule(raw), now.timestamp())
    return {k: v["now"] for k, v in listings.items() if v["now"]}


def binary(name):
    from tools_bin import find_tool
    return find_tool(name) or ""


class Streams(QObject):
    message = Signal(str)
    channels = Signal("QVariantList")
    listingsChanged = Signal("QVariantMap")
    busy = Signal(bool)
    saved = Signal()

    def __init__(self, desk):
        super().__init__()
        self.desk = desk
        self.rows = []
        self.schedule = {}
        self.listings = {}
        self.rollover = QTimer(self)
        self.rollover.setSingleShot(True)
        self.rollover.setTimerType(Qt.PreciseTimer)
        self.rollover.timeout.connect(self.refreshGuide)
        self.proc = None
        self.tmp = None
        self.stopper = QTimer(self)
        self.stopper.setSingleShot(True)
        self.stopper.timeout.connect(self.kill)

    @Slot(str, result=str)
    def url(self, value):
        return public_link(value)

    def refreshGuide(self, now=None):
        self.rollover.stop()
        stamp = (now or datetime.now(timezone.utc)).timestamp()
        listings, change = guide_at(self.schedule, stamp)
        if listings != self.listings:
            self.listings = listings
            for row in self.rows:
                item = listings.get(row["channel"], {})
                row.update(now=item.get("now", ""), next=item.get("next", ""))
            self.listingsChanged.emit(listings)
        if change != float("inf"):
            self.rollover.start(min(2_000_000_000, int((change-stamp)*1000)+1))

    def clearGuide(self):
        self.rollover.stop()
        self.schedule = {}
        self.listings = {}
        self.listingsChanged.emit({})

    @Slot()
    def clear(self):
        self.clearGuide()
        self.rows = []
        self.channels.emit([])

    @Slot(bool)
    def pick(self, xml):
        if QApplication.platformName() == "offscreen":
            return
        path, _ = QFileDialog.getOpenFileName(
            None,
            "Open guide" if xml else "Open stations",
            "",
            "XMLTV (*.xml)" if xml else "Stations (*.m3u *.m3u8)",
        )
        if path:
            self.load(Path(path), xml)

    def load(self, path, xml):
        try:
            if path.stat().st_size > 4000000:
                return self.message.emit("Choose a list under 4 MB")
            raw = path.read_text(encoding="utf-8-sig")
            if xml:
                self.schedule = schedule(raw, {row["channel"] for row in self.rows})
                self.refreshGuide()
                if not self.listings:
                    self.message.emit("No current or upcoming listings matched")
                return
            else:
                rows = stations(raw)
                if not rows:
                    return self.message.emit("No eligible public stations in this list")
                self.clearGuide()
                self.rows = rows
            self.channels.emit(self.rows)
        except (OSError, ValueError, ET.ParseError):
            self.message.emit("Couldn’t read this list")

    @Slot(str, bool)
    def save(self, value, record):
        if self.proc:
            return
        link = public_link(value)
        if not link:
            return self.message.emit(
                "Use a direct HTTP or HTTPS link without credentials or query strings"
            )
        if not binary("ffmpeg") or not binary("ffprobe"):
            return self.message.emit("FFmpeg and FFprobe are required")
        self.record = record
        self.partial = False
        self.canceled = False
        self.checking = False
        self.folder = "Recordings" if record else "Downloads"
        dest = self.desk.folder / self.folder
        try:
            dest.mkdir(parents=True, exist_ok=True)
        except OSError:
            return self.message.emit("Can’t write to Downloads")
        self.tmp = dest / ("." + uuid.uuid4().hex + ".mkv")
        self.busy.emit(True)
        self.message.emit("Recording…" if record else "Saving…")
        args = [
            "-hide_banner",
            "-v",
            "error",
            "-n",
            "-protocol_whitelist",
            "http,https,tcp,tls",
            "-rw_timeout",
            "12000000",
        ]
        if link.startswith("https://"):
            args += ["-tls_verify", "1"]
        args += [
            "-i",
            link,
            "-map",
            "0:v:0?",
            "-map",
            "0:a:0?",
            "-map_metadata",
            "-1",
            "-map_chapters",
            "-1",
            "-c",
            "copy",
            "-cluster_time_limit",
            "1000",
            "-flush_packets",
            "1",
            str(self.tmp),
        ]
        self.launch("ffmpeg", args)

    def launch(self, name, args):
        p = self.proc = QProcess(self)
        p.setStandardErrorFile(QProcess.nullDevice())
        p.finished.connect(lambda code, status: self.done(p, code))
        p.errorOccurred.connect(
            lambda e: self.done(p, 1) if e == QProcess.FailedToStart else None
        )
        p.start(binary(name), args)
        if self.checking:
            self.stopper.start(10000)

    def done(self, p, code):
        p.deleteLater()
        if self.proc is not p:
            return
        self.stopper.stop()
        self.proc = None
        if not self.checking:
            self.partial = self.partial or bool(code)
            if (not self.partial or self.record) and self.tmp.is_file():
                self.checking = True
                self.message.emit(
                    "Checking recording…" if self.record else "Checking copy…"
                )
                self.launch(
                    "ffprobe",
                    [
                        "-v",
                        "error",
                        "-protocol_whitelist",
                        "file",
                        "-read_intervals",
                        "%+#1",
                        "-show_entries",
                        "packet=size",
                        "-of",
                        "csv=p=0",
                        str(self.tmp),
                    ],
                )
                return
        elif not code and re.match(rb"[1-9][0-9]*", bytes(p.readAllStandardOutput())):
            stem = ("Recording" if self.record else "Stream") + (
                " — Partial" if self.partial else ""
            )
            try:
                for n in range(1, 10001):
                    target = self.tmp.with_name(
                        stem + ("" if n == 1 else f" ({n})") + ".mkv"
                    )
                    try:
                        os.link(self.tmp, target)
                    except FileExistsError:
                        continue
                    except OSError:
                        if target.exists() or target.is_symlink():
                            continue
                        try:
                            shutil.copy2(self.tmp, target)
                        except OSError:
                            target.unlink(missing_ok=True)
                            raise
                    self.desk.last = target
                    self.finish("Saved " + target.name + " in " + self.folder)
                    self.saved.emit()
                    return
            except OSError:
                pass
        self.finish(
            "Download canceled"
            if self.partial and not self.record and self.canceled
            else "Couldn’t save a playable copy"
        )

    def finish(self, note):
        if self.tmp:
            try:
                self.tmp.unlink(missing_ok=True)
            except OSError:
                pass
        self.tmp = None
        self.busy.emit(False)
        self.message.emit(note)

    @Slot()
    def stop(self):
        if not self.proc or self.checking:
            return
        self.canceled = True
        self.partial = True
        self.proc.write(b"q\n")
        self.stopper.start(3500)
        self.message.emit("Stopping…")

    def kill(self):
        if self.proc:
            self.proc.kill()

    def shutdown(self):
        self.rollover.stop()
        if self.proc:
            self.stop()
            for _ in range(2):
                p = self.proc
                if p and not p.waitForFinished(4000):
                    p.kill()
                    p.waitForFinished(1000)
