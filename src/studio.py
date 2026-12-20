# SPDX-License-Identifier: GPL-3.0-or-later
"""Local session tools. No watchers, automatic discovery or network clients."""
import csv, io, json, math, re, os, time, uuid, hashlib
from pathlib import Path
from sound import profile
import cuesheet
from titles import file_key, natural
from timedtext import intervals
from tools_bin import find_tool
from html import escape
from PySide6.QtCore import (
    QObject,
    Slot,
    Signal,
    QUrl,
    QSettings,
    QSize,
    Qt,
    QProcess,
    QTimer,
    QStandardPaths,
)
from PySide6.QtWidgets import QFileDialog, QApplication


def kept(duration, sections):
    stop = 0
    result = []
    for lo, hi in sorted(sections):
        lo = max(0, min(duration, round(lo)))
        hi = max(0, min(duration, round(hi)))
        if hi <= lo:
            continue
        if lo > stop:
            result.append((stop, lo))
        stop = max(stop, hi)
    if duration > stop:
        result.append((stop, duration))
    return result


def stamp(ms, ext):
    s, ms = divmod(max(0, round(ms)), 1000)
    return (
        f"{s//3600:02}:{s//60%60:02}:{s%60:02}"
        + ("," if ext == "srt" else ".")
        + f"{ms:03}"
    )


def timed(rows, ext, duration, offset):
    output = io.StringIO()
    write_timed(output, rows, ext, duration, offset)
    return output.getvalue()


def write_timed(output, rows, ext, duration, offset, stop=None):
    """Stream formatted captions and return the count, or None on cancellation."""
    count = 0
    writer = csv.writer(output)
    if ext == "vtt":
        output.write("WEBVTT\n\n")
    if ext == "csv":
        writer.writerow(["start_ms", "end_ms", "text"])
    if ext == "txt":
        for count, row in enumerate(rows, 1):
            if stop and count % 128 == 0 and stop():
                return None
            output.write(row["line"] + "\n")
        return count
    for i, (t, end, text) in enumerate(intervals(rows, duration, offset), 1):
        count = i
        if stop and i % 128 == 0 and stop():
            return None
        if ext == "csv":
            writer.writerow([t, end, text])
        else:
            if ext == "srt":
                output.write(f"{i}\n")
            text = escape(text, quote=False)
            output.write(f"{stamp(t,ext)} --> {stamp(end,ext)}\n{text}\n\n")
    return count


def locations(path):
    p = Path(path)
    if p.is_dir():
        allowed = "mp4 mkv m4v webm mov avi flv wmv ts m2ts mpg mpeg mxf ogv mp3 wav flac m4a ogg opus aac alac aiff aif m4b wma wv dsf dff".split()
        return sorted(
            (q for q in p.iterdir() if q.suffix[1:].lower() in allowed and q.is_file()),
            key=file_key,
        )
    if p.suffix.lower() == ".cue":
        return [entry["path"] for entry in cuesheet.read(p)]
    if p.suffix.lower() not in (".pls", ".m3u", ".m3u8"):
        return [p]
    if p.stat().st_size > 8 * 1024 * 1024:
        return []
    found = []
    for line in p.read_text(encoding="utf-8-sig", errors="replace").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        if p.suffix.lower() == ".pls":
            m = re.match(r"File\d+=(.*)", line, re.I)
            if not m:
                continue
            line = m[1]
        if "://" in line or line.startswith(("//", "\\\\")):
            continue
        q = p.parent / line
        if q.is_file():
            found.append(q)
    return found


