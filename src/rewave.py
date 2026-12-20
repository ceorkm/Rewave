# SPDX-License-Identifier: GPL-3.0-or-later
import os, sys, re, shutil, tempfile, uuid, platform
from pathlib import Path
from sound import gain, filters
from titles import VIDEO, selected, video_label
from timedtext import cues, edit_cues, phrase_matches
from songtext import SongText
from artwork import Covers, AlbumArt
from listening import Listening
from levels import Levels
from sources import Sources
from discimage import DiscImage
from markers import Markers, display_crop
from collection import Collection
from streams import Streams
from podcasts import Podcasts
from tracks import Tracks
from mixdown import Mixdown, graph as mix_graph
import episodechapters
from difference import Difference
import cuesheet
from capture import Capture
from share import Share
from looks import Looks
from lookup import Lookup
from continuous import Continuous
from fileinfo import FileDetails
from captionbatch import CaptionBatch
from waveform import Waveform
from boost import AudioBooster
from matching import Matcher
from framesteps import FrameSteps
import pairsession
from recovery import Recovery
import captionlinks
from study import Study
from keymap import KeyMap
from joinvideo import JoinVideo
from picture import FILTERS, pair_filter, pair_sound, pair_size
from studio import Studio, kept, locations, timed
import mutagen, subprocess, json

os.environ["QT_MEDIA_BACKEND"] = "ffmpeg"
os.environ["QT_QUICK_CONTROLS_STYLE"] = "Basic"
from PySide6.QtCore import (
    QObject,
    Signal,
    Slot,
    QUrl,
    QTimer,
    QStandardPaths,
    QProcess,
    Qt,
    QEvent,
)
from PySide6.QtGui import QDesktopServices, QImage
from PySide6.QtWidgets import QApplication, QFileDialog
from PySide6.QtQuick import QQuickView
from PySide6.QtQml import QQmlComponent
from PySide6.QtMultimedia import QMediaPlayer, QAudioOutput, QMediaMetaData, QMediaFormat
from PySide6 import QtQuickControls2, QtQuickWidgets

BACKING = "aformat=channel_layouts=stereo,pan=stereo|c0=0.5*c0-0.5*c1|c1=0.5*c0-0.5*c1"
VIDEO_EXTS = "*.mp4 *.mkv *.m4v *.webm *.mov *.avi *.flv *.wmv *.ts *.m2ts *.mpg *.mpeg *.mxf *.ogv"
AUDIO_EXTS = "*.mp3 *.wav *.flac *.m4a *.ogg *.opus *.aac *.alac *.aiff *.aif *.m4b *.wma *.wv *.dsf *.dff"
SESSION_EXTS = "*.m3u *.m3u8 *.pls *.cue *.rewave *.iso"
MEDIA_FILTER = (
    f"Media files ({VIDEO_EXTS} {AUDIO_EXTS} {SESSION_EXTS});;"
    f"Videos ({VIDEO_EXTS});;"
    f"Audio ({AUDIO_EXTS});;"
    f"Playlists and sessions ({SESSION_EXTS})"
)
STILL_IMAGES = frozenset(
    "png jpg jpeg heic heif webp bmp tif tiff svg ico icns psd avif raw dng cr2 nef arw".split()
)
PLAYABLE = frozenset(
    "mp4 mkv m4v webm mov avi flv wmv ts m2ts mpg mpeg mxf ogv gif "
    "mp3 wav flac m4a ogg opus aac alac aiff aif m4b wma wv dsf dff "
    "m3u m3u8 pls cue rewave".split()
)
ROOT = Path(__file__).resolve().parent


def exe(name):
    from tools_bin import find_tool
    return find_tool(name)


def mac_major():
    if sys.platform != "darwin":
        return 0
    try:
        version = platform.mac_ver()[0]
        return int(version.split(".", 1)[0]) if version else 0
    except (ValueError, IndexError):
        return 0


def native_transcriber():
    if mac_major() < 26:
        return None
    candidates = [
        ROOT / "rewave-transcribe",
        Path(sys.executable).resolve().parent / "rewave-transcribe",
    ]
    meipass = getattr(sys, "_MEIPASS", None)
    if meipass:
        candidates.append(Path(meipass) / "rewave-transcribe")
    for candidate in candidates:
        if candidate.is_file() and os.access(candidate, os.X_OK):
            return str(candidate)
    return None


def pick_filter(kind):
    if kind == "Load text":
        return "Timed text (*.lrc *.srt *.vtt *.ass *.ssa *.txt)"
    if kind == "Choose a local Whisper model":
        return "Whisper models (*.bin *.gguf)"
    if kind == "Choose audio":
        return f"Audio and video ({AUDIO_EXTS} {VIDEO_EXTS});;Audio ({AUDIO_EXTS});;Videos ({VIDEO_EXTS})"
    if kind in ("Compare videos", "Choose another episode"):
        return f"Videos ({VIDEO_EXTS})"
    if kind == "Import shortcuts":
        return "Shortcut profiles (*.json)"
    return f"Media files ({VIDEO_EXTS} {AUDIO_EXTS});;Videos ({VIDEO_EXTS});;Audio ({AUDIO_EXTS})"


def stereo(path):
    try:
        return mutagen.File(str(path)).info.channels == 2
    except (mutagen.MutagenError, AttributeError, OSError, ValueError):
        return False

def size_budget(megabytes, duration, sound):
    """Reserve space for audio, container metadata and short bitrate bursts."""
    if not 1 <= megabytes <= 9999 or not 0 < duration < 2**44:
        return {}
    limit = megabytes * 1_000_000
    kbps = min(6000, int((limit - 32000) * 7 / duration) - (128 if sound else 0))
    if kbps < 180:
        return {}
    width, quality = ((1920, "High") if kbps >= 4000 else
                      (1280, "Balanced") if kbps >= 1600 else
                      (854, "Compact") if kbps >= 600 else (480, "Low"))
    return dict(limit=limit, rate=kbps, width=width, quality=quality)


