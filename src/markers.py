# SPDX-License-Identifier: GPL-3.0-or-later
"""Bounded, on-demand frame export for the original source clock."""
import csv, re, shutil, subprocess, tempfile, time
from pathlib import Path
from PySide6.QtCore import QThread, QUrl, Slot, Signal, Qt, QRect
from PySide6.QtGui import QImage, QPainter, QColor, QFont
from sources import executable


def display_scale():
    # Match Qt's display pixels after FFmpeg autorotation. The scale
    # filter passes square-pixel frames through at their original size.
    return ("scale=w='if(between(sar,1,4)*lte(iw*sar,16384),trunc(iw*sar+0.000001),iw)':"
                 "h='if(between(sar,0.25,1)*lte(ih,16384*sar),trunc(ih/sar+0.000001),ih)',setsar=1")


def display_crop(x, y, w, h):
    return display_scale() + f",crop=trunc(iw*{w:.15f}/2+0.000001)*2:trunc(ih*{h:.15f}/2+0.000001)*2:iw*{x:.15f}:ih*{y:.15f}"


def timestamp(ms):
    sec, milli = divmod(ms, 1000)
    return f"{sec//3600:02}:{sec//60%60:02}:{sec%60:02}.{milli:03}"


def safe_cell(label):
    return "'" + label if label.lstrip().startswith(("=", "@", "+", "-")) else label


