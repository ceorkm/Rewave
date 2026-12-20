# SPDX-License-Identifier: GPL-3.0-or-later
"""On-demand loudness metadata and selected track and album analysis. No library enumeration."""
import hashlib
import json
import math
import os
import re
from PySide6.QtCore import QObject, QProcess, QTimer, QUrl, Signal, Slot

KEYS = ",".join(
    "replaygain_" + group + "_" + field
    for group in ("track", "album")
    for field in ("gain", "peak")
)
CACHE = "loudness/v1"
ALBUM_CACHE = "loudness/album/v1"
MODES = ("Off", "Track", "Album")


def number(value, low, high):
    match = re.fullmatch(
        r"\s*([-+]?(?:\d{1,4}(?:\.\d{0,12})?|\.\d{1,12}))\s*(?:dB)?\s*",
        str(value),
        re.I,
    )
    if match:
        v = float(match[1])
        if low <= v <= high:
            return v
    return None


def parse_tags(data):
    info = json.loads(data)
    if not isinstance(info, dict):
        return {}
    tags = {}
    for section in [info.get("format", {}), *info.get("streams", [])]:
        for k, v in section.get("tags", {}).items():
            tags[k.lower()] = v
    result = {}
    for mode in MODES[1:]:
        key = "replaygain_" + mode.lower()
        gain = number(tags.get(key + "_gain"), -80, 64)
        peak = number(tags.get(key + "_peak"), 0.000001, 32)
        if gain is not None:
            result[mode] = (gain, peak)
    return result


def measurement(data):
    # Only accept output from the actual filter, not file metadata.
    fields = dict(
        re.findall(
            rb"^\[Parsed_replaygain_\d+ @ [^\]]+\]\s+track_(gain|peak)\s*=\s*([+\d.\-]+)",
            data,
            re.M,
        )
    )
    gain = number(fields.get(b"gain", b"").decode(), -80, 64)
    peak = number(fields.get(b"peak", b"").decode(), 0.000001, 32)
    if gain is None or peak is None:
        return None
    return gain, peak


def adjustment(pair):
    if not pair:
        return 0.0
    gain, peak = pair
    # Unknown peaks may be attenuated, never boosted. Reserve 1 dB on boosts.
    cap = min(6.0, -1 - 20 * math.log10(peak)) if peak else 0.0
    return min(gain, max(0.0, cap))


def identity(path):
    try:
        st = os.stat(path)
        return hashlib.sha256(
            os.fsencode(path) + f"\0{st.st_size}:{st.st_mtime_ns}".encode()
        ).hexdigest()
    except OSError:
        return ""