class Desk(QObject):
    added = Signal("QVariantList")
    notice = Signal(str)
    finished = Signal(str)
    recovered = Signal(str, str, float, float, str)
    words = Signal("QVariantList")
    secondWords = Signal("QVariantList")
    frames = Signal(str)
    preview = Signal(str)
    enhanced = Signal(QUrl)
    details = Signal(str, "QVariantMap")
    skipReady = Signal("QVariantList")
    chaptersReady = Signal("QVariantList")
    palette = Signal(str)

    @Slot()
    @Slot(bool)
    def chapters(self, skip=False):
        source = a.source()
        if not source.isLocalFile() or not source.toLocalFile():
            return self.notice.emit("No chapters found")
        rows = episodechapters.read(Path(source.toLocalFile()), a.duration())
        if rows:
            return (self.skipReady if skip else self.chaptersReady).emit(rows)
        if not exe("ffprobe"):
            return self.notice.emit("Install FFprobe to read chapters")
        previous = self.background.get("chapterProbe")
        if previous:
            previous.kill()
        p = QProcess(self)

        self.background["chapterProbe"] = p
        p.setStandardErrorFile(QProcess.nullDevice())
        timer = QTimer(p)
        timer.setSingleShot(True)
        timer.timeout.connect(p.kill)
        timer.start(8000)

        def read(code, status):
            timer.stop()
            p.deleteLater()
            if self.background.get("chapterProbe") is not p:
                return
            self.background.pop("chapterProbe")
            if source != a.source():
                return
            try:
                data = json.loads(bytes(p.readAllStandardOutput()))
                rows = [
                    dict(
                        t=round(1000 * float(c["start_time"])),
                        end=round(1000 * float(c.get("end_time", 0))),
                        title=c.get("tags", {}).get("title", f"Chapter {i+1}"),
                    )
                    for i, c in enumerate(data["chapters"])
                ]
                if rows:
                    return (self.skipReady if skip else self.chaptersReady).emit(rows)
            except (ValueError, KeyError):
                pass
            self.notice.emit("No chapters found")

        p.finished.connect(read)
        p.errorOccurred.connect(lambda err: read(1,None) if err == QProcess.FailedToStart else None)
        p.start(
            exe("ffprobe"),
            [
                "-v",
                "error",
                "-protocol_whitelist",
                "file,pipe",
                "-show_entries",
                "chapter=start_time,end_time:chapter_tags=title",
                "-of",
                "json",
                source.toLocalFile(),
            ],
        )

    thumb = Signal(str, str)

    @Slot()
    def clearThumbs(self):
        self.pending = {}
        if self.thumbTask:
            self.thumbTask.kill()
            self.thumbTask = None

    @Slot(str)
    def thumbnail(self, key):
        if not key or not exe("ffmpeg"):
            return
        target = QUrl(key)
        if not target.isLocalFile() or not target.toLocalFile():
            return
        if key in self.pictures:
            self.thumb.emit(key, self.pictures[key])
            return
        self.pending[key] = None
        if len(self.pending) > 24:
            self.pending.pop(next(iter(self.pending)))
        self.pump()

    def pump(self):
        if self.thumbTask or not self.pending:
            return
        ffmpeg = exe("ffmpeg")
        if not ffmpeg:
            self.pending.clear()
            return
        while self.pending:
            key = next(iter(self.pending))
            self.pending.pop(key)
            target = QUrl(key)
            local = target.toLocalFile() if target.isLocalFile() else ""
            if local:
                break
        else:
            return
        path = Path(self.temp.name) / ("thumb-" + uuid.uuid4().hex + ".jpg")
        proc = self.thumbTask = QProcess(self)

        def complete(code, status):
            proc.deleteLater()
            if proc is not self.thumbTask:
                return
            self.thumbTask = None
            if code == 0 and path.is_file():
                url = QUrl.fromLocalFile(str(path)).toString()
                self.pictures[key] = url
                self.thumb.emit(key, url)
            else:
                self.pictures[key] = ""
            while len(self.pictures) > 64:
                old = self.pictures.pop(next(iter(self.pictures)))
                if old:
                    Path(QUrl(old).toLocalFile()).unlink(missing_ok=True)
            self.pump()

        proc.finished.connect(complete)
        proc.errorOccurred.connect(
            lambda err: complete(1, None) if err == QProcess.FailedToStart else None
        )
        proc.start(
            ffmpeg,
            [
                "-v",
                "error",
                "-nostdin",
                "-protocol_whitelist",
                "file,pipe",
                "-threads",
                "1",
                "-i",
                local,
                "-frames:v",
                "1",
                "-an",
                "-vf",
                "scale=160:160:force_original_aspect_ratio=increase,crop=160:160",
                "-threads",
                "1",
                str(path),
            ],
        )

    def __init__(self):
        super().__init__()
        self.recovery = None
        self.songText = SongText(self)
        self.captionFiles = [None, None]
        self.words.connect(self.clearCaptionFiles)
        self.itemsToRead = {}
        self.tags = QTimer(self)
        self.tags.setSingleShot(True)
        self.tags.timeout.connect(self.readTags)
        self.temp = tempfile.TemporaryDirectory()
        self.job = None
        self.strip = None
        self.stripPath = None
        self._last = None
        self.lastMedia = None
        self.background = {}
        self.seekPictures = {}
        self.pending = {}
        self.pictures = {}
        self.thumbTask = None
        self.folder = (
            Path(QStandardPaths.writableLocation(QStandardPaths.DownloadLocation))
            / "Rewave"
        )

    def readTags(self):
        if not self.itemsToRead:
            return
        url, path = self.itemsToRead.popitem()
        if Path(path).is_file():
            row = self.item(path)
            self.details.emit(url, row)
        if self.itemsToRead:
            self.tags.start(75)

    @Slot(result=QUrl)
    def emptyUrl(self):
        return QUrl()

    @Slot(str, result="QVariantMap")
    def item(self, path, detailed=True):
        p = Path(path)
        row = dict(
            url=QUrl.fromLocalFile(str(p.absolute())).toString(),
            title=p.stem,
            kind=p.suffix[1:].upper(),
            music=p.suffix.lower()[1:]
            in "mp3 wav flac aac m4a m4b ogg opus aiff aif wma alac ape ac3 dts wavpack wv dsf dff".split(),
        )
        if p.suffix[1:].lower() in VIDEO:
            row.update(video_label(p.stem))
        if detailed and row["music"]:
            try:
                meta = mutagen.File(str(p), easy=True)
                if meta is not None:
                    row.update(
                        title=str(meta.get("title", [p.stem])[0]),
                        artist=str(meta.get("artist", [""])[0]),
                        duration=round(meta.info.length * 1000),
                    )
            except (
                OSError,
                ValueError,
                mutagen.MutagenError,
                KeyError,
                IndexError,
                TypeError,
            ):
                pass
        return row

    @Slot(QUrl, result=bool)
    def readable(self, url):
        p = Path(url.toLocalFile())
        try:
            if not p.is_file():
                return False
            # Do not accept an inferred raw CD+G stream under a different extension for tiny files.
            if p.stat().st_size > 4096 or p.suffix.lower() == ".cdg":
                return True
            probe = exe("ffprobe")
            if not probe:
                return True
            r = subprocess.run(
                [
                    probe,
                    "-v",
                    "error",
                    "-protocol_whitelist",
                    "file,pipe",
                    "-show_entries",
                    "format=format_name,probe_score",
                    "-of",
                    "json",
                    str(p),
                ],
                capture_output=True,
                timeout=1,
            )
            info = json.loads(r.stdout).get("format", {})
            return not (info.get("format_name") == "cdg")
        except (ValueError, subprocess.TimeoutExpired, OSError):
            return False

    editOpened = Signal("QVariantMap", "QVariantMap")

    def discardRecovery(self):
        if self.recovery:
            try:
                if self.recovery.owner.isLocked() or (self.recovery.marker.exists() and self.recovery.acquire()):
                    self.recovery.close()
            except OSError:
                self.notice.emit("Couldn’t remove the recovery record")

    def recoverEdit(self):
        if not self.recovery or not studio.history or root.property("idx") >= 0:
            self.discardRecovery()
            return
        try:
            saved = self.recovery.take(self.folder / "Sessions")
            if saved:
                source, state = saved
                self.editOpened.emit(self.item(source, False), state)
        except (OSError, ValueError, TypeError, KeyError, OverflowError, RecursionError):
            self.notice.emit("Couldn’t restore the saved edit. Check the plan and original file.")


    @Slot(QUrl, "QVariantMap")
    def savePlan(self, source, state):
        try:
            self.last = pairsession.save_edit(self.folder / "Sessions", Path(source.toLocalFile()), state)
            if studio.history and self.recovery and not self.recovery.remember(self.last):
                self.discardRecovery()
                return self.notice.emit("Plan saved. Automatic recovery unavailable.")
            self.notice.emit("Saved to Sessions")
        except (ValueError, OSError, TypeError, KeyError):
            self.notice.emit("Couldn’t save the edit")

    sessionOpened = Signal("QVariantMap", QUrl, "QVariantMap")

    @Slot(QUrl, QUrl, "QVariantMap")
    def saveSession(self, first, second, state):
        try:
            self.last = pairsession.save(self.folder / "Sessions", Path(first.toLocalFile()),
                                         Path(second.toLocalFile()), state)
            self.notice.emit("Saved to Sessions")
        except (OSError, ValueError, KeyError, TypeError):
            self.notice.emit("Couldn’t save this comparison")

    def locateSessionFile(self, path, index):
        label = " ".join(path.name.split())[:120]
        choice = QUrl(self.pick(f"Locate {label}"))
        return choice.toLocalFile() if choice.isLocalFile() else None

    def openPaths(self, paths):
        if len(paths) == 1 and Path(paths[0]).suffix.lower() == ".rewave":
            try:
                files, state = pairsession.load(paths[0], self.locateSessionFile)
                if len(files) == 1:
                    self.editOpened.emit(self.item(files[0], False), state)
                    return
                first, second = files
                self.sessionOpened.emit(self.item(first, False), QUrl.fromLocalFile(second), state)
            except FileNotFoundError:
                self.notice.emit("A session file moved or changed")
            except (OSError, ValueError, KeyError, TypeError, RecursionError, OverflowError):
                self.notice.emit("Couldn’t read this session")
            return
        if len(paths)==1 and Path(paths[0]).suffix.lower()==".iso":
            root.command("Discs")
            discImage.scan(paths[0])
            return
        rows = []
        skipped_images = False
        try:
            for path in paths:
                if Path(path).suffix.lower() == ".cue":
                    for entry in cuesheet.read(path):
                        row = self.item(str(entry["path"]), False)
                        tracks = entry["tracks"]
                        if tracks:
                            row["cueTracks"] = tracks
                            row["title"] = tracks[0]["title"] if len(tracks) == 1 else entry.get("title", row["title"])
                            row["artist"] = entry.get("artist", "")
                        rows.append(row)
                    continue
                for p in locations(path):
                    ext = p.suffix.lower()
                    if ext in (".lrc", ".srt", ".vtt", ".ass", ".ssa", ".txt"):
                        self.load(QUrl.fromLocalFile(str(p.absolute())))
                    elif ext[1:] in STILL_IMAGES:
                        skipped_images = True
                    else:
                        row = self.item(str(p), False)
                        if row["music"] and len(rows) < 16:
                            self.itemsToRead[row["url"]] = str(p)
                        rows.append(row)
            if rows:
                self.added.emit(rows)
                if self.itemsToRead:
                    self.tags.start(350)
            elif skipped_images:
                self.notice.emit("Choose a video or audio file (pictures aren’t supported)")
            elif not rows and any(
                Path(f).suffix.lower() in (".pls", ".m3u", ".m3u8", ".cue")
                for f in paths
            ):
                self.notice.emit("No playable local entries")
        except OSError:
            self.notice.emit("Could not open this location")

    @Slot("QStringList", str, result="QVariantList")
    def findPhrases(self, texts, query):
        return phrase_matches(texts, query)

    @Slot("QVariantList")
    def drop(self, urls):
        local = [QUrl(value) for value in urls if isinstance(value, (QUrl, str))]
        self.openPaths(selected([u.toLocalFile() for u in local if u.isLocalFile()]))

    @Slot(str, result=str)
    def pick(self, kind):
        if app.platformName() == "offscreen":
            return ""
        if kind == "media":
            fs, _ = QFileDialog.getOpenFileNames(None, "Open media", "", MEDIA_FILTER)
            if fs:
                self.openPaths(selected(fs))
            return ""
        f, _ = QFileDialog.getOpenFileName(None, kind, "", pick_filter(kind))
        return QUrl.fromLocalFile(f).toString() if f else ""

    @Slot(QUrl)
    @Slot(QUrl, bool)
    @Slot(QUrl, bool, str)
    def load(self, url, secondary=False, encoding="auto"):
        try:
            link = captionlinks.source(url, encoding, self.temp.name)
            rows = cues(url.toLocalFile(), allow_plain=not secondary, encoding=encoding)
            if not rows:
                self.notice.emit("Choose timed lyrics or subtitles")
            else:
                (self.secondWords if secondary else self.words).emit(rows)
                self.captionFiles[int(secondary)] = link
        except (OSError, ValueError):
            self.notice.emit("Could not read timed text")

    @Slot(str)
    def copy(self, s):
        QApplication.clipboard().setText(s)
        self.notice.emit("Copied")

    @Slot()
    def copyFrame(self):
        from macnative import copy_frame_to_clipboard

        _, msg = copy_frame_to_clipboard(a)
        self.notice.emit(msg)

    @Slot()
    def reveal(self):
        if self.last and app.platformName() != "offscreen":
            QDesktopServices.openUrl(QUrl.fromLocalFile(str(self.last.parent)))

    @Slot()
    def clearCaptionFiles(self):
        self.captionFiles = [None, None]

    @Slot(QUrl, result=bool)
    def hasCaptionLink(self, url):
        slot = captionlinks.key(url)
        return bool(slot and studio.settings.contains(slot))

    @Slot(QUrl, bool, float, float, result=bool)
    @Slot(QUrl, bool, float, float, float, result=bool)
    def rememberCaptions(self, url, dual, delay, rate, second_delay=0):
        try:
            return captionlinks.save(studio.settings, url, self.captionFiles[:2 if dual else 1], delay, rate, second_delay)
        except (OSError, ValueError, RuntimeError):
            return False

    @Slot(QUrl, result=bool)
    def forgetCaptions(self, url):
        slot = captionlinks.key(url)
        if not slot:
            return False
        studio.settings.remove(slot)
        studio.settings.sync()
        return studio.settings.status() == studio.settings.Status.NoError

    @Slot(QUrl, bool)
    def sidecar(self, url, music=False):
        try:
            saved = captionlinks.restore(studio.settings, url, self.temp.name)
        except (OSError, ValueError, KeyError, TypeError, RuntimeError, RecursionError, OverflowError):
            self.notice.emit("Saved subtitles unavailable. Load the files again.")
            return
        if saved:
            rows, links, delay, rate, second_delay = saved
            self.words.emit(rows[0])
            if len(rows) == 2:
                self.secondWords.emit(rows[1])
            self.captionFiles[:len(links)] = links
            root.setProperty("secondDelay", second_delay)
            root.setProperty("lineDelay", delay)
            root.setProperty("cueRate", rate)
            root.findLine()
            return
        if not url.isLocalFile():
            return
        f = Path(url.toLocalFile())
        if music:
            self.songText.request(f)
            return
        for ext in [".lrc", ".srt", ".vtt", ".ass", ".ssa", ".txt"]:
            path = f.with_suffix(ext)
            if path.is_file():
                self.load(QUrl.fromLocalFile(str(path)))
                return


    @Slot()
    def cancelSongText(self):
        self.songText.cancel()

    @Slot(result=str)
    def poster(self):
        for key in (QMediaMetaData.CoverArtImage, QMediaMetaData.ThumbnailImage):
            im = a.metaData().value(key)
            if isinstance(im, QImage) and not im.isNull():
                path = Path(self.temp.name) / "poster.jpg"
                if im.scaled(200, 264, Qt.KeepAspectRatio, Qt.SmoothTransformation).save(str(path)):
                    return QUrl.fromLocalFile(str(path)).toString()
        return ""

    @Slot(result=str)
    def artwork(self):
        for key in (QMediaMetaData.CoverArtImage, QMediaMetaData.ThumbnailImage):
            im = a.metaData().value(key)
            if isinstance(im, QImage) and not im.isNull():
                tone = im.scaled(
                    1, 1, Qt.IgnoreAspectRatio, Qt.SmoothTransformation
                ).pixelColor(0, 0)
                tone.setHsv(
                    max(0, tone.hsvHue()),
                    min(185, tone.hsvSaturation()),
                    min(130, max(65, tone.value())),
                )
                self.palette.emit(tone.name())
                path = Path(self.temp.name) / (uuid.uuid4().hex + ".jpg")
                if im.scaled(
                    960, 960, Qt.KeepAspectRatio, Qt.SmoothTransformation
                ).save(str(path)):
                    return QUrl.fromLocalFile(str(path)).toString()
        return ""

    @Slot()
    def clearSeekPictures(self):
        task = self.background.pop("preview", None)
        if task:
            task.kill()
        self.preview.emit("")
        for image in self.seekPictures.values():
            self.removeTemp(image)
        self.seekPictures.clear()

    @Slot()
    def resetTasks(self):
        self.clearSeekPictures()
        for p in Path(self.temp.name).glob("*"):
            if not p.name.startswith("thumb-") and p.suffix in (
                ".flac",
                ".jpg",
                ".srt",
            ):
                try:
                    p.unlink()
                except OSError:
                    pass
        for task in list(self.background.values()):
            task.kill()
        self.background.clear()

    @Slot()
    def cancelSound(self):
        for name in ("enhanced", "Voice", "Night", "Lift", "Treble", "Backing", "EQ"):
            task = self.background.pop(name, None)
            if task is not None:
                task.kill()

    @Slot(str, float)
    def request(self, kind, at):
        if kind in self.background:
            self.background.pop(kind).kill()
        if kind == "preview":
            self.preview.emit("")
            if not (0 <= at <= a.duration() and a.isSeekable() and
                    a.source().isLocalFile() and a.source().toLocalFile() and
                    a.activeVideoTrack() >= 0):
                return
            at = min(round(at), max(0, a.duration() - round(self.frameTime())))
            key = (a.source().toString(), a.activeVideoTrack(), at)
            cached = self.seekPictures.pop(key, None)
            if cached and cached.is_file():
                self.seekPictures[key] = cached
                self.preview.emit(QUrl.fromLocalFile(str(cached)).toString())
                return
        if at < 0:
            return
        if not exe("ffmpeg"):
            return self.notice.emit("Could not find FFmpeg")
        uid = uuid.uuid4().hex
        args = [
            "-nostdin",
            "-v",
            "error",
            "-threads",
            "2",
            "-protocol_whitelist",
            "file,pipe",
        ]
        src = a.source()
        if kind == "preview":
            args += [
                "-ss",
                str(at / 1000),
                "-i",
                src.toLocalFile(),
                "-map", f"0:v:{key[1]}",
                "-frames:v", "1",
                "-an", "-sn",
                "-filter_threads", "1", "-threads", "1",
                "-vf", "scale=192:108:force_original_aspect_ratio=decrease",
            ]
            ext = ".jpg"
        elif kind in ("enhanced", "Voice", "Night", "Lift", "Treble", "Backing", "EQ"):
            if a.duration() > 1200000:
                return self.notice.emit(
                    "Sound previews support tracks up to 20 minutes"
                )
            original_url = QUrl(root.property("original"))
            if not original_url.isLocalFile() or not original_url.toLocalFile():
                return self.notice.emit("Choose a local file first")
            original = original_url.toLocalFile()
            if kind=="Backing" and not stereo(original):
                return self.notice.emit("Could not confirm a stereo track")
            eq = ""
            if kind == "EQ":
                values = root.property("pendingSound")
                try:
                    eq = filters(
                        values.toVariant() if hasattr(values, "toVariant") else values
                    )
                except (TypeError, ValueError):
                    return self.notice.emit("Could not read sound settings")
                if not eq:
                    return self.enhanced.emit(QUrl.fromLocalFile(original))
            args += [
                "-i",
                original,
                "-filter_threads",
                "1",
                "-vn",
                "-af",
                {
                    "EQ": eq,
                    "Backing": BACKING,
                    "Voice": "highpass=f=90,equalizer=f=2500:t=q:w=1:g=3",
                    "Night": "acompressor=threshold=0.08:ratio=5:attack=8:release=250:makeup=2",
                    "Lift": "volume=5dB",
                    "Treble": "treble=g=3",
                    "enhanced": "bass=g=4:f=90:w=0.7",
                }[kind]
                + ",alimiter=limit=0.95:level=false:latency=1",
                "-c:a",
                "flac",
            ]
            ext = ".flac"
        else:
            if not src.isLocalFile() or not src.toLocalFile():
                return self.notice.emit("Choose a local file first")
            args += ["-i", src.toLocalFile(), "-map", f"0:s:{max(0,a.activeSubtitleTrack())}", "-c:s", "srt"]
            ext = ".srt"
        f = Path(self.temp.name) / (uid + ext)
        task = QProcess(self)
        self.background[kind] = task
        if kind == "preview":
            task.setStandardErrorFile(QProcess.nullDevice())
            timeout = QTimer(task)
            timeout.setSingleShot(True)
            timeout.timeout.connect(task.kill)
            timeout.start(3000)

        def ready(code, status):
            task.deleteLater()
            if self.background.get(kind) is not task:
                self.removeTemp(f)
                return
            self.background.pop(kind)
            if src != a.source():
                self.removeTemp(f)
                return
            if code or not f.is_file():
                self.removeTemp(f)
                if kind != "preview":
                    if (
                        kind == "EQ"
                        and "rubberband" in eq
                        and b"No such filter" in bytes(task.readAllStandardError())
                    ):
                        self.notice.emit(
                            "Could not shift pitch. Install FFmpeg with Rubber Band."
                        )
                    else:
                        self.notice.emit("Could not prepare this track")
                return
            url = QUrl.fromLocalFile(str(f))
            if kind == "preview":
                if a.activeVideoTrack() != key[1]:
                    self.removeTemp(f)
                    return
                self.seekPictures[key] = f
                if len(self.seekPictures) > 12:
                    self.removeTemp(self.seekPictures.pop(next(iter(self.seekPictures))))
                self.preview.emit(url.toString())
            elif kind in ("enhanced", "Voice", "Night", "Lift", "Treble", "Backing", "EQ"):
                self.enhanced.emit(url)
                for stale in f.parent.glob("*.flac"):
                    if stale != f:
                        try:
                            stale.unlink()
                        except OSError:
                            pass
            else:
                self.load(url)
                self.removeTemp(f)

        task.finished.connect(ready)
        task.errorOccurred.connect(
            lambda err: ready(1, None) if err == QProcess.FailedToStart else None
        )
        if kind == "enhanced":
            task.finished.disconnect(ready)

            def measured(code, status):
                if self.background.get(kind) is not task or code:
                    ready(1, status)
                    return
                level = gain(bytes(task.readAllStandardOutput()))
                args[args.index("-af") + 1] = args[args.index("-af") + 1].replace(
                    "g=4:", f"g={level}:"
                )
                task.finished.disconnect(measured)
                task.finished.connect(ready)
                task.start(exe("ffmpeg"), args + [str(f)])

            task.finished.connect(measured)
            task.start(
                exe("ffmpeg"),
                [
                    "-v",
                    "error",
                    "-nostdin",
                    "-protocol_whitelist",
                    "file,pipe",
                    "-ss",
                    str(max(0, min(a.position(), a.duration() - 8000)) / 1000),
                    "-i",
                    original,
                    "-t",
                    "8",
                    "-vn",
                    "-ac",
                    "1",
                    "-ar",
                    "8000",
                    "-f",
                    "s16le",
                    "pipe:1",
                ],
            )
        else:
            task.start(exe("ffmpeg"), args + [str(f)])

    @Slot(result=float)
    def otherStep(self):
        return 1000 / (b.metaData().value(QMediaMetaData.VideoFrameRate) or 25)

    @Slot(result=float)
    def frameTime(self):
        rate = a.metaData().value(QMediaMetaData.VideoFrameRate)
        return 1000 / (rate or 25)

    @Slot()
    def thumbnails(self):
        self.stopStrip()
        src = a.source()
        if (
            not exe("ffmpeg")
            or not a.duration()
            or not src.isLocalFile()
            or not src.toLocalFile()
        ):
            return
        p = self.strip = QProcess(self)
        f = self.temp.name + "/" + uuid.uuid4().hex + ".jpg"
        args = [
            "-nostdin",
            "-protocol_whitelist",
            "file,pipe",
            "-loglevel",
            "error",
            "-threads",
            "2",
            "-i",
            src.toLocalFile(),
            "-an",
            "-vf",
            f"fps={12000/a.duration()}:round=up,scale=144:82:force_original_aspect_ratio=increase,crop=144:82,tile=12x1",
            "-frames:v",
            "1",
            f,
        ]
        if a.duration() > 60000:
            args[args.index("-i") : args.index("-i")] = ["-skip_frame", "nokey"]

        def ready(code, status):
            p.deleteLater()
            if p is self.strip:
                self.strip = None
                if code == 0:
                    self.stripPath = Path(f)
                    self.frames.emit(QUrl.fromLocalFile(f).toString())
                    return
            self.removeTemp(Path(f))

        p.finished.connect(ready)
        p.errorOccurred.connect(
            lambda err: ready(1, None) if err == QProcess.FailedToStart else None
        )
        p.start(exe("ffmpeg"), args)

    @staticmethod
    def removeTemp(path):
        try:
            path.unlink(missing_ok=True)
        except OSError:
            pass

    @Slot()
    def stopStrip(self):
        task, self.strip = self.strip, None
        if task:
            task.kill()
        if self.stripPath:
            self.removeTemp(self.stripPath)
            self.stripPath = None

    @Slot(bool)
    def closeAfter(self, cancel):
        if not self.job:
            return view.close()
        self.closing = True
        if cancel:
            self.cancel()

    @property
    def last(self):
        return self._last

    @last.setter
    def last(self, value):
        self._last = value
        if value is None:
            self.lastMedia = None
        else:
            p = Path(value)
            if p.suffix[1:].lower() in PLAYABLE:
                self.lastMedia = p

    @Slot()
    def playCopy(self):
        target = self.lastMedia
        if target and target.is_file():
            self.openPaths([target])
        else:
            self.notice.emit("No saved copy to play yet")

    @Slot()
    def cancel(self):
        if self.job:
            self.job.kill()

    @Slot(str, int, "QVariantList", "QVariantList")
    def savePair(self, view, height, cropA, cropB):
        modes = {"Pair":"Comparison", "A":"Video A", "B":"Video B", "Difference":"Difference"}
        if view not in modes or not root.property("compare"):
            return self.notice.emit("Choose a comparison first")
        self.save(modes[view], 0, a.duration(), 0, 0, 1, 1, height, (cropA, cropB))

    @Slot(int, result="QVariantMap")
    def estimateSize(self, mb):
        if not a.hasVideo() or a.activeVideoTrack() < 0:
            return {}
        return size_budget(mb, a.duration(), a.activeAudioTrack() >= 0)

    @Slot(int)
    def fitSize(self, mb):
        budget = self.estimateSize(mb)
        if not budget:
            return self.notice.emit("Choose a larger size or a shorter video")
        if not exe("ffprobe"):
            return self.notice.emit("Install FFprobe to verify the copy")
        self.save("Convert", 0, a.duration(), 0, 0, 1, 1, budget=budget)

    @Slot(str, float, float, float, float, float, float)
    def save(self, mode, lo, hi, x, y, w, h, view_height=360, crops=(None,None), sound_plan=None, budget=None):
        comparing = mode in ("Comparison", "Difference", "Video A", "Video B")
        if self.job:
            return self.notice.emit("Finish the current export first")
        self.stopStrip()
        self.clearThumbs()
        if not exe("ffmpeg"):
            return self.notice.emit("Install FFmpeg to export")
        source_url = QUrl(root.property("original"))
        src = Path(source_url.toLocalFile())
        recovering = mode == "Recover"
        if recovering:
            if (not source_url.isLocalFile() or source_url.authority() or not src.is_absolute()
                    or not src.is_file() or src.suffix.lower() in (".m3u", ".m3u8", ".pls", ".cue", ".rewave")):
                return self.notice.emit("Choose a local media file first")
            verifier = exe("ffprobe")
            if not verifier:
                return self.notice.emit("Install FFprobe to verify the copy")
        if mode == "Backing" and not stereo(src):
            return self.notice.emit("Could not confirm a stereo track")
        editing = mode in ("Clip", "Cut") and root.property("edit") == mode
        crop_edit = mode in ("Crop", "Frame") and root.property("edit") == "Crop"
        extract = editing and root.property("exportFlac")
        if extract and a.activeAudioTrack() < 0:
            return self.notice.emit("Choose an audio track first")
        audio = extract or not a.hasVideo()
        ext = "flac" if extract else {
            "Repack": "mkv",
            "Recover": "mkv",
            "Backing": "flac",
            "Wave": "wav",
            "Sheet": "jpg",
            "Frame": "png",
            "GIF": "gif",
            "Audio": "flac",
            "Transcript": "srt",
        }.get(mode, "m4a" if audio else "mp4")
        folder = self.folder / (
            {
                "Join": "Edits",
                "Mix": "Edits",
                "Replace": "Edits",
                "Convert": "Edits",
                "Repack": "Edits",
                "Recover": "Recovered",
                "Backing": "Audio",
                "Wave": "Audio",
                "Sheet": "Frames",
                "Mute": "Edits",
                "Mirror": "Edits",
                "Rotate": "Edits",
                "Audio": "Audio",
                "Transcript": "Transcripts",
            }.get(mode, mode + "s")
        )
        if comparing:
            folder = self.folder / "Comparisons"
        if mode in FILTERS:
            if audio:
                return self.notice.emit("Choose a video first")
            size = a.metaData().value(QMediaMetaData.Resolution)
            if mode == "Upscale" and (
                not size or size.width() * size.height() > 3840 * 2160
            ):
                return self.notice.emit("Choose a source up to 4K for 2× enlargement")
            folder = self.folder / "Edits"
        if audio and mode in ("Clip", "Cut"):
            folder = self.folder / "Audio"
        try:
            folder.mkdir(parents=True, exist_ok=True)
        except OSError:
            return self.notice.emit("Cannot write to Downloads")
        if mode == "GIF" and hi - lo > 60000:
            return self.notice.emit("Choose up to 60 seconds for a GIF")
        speed = root.property("exportSpeed") if editing else 1
        gain = root.property("exportGain") if editing else 1
        turn = root.property("exportTurn") if (editing or crop_edit) and not extract else 0
        fade = root.property("exportFade") if editing else 0
        if turn not in (0, 90, 180, 270) or (audio and turn) or fade not in (0, .25, .5, 1):
            return self.notice.emit("Check rotation and fades")
        if speed not in (.5, .75, 1, 1.25, 1.5, 2) or gain not in (0, .5, 1) or (audio and not gain):
            return self.notice.emit("Check export settings")
        stem = f"{src.stem[:48]} · {mode}"
        dest = folder / f"{stem}.{ext}"
        out = folder / ("." + uuid.uuid4().hex + "." + ext)
        args = [
            "-nostdin",
            "-v",
            "error",
            "-n",
            "-threads",
            "3",
            "-protocol_whitelist",
            "file,pipe",
        ]
        if mode == "Frame":
            dur = a.duration() or hi
            if dur > 0:
                margin = max(100, round(self.frameTime() * 1.5))
                lo = max(0, min(lo, max(0, dur - margin)))
            else:
                lo = max(0, lo)
        if not comparing and mode not in (
            "Cut",
            "Join",
            "Mix",
            "Replace",
            "Repack",
            "Recover",
            "Convert",
        ):
            args += ["-ss", str(lo / 1000)]
        if recovering:
            # Work only with the local packets available at this attempt.
            args += ["-fflags", "+discardcorrupt+genpts", "-err_detect", "ignore_err"]
        if extract:
            # Skip picture decoding even for multi-cut timelines.
            args += ["-vn", "-sn", "-dn"]
        # Limit input before changing the playback clock.
        duration_args = ["-t", str(max(0.05, (hi - lo) / 1000))]
        if speed != 1 and mode == "Clip":
            args += duration_args
        args += ["-i", str(src)]
        input_end = len(args)
        if speed == 1 and not comparing and mode not in (
            "Cut",
            "Join",
            "Mix",
            "Replace",
            "Repack",
            "Recover",
            "Convert",
            "Frame",
        ):
            args += duration_args
        if mode in ("Join", "Mix", "Replace"):
            part = sound_plan["file"] if sound_plan else self.pick(
                "Choose a second video" if mode == "Join" else "Choose audio"
            )
            if not part:
                return
            args += ["-protocol_whitelist", "file,pipe", "-i", QUrl(part).toLocalFile()]
            if mode == "Join":
                rect = a.metaData().value(QMediaMetaData.Resolution)
                if not rect:
                    return self.notice.emit("Choose a video first")
                w, h = rect.width() // 2 * 2, rect.height() // 2 * 2
                chain = []
                for i in (0, 1):
                    chain.append(
                        f"[{i}:v:0]scale={w}:{h}:force_original_aspect_ratio=decrease,pad={w}:{h}:(ow-iw)/2:(oh-ih)/2,setsar=1,setpts=PTS-STARTPTS[v{i}]"
                    )
                if a.hasAudio():
                    chain += [
                        f"[{i}:a:0]aresample=48000,aformat=channel_layouts=stereo,asetpts=PTS-STARTPTS[a{i}]"
                        for i in (0, 1)
                    ]
                    chain.append("[v0][a0][v1][a1]concat=n=2:v=1:a=1[v][a]")
                else:
                    chain.append("[v0][v1]concat=n=2:v=1:a=0[v]")
                args += ["-filter_complex", ";".join(chain), "-map", "[v]"]
                if a.hasAudio():
                    args += ["-map", "[a]"]
            else:
                mix_duration = a.duration()/1000
                try:
                    args += mix_graph(sound_plan or {}, mix_duration, a.activeVideoTrack(),
                                      a.activeAudioTrack(), mode == "Mix")
                except ValueError as exc:
                    return self.notice.emit(str(exc))
        if budget:
            cap = budget["width"]
            rate = budget["rate"]
            args += ["-filter_threads", "1", "-vf", f"scale='trunc(min({cap},iw)/2)*2':-2",
                     "-crf", "21", "-maxrate", f"{rate}k", "-bufsize", f"{rate}k",
                     "-map_metadata", "-1", "-map_chapters", "-1"]
        elif mode == "Convert":
            args += ["-vf", "scale='min(1280,iw)':-2", "-crf", "26"]
        if mode in FILTERS:
            args += ["-filter_threads", "2", "-vf", FILTERS[mode]]
        if comparing:
            offset = root.property("delta")
            length = (
                min(a.duration() - max(0, -offset), b.duration() - max(0, offset))
                / 1000
            )
            if length <= 0:
                return self.notice.emit("The videos do not overlap")
            layout = {"Comparison":root.property("layoutMode"), "Difference":"Difference",
                      "Video A":"A", "Video B":"B"}[mode]
            sound, audio_map = pair_sound(
                [deck.activeAudioTrack() if deck.hasAudio() else -1 for deck in (a, b)],
                [root.property("gainA"), root.property("gainB")],
            )
            try:
                dimensions = pair_size(layout, view_height)
                graph = pair_filter(layout, root.property("blend"), view_height, crops,
                                    (a.activeVideoTrack(), b.activeVideoTrack()), root.property("swapped")) + sound
            except (ValueError, TypeError, KeyError):
                return self.notice.emit("Check both videos and the crop")

            args = args[:-2] + [
                "-ss",
                str(max(0, -offset) / 1000),
                "-i",
                str(src),
                "-ss",
                str(max(0, offset) / 1000),
                "-protocol_whitelist",
                "file,pipe",
                "-i",
                b.source().toLocalFile(),
                "-filter_complex_threads", "2",
                "-filter_complex",
                graph,
                "-map",
                "[out]",
                *audio_map,
                "-t",
                str(length),
            ]
        # A rendered edit follows the selected streams. FFmpeg's automatic
        # choice can otherwise prefer another language with more channels.
        selected_sound = a.activeAudioTrack() if gain else -1
        sound_fx = []
        if speed != 1:
            sound_fx.append(f"atempo={speed}")
        if gain == .5:
            sound_fx.append("volume=0.5")
        video_fx = f"settb=AVTB,setpts=PTS/{speed}" if speed != 1 else ""
        selected_picture = -1 if extract else a.activeVideoTrack()
        render = mode in ("Clip", "Crop", "Rotate", "Mirror", "Convert") or mode in FILTERS
        if render or mode in ("Frame", "Sheet", "GIF", "Mute"):
            if not audio and selected_picture >= 0:
                args += ["-map", f"0:v:{selected_picture}"]
        if render or mode in ("Audio", "Wave", "Transcript"):
            if selected_sound >= 0:
                args += ["-map", f"0:a:{selected_sound}"]
            elif audio or mode in ("Audio", "Wave", "Transcript"):
                return self.notice.emit("Choose an audio track first")
            else:
                args += ["-an"]
        crop_filter = ""
        if mode in ("Crop", "Frame", "GIF", "Clip", "Cut") and (crop_edit or (x, y, w, h) != (0, 0, 1, 1)):
            if not (0 <= x < 1 and 0 <= y < 1 and 0 < w <= 1 and 0 < h <= 1
                    and x+w <= 1.000001 and y+h <= 1.000001):
                return self.notice.emit("Reset the crop area")
            crop_filter = display_crop(x, y, w, h)

        length_ms = hi - lo
        if mode == "Cut":
            if selected_sound < 0:
                args += ["-an"]
            spans = root.property("cuts")
            sections = kept(
                a.duration(),
                [
                    *(
                        spans.toVariant()
                        if hasattr(spans, "toVariant")
                        else spans or []
                    ),
                    [lo, hi],
                ],
            )
            if not sections:
                return self.notice.emit("Leave some media outside the cut")
            length_ms = sum(end - start for start, end in sections)
        # Process the joined result once. Crop in source coordinates before
        # rotating, then fade the outer ends on the final playback clock.
        rotation = {0: "", 90: "transpose=clock", 180: "hflip,vflip", 270: "transpose=cclock"}[turn]
        flip = root.property("exportFlip") if (editing or crop_edit) and not extract else 0
        tilt = root.property("exportTilt") if (editing or crop_edit) and not extract else 0
        if flip not in (0, 1, 2) or not -10 <= tilt <= 10 or (audio and (flip or tilt)):
            return self.notice.emit("Check flip and angle")
        straighten = ""
        if tilt:
            from math import radians, sin, cos
            angle = radians(tilt)
            # Fit a rectangle of the same aspect ratio inside the rotated frame.
            scale = f"({cos(angle):.10f}+{abs(sin(angle)):.10f}*max(iw/ih,ih/iw))"
            straighten = (f"rotate={angle:.10f}:ow='trunc(iw/{scale}/2)*2':"
                          f"oh='trunc(ih/{scale}/2)*2'")
        picture_fx = [crop_filter, rotation, ("", "hflip", "vflip")[flip], straighten, video_fx]
        if fade:
            seconds = length_ms / (1000 * speed)
            edge = min(fade, seconds / 2)
            for target, name in ((picture_fx, "fade"), (sound_fx, "afade")):
                target.extend([f"{name}=in:st=0:d={edge:.9f}",
                               f"{name}=out:st={seconds-edge:.9f}:d={edge:.9f}"])
        picture_chain = ",".join(filter(None, picture_fx))
        if mode == "Cut":
            filters = []
            pads = ""
            for i, (s, e) in enumerate(sections):
                for tag, prefix, idx in [
                    ("v", "", selected_picture),
                    ("a", "a", selected_sound),
                ]:
                    if idx < 0:
                        continue
                    filters.append(
                        f"[0:{tag}:{idx}]{prefix}trim={s/1000}:{e/1000},{prefix}setpts=PTS-STARTPTS[{tag}{i}]"
                    )
                    pads += f"[{tag}{i}]"
            filters.append(
                pads
                + f"concat=n={len(sections)}:v={int(selected_picture >= 0)}:a={int(selected_sound >= 0)}"
            )
            # Apply tempo once to the joined timeline, preserving pitch across cuts.
            if picture_chain or sound_fx:
                outputs = []
                for idx, tag, effect in ((selected_picture, "v", picture_chain or "null"),
                                         (selected_sound, "a", ",".join(sound_fx) or "anull")):
                    if idx >= 0:
                        filters[-1] += f"[joined{tag}]"
                        outputs.append(f"[joined{tag}]{effect}")
                filters.extend(outputs)
            args += ["-filter_complex_threads", "2", "-filter_complex", ";".join(filters)]
        if mode == "Cut" or (mode == "Clip" and video_fx):
            # Concat can omit the last packet duration. Keep presentation times
            # while supplying a nominal duration for the final video sample.
            rate = a.metaData().value(QMediaMetaData.VideoFrameRate)
            if not audio and rate and 0 < rate <= 1000:
                rate *= speed
                if video_fx:
                    args += ["-enc_time_base:v", "1:90000"]
                args += ["-fps_mode", "passthrough", "-bsf:v", f"setts=pts=PTS:dts=DTS:duration=if(gt(DURATION\\,0)\\,DURATION\\,1/({rate}*TB))"]
        if mode == "Rotate":
            args += ["-vf", "transpose=1"]
        if mode == "Mirror":
            args += ["-vf", "hflip"]
        if mode == "Mute":
            args += ["-an"]
        if mode in ("Crop", "Frame") and picture_chain:
            args += ["-vf", picture_chain]
        if mode == "Clip":
            if picture_chain and not audio:
                args += ["-vf", picture_chain]
            if sound_fx and selected_sound >= 0:
                args += ["-af", ",".join(sound_fx)]
        if recovering:
            args += ["-map", "0:V:0?", "-map", "0:a:0?", "-map_metadata", "-1",
                     "-map_chapters", "-1", "-c", "copy", "-avoid_negative_ts", "make_zero"]
        elif mode == "Repack":
            args += ["-map", "0:v?", "-map", "0:a?", "-map", "0:s?", "-c", "copy"]
        elif mode == "Backing":
            args += ["-vn","-af",BACKING,"-c:a","flac"]
        elif mode == "Wave":
            args += ["-vn", "-c:a", "pcm_s24le"]
        elif mode == "Sheet":
            args += [
                "-vf",
                f"fps={12/max(.001,a.duration()/1000)}:round=up,scale=320:-2,tile=4x3",
                "-update", "1",
                "-frames:v",
                "1",
                "-an",
            ]
        elif mode == "Frame":
            args += ["-frames:v", "1", "-an", "-update", "1"]
        elif mode == "GIF":
            filters = ["fps=12"]
            if crop_filter:
                filters.append(crop_filter)
            filters.append("scale=640:-2")
            args += ["-vf", ",".join(filters), "-an"]
        elif mode == "Audio" or extract:
            args += ["-vn", "-c:a", "flac"]
        elif mode == "Transcript":
            if not source_url.isLocalFile() or not src.is_file():
                return self.notice.emit("Choose a local media file first")
            native = native_transcriber()
            cli = None
            model = None
            if not native:
                cli = exe("whisper-cli")
                if not cli:
                    return self.notice.emit("Install whisper-cli for offline transcription")
                model = self.pick("Choose a local Whisper model")
                if not model:
                    return
            wav = str(Path(self.temp.name) / f"voice-{uuid.uuid4().hex}.wav")
            Path(wav).unlink(missing_ok=True)
            args += ["-vn", "-ar", "16000", "-ac", "1", wav]
        else:
            if not audio:
                args += [
                    "-c:v",
                    "libx264",
                    "-preset",
                    "veryfast",
                    "-pix_fmt",
                    "yuv420p",
                    "-threads",
                    "4",
                ]
            args += ["-c:a", "aac", "-b:a", "128k" if budget else "192k", "-movflags", "+faststart"]
            if budget and selected_sound >= 0:
                args += ["-ac", "2"]
        subtitle_file = None
        if editing and not audio:
            rows = root.property("exportCues")
            rows = rows.toVariant() if hasattr(rows, "toVariant") else rows
            if rows:
                spans = sections if mode == "Cut" else [(lo, hi)]
                adjusted = edit_cues(rows, spans, speed)
                if not adjusted:
                    return self.notice.emit("No subtitles in this edit. Choose Off or change the range.")
                subtitle_file = Path(self.temp.name) / (uuid.uuid4().hex + ".subtmp")
                try:
                    subtitle_file.write_text(timed(adjusted, "srt", length_ms / speed, 0), encoding="utf-8")
                except OSError:
                    subtitle_file.unlink(missing_ok=True)
                    return self.notice.emit("Couldn’t prepare subtitles")
                args[input_end:input_end] = ["-protocol_whitelist", "file", "-f", "srt", "-i", str(subtitle_file)]
                args += ["-map", "1:s:0", "-c:s", "mov_text", "-disposition:s:0", "0"]
        if mode != "Transcript":
            args += [str(out)]
        encode_retry = None
        if mode in ("Mix", "Replace") and src.suffix.lower() in (".mp4", ".mov", ".m4v"):
            # Sound edits leave compressed picture packets untouched where possible.
            tracks = a.videoTracks()
            codec = tracks[selected_picture].value(QMediaMetaData.VideoCodec) if 0 <= selected_picture < len(tracks) else None
            if codec in (QMediaFormat.VideoCodec.H264, QMediaFormat.VideoCodec.H265):
                encode_retry = args
                args = args[:args.index("-c:v")] + ["-c:v", "copy"] + args[args.index("-c:a"):]
        p = self.job = QProcess(self)
        if recovering:
            # Damaged inputs can emit a warning per packet.
            p.setStandardErrorFile(QProcess.nullDevice())
        self.partial = out
        self.closing = False
        self.notice.emit("Saving…")

        def done(code, status):
            nonlocal encode_retry
            if (encode_retry and code and status == QProcess.NormalExit
                    and p.program() == exe("ffmpeg") and not self.closing):
                retry, encode_retry = encode_retry, None
                try:
                    out.unlink(missing_ok=True)
                except OSError:
                    self.job = None
                    p.deleteLater()
                    self.finished.emit("Could not remove the partial export")
                    return
                p.start(exe("ffmpeg"), retry)
                return
            if subtitle_file:
                subtitle_file.unlink(missing_ok=True)
            if (
                code == 0
                and status == QProcess.NormalExit
                and mode == "Transcript"
                and p.program() == exe("ffmpeg")
                and not self.closing
            ):
                p.readAllStandardError()
                if native:
                    p.start(native, [wav, str(out)])
                else:
                    p.start(
                        cli,
                        [
                            "-m",
                            QUrl(model).toLocalFile(),
                            "-f",
                            wav,
                            "-l",
                            "auto",
                            "-osrt",
                            "-of",
                            str(out.with_suffix("")),
                        ],
                    )
                return
            if (
                not code
                and mode != "Transcript"
                and p.program() == exe("ffmpeg")
                and (verifier if recovering else exe("ffprobe"))
            ):
                p.start(
                    verifier if recovering else exe("ffprobe"),
                    [
                        *(["-f", "image2", "-pattern_type", "none"] if mode in ("Frame","Sheet") else []),
                        "-v",
                        "error",
                        *(["-protocol_whitelist", "file,pipe", "-threads", "1", "-read_intervals", "%+2",
                           "-count_frames"] if recovering else []),
                        "-show_entries",
                        "stream=codec_type,codec_name,width,height,duration,nb_read_frames:stream_tags=language:format=duration",
                        "-of",
                        "json",
                        str(out),
                    ],
                )
                return
            if not code and p.program() == (verifier if recovering else exe("ffprobe")):
                try:
                    streaminfo = json.loads(bytes(p.readAllStandardOutput()))
                    tracks = streaminfo["streams"]
                    if budget:
                        pictures = [t for t in tracks if t["codec_type"] == "video"]
                        sound_count = sum(t["codec_type"] == "audio" for t in tracks)
                        if (len(pictures) != 1 or pictures[0]["codec_name"] != "h264"
                                or pictures[0]["width"] > budget["width"]
                                or sound_count != int(selected_sound >= 0)
                                or abs(float(streaminfo["format"]["duration"]) - hi/1000) > .25):
                            code = 1
                    if mode in ("Mix","Replace"):
                        sound_tracks=[t for t in tracks if t.get("codec_type")=="audio"]
                        if (sum(t.get("codec_type") == "video" for t in tracks) != 1
                                or len(sound_tracks) != 1 or sound_tracks[0].get("codec_name") != "aac"
                                or abs(float(sound_tracks[0]["duration"]) - mix_duration) > .08):
                            code=1
                        elif sound_plan and sound_plan["language"]!="und" and sound_tracks[0].get("tags",{}).get("language")!=sound_plan["language"]:
                            code=1
                    if subtitle_file and sum(t.get("codec_name") == "mov_text" for t in tracks) != 1:
                        code = 1
                    if extract and (len(tracks) != 1 or tracks[0].get("codec_name") != "flac"):
                        code = 1
                    if render or mode == "Cut":
                        if any(t.get("codec_type") == "audio" for t in tracks) != (selected_sound >= 0):
                            code = 1
                    want = "audio" if mode in ("Audio", "Wave") or audio else "video"
                    if recovering:
                        recovered_ms = round(1000 * float(streaminfo["format"]["duration"]))
                        decoded = {row["codec_type"] for row in tracks
                                   if row.get("codec_type") in ("audio", "video") and
                                   str(row.get("nb_read_frames")).isdigit() and int(row["nb_read_frames"]) > 0}
                        if recovered_ms <= 0 or not decoded:
                            code = 1
                    elif not any(row.get("codec_type") == want for row in tracks):
                        code = 1
                    if (
                        mode
                        in ("Clip", "Cut", "Crop", "Audio")
                        or comparing
                        or mode in FILTERS
                    ):
                        expected = (hi - lo) / 1000
                        if mode == "Cut":
                            expected = (
                                sum(end - start for start, end in sections) / 1000
                            )
                        expected /= speed
                        if comparing:
                            expected = length
                            video = next((t for t in tracks if t.get("codec_type") == "video"), {})
                            if (video.get("width"), video.get("height")) != dimensions:
                                code = 1
                            if any(t.get("codec_type") == "audio" for t in tracks) != (audio_map != ["-an"]):
                                code = 1
                        actual = float(streaminfo["format"]["duration"])
                        if abs(actual - expected) > max(0.22, expected * 0.01):
                            code = 1
                except (KeyError, ValueError, TypeError, OverflowError):
                    code = 1
            transcript_err = ""
            if mode == "Transcript":
                if code and native and p.program() == native:
                    err_text = bytes(p.readAllStandardError()).decode("utf-8", "replace").strip()
                    if "No speech detected" in err_text:
                        transcript_err = "No speech detected"
                Path(wav).unlink(missing_ok=True)
                if not code:
                    try:
                        if not cues(out):
                            code = 1
                            transcript_err = "No speech detected"
                    except (ValueError, OSError):
                        code = 1
            self.job = None
            p.deleteLater()
            if self.closing:
                QTimer.singleShot(0, view.close)
            nonlocal dest
            if budget and not code and out.exists() and out.stat().st_size > budget["limit"]:
                out.unlink(missing_ok=True)
                self.finished.emit("Copy exceeded the limit. Choose a larger size.")
                return
            if code or not out.exists() or not out.stat().st_size:
                out.unlink(missing_ok=True)
                self.finished.emit(
                    "Export stopped"
                    if status == QProcess.CrashExit
                    else "No readable copy yet. Retry when more data is available." if recovering
                    else transcript_err or "Cannot export this selection"
                )
                return
            try:
                count = 1
                while True:
                    try:
                        try:
                            os.link(out, dest)
                        except FileExistsError:
                            raise
                        except OSError:
                            dst = dest.open("xb")
                            try:
                                with dst, out.open("rb") as source:
                                    shutil.copyfileobj(source, dst)
                            except OSError:
                                # Buffered writes can fail on close too.
                                dest.unlink(missing_ok=True)
                                raise
                        break
                    except FileExistsError:
                        count += 1
                        dest = folder / f"{stem} ({count}).{ext}"
                out.unlink()
                self.last = dest
                if mode == "Transcript" and QUrl(
                    root.property("original")
                ).toLocalFile() == str(src):
                    self.load(QUrl.fromLocalFile(str(dest)))
                if recovering:
                    label = "Picture and sound" if len(decoded) == 2 else "Picture" if "video" in decoded else "Sound"
                    self.recovered.emit(source_url.toString(), QUrl.fromLocalFile(str(dest)).toString(),
                                        recovered_ms, hi, label)
                size_text = f" · {dest.stat().st_size/1_000_000:.2f} MB" if budget else ""
                self.finished.emit("Saved to " + folder.name + size_text + "   ↗")
            except OSError:
                out.unlink(missing_ok=True)
                self.finished.emit("Cannot save to Downloads")

        p.finished.connect(done)
        p.errorOccurred.connect(
            lambda e: done(1, None) if e == QProcess.FailedToStart else None
        )
        p.start(exe("ffmpeg"), args)