class Markers(QThread):
    notice = Signal(str)
    saved = Signal(str)

    def __init__(self, desk):
        super().__init__()
        self.desk = desk
        self.saved.connect(self.completed)

    @Slot(str)
    def completed(self, path):
        self.desk.last = Path(path)

    @Slot(QUrl, float, "QVariantList", str, int, str)
    def export(self, url, duration, items, mode, columns, fmt):
        if self.isRunning():
            return
        self.source = Path(url.toLocalFile())
        if not self.source.is_file() or not 0 < duration < 2**44:
            return self.notice.emit("Choose a local file with a known length.")
        if (
            mode not in ("List", "Frames", "Marked sheet", "Overview")
            or columns not in (2, 3, 4, 5, 6)
            or fmt not in ("PNG", "JPG")
        ):
            return self.notice.emit("Check export settings.")
        self.mode, self.cols, self.fmt = mode, columns, fmt
        self.rows = []
        if mode == "Overview":
            count = columns * 3
            self.rows = [(int(duration * (i + 0.5) / count), "") for i in range(count)]
        else:
            for entry in items:
                if (
                    not isinstance(entry, dict)
                    or not isinstance(entry.get("ms"), (float, int))
                    or not 0 <= entry["ms"] <= duration
                ):
                    return self.notice.emit("A marker is outside this file.")
                self.rows.append((int(entry["ms"]), str(entry.get("name", ""))[:100]))
            self.rows.sort()
        if not self.rows:
            return self.notice.emit("Add a bookmark first.")
        self.start(QThread.LowPriority)

    @Slot(QUrl, float, float, float, str, "QVariantList", result=bool)
    def sequence(self, url, duration, start, stop, fmt, rect):
        if self.isRunning():
            return self.reject("Finish the current export first.")
        if not url.isLocalFile() or not Path(url.toLocalFile()).is_file():
            return self.reject("Choose a local video.")
        if not 0 <= start < stop <= duration < 2**44 or fmt not in ("PNG", "JPG"):
            return self.reject("Check the selection and format.")
        if rect:
            if len(rect) != 4 or not all(
                isinstance(v, (float, int)) and 0 <= v <= 1 for v in rect
            ):
                return self.reject("Reset the crop area.")
            x, y, w, h = rect
            if not w or not h or x + w > 1.000001 or y + h > 1.000001:
                return self.reject("Reset the crop area.")
        self.source = Path(url.toLocalFile())
        self.mode, self.fmt = "Range", fmt
        self.bounds = start, stop, rect
        self.start(QThread.LowPriority)
        return True

    def reject(self, message):
        self.notice.emit(message)
        return False

    def extract_range(self, folder):
        start, stop, rect = self.bounds
        cmd = [
            executable("ffmpeg"),
            "-nostdin",
            "-v",
            "error",
            "-xerror",
            "-threads",
            "1",
            "-protocol_whitelist",
            "file,pipe",
            "-copyts",
            "-start_at_zero",
            "-ss",
            f"{start/1000:.6f}",
            "-i",
            str(self.source),
            "-map",
            "0:V:0",
            "-an",
            "-sn",
            "-fps_mode",
            "passthrough",
            "-threads",
            "1",
            "-frames:v",
            "601",
        ]
        # Preserve the source clock through the input seek. An output duration
        # can round to the next frame on variable-rate streams.
        filters = ["settb=AVTB", f"trim=start_pts={round(start*1000)}:end_pts={round(stop*1000)}"]
        if rect:
            filters.append(display_crop(*rect))
        # Record the same decoded frames without a second probe or video pass.
        filters.extend(["metadata=mode=add:key=rewave_index:value=1",
                        "metadata=mode=print:key=rewave_index:file=.clock"])
        cmd += ["-filter_threads", "1", "-vf", ",".join(filters)]
        if self.fmt == "JPG":
            cmd += ["-q:v", "2"]
        suffix = self.fmt.lower()
        # A relative pattern prevents percent signs in the Downloads path from
        # changing the image sequence numbering.
        cmd += ["-n", f"Frame %04d.{suffix}"]

        def check_space():
            self.check()
            if shutil.disk_usage(folder).free < 256 * 1024 * 1024:
                raise ValueError("Free some space before saving frames.")

        check_space()
        self.notice.emit("Saving frames…")
        with subprocess.Popen(
            cmd,
            cwd=folder,
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        ) as proc:
            deadline = time.monotonic() + 300
            try:
                while proc.poll() is None:
                    check_space()
                    if time.monotonic() > deadline:
                        raise ValueError("Try a shorter selection.")
                    self.msleep(120)
            finally:
                if proc.poll() is None:
                    proc.kill()
        self.check()
        files = sorted(folder.glob(f"Frame *.{suffix}"))
        if len(files) > 600:
            raise ValueError("Select up to 600 frames at a time.")
        if proc.returncode or not files or any(not p.stat().st_size for p in files):
            raise ValueError("Could not save frames. Check the range and video.")
        clock = folder / ".clock"
        times = [int(value) for value in re.findall(
            rb"^frame:\s*\d+\s+pts:\s*(-?\d+)", clock.read_bytes(), re.MULTILINE)]
        clock.unlink()
        if len(times) != len(files) or any(not round(start*1000) <= t < round(stop*1000) for t in times):
            raise ValueError("Could not verify frame times.")
        with (folder / "Frames.csv").open("x", encoding="utf-8", newline="") as stream:
            writer = csv.writer(stream)
            writer.writerow(["File", "Time", "Microseconds"])
            for file, t in zip(files, times):
                self.check()
                writer.writerow([file.name, timestamp((t + 500) // 1000), t])
        return files[0]

    def check(self):
        if self.isInterruptionRequested():
            raise InterruptedError

    def frame(self, ms, out, small):
        deadline = time.monotonic() + 45
        # Some demuxers seek to a later keyframe in a sparse timeline.
        # Only widen the seek window if no frame survived the time cutoff.
        for lead in (0, 1000, 10000, 60000):
            self.check()
            start = max(0, ms - lead)
            if self.sample(ms, start, out, small, deadline):
                return
            if not start:
                break
        raise ValueError("No frame at " + timestamp(ms))

    def sample(self, ms, start, out, small, deadline):
        cmd = [
            executable("ffmpeg"),
            "-nostdin",
            "-v",
            "error",
            "-threads",
            "1",
            "-protocol_whitelist",
            "file,pipe",
            "-ss",
            f"{start/1000:.3f}",
            "-copyts", "-start_at_zero", "-noaccurate_seek",
            "-i",
            str(self.source),
            "-map",
            "0:V:0",
            "-frames:v",
            "1",
            "-an",
            "-sn",
            "-threads",
            "1",
        ]
        # Keep preroll through the requested instant, then collapse it into
        # one output interval. fps retains only the last frame in that interval.
        # A positive timestamp lets eof_action emit even a single final frame.
        filters = [
            "settb=AVTB", f"trim=end_pts={ms*1000 + 1}", "setpts=1",
            "fps=1:round=down:eof_action=pass",
        ]
        if small:
            # Fit directly to display aspect, avoiding a full-size intermediate.
            aspect = "if(gt(sar,0),dar,iw/ih)"
            filters.append(
                f"scale=w='clip(round(90*{aspect})*2,2,320)':"
                f"h='clip(round(160/({aspect}))*2,2,180)',setsar=1,"
                "pad=320:180:(ow-iw)/2:(oh-ih)/2"
            )
        else:
            filters.append(display_scale())
        cmd += ["-filter_threads", "1", "-vf", ",".join(filters)]
        if out.suffix == ".jpg":
            cmd += ["-q:v", "2"]
        with subprocess.Popen(
            cmd + ["-update", "1", "-y", str(out)],
            stdin=subprocess.DEVNULL,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        ) as proc:
            try:
                while proc.poll() is None:
                    self.check()
                    if time.monotonic() > deadline:
                        raise ValueError("Frame extraction timed out")
                    self.msleep(35)
            finally:
                if proc.poll() is None:
                    proc.kill()
        if proc.returncode:
            raise ValueError("No frame at " + timestamp(ms))
        return out.is_file() and out.stat().st_size > 0

    def run(self):
        dest = None
        try:
            base = self.desk.folder / ("Bookmarks" if self.mode == "List" else "Frames")
            base.mkdir(parents=True, exist_ok=True)
            stem = re.sub(r"[^\w .-]", "_", self.source.stem)[:44]
            dest = Path(tempfile.mkdtemp(prefix=stem + " - ", dir=base))
            if self.mode == "Range":
                first = self.extract_range(dest)
                self.check()
                self.saved.emit(str(first))
                dest = None
                self.notice.emit("Saved in Downloads / Rewave / Frames")
                return
            manifest = dest / "Bookmarks.csv"
            with manifest.open("x", encoding="utf-8-sig", newline="") as f:
                writer = csv.writer(f)
                writer.writerow(["Time", "Milliseconds", "Name"])
                for ms, label in self.rows:
                    self.check()
                    writer.writerow([timestamp(ms), ms, safe_cell(label)])
            main = manifest
            if self.mode == "Frames":
                for n, (ms, label) in enumerate(self.rows, 1):
                    self.check()
                    self.notice.emit(f"Frame {n} of {len(self.rows)}")
                    main = dest / f"{n:03} - {ms}ms.{self.fmt.lower()}"
                    self.frame(ms, main, False)
            elif self.mode != "List":
                # Four rows per page bounds memory regardless of bookmark count.
                limit = self.cols * 4
                thumb = dest / ".thumb.png"
                for start in range(0, len(self.rows), limit):
                    chunk = self.rows[start : start + limit]
                    page = QImage(
                        self.cols * 336 + 16,
                        ((len(chunk) + self.cols - 1) // self.cols) * 236 + 16,
                        QImage.Format_RGB32,
                    )
                    page.fill(QColor("#17171a"))
                    painter = QPainter(page)
                    try:
                        font = QFont()
                        font.setPixelSize(14)
                        painter.setFont(font)
                        for i, (ms, label) in enumerate(chunk):
                            self.check()
                            self.notice.emit(f"Frame {start+i+1} of {len(self.rows)}")
                            self.frame(ms, thumb, True)
                            im = QImage(str(thumb))
                            thumb.unlink()
                            if im.isNull():
                                raise ValueError("Could not read thumbnail")
                            x, y = 16 + i % self.cols * 336, 16 + i // self.cols * 236
                            painter.drawImage(x, y, im)
                            painter.setPen(QColor("#f0f0f2"))
                            text = timestamp(ms) + "   " + label
                            painter.drawText(
                                QRect(x, y + 182, 320, 32),
                                Qt.AlignVCenter | Qt.AlignLeft,
                                painter.fontMetrics().elidedText(
                                    text, Qt.ElideRight, 318
                                ),
                            )
                    finally:
                        painter.end()
                    main = dest / f"Sheet {start//limit+1:02}.{self.fmt.lower()}"
                    if not page.save(str(main), None, 94):
                        raise ValueError("Could not save sheet")
                    del page
            self.check()
            self.saved.emit(str(main))
            dest = None
            self.notice.emit("Saved in Downloads / Rewave / " + base.name)
        except InterruptedError:
            self.notice.emit("Canceled")
        except (OSError, ValueError) as e:
            self.notice.emit(
                str(e)
                if isinstance(e, ValueError)
                else "Check storage space and permissions"
            )
        finally:
            if dest:
                shutil.rmtree(dest, ignore_errors=True)

    @Slot()
    def cancel(self):
        self.requestInterruption()

    def shutdown(self):
        self.cancel()
        self.wait()