class Levels(QObject):
    changed = Signal("QVariantMap")

    def __init__(self, studio, exe):
        super().__init__()
        self.studio, self.exe = studio, exe
        self.path = self.key = self.busy = self.message = ""
        self.mode = "Off"
        self.tags = {}
        self.tag_cache = {}
        self.album_level = None
        self.measured = None
        self.checked = False
        self.task = None
        self.timer = QTimer(self)
        self.timer.setSingleShot(True)
        self.timer.timeout.connect(self.timeout)

    def report(self):
        pair = self.tags.get(self.mode)
        if self.mode == "Track" and self.measured:
            pair = self.measured
        if self.mode == "Album" and self.album_level:
            pair = self.album_level
        self.changed.emit(
            dict(
                mode=self.mode,
                busy=self.busy,
                message=self.message,
                available=bool(pair),
                measured=bool(self.measured),
                track=bool(self.measured or self.tags.get("Track")),
                album=bool(self.album_level or "Album" in self.tags),
                measuredAlbum=bool(self.album_level),
                db=adjustment(pair),
            )
        )

    @Slot(str)
    def select(self, source):
        self.abort()
        self.path = QUrl(source).toLocalFile()
        self.key = self.message = ""
        self.tags = {}
        self.album_level = None
        self.measured = None
        self.checked = False
        if self.path and self.mode != "Off":
            self.inspect()
        else:
            self.report()

    @Slot(str)
    def choose(self, mode):
        if mode not in MODES:
            return
        self.mode = mode
        self.message = ""
        if mode == "Off":
            self.abort()
        elif self.path and not self.checked and not self.task:
            return self.inspect()
        self.report()

    def cached(self, group=CACHE):
        try:
            items = json.loads(self.studio.settings.value(group, "{}"))
            return items if isinstance(items, dict) else {}
        except (ValueError, TypeError, RecursionError):
            return {}

    @Slot()
    def inspect(self):
        if self.checked or self.task or not self.path:
            return self.report()
        self.key = identity(self.path)
        if not self.key:
            self.message = "This file is unavailable."
            return self.report()
        for group, attr in ((CACHE, "measured"), (ALBUM_CACHE, "album_level")):
            saved = self.cached(group).get(self.key)
            if isinstance(saved, list) and len(saved) == 2:
                gain, peak = number(saved[0], -80, 64), number(saved[1], 0.000001, 32)
                if gain is not None and peak is not None:
                    setattr(self, attr, (gain, peak))
        if self.key in self.tag_cache:
            self.tags = self.tag_cache[self.key]
            self.checked = True
            return self.report()
        self.start(
            "Reading",
            "ffprobe",
            [
                "-v",
                "error",
                "-select_streams",
                "a:0",
                "-show_entries",
                f"format_tags={KEYS}:stream_tags={KEYS}",
                "-of",
                "json",
                self.path,
            ],
        )

    @Slot()
    def analyse(self):
        if self.task or not self.path:
            return
        key = identity(self.path)
        if not key or (self.key and key != self.key):
            self.measured = None
            self.album_level = None
            self.tags = {}
            self.checked = False
            self.message = "The file changed. Open it again."
            return self.report()
        self.key = key
        self.start(
            "Measuring",
            "ffmpeg",
            [
                "-nostdin",
                "-nostats",
                "-hide_banner",
                "-threads",
                "1",
                "-i",
                self.path,
                "-vn",
                "-sn",
                "-dn",
                "-map",
                "0:a:0",
                "-map_metadata",
                "-1",
                "-filter_threads",
                "1",
                "-af",
                "replaygain",
                "-f",
                "null",
                "-",
            ],
        )

    @Slot("QVariantList")
    def analyseAlbum(self, urls):
        if self.task or not self.path:
            return
        self.message = "Select two to 32 local songs including this one."
        if not 2 <= len(urls) <= 32:
            return self.report()
        members = {}
        for value in urls:
            if not isinstance(value, str):
                return self.report()
            url = QUrl(value)
            path = url.toLocalFile()
            if (not url.isLocalFile() or url.authority() or url.hasQuery() or url.hasFragment()
                    or path.startswith(("//", "\\")) or not os.path.isabs(path)
                    or path in members or not os.path.isfile(path)):
                return self.report()
            members[path] = identity(path)
        if self.path not in members or not all(members.values()):
            return self.report()
        if self.key and members[self.path] != self.key:
            self.measured = self.album_level = None
            self.tags = {}
            self.checked = False
            self.message = "The file changed. Open it again."
            return self.report()
        self.key = members[self.path]
        # Use one ReplayGain histogram and peak across the full program.
        # Never average dB readings or write a combined audio file.
        args = ["-nostdin", "-nostats", "-hide_banner", "-filter_complex_threads", "1"]
        filters = []
        for i, path in enumerate(members):
            args.extend(["-protocol_whitelist", "file,pipe", "-threads", "1",
                         "-vn", "-sn", "-dn", "-i", path])
            filters.append(f"[{i}:a:0]aformat=sample_rates=48000:channel_layouts=stereo,asetpts=N/SR/TB[a{i}]")
        pads = "".join(f"[a{i}]" for i in range(len(members)))
        filters.append(f"{pads}concat=n={len(members)}:v=0:a=1,replaygain[out]")
        args.extend(["-filter_complex", ";".join(filters), "-map", "[out]",
                     "-map_metadata", "-1", "-f", "null", "-"])
        self.start("Album", "ffmpeg", args, members)

    def start(self, kind, tool, args, members=None):
        program = self.exe(tool)
        if not program:
            self.message = "Install FFmpeg and FFprobe for loudness matching."
            return self.report()
        self.task = p = QProcess(self)
        self.busy = kind
        self.message = ""
        self.report()
        log = bytearray()
        result = bytearray()
        oversized = False

        def output():
            nonlocal oversized
            chunk = bytes(p.readAllStandardOutput())
            if len(result) + len(chunk) > 65536:
                oversized = True
            elif not oversized:
                result.extend(chunk)

        def drain():
            log.extend(bytes(p.readAllStandardError()))
            del log[:-4096]

        def finish(code, *_):
            p.deleteLater()
            if self.task is not p:
                return
            self.timer.stop()
            self.task = None
            self.busy = ""
            drain()
            output()
            if identity(self.path) != self.key or (members and any(
                    identity(path) != key for path, key in members.items())):
                self.message = "The file changed. Open it again."
                self.tags = {}
                self.album_level = None
                self.measured = None
                self.checked = False
            elif code:
                self.message = "Couldn’t read loudness for this file."
            elif kind == "Reading":
                try:
                    if oversized:
                        raise ValueError("Oversized tags")
                    self.tags = parse_tags(bytes(result))
                    self.tag_cache[self.key] = self.tags
                    if len(self.tag_cache) > 128:
                        self.tag_cache.pop(next(iter(self.tag_cache)))
                    self.checked = True
                except (AttributeError, ValueError, TypeError):
                    self.message = "Couldn’t read loudness tags."
            else:
                pair = measurement(log)
                if pair is None:
                    self.message = "No measurable sound found."
                else:
                    group = ALBUM_CACHE if members else CACHE
                    store = self.cached(group)
                    for key in members.values() if members else [self.key]:
                        store.pop(key, None)
                        store[key] = pair
                    self.studio.settings.setValue(group, json.dumps(dict(list(store.items())[-512:])))
                    self.studio.settings.sync()
                    if members:
                        self.album_level = pair
                        self.mode = "Album"
                    else:
                        self.measured = pair
                        self.mode = "Track"
                    if self.studio.settings.status().value:
                        self.message = "Measurement available for this session only."
            self.report()

        p.readyReadStandardError.connect(drain)
        p.readyReadStandardOutput.connect(output)
        p.finished.connect(finish)
        p.errorOccurred.connect(
            lambda err: finish(1) if err == QProcess.FailedToStart else None
        )
        self.timer.start(8000 if kind == "Reading" else 600000)
        p.start(program, args if members else ["-protocol_whitelist", "file,pipe", *args])

    def abort(self):
        self.timer.stop()
        task, self.task = self.task, None
        self.busy = ""
        if task:
            task.kill()

    @Slot()
    def cancel(self):
        self.abort()
        self.report()

    def timeout(self):
        self.message = "Loudness check timed out."
        self.cancel()

    @Slot()
    def clear(self):
        self.abort()
        self.tag_cache.clear()
        self.studio.settings.remove(CACHE)
        self.studio.settings.remove(ALBUM_CACHE)
        self.album_level = None
        self.measured = None
        self.message = "Local measurements cleared."
        self.report()

    def shutdown(self):
        self.abort()
        for p in self.findChildren(QProcess):
            if p.state() != QProcess.NotRunning:
                p.kill()
                p.waitForFinished(1000)