class ExportCloseFilter(QObject):
    def eventFilter(self, window, event):
        if event.type() == QEvent.Close and desk.job is not None and window.rootObject():
            window.rootObject().askClose()
            event.ignore()
            return True
        return False


class App(QApplication):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, **kwargs)
        self._pending_open = []
        self._open_ready = False
        self._open_timer = QTimer(self)
        self._open_timer.setSingleShot(True)
        self._open_timer.setInterval(35)
        self._open_timer.timeout.connect(self._flush_open)

    def enable_file_open(self):
        self._open_ready = True
        if self._pending_open:
            self._open_timer.start(35)

    def _flush_open(self):
        if not self._open_ready or not self._pending_open:
            return
        batch = self._pending_open[:]
        self._pending_open.clear()
        desk.openPaths(batch)
        if self.platformName() != "offscreen":
            if view.visibility() == view.Visibility.Minimized:
                view.showNormal()
            elif not view.isVisible():
                view.show()
            view.raise_()
            view.requestActivate()

    def event(self, e):
        if e.type() == QEvent.FileOpen:
            path = ""
            if hasattr(e, "file"):
                path = e.file() or ""
            if not path and hasattr(e, "url"):
                url = e.url()
                if url.isLocalFile():
                    path = url.toLocalFile()
            if path:
                try:
                    valid = Path(path).is_file() or Path(path).is_dir()
                except OSError:
                    valid = False
                if valid:
                    if path not in self._pending_open:
                        self._pending_open.append(path)
                    if self._open_ready:
                        self._open_timer.start(35)
                    return True
        return super().event(e)


