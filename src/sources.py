# SPDX-License-Identifier: GPL-3.0-or-later
"""Explicit local selection. No discovery beyond the selected disc layout."""
import hashlib, json, re, shutil, subprocess, tempfile
from pathlib import Path
from fractions import Fraction
from time import monotonic
from PySide6.QtCore import QThread, QUrl, Signal, Slot
from PySide6.QtWidgets import QApplication, QFileDialog
from titles import natural


def disc_files(folder):
    folder = Path(folder)
    if any((folder / t).exists() for t in ("AACS", "BDSVM")):
        raise ValueError("Choose an unprotected disc")
    for base in (
        folder / "VIDEO_TS",
        folder / "BDMV" / "STREAM",
        folder / "STREAM",
        folder,
    ):
        if not base.is_dir() or base.is_symlink() or base.parent.is_symlink():
            continue
        dvd = base.name.upper() == "VIDEO_TS"
        bluray = base.name.upper() == "STREAM"
        if not (dvd or bluray):
            continue
        files = [
            p
            for p in base.iterdir()
            if not p.is_symlink()
            and p.is_file()
            and re.fullmatch(
                r"VTS_\d\d_[1-9]\.VOB" if dvd else r"\d{5}\.m2ts", p.name, re.I
            )
        ]
        if files:
            return sorted(files, key=lambda p: natural(p.name))
    raise ValueError("No DVD or Blu-ray video files here")


def executable(name):
    from tools_bin import find_tool
    tool = find_tool(name)
    if tool:
        return tool
    raise ValueError(f"{name} is required")


def restore(file):
    path = Path(file)
    if path.stat().st_size > 2000000:
        raise ValueError("Progress file is too large")
    entries = json.loads(path.read_text(encoding="utf-8"))
    if not isinstance(entries, list) or not entries:
        raise ValueError("No positions")
    result = {}
    for entry in entries:
        name, ms = entry
        if (
            not isinstance(name, str)
            or not re.fullmatch(r"\d{3,} - [^/\\:\x00-\x1f]+", name)
            or not isinstance(ms, int)
            or not 0 < ms < 2**40
        ):
            raise ValueError("Invalid position")
        media = path.parent / name
        if media.is_file() and not media.is_symlink():
            result[QUrl.fromLocalFile(str(media.absolute())).toString()] = ms
    return result