class Studio(QObject):
    cacheCleared = Signal()
    discardRecovery = Signal()
    recentsChanged = Signal()
    recentThumbReady = Signal(str, str)

    def __init__(self, desk, view):
        super().__init__()
        self.desk, self.view = desk, view
        self.settings = QSettings("Rewave", "Player")
        self.history = self.settings.value("resume", False, type=bool)
        self.saved = self.settings.value("positions", "{}")
        try:
            self.saved = json.loads(self.saved)
        except (TypeError, ValueError):
            self.saved = {}
        if not isinstance(self.saved, dict):
            self.saved = {}
        self.saved = {
            u: t
            for u, t in list(self.saved.items())[-500:]
            if self.local_position(u) and type(t) is int and 0 < t < 2**44
        }
        self.normal = None
        self._thumb_dir = None
        self._thumb_queue = []
        self._thumb_active = {}
        self._shutting_down = False

    @Slot(result="QVariantList")
    def appearance(self):
        try:
            values = json.loads(self.settings.value("controls/appearance", "[]"))
            if isinstance(values, list) and len(values) == 3 and all(
                type(v) is int and 0 <= v < limit for v, limit in zip(values, (3, 3, 3))
            ):
                return values
        except (TypeError, ValueError):
            pass
        return [0, 0, 0]

    @Slot(int, int, int, result=bool)
    def saveAppearance(self, theme, width, display):
        values = [theme, width, display]
        if any(v not in range(3) for v in values):
            return False
        self.settings.setValue("controls/appearance", json.dumps(values))
        self.settings.sync()
        return self.settings.status() == QSettings.NoError

    @Slot(result=str)
    def videoControls(self):
        value = self.settings.value("controls/video", "Full")
        return value if value in ("Full", "Compact", "Minimal") else "Full"

    @Slot(str, result=bool)
    def saveVideoControls(self, value):
        if value not in ("Full", "Compact", "Minimal"):
            return False
        self.settings.setValue("controls/video", value)
        self.settings.sync()
        return self.settings.status() == QSettings.NoError

    @Slot("QStringList", result="QVariantList")
    def titleOrder(self, labels):
        return sorted(range(len(labels)), key=lambda i: natural(labels[i]))

    @Slot(int, result="QVariantMap")
    def preset(self, slot):
        if slot == 0:
            return profile()
        if slot in (1, 2, 3):
            try:
                raw = self.settings.value(f"sound/v1/{slot}", "")
                if raw:
                    return profile(json.loads(raw))
            except (TypeError, ValueError, RecursionError):
                pass
        return {}

    @Slot(int, "QVariantMap", result=bool)
    def savePreset(self, slot, values):
        if slot not in (1, 2, 3):
            return False
        try:
            self.settings.setValue(f"sound/v1/{slot}", json.dumps(profile(values)))
            self.settings.sync()
            return self.settings.status() == QSettings.NoError
        except (TypeError, ValueError):
            return False

    @Slot(bool)
    def buttons(self, visible):
        if self.mac:
            self.mac.controls(visible)

    @staticmethod
    def valid_caption_style(values):
        return (isinstance(values, list) and len(values) == 4
                and all(type(value) is int and 0 <= value < limit
                        for value, limit in zip(values, (4, 3, 3, 3))))

    @Slot(result="QVariantList")
    def captionStyle(self):
        try:
            values = json.loads(self.settings.value("caption/style", "[]"))
            if self.valid_caption_style(values):
                return values
        except (ValueError, TypeError):
            pass
        return [1, 0, 0, 2]

    @Slot("QVariantList", result=bool)
    def saveCaptionStyle(self, values):
        if not self.valid_caption_style(values):
            return False
        self.settings.setValue("caption/style", json.dumps(values))
        self.settings.sync()
        return self.settings.status() == QSettings.NoError

    @Slot(result=bool)
    def remembers(self):
        return self.history

    @Slot(bool)
    def remember(self, enable):
        self.history = enable
        self.settings.setValue("resume", enable)
        if not enable:
            self.discardRecovery.emit()

    @Slot()
    def forget(self):
        self.saved = {}
        self.discardRecovery.emit()
        self.settings.remove("positions")
        self.settings.remove("bookmarks")
        self.settings.remove("captionLinks")
        self.settings.remove("recents/v1")
        self.settings.sync()
        self._stop_recent_thumbs()
        self._clear_recent_thumbs()
        self.recentsChanged.emit()
        self.desk.notice.emit("History cleared")

    @staticmethod
    def local_position(url):
        target = QUrl(url)
        return (
            target.isValid()
            and target.isLocalFile()
            and not (target.authority() or target.hasQuery() or target.hasFragment())
            and Path(target.toLocalFile()).is_absolute()
        )

    @staticmethod
    def bookmark_key(url):
        return "bookmarks/" + hashlib.sha256(url.encode()).hexdigest()

    @staticmethod
    def bookmark_stamp(url):
        stat = Path(QUrl(url).toLocalFile()).stat()
        return [stat.st_size, stat.st_mtime_ns]

    @Slot(str, result="QVariantList")
    def bookmarks(self, url):
        if not self.history or not self.local_position(url):
            return []
        raw = self.settings.value(self.bookmark_key(url))
        if not isinstance(raw, str) or len(raw) > 4_000_000:
            return []
        try:
            stamp, rows = json.loads(raw)
            if stamp != self.bookmark_stamp(url) or not isinstance(rows, list) or len(rows) > 5000:
                return []
            return [{"ms": ms, "name": name} for ms, name in rows
                    if type(ms) is int and 0 <= ms < 2**44 and
                    isinstance(name, str) and len(name) <= 512]
        except (OSError, TypeError, ValueError, RecursionError):
            return []

    @Slot(str, "QVariantList", result=bool)
    def storeBookmarks(self, url, rows):
        if not self.history or not self.local_position(url):
            return True
        key = self.bookmark_key(url)
        try:
            if not rows:
                self.settings.remove(key)
            else:
                if len(rows) > 5000:
                    return False
                entries = [[round(row["ms"]), row["name"][:512]] for row in rows]
                value = json.dumps([self.bookmark_stamp(url), entries], ensure_ascii=False)
                if len(value) > 4_000_000:
                    return False
                self.settings.setValue(key, value)
            return self.settings.status() == QSettings.NoError
        except (OSError, ValueError, TypeError, KeyError, OverflowError):
            return False

    @Slot(result="QVariantList")
    def favourites(self):
        # Only explicit saves. Never probe the media while listing or filtering.
        try:
            raw = self.settings.value("favourites/v1", "[]")
            if not isinstance(raw, str) or len(raw) > 4 * 1024 * 1024:
                return []
            items = json.loads(raw)
            if not isinstance(items, list):
                return []
        except (ValueError, RecursionError):
            return []
        seen = set()
        rows = []
        for item in items[:5000]:
            if not isinstance(item, dict):
                continue
            url = item.get("url")
            if not isinstance(url, str) or not self.local_position(url) or url in seen:
                continue
            seen.add(url)
            row = self.desk.item(QUrl(url).toLocalFile(), False)
            for key in ("title", "artist", "album"):
                if isinstance(item.get(key), str) and item[key]:
                    row[key] = item[key][:256]
            rows.append(row)
        return rows

    @Slot(result="QVariantList")
    def recentItems(self):
        if not self.history:
            return []
        result = []
        for url, ms in reversed(self.saved.items()):
            row = self.desk.item(QUrl(url).toLocalFile(), False)
            row["position"] = ms
            result.append(row)
        return result

    def save_favourites(self, rows):
        data = [
            {key: row[key] for key in ("url", "title", "artist", "album") if key in row}
            for row in rows
        ]
        content = json.dumps(data, ensure_ascii=False)
        if len(content) > 4 * 1024 * 1024 or len(data) > 5000:
            return False
        if data:
            self.settings.setValue("favourites/v1", content)
        else:
            self.settings.remove("favourites/v1")
        self.settings.sync()
        return self.settings.status() == QSettings.NoError

    @Slot("QVariantMap", result=bool)
    def toggleFavourite(self, item):
        url = item.get("url")
        if not isinstance(url, str) or not self.local_position(url):
            return False
        rows = self.favourites()
        kept = [row for row in rows if row["url"] != url]
        if len(kept) == len(rows):
            entry = {"url": url}
            for key in ("title", "artist", "album"):
                if isinstance(item.get(key), str):
                    entry[key] = item[key][:256]
            kept.insert(0, entry)
        return self.save_favourites(kept)

    @Slot(str, str, result="QVariantMap")
    def locate(self, old, new):
        if not self.local_position(old) or not self.local_position(new):
            return {}
        if not self.desk.readable(QUrl(new)):
            return {}
        replacement = self.desk.item(QUrl(new).toLocalFile(), True)
        rows = self.favourites()
        existing = next((row for row in rows if row["url"] == old), None)
        if old != new and existing is not None:
            for key in ("title", "artist", "album"):
                if isinstance(existing.get(key), str) and existing[key]:
                    replacement[key] = existing[key][:256]
            updated = [
                replacement if row["url"] == old else row
                for row in rows
                if row["url"] != new
            ]
            if not self.save_favourites(updated):
                return {}
        if self.history and old != new:
            previous, target = self.bookmark_key(old), self.bookmark_key(new)
            raw = self.settings.value(previous)
            if isinstance(raw, str) and not self.settings.contains(target):
                try:
                    if json.loads(raw)[0] == self.bookmark_stamp(new):
                        self.settings.setValue(target, raw)
                        self.settings.remove(previous)
                except (ValueError, TypeError, IndexError, KeyError, OSError, RecursionError):
                    pass
        if self.history and old in self.saved:
            position = self.saved.pop(old)
            self.saved.setdefault(new, position)
            self.settings.setValue("positions", json.dumps(self.saved))
        if old != new:
            recent_rows = self._load_recents()
            if any(row["url"] == old for row in recent_rows):
                new_local = Path(QUrl(new).toLocalFile())
                updated_recents = []
                for row in recent_rows:
                    if row["url"] == new:
                        continue
                    if row["url"] == old:
                        row = dict(row, url=new)
                        if not row.get("title"):
                            row["title"] = new_local.stem[:256]
                    updated_recents.append(row)
                self.settings.setValue(
                    "recents/v1",
                    json.dumps(updated_recents[:24], ensure_ascii=False),
                )
                self.settings.sync()
                self.recentsChanged.emit()
        return replacement

    @staticmethod
    def _recent_seek_sec(ms, dur, music):
        if music:
            return 0.0
        ms_v = (
            ms
            if isinstance(ms, (int, float))
            and not isinstance(ms, bool)
            and math.isfinite(ms)
            else 0.0
        )
        dur_v = (
            dur
            if isinstance(dur, (int, float))
            and not isinstance(dur, bool)
            and math.isfinite(dur)
            else 0.0
        )
        if ms_v > 1000 and dur_v > 2000 and ms_v < dur_v - 1000:
            return ms_v / 1000.0
        return (dur_v * 0.15 / 1000.0) if dur_v > 2000 else 0.0

    def thumb_cache_dir(self):
        if self._thumb_dir is not None:
            return Path(self._thumb_dir)
        base = QStandardPaths.writableLocation(QStandardPaths.CacheLocation)
        if not base:
            return Path(self.desk.temp.name) / "recent-thumbs"
        return Path(base) / "recent-thumbs"

    def _thumb_cache_path(self, url, local, ms, dur, music):
        try:
            st = Path(local).stat()
        except OSError:
            return None, 0.0
        seek_sec = self._recent_seek_sec(ms, dur, music)
        seek_bucket = round(seek_sec / 2) * 2
        digest = hashlib.sha256(
            f"{url}|{st.st_size}|{st.st_mtime_ns}|{seek_bucket}".encode("utf-8")
        ).hexdigest()[:24]
        return self.thumb_cache_dir() / f"{digest}.jpg", seek_sec

    def _load_recents(self):
        raw = self.settings.value("recents/v1", "[]")
        if not isinstance(raw, str) or len(raw) > 2 * 1024 * 1024:
            return []
        try:
            items = json.loads(raw)
        except (ValueError, TypeError, RecursionError):
            return []
        if not isinstance(items, list):
            return []
        seen = set()
        rows = []
        for entry in items:
            if not isinstance(entry, dict):
                continue
            url = entry.get("url")
            if not isinstance(url, str) or not self.local_position(url) or url in seen:
                continue
            seen.add(url)
            raw_title = entry.get("title")
            title = raw_title[:256] if isinstance(raw_title, str) else ""
            raw_pos = entry.get("pos", 0)
            pos = (
                max(0, round(raw_pos))
                if isinstance(raw_pos, (int, float))
                and not isinstance(raw_pos, bool)
                and math.isfinite(raw_pos)
                else 0
            )
            raw_dur = entry.get("dur", 0)
            dur = (
                max(0, round(raw_dur))
                if isinstance(raw_dur, (int, float))
                and not isinstance(raw_dur, bool)
                and math.isfinite(raw_dur)
                else 0
            )
            raw_ts = entry.get("ts", 0)
            ts = (
                max(0, int(raw_ts))
                if isinstance(raw_ts, (int, float))
                and not isinstance(raw_ts, bool)
                and math.isfinite(raw_ts)
                else 0
            )
            rows.append(
                {
                    "url": url,
                    "title": title,
                    "pos": pos,
                    "dur": dur,
                    "music": bool(entry.get("music", False)),
                    "ts": ts,
                }
            )
            if len(rows) >= 24:
                break
        return rows

    @Slot(str, float, float, str, bool)
    def recordRecent(self, url, ms, dur, title, music, force=False):
        if not isinstance(url, str) or not self.local_position(url):
            return
        local = QUrl(url).toLocalFile()
        try:
            if not Path(local).is_file():
                return
        except OSError:
            return
        pos = (
            max(0, round(ms))
            if isinstance(ms, (int, float))
            and not isinstance(ms, bool)
            and math.isfinite(ms)
            else 0
        )
        dur_i = (
            max(0, round(dur))
            if isinstance(dur, (int, float))
            and not isinstance(dur, bool)
            and math.isfinite(dur)
            else 0
        )
        if dur_i > 3000 and pos >= dur_i - 1500:
            pos = dur_i
        clean_title = (
            (title.strip() if isinstance(title, str) else "") or Path(local).stem
        )[:256]
        music_b = bool(music)
        rows = self._load_recents()
        if not force and rows and rows[0]["url"] == url:
            prev = rows[0]
            if (
                prev["title"] == clean_title
                and bool(prev["music"]) == music_b
                and prev["dur"] == dur_i
                and abs(pos - prev["pos"]) < 500
            ):
                return
        entry = {
            "url": url,
            "title": clean_title,
            "pos": pos,
            "dur": dur_i,
            "music": music_b,
            "ts": int(time.time()),
        }
        kept = [row for row in rows if row["url"] != url]
        kept.insert(0, entry)
        kept = kept[:24]
        self.settings.setValue("recents/v1", json.dumps(kept, ensure_ascii=False))
        self.settings.sync()
        self.recentsChanged.emit()

    @Slot(result="QVariantList")
    def startRecents(self):
        rows = self._load_recents()
        result = []
        for entry in rows:
            url = entry["url"]
            local = QUrl(url).toLocalFile()
            p = Path(local)
            try:
                if not p.is_file():
                    continue
            except OSError:
                continue
            pos = entry["pos"]
            dur = entry["dur"]
            music = bool(entry["music"])
            pct = min(100, round(100 * pos / dur)) if dur > 0 and pos > 500 else 0
            thumb = ""
            cache_path, _ = self._thumb_cache_path(url, local, pos, dur, music)
            if cache_path is not None:
                try:
                    if cache_path.is_file() and cache_path.stat().st_size > 0:
                        thumb = QUrl.fromLocalFile(str(cache_path)).toString()
                except OSError:
                    thumb = ""
            result.append(
                {
                    "url": url,
                    "path": local,
                    "title": entry["title"] or p.stem,
                    "filename": p.name,
                    "ext": p.suffix.lstrip(".").upper(),
                    "pos": int(pos),
                    "dur": int(dur),
                    "pct": int(pct),
                    "music": music,
                    "thumb": thumb,
                }
            )
            if len(result) >= 16:
                break
        return result

    @Slot(str)
    def removeRecent(self, url):
        if not isinstance(url, str) or not url:
            return
        rows = self._load_recents()
        kept = [row for row in rows if row["url"] != url]
        if kept:
            self.settings.setValue("recents/v1", json.dumps(kept, ensure_ascii=False))
        else:
            self.settings.remove("recents/v1")
        self.settings.sync()
        self.recentsChanged.emit()

    @Slot()
    def clearRecents(self):
        self.settings.remove("recents/v1")
        self.settings.sync()
        self._stop_recent_thumbs()
        self._clear_recent_thumbs()
        self.recentsChanged.emit()

    def _clear_recent_thumbs(self):
        cache_dir = self.thumb_cache_dir()
        if not cache_dir.is_dir():
            return
        try:
            for p in cache_dir.iterdir():
                if p.is_file():
                    try:
                        p.unlink()
                    except OSError:
                        pass
        except OSError:
            pass

    def _stop_recent_thumbs(self):
        self._thumb_queue.clear()
        active = list(self._thumb_active.values())
        self._thumb_active.clear()
        for proc, tmp_out in active:
            try:
                if proc.state() != QProcess.NotRunning:
                    proc.kill()
                    proc.waitForFinished(1000)
            except RuntimeError:
                pass
            try:
                tmp_out.unlink(missing_ok=True)
            except OSError:
                pass
            try:
                proc.deleteLater()
            except RuntimeError:
                pass

    def shutdown(self):
        self._shutting_down = True
        self._stop_recent_thumbs()

    @Slot(str, float, float, bool)
    def requestRecentThumb(self, url, ms, dur, music):
        if (
            self._shutting_down
            or not isinstance(url, str)
            or not self.local_position(url)
        ):
            return
        local = QUrl(url).toLocalFile()
        try:
            if not Path(local).is_file():
                return
        except OSError:
            return
        out, seek_sec = self._thumb_cache_path(url, local, ms, dur, bool(music))
        if out is None:
            return
        try:
            if out.is_file() and out.stat().st_size > 0:
                self.recentThumbReady.emit(
                    url, QUrl.fromLocalFile(str(out)).toString()
                )
                return
        except OSError:
            return
        if not find_tool("ffmpeg"):
            return
        if url in self._thumb_active:
            return
        job = {
            "url": url,
            "local": local,
            "out": out,
            "seek": seek_sec,
            "music": bool(music),
        }
        for i, existing in enumerate(self._thumb_queue):
            if existing["url"] == url:
                self._thumb_queue[i] = job
                break
        else:
            if len(self._thumb_queue) >= 32:
                self._thumb_queue.pop(0)
            self._thumb_queue.append(job)
        self._pump_recent_thumbs()

    def _pump_recent_thumbs(self):
        if self._shutting_down:
            return
        ffmpeg = find_tool("ffmpeg")
        if not ffmpeg:
            self._thumb_queue.clear()
            return
        while len(self._thumb_active) < 2 and self._thumb_queue:
            job = self._thumb_queue.pop(0)
            url = job["url"]
            if url in self._thumb_active:
                continue
            out = job["out"]
            try:
                if out.is_file() and out.stat().st_size > 0:
                    self.recentThumbReady.emit(
                        url, QUrl.fromLocalFile(str(out)).toString()
                    )
                    continue
                out.parent.mkdir(parents=True, exist_ok=True)
            except OSError:
                continue
            if job["music"]:
                try:
                    from artwork import local_cover

                    img = local_cover(Path(job["local"]), 360)
                    if not img.isNull():
                        tmp_out = out.with_name(f".{out.stem}.{uuid.uuid4().hex[:8]}.part.jpg")
                        if img.save(str(tmp_out), "JPEG", 88):
                            os.replace(tmp_out, out)
                            self.recentThumbReady.emit(
                                url, QUrl.fromLocalFile(str(out)).toString()
                            )
                            continue
                        tmp_out.unlink(missing_ok=True)
                except (OSError, ValueError, RuntimeError):
                    pass
                continue
            self._start_recent_thumb_job(ffmpeg, job)

    def _start_recent_thumb_job(self, ffmpeg, job):
        url = job["url"]
        local = job["local"]
        out = job["out"]
        seek = job["seek"]
        music = job["music"]
        tmp_out = out.with_name(f".{out.stem}.{uuid.uuid4().hex[:8]}.part.jpg")
        proc = QProcess(self)
        proc.setStandardErrorFile(QProcess.nullDevice())
        proc.setStandardOutputFile(QProcess.nullDevice())
        self._thumb_active[url] = (proc, tmp_out)

        state = {"retried": False, "timed_out": False, "finished": False}
        timer = QTimer(proc)
        timer.setSingleShot(True)

        def on_timeout():
            state["timed_out"] = True
            try:
                if proc.state() != QProcess.NotRunning:
                    proc.kill()
            except RuntimeError:
                pass

        timer.timeout.connect(on_timeout)

        def build_args(seek_pos):
            if music:
                return [
                    "-nostdin",
                    "-v",
                    "error",
                    "-y",
                    "-protocol_whitelist",
                    "file,pipe",
                    "-i",
                    local,
                    "-an",
                    "-sn",
                    "-map",
                    "0:v:0",
                    "-frames:v",
                    "1",
                    "-vf",
                    "scale=360:-2:force_original_aspect_ratio=decrease",
                    "-q:v",
                    "4",
                    str(tmp_out),
                ]
            return [
                "-nostdin",
                "-v",
                "error",
                "-y",
                "-protocol_whitelist",
                "file,pipe",
                "-ss",
                f"{seek_pos:.3f}",
                "-i",
                local,
                "-an",
                "-sn",
                "-frames:v",
                "1",
                "-vf",
                "scale=360:-2:force_original_aspect_ratio=decrease",
                "-q:v",
                "4",
                str(tmp_out),
            ]

        def complete(code, status):
            if state["finished"]:
                return
            timer.stop()
            active = self._thumb_active.get(url)
            if not active or active[0] is not proc:
                state["finished"] = True
                try:
                    tmp_out.unlink(missing_ok=True)
                except OSError:
                    pass
                proc.deleteLater()
                return

            has_file = False
            try:
                has_file = (
                    code == 0 and tmp_out.is_file() and tmp_out.stat().st_size > 0
                )
            except OSError:
                has_file = False

            if (
                not has_file
                and not music
                and seek > 0
                and not state["retried"]
                and not state["timed_out"]
                and not self._shutting_down
                and status != QProcess.CrashExit
            ):
                try:
                    tmp_out.unlink(missing_ok=True)
                except OSError:
                    pass
                state["retried"] = True
                timer.start(8000)
                proc.start(ffmpeg, build_args(0.0))
                return

            state["finished"] = True
            self._thumb_active.pop(url, None)
            proc.deleteLater()

            if has_file and not self._shutting_down:
                try:
                    os.replace(tmp_out, out)
                    self.recentThumbReady.emit(
                        url, QUrl.fromLocalFile(str(out)).toString()
                    )
                except OSError:
                    try:
                        tmp_out.unlink(missing_ok=True)
                    except OSError:
                        pass
            else:
                try:
                    tmp_out.unlink(missing_ok=True)
                except OSError:
                    pass
            self._pump_recent_thumbs()

        proc.finished.connect(complete)
        proc.errorOccurred.connect(
            lambda err: complete(1, QProcess.CrashExit)
            if err == QProcess.FailedToStart
            else None
        )
        timer.start(8000)
        proc.start(ffmpeg, build_args(seek))

    @Slot()
    def exportHistory(self):
        if not self.history or not self.saved:
            return self.desk.notice.emit("No remembered positions to export.")
        rows = [
            {"path": QUrl(u).toLocalFile(), "milliseconds": t}
            for u, t in self.saved.items()
            if self.local_position(u)
        ]
        if not rows:
            return self.desk.notice.emit("No local positions to export.")
        self.writeLocal(
            "History",
            "Resume positions",
            "json",
            json.dumps(rows, ensure_ascii=False, indent=2) + "\n",
        )

    @Slot(str, float, float)
    def store(self, url, ms, dur):
        if not self.history or not self.local_position(url):
            return
        self.saved.pop(url, None)
        if ms > 1000 and ms < dur - 1500:
            self.saved[url] = round(ms)
        while len(self.saved) > 500:
            self.saved.pop(next(iter(self.saved)))
        self.settings.setValue("positions", json.dumps(self.saved))

    @Slot(str, result=float)
    def position(self, url):
        return self.saved.get(url, 0) if self.history else 0

    @Slot(bool)
    def mini(self, enable):
        if enable:
            self.normal = self.view.geometry()
            self.view.setMinimumSize(QSize(370, 220))
            self.view.resize(510, 292)
        elif self.normal:
            self.view.setMinimumSize(QSize(760, 480))
            self.view.setGeometry(self.normal)
        if self.mac:
            self.mac.floating(enable)
            return
        self.view.setFlag(Qt.WindowStaysOnTopHint, enable)
        if QApplication.platformName() != "offscreen":
            self.view.show()

    @Slot()
    def folder(self):
        if QApplication.platformName() == "offscreen":
            return
        f = QFileDialog.getExistingDirectory(None, "Open folder as queue")
        if f:
            self.desk.openPaths([f])

    @Slot(str, str, "QVariantList", float, float)
    def write(self, ext, title, rows, duration, offset):
        folder = (
            "Playlists"
            if ext == "m3u8"
            else "Subtitles"
            if ext in ("srt", "vtt")
            else "Transcripts"
        )
        if ext == "m3u8":
            content = "#EXTM3U\n" + "".join(
                QUrl(row["url"]).toLocalFile() + "\n"
                for row in rows
                if "\n" not in QUrl(row["url"]).toLocalFile()
                and "\r" not in QUrl(row["url"]).toLocalFile()
            )
        elif ext in ("srt", "vtt", "txt", "csv"):
            content = timed(rows, ext, duration, offset)
        else:
            return
        self.writeLocal(folder, title, ext, content)

    def writeLocal(self, folder, title, ext, content):
        try:
            base = self.desk.folder / folder
            base.mkdir(parents=True, exist_ok=True)
            name = re.sub(r'[/\\:*?"<>|]', "_", title)[:70] or "Rewave"
            dest = base / (name + "." + ext)
            index = 1
            while True:
                try:
                    f = open(
                        dest,
                        "x",
                        encoding="utf-8",
                        opener=lambda path, flags: os.open(path, flags, 0o600),
                    )
                    try:
                        with f:
                            f.write(content)
                    except (OSError, UnicodeError):
                        dest.unlink(missing_ok=True)
                        raise
                    break
                except FileExistsError:
                    index += 1
                    dest = base / f"{name} ({index}).{ext}"
            self.desk.last = dest
            self.desk.notice.emit("Saved to " + folder + "   ↗")
            return True
        except (OSError, UnicodeError):
            self.desk.notice.emit("Could not save this file")

    @Slot()
    def clearCache(self):
        if self.desk.job or self.desk.background:
            return self.desk.notice.emit("Wait for current work to finish")
        self.desk.clearThumbs()
        self.desk.pictures.clear()
        self._stop_recent_thumbs()
        self._clear_recent_thumbs()
        for p in Path(self.desk.temp.name).iterdir():
            if p.suffix in (".jpg", ".srt", ".wav"):
                try:
                    p.unlink()
                except OSError:
                    pass
        self.cacheCleared.emit()
        self.recentsChanged.emit()
        self.desk.notice.emit("Cleared temporary files and loudness measurements")