app = App(sys.argv[:1])
if sys.platform == "darwin" and app.font().family() == "Sans Serif":
    font = app.font()
    font.setFamily(".AppleSystemUIFont")
    app.setFont(font)
app.setApplicationName("Rewave")
desk = Desk()
view = QQuickView()
closeFilter = ExportCloseFilter(view)
view.installEventFilter(closeFilter)
view.engine().addImageProvider("covers", Covers())
studio = Studio(desk, view)
studio.discardRecovery.connect(desk.discardRecovery)
albumArt = AlbumArt(desk)
studio.cacheCleared.connect(albumArt.clear)
keyMap = KeyMap(studio)
studyCards = Study(desk, exe)
joinVideo = JoinVideo(desk, exe)
view.setTitle("Rewave")
studio.mac = None
if sys.platform == "darwin" and app.platformName() == "cocoa":
    from macwindow import MacWindow

    app.styleHints().setColorScheme(Qt.ColorScheme.Dark)
    view.setFlags(
        view.flags() | Qt.ExpandedClientAreaHint | Qt.NoTitleBarBackgroundHint
    )
    studio.mac = MacWindow(view)
    view.visibleChanged.connect(
        lambda visible: QTimer.singleShot(0, studio.mac.style) if visible else None
    )
view.setColor(Qt.black)
view.setResizeMode(QQuickView.SizeRootObjectToView)
a, b = QMediaPlayer(), QMediaPlayer()
for deck in (a, b):
    if deck.pitchCompensationAvailability() == QMediaPlayer.PitchCompensationAvailability.Available:
        deck.setPitchCompensation(True)