class Sources(QThread):
    status = Signal(str)
    angles = Signal("QStringList", str)
    restored = Signal("QVariantMap")

    def __init__(self, desk):
        super().__init__()
        self.desk = desk
        self.saved = None
        self.finished.connect(self.finishJob)

    @Slot()
    def finishJob(self):
        if self.saved:
            self.desk.last = self.saved

    @Slot(str, result=bool)
    def choose(self, kind):
        if self.isRunning() or QApplication.platformName() == "offscreen":
            return False
        try:
            if kind == "disc":
                path = QFileDialog.getExistingDirectory(
                    None, "Choose unprotected DVD or Blu-ray folder"
                )
                if path:
                    self.desk.openPaths(disc_files(path))
                    return True
            elif kind == "grid":
                paths, _ = QFileDialog.getOpenFileNames(
                    None,
                    "Choose four to six videos",
                    "",
                    "Videos (*.mp4 *.mkv *.m4v *.mov *.avi *.webm *.m2ts *.ts *.vob *.mpg *.mpeg *.mxf)",
                )
                if paths:
                    self.grid(paths)
            elif kind == "progress":
                path, _ = QFileDialog.getOpenFileName(
                    None, "Load positions", "", "Rewave positions (*.json)"
                )
                if path:
                    positions = restore(path)
                    self.restored.emit(positions)
                    self.status.emit(
                        f"{len(positions)} positions loaded for this session"
                    )
            elif kind == "cd":
                paths, _ = QFileDialog.getOpenFileNames(
                    None,
                    "Choose mounted CD tracks",
                    "",
                    "Audio tracks (*.aiff *.aif *.wav *.AIFF *.AIF *.WAV)",
                )
                if paths:
                    self.begin(
                        [(Path(p), 0, True) for p in sorted(paths, key=natural)],
                        self.desk.folder / "CDs",
                        "cd",
                    )
        except (OSError, TypeError, ValueError, RecursionError) as exc:
            self.status.emit(
                str(exc) if type(exc) == ValueError else "Could not read that selection"
            )
        return False

    def grid(self, paths):
        if not 4 <= len(paths) <= 6:
            self.status.emit("Choose four to six videos")
            return
        if self.isRunning():
            return
        self.begin([Path(p).absolute() for p in paths], None, "grid")

    def inspect_grid(self):
        urls = []
        total = 0
        unknown = heavy = False
        self.status.emit("Checking video sizes…")
        for path in self.media:
            self.check()
            if not path.is_file():
                raise ValueError("Choose readable local videos")
            urls.append(QUrl.fromLocalFile(str(path)).toString())
            try:
                raw = self.command("ffprobe", [
                    "-protocol_whitelist", "file,pipe", "-select_streams", "V:0",
                    "-show_entries", "stream=width,height,avg_frame_rate", "-of", "json",
                    str(path)], timeout=4)
            except InterruptedError:
                raise
            except (OSError, ValueError):
                unknown = True
                continue
            streams = json.loads(raw).get("streams", [])
            if not streams:
                raise ValueError("Each view needs a video track")
            track = streams[0]
            pixels = track.get("width", 0) * track.get("height", 0)
            try:
                fps = Fraction(track.get("avg_frame_rate", "0"))
            except (ValueError, ZeroDivisionError):
                fps = 0
            if not pixels or fps <= 0:
                unknown = True
            heavy |= pixels > 1920 * 1080
            total += pixels * fps
        self.check()
        warning = ""
        if heavy or total > 4 * 1920 * 1080 * 30:
            warning = "These videos may drop frames together."
        elif unknown:
            warning = "Some video sizes or frame rates are unknown."
        self.angles.emit(urls, warning)

    @Slot("QVariantList", bool)
    def transfer(self, rows, compact):
        if self.isRunning() or QApplication.platformName() == "offscreen":
            return
        media = []
        for row in rows:
            url = QUrl(row["url"])
            if not url.isLocalFile():
                self.status.emit("Only local files can be copied")
                return
            media.append((Path(url.toLocalFile()), row["position"], row["music"]))
        dest = QFileDialog.getExistingDirectory(None, "Choose destination on device")
        if dest:
            self.begin(media, Path(dest), "compact" if compact else "copy")

    @Slot("QVariantList", int)
    def convertQueue(self, rows, preset):
        if self.isRunning():
            return
        if not rows or preset not in (0, 1, 2):
            return self.status.emit("Choose a queue and format")
        media = []
        for row in rows:
            url = QUrl(row.get("url", ""))
            if not url.isLocalFile() or url.authority() or url.hasQuery() or url.hasFragment():
                return self.status.emit("Choose local files only")
            path = Path(url.toLocalFile())
            if not path.is_absolute() or path.suffix.lower() in (".m3u", ".m3u8", ".pls", ".cue", ".rewave"):
                return self.status.emit("Choose individual media files")
            media.append((path, 0, preset == 2 or bool(row.get("music"))))
        dest = self.desk.folder / ("Audio" if preset == 2 else "Edits")
        self.begin(media, dest, ("720p", "1080p", "flac")[preset])

    def begin(self, media, dest, mode):
        if self.isRunning() or not media:
            return
        self.media, self.dest, self.mode = media, dest, mode
        self.saved = None
        self.start(QThread.LowPriority)

    def check(self):
        if self.isInterruptionRequested():
            raise InterruptedError

    def command(self, tool, args, timeout=None):
        started = monotonic()
        with subprocess.Popen(
            [executable(tool), "-v", "error", *args],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
        ) as proc:
            try:
                while True:
                    self.check()
                    try:
                        data = proc.communicate(timeout=0.2)[0]
                        break
                    except subprocess.TimeoutExpired:
                        if timeout and monotonic() - started >= timeout:
                            proc.kill()
                            raise ValueError("Video check timed out")
            except InterruptedError:
                proc.kill()
                raise
            if proc.returncode:
                raise ValueError("Read or conversion failed")
            return data

    def digest(self, path, out=None):
        hash_ = hashlib.sha256()
        with path.open("rb") as f:
            while chunk := f.read(1024 * 1024):
                self.check()
                hash_.update(chunk)
                if out:
                    out.write(chunk)
        return hash_.digest()

    def encode(self, src, dst, music):
        args = [
            "-nostdin",
            "-xerror",
            "-protocol_whitelist",
            "file,pipe",
            "-threads",
            "1",
            "-i",
            str(src),
        ]
        if self.mode in ("720p", "1080p", "flac"):
            args += ["-map_chapters", "-1", "-map_metadata", "-1"]
        if self.mode in ("cd", "flac"):
            args += ["-map", "0:a:0", "-c:a", "flac"]
        elif music:
            args += ["-map", "0:a:0", "-c:a", "aac", "-b:a", "160k", "-ac", "2"]
        else:
            width, height = (1920, 1080) if self.mode == "1080p" else (1280, 720)
            args += [
                "-filter_threads", "1",
                "-map",
                "0:V:0",
                "-map",
                "0:a:0?",
                "-vf",
                f"scale=w='min({width},iw)':h='min({height},ih)':force_original_aspect_ratio=decrease:force_divisible_by=2",
                "-c:v",
                "libx264",
                "-pix_fmt",
                "yuv420p",
                "-preset",
                "veryfast",
                "-c:a",
                "aac",
                "-ac",
                "2",
            ]
        self.command("ffmpeg", args + ["-threads", "1", "-n", str(dst)])
        if self.mode == "cd":

            def pcm(file):
                return self.command(
                    "ffmpeg",
                    [
                        "-xerror",
                        "-protocol_whitelist",
                        "file,pipe",
                        "-i",
                        str(file),
                        "-map",
                        "0:a:0",
                        "-c:a",
                        "pcm_s16le",
                        "-f",
                        "hash",
                        "-hash",
                        "sha256",
                        "-",
                    ],
                )

            if pcm(src) != pcm(dst):
                raise ValueError("Track verification failed")
        else:
            self.command(
                "ffmpeg",
                ["-xerror", "-threads", "1", "-i", str(dst), "-f", "null", "-"],
            )

    def run(self):
        folder = None
        index = 0
        try:
            if self.mode == "grid":
                return self.inspect_grid()
            self.dest.mkdir(parents=True, exist_ok=True)
            folder = Path(tempfile.mkdtemp(prefix="Rewave - ", dir=self.dest))
            names, positions, cue = [], [], []
            for index, (src, pos, music) in enumerate(self.media, 1):
                self.check()
                self.status.emit(f"{index} of {len(self.media)}   ·   {src.name}")
                ext = (
                    src.suffix
                    if self.mode == "copy"
                    else ".flac"
                    if self.mode in ("cd", "flac")
                    else ".m4a"
                    if music
                    else ".mp4"
                )
                if not re.fullmatch(r"\.[\w-]{1,20}", ext):
                    raise ValueError("Unsupported extension")
                name = (
                    f"{index:03} - "
                    + re.sub(r'[/\\:*?"<>|\x00-\x1f]', "_", src.stem)[:55]
                    + ext
                )
                dst = folder / name
                if self.mode == "copy":
                    with dst.open("xb") as out:
                        before = self.digest(src, out)
                    if before != self.digest(dst):
                        raise ValueError("Copy verification failed")
                else:
                    self.encode(src, dst, music)
                names.append(name)
                if pos > 0:
                    positions.append([name, int(pos)])
                if self.mode == "cd":
                    cue.append(
                        f'FILE "{name}" WAVE\n  TRACK {index:02} AUDIO\n    INDEX 01 00:00:00\n'
                    )
            self.check()
            if cue:
                (folder / "Album.cue").write_text("".join(cue), encoding="utf-8")
            if positions:
                (folder / "Positions.json").write_text(
                    json.dumps(positions), encoding="utf-8"
                )
            playlist = folder / "Queue.m3u8"
            playlist.write_text("#EXTM3U\n" + "\n".join(names) + "\n", encoding="utf-8")
            self.saved = playlist
            self.status.emit(f"Saved {len(names)} files in {folder.name}")
        except InterruptedError:
            self.status.emit("Canceled")
        except (OSError, ValueError) as err:
            reason = (
                str(err)
                if isinstance(err, ValueError)
                else "Check storage space and access"
            )
            self.status.emit(f"Item {index} · {reason}" if index else reason)
        finally:
            self.media = []
            if folder and not self.saved:
                shutil.rmtree(folder, ignore_errors=True)

    @Slot()
    def cancel(self):
        self.requestInterruption()

    def shutdown(self):
        self.cancel()
        self.wait()
