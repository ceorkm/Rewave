# SPDX-License-Identifier: GPL-3.0-or-later
"""Ordered local video joins. Open one decoder at a time during conversion."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import time
from PySide6.QtCore import QThread, QUrl, Signal, Slot
from PySide6.QtWidgets import QApplication, QFileDialog


class JoinError(Exception):
    pass


class JoinVideo(QThread):
    added = Signal("QVariantList")
    update = Signal(str)
    done = Signal(str, str)

    def __init__(self, desk, exe):
        super().__init__(desk)
        self.desk = desk
        self.exe = exe
        self.done.connect(self.complete)

    @Slot(str, str)
    def complete(self, path, message):
        if path:
            self.desk.last = Path(path)

    @Slot()
    def pick(self):
        if self.isRunning() or QApplication.platformName() == "offscreen":
            return
        files, _ = QFileDialog.getOpenFileNames(
            None,
            "Add videos",
            "",
            "Videos (*.mp4 *.mkv *.m4v *.webm *.mov *.avi *.flv *.wmv *.ts *.m2ts *.mpg *.mpeg *.mxf *.ogv)",
        )
        self.added.emit(
            [
                dict(name=Path(f).name, url=QUrl.fromLocalFile(f).toString())
                for f in files
            ]
        )

    @Slot("QVariantList", result=bool)
    def join(self, urls):
        if self.isRunning() or self.desk.job:
            self.update.emit("Wait for the current export")
            return False
        if not 2 <= len(urls) <= 24:
            self.update.emit("Choose 2 to 24 videos")
            return False
        self.paths = [Path(QUrl(url).toLocalFile()) for url in urls]
        self.tools = [self.exe(name) for name in ("ffmpeg", "ffprobe")]
        if not all(self.tools):
            self.update.emit("Install FFmpeg and ffprobe to join videos")
            return False
        self.folder = self.desk.folder / "Edits"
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
            raise JoinError("Join canceled")

    def execute(self, args, probe=False):
        self.check()
        cmd = [
            self.tools[int(probe)],
            "-v",
            "error",
            "-protocol_whitelist",
            "file,pipe",
        ]
        if not probe:
            cmd += ["-nostdin", "-n", "-threads", "2", "-filter_threads", "1"]
        with subprocess.Popen(
            cmd + args,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.PIPE if probe else subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        ) as process:
            start = time.monotonic()
            try:
                while True:
                    self.check()
                    if probe and time.monotonic() - start > 12:
                        raise JoinError("Reading the tracks took too long")
                    try:
                        output, _ = process.communicate(timeout=0.15)
                        break
                    except subprocess.TimeoutExpired:
                        pass
            finally:
                if process.poll() is None:
                    process.kill()
                    process.wait()
        if process.returncode:
            raise JoinError("Couldn’t read or convert this video")
        return output

    def inspect(self, path):
        if not path.is_absolute() or not path.is_file():
            raise JoinError("Choose a local video")
        data = json.loads(
            self.execute(
                [
                    "-show_data_hash",
                    "sha256",
                    "-show_entries",
                    "stream=codec_type,codec_name,width,height,avg_frame_rate,r_frame_rate,time_base,pix_fmt,extradata_hash,duration,start_time,sample_aspect_ratio:stream_disposition=attached_pic:stream_side_data=rotation:format=duration",
                    "-of",
                    "json",
                    str(path),
                ],
                True,
            )
        )
        streams = data["streams"]
        v = next(
            (
                s
                for s in streams
                if s["codec_type"] == "video"
                and not s.get("disposition", {}).get("attached_pic")
            ),
            None,
        )
        if not v:
            raise JoinError("No video track")
        if streams.index(v) != next(
            i for i, s in enumerate(streams) if s["codec_type"] == "video"
        ):
            raise JoinError("Cover art precedes the video track")
        audio = next((s for s in streams if s["codec_type"] == "audio"), None)
        duration = float(v.get("duration", data["format"].get("duration", 0)))
        if not 0.01 < duration < 86400:
            raise JoinError("Unknown video length")
        return v, audio, duration

    def convert(self, index, info, size, sound):
        path = self.paths[index]
        v, audio, duration = info
        w, h = size
        seg = self.tmp / f"part{index}.mkv"
        args = ["-i", str(path)]
        if sound and not audio:
            args += ["-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo"]
        args += [
            "-map",
            "0:v:0",
            "-vf",
            f"setpts=PTS-STARTPTS,scale={w}:{h}:force_original_aspect_ratio=decrease,pad={w}:{h}:(ow-iw)/2:(oh-ih)/2,setsar=1,fps=30",
            "-c:v",
            "libx264",
            "-preset",
            "veryfast",
            "-pix_fmt",
            "yuv420p",
            "-threads",
            "2",
            "-bf",
            "0",
        ]
        if sound:
            offset = (
                float(audio.get("start_time", 0)) - float(v.get("start_time", 0))
                if audio
                else 0
            )
            timing = (
                f"atrim=start={-offset}," if offset < 0 else ""
            ) + "asetpts=PTS-STARTPTS,"
            if offset > 0:
                timing += f"adelay={round(offset*1000)}:all=1,"
            args += [
                "-map",
                "0:a:0" if audio else "1:a:0",
                "-af",
                timing + "aresample=48000,apad",
                "-ac",
                "2",
                "-c:a",
                "flac",
            ]
        self.execute(args + ["-t", str(duration), str(seg)])
        return seg

    @staticmethod
    def compatible(infos):
        # Copy only a conservative subset. Re-encode audio once after joining to
        # avoid inserting AAC priming samples at each segment boundary.
        first = infos[0][0]
        signature = (
            "codec_name",
            "width",
            "height",
            "time_base",
            "pix_fmt",
            "extradata_hash",
            "sample_aspect_ratio",
            "r_frame_rate",
            "avg_frame_rate",
        )
        return (
            first.get("codec_name") == "h264"
            and bool(first.get("extradata_hash"))
            and all(
                not v.get("side_data_list")
                and float(v.get("start_time", 0)) == 0
                and v.get("avg_frame_rate") == v.get("r_frame_rate")
                and all(v.get(k) == first.get(k) for k in signature)
                for v, audio, _ in infos
            )
        )

    def prepare_sound(self, index, info, samples):
        """Normalize one audio track without sending the picture through a decoder."""
        video, audio, _ = info
        target = self.tmp / f"sound{index}.flac"
        offset = (float(audio.get("start_time", 0)) - float(video.get("start_time", 0))
                  if audio else 0)
        if not audio or offset * 48000 >= samples:
            args = ["-f", "lavfi", "-i", "anullsrc=r=48000:cl=stereo"]
            filters = []
        else:
            args = ["-vn", "-sn", "-dn", "-i", str(self.paths[index])]
            filters = ["aresample=48000", "aformat=channel_layouts=stereo"]
            if offset < 0:
                filters.append(f"atrim=start_sample={round(-offset * 48000)}")
            filters.append("asetpts=PTS-STARTPTS")
            if offset > 0:
                # Generate long leading silence incrementally rather than
                # reserving an audio buffer as long as the offset.
                delay = round(offset * 48000)
                if delay > 96000:
                    filters.append(f"anull[body];anullsrc=r=48000:cl=stereo,"
                                   f"atrim=end_sample={delay},aformat=sample_fmts=fltp[lead];"
                                   "[lead][body]concat=n=2:v=0:a=1")
                else:
                    filters.append(f"adelay={delay}S:all=1")
            filters.append("apad")
        filters.append(f"atrim=end_sample={samples}")
        self.execute(args + ["-map", "0:a:0", "-af", ",".join(filters),
                             "-c:a", "flac", "-sample_fmt", "s32", "-threads", "1",
                             "-map_metadata", "-1", str(target)])
        return target

    def manifest(self, name, segments):
        target = self.tmp / name
        target.write_text(
            "ffconcat version 1.0\n" + "".join(f"file {s.name}\n" for s in segments),
            encoding="ascii", newline="\n"
        )
        return ["-f", "concat", "-safe", "1", "-i", str(target)]

    def assemble(self):
        infos = []
        for i, path in enumerate(self.paths):
            self.update.emit(f"Checking {i+1} of {len(self.paths)}")
            try:
                infos.append(self.inspect(path))
            except JoinError as e:
                raise JoinError(f"{i+1}. {e}") from e
        first = infos[0][0]
        w, h = first["width"], first["height"]
        if any(
            round(float(s.get("rotation") or 0)) % 180
            for s in first.get("side_data_list", [])
        ):
            w, h = h, w
        size = (w // 2 * 2, h // 2 * 2)
        sound = any(a for _, a, _ in infos)
        copy = self.compatible(infos)
        if not copy and w * h > 4096 * 2160:
            raise JoinError("Choose a first video up to 4K for conversion")
        segments = []
        sounds = []
        elapsed = 0.0
        previous_sample = 0
        for i, info in enumerate(infos):
            self.check()
            if copy:
                segment = self.tmp / f"part{i}.mp4"
                if sound:
                    self.update.emit(f"Preparing audio {i+1} of {len(infos)}")
                    elapsed += info[2]
                    boundary = round(elapsed * 48000)
                    sounds.append(self.prepare_sound(i, info, boundary - previous_sample))
                    previous_sample = boundary
                # A concat input must have the same stream order and duration
                # even when the original audio ends later than the picture.
                if not sound:
                    try:
                        os.link(self.paths[i], segment)
                    except OSError:
                        pass
                if not segment.exists():
                    self.execute(
                        [
                            "-i",
                            str(self.paths[i]),
                            "-map",
                            "0:v:0",
                            "-c",
                            "copy",
                            str(segment),
                        ]
                    )
            else:
                self.update.emit(f"Preparing {i+1} of {len(infos)}")
                segment = self.convert(i, info, size, sound)
            segments.append(segment)
        self.update.emit("Joining videos")
        out = self.tmp / "joined.mp4"
        args = self.manifest("list.ffconcat", segments)
        if sounds:
            args += self.manifest("sound.ffconcat", sounds)
        args += ["-map", "0:v:0", "-c:v", "copy"]
        if sound:
            args += ["-map", "1:a:0" if sounds else "0:a:0", "-c:a", "aac", "-b:a", "192k"]
        self.execute(args + ["-movflags", "+faststart", str(out)])
        video, audio, duration = self.inspect(out)
        expected = sum(d for _, _, d in infos)
        if (
            abs(duration - expected) > max(0.10, len(infos) / 30)
            or bool(audio) != sound
            or (audio and abs(float(audio.get("duration", 0)) - duration) > 0.10)
        ):
            raise JoinError("The joined tracks didn’t line up")
        self.check()
        stem = self.paths[0].stem[:48] + " · Joined"
        for n in range(1, 10001):
            dest = self.folder / (stem + ("" if n == 1 else f" ({n})") + ".mp4")
            try:
                os.link(out, dest)
            except FileExistsError:
                continue
            except OSError:
                try:
                    f = dest.open("xb")
                except FileExistsError:
                    continue
                try:
                    with f, out.open("rb") as source:
                        while chunk := source.read(1024 * 1024):
                            self.check()
                            f.write(chunk)
                except (OSError, JoinError):
                    dest.unlink(missing_ok=True)
                    raise
            if sounds:
                return str(dest), "Saved without re-encoding video"
            return str(dest), "Saved without conversion" if copy else "Saved to Edits"
        raise JoinError("Too many copies")

    def run(self):
        try:
            self.folder.mkdir(parents=True, exist_ok=True)
            with tempfile.TemporaryDirectory(
                dir=self.folder, prefix=".joining-"
            ) as folder:
                self.tmp = Path(folder)
                result = self.assemble()
        except JoinError as e:
            result = "", str(e)
        except (OSError, ValueError, KeyError, IndexError, TypeError, OverflowError):
            result = "", "Couldn’t finish the join"
        self.done.emit(*result)