a.sourceChanged.connect(desk.clearSeekPictures)
a.activeTracksChanged.connect(desk.clearSeekPictures)
studio.cacheCleared.connect(desk.clearSeekPictures)
# Qt tears down audio connections on a decoder thread while the GUI waits.
# Native outputs avoid Python disconnectNotify callbacks during that wait.
outputs = QQmlComponent(view.engine())
outputs.setData(b"import QtMultimedia\nAudioOutput {}", QUrl())
if not outputs.isReady():
    raise RuntimeError(outputs.errorString())
aa, bb = outputs.create(), outputs.create()
aa.setParent(a)
bb.setParent(b)
if app.platformName() == "offscreen":
    aa.setMuted(True)
    bb.setMuted(True)
a.setAudioOutput(aa)
b.setAudioOutput(bb)
difference = Difference((a,b))
view.engine().addImageProvider("difference", difference)
mixdown = Mixdown(desk,a,exe)
trackPicker = Tracks(studio, a, b, exe("ffprobe"))
matcher = Matcher(a, b, exe)
frameSteps = FrameSteps(a, b, exe)
waveform = Waveform(a, exe('ffmpeg'))
booster = AudioBooster(a, waveform, headless=app.platformName() == "offscreen")
listening = Listening(a, (aa, bb, booster), exe("ffmpeg"))
listening.outputsUpdated.connect(booster.checkDefaultDevice)
batch = CaptionBatch(desk)
sources = Sources(desk)
discImage = DiscImage(desk)
markers = Markers(desk)
collection = Collection(desk)
streams = Streams(desk)
podcasts = Podcasts(desk, exe)
capture = Capture(desk)
capture.deck = a
sharing = Share(desk)
looks = Looks(desk)
lookup = Lookup(desk)
continuous = Continuous(desk)
detailsReader = FileDetails(exe, a, view)
from macnative import KeepAwake, NowPlaying, restore_window_geometry, save_window_geometry

keepAwake = KeepAwake(app)
nowPlaying = NowPlaying(app)
loudness = Levels(studio, exe)
studio.cacheCleared.connect(loudness.clear)
studio.cacheCleared.connect(discImage.clear)
desk.skipReady.connect(listening.chapters)
for key, value in dict(
    headless=app.platformName() == "offscreen",
    keepAwake=keepAwake,
    nowPlaying=nowPlaying,
    mixdown=mixdown,
    trackPicker=trackPicker,
    matcher=matcher,
    frameSteps=frameSteps,
    keyMap=keyMap,
    studyCards=studyCards,
    joinVideo=joinVideo,
    listening=listening,
    captionBatch=batch,
    sources=sources,
    discImage=discImage,
    markers=markers,
    collection=collection,
    streams=streams,
    podcasts=podcasts,
    capture=capture,
    sharing=sharing,
    looks=looks,
    lookup=lookup,
    continuous=continuous,
    fileDetails=detailsReader,
    waveform=waveform,
    booster=booster,
    loudness=loudness,
    albumArt=albumArt,
    desk=desk,
    studio=studio,
    mainDeck=a,
    otherDeck=b,
    mainSound=aa,
    otherSound=bb,
    windowView=view,
).items():
    view.rootContext().setContextProperty(key, value)
qml_main = ROOT / "qml" / "Main.qml"
if not qml_main.is_file():
    qml_main = ROOT / "Main.qml"
view.setSource(QUrl.fromLocalFile(str(qml_main)))
root = view.rootObject()
if not root:
    sys.exit(2)
from PySide6.QtCore import QSize

view.setMinimumSize(QSize(760, 480))
view.resize(1160, 680)
if app.platformName() != "offscreen":
    restore_window_geometry(view, studio.settings)
    view.show()
if studio.mac:
    studio.mac.style()


def shutdown():
    app._open_ready = False
    app._open_timer.stop()
    app._pending_open.clear()
    try:
        if app.platformName() != "offscreen" and (root is None or not bool(root.property("mini"))):
            save_window_geometry(view, studio.settings)
    except Exception:
        pass
    try:
        idx = root.property("idx") if root is not None else -1
        if isinstance(idx, int) and idx >= 0 and not root.property("error"):
            track = root.property("track")
            if hasattr(track, "toVariant"):
                track = track.toVariant()
            title = track.get("title", "") if isinstance(track, dict) else ""
            studio.recordRecent(
                str(root.property("original") or ""),
                float(root.property("pos") or 0),
                float(root.property("dur") or 0),
                str(title or ""),
                bool(root.property("music")),
                force=True,
            )
    except Exception:
        pass
    keepAwake.shutdown()
    nowPlaying.shutdown()
    studio.shutdown()
    trackPicker.shutdown()
    desk.discardRecovery()
    studyCards.shutdown()
    mixdown.shutdown()
    joinVideo.shutdown()
    desk.songText.shutdown()
    albumArt.shutdown()
    batch.shutdown()
    collection.shutdown()
    markers.shutdown()
    discImage.shutdown()
    sources.shutdown()
    podcasts.shutdown()
    streams.shutdown()
    capture.shutdown()
    sharing.stop()
    looks.shutdown()
    lookup.shutdown()
    lookup.pool.waitForDone()
    continuous.shutdown()
    detailsReader.shutdown()
    booster.shutdown()
    waveform.shutdown()
    waveform.stopInspection()
    waveform.enable(False)
    loudness.shutdown()
    matcher.shutdown()
    frameSteps.shutdown()
    listening.reset()
    desk.clearThumbs()
    desk.stopStrip()
    desk.cancel()
    desk.resetTasks()
    for task in desk.findChildren(QProcess):
        if task.state() != QProcess.NotRunning:
            task.kill()
            task.waitForFinished(1000)
    for deck in (a, b):
        deck.stop()
        deck.setSource(QUrl())
        deck.setVideoOutput(None)
        deck.setAudioOutput(None)
    view.setSource(QUrl())
    # Release the tap while its player still exists, before PySide teardown.
    waveform.tap.deleteLater()
    app.sendPostedEvents(None, QEvent.DeferredDelete)
    desk.temp.cleanup()


if __name__ == "__main__":
    cache = QStandardPaths.writableLocation(QStandardPaths.CacheLocation)
    if cache:
        desk.recovery = Recovery(cache)
        app.aboutToQuit.connect(desk.discardRecovery)
    items = [f for f in sys.argv[1:] if Path(f).exists()]
    if items:
        desk.discardRecovery()
        desk.openPaths(items)
        seen_items = {os.path.abspath(f) for f in items}
        app._pending_open = [
            p for p in app._pending_open if os.path.abspath(p) not in seen_items
        ]
    elif app._pending_open:
        desk.discardRecovery()
    else:
        QTimer.singleShot(250, desk.recoverEdit)
    app.aboutToQuit.connect(
        lambda: not root.property("error") and studio.store(root.property("original"), a.position(), a.duration())
    )
    app.enable_file_open()
    app.exec()
    shutdown()
