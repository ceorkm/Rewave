# SPDX-License-Identifier: GPL-3.0-or-later
"""User-initiated silent capture and local frame text recognition."""
from datetime import datetime
from pathlib import Path
import json, os, shutil, sys, tempfile, uuid
from PySide6.QtCore import (
    QObject,
    Signal,
    Slot,
    Qt,
    QUrl,
    QTimer,
    QProcess,
    QCameraPermission,
    QEventLoop,
)
from PySide6.QtWidgets import QApplication
from PySide6.QtMultimedia import (
    QCamera,
    QMediaDevices,
    QScreenCapture,
    QWindowCapture,
    QMediaFormat,
    QMediaRecorder,
    QMediaCaptureSession,
)


def words(raw):
    lines = {}
    unsure = 0
    for row in raw.decode("utf8", errors="replace").splitlines():
        cells = row.split("\t", 11)
        if len(cells) != 12 or cells[0] != "5" or not cells[-1].strip():
            continue
        try:
            if float(cells[-2]) < 75:
                unsure += 1
        except ValueError:
            continue
        lines.setdefault(tuple(cells[1:5]), []).append(cells[-1])
    return "\n".join(" ".join(line) for line in lines.values()), unsure


def native_ocr():
    if sys.platform != "darwin":
        return None
    candidates = [
        Path(__file__).resolve().parent / "rewave-ocr",
        Path(sys.executable).resolve().parent / "rewave-ocr",
    ]
    meipass = getattr(sys, "_MEIPASS", None)
    if meipass:
        candidates.append(Path(meipass) / "rewave-ocr")
    for candidate in candidates:
        if candidate.is_file() and os.access(candidate, os.X_OK):
            return str(candidate)
    return None


class Capture(QObject):
    message = Signal(str)
    choices = Signal("QStringList")
    recording = Signal(bool)
    elapsed = Signal(int)
    reading = Signal(bool)
    preview = Signal(str)
    result = Signal(str, int)
    deck = None

    def __init__(self, desk):
        super().__init__()
        self.desk = desk
        self.options = []
        self.kind = ""
        self.session = (
            self.source
        ) = self.rec = self.job = self.folder = self.image = self.path = None
        self.error = ""
        self.timer = QTimer(self)
        self.timer.setSingleShot(True)
        self.timer.timeout.connect(
            lambda: self.fail("No frames received. Check recording permission.")
        )
        self.generation = 0

    @Slot(str)
    def listSources(self, kind):
        if self.session:
            return
        self.clear()
        self.kind = kind
        app = QApplication.instance()
        if app.platformName() in ("offscreen", "minimal"):
            self.message.emit("Recording is unavailable offscreen.")
            return
        if kind == "Camera":
            perm = QCameraPermission()
            state = app.checkPermission(perm)
            if state == Qt.PermissionStatus.Undetermined:
                generation = self.generation

                def checked(*args):
                    if generation == self.generation:
                        if app.checkPermission(perm) == Qt.PermissionStatus.Granted:
                            self.listSources(kind)
                        else:
                            self.message.emit("Allow camera access in system settings.")

                app.requestPermission(perm, self, checked)
                return
            if state != Qt.PermissionStatus.Granted:
                self.message.emit("Allow camera access in system settings.")
                return
            self.options = list(QMediaDevices.videoInputs())
            names = [o.description() for o in self.options]
        elif kind == "Window":
            self.options = [
                o
                for o in QWindowCapture.capturableWindows()
                if o.isValid() and o.description()
            ]
            names = [o.description() for o in self.options]
        elif kind == "Screen":
            self.options = app.screens()
            names = [
                f"Display {i+1}   ·   {o.name()}" for i, o in enumerate(self.options)
            ]
        else:
            return
        self.choices.emit(names)
        self.message.emit(
            "Choose a source to record without sound."
            if names
            else "No source available. Check permissions."
        )

    @Slot(int)
    def start(self, index):
        if (
            self.session
            or QApplication.platformName() in ("offscreen", "minimal")
            or not 0 <= index < len(self.options)
        ):
            return
        device = self.options[index]
        try:
            self.session = QMediaCaptureSession(self)
            if self.kind == "Window" and device.isValid():
                self.source = QWindowCapture(self.session)
                self.source.setWindow(device)
                self.session.setWindowCapture(self.source)
            elif self.kind == "Screen" and device in QApplication.screens():
                self.source = QScreenCapture(self.session)
                self.source.setScreen(device)
                self.session.setScreenCapture(self.source)
            elif self.kind == "Camera" and device in QMediaDevices.videoInputs():
                self.source = QCamera(device, self.session)
                self.session.setCamera(self.source)
            else:
                self.fail("Choose your source again.")
                return
            source = self.source
            source.errorOccurred.connect(
                lambda *args: self.fail("Could not capture. Check system permissions.")
                if self.source is source
                else None
            )
            self.begin()
        except (OSError, RuntimeError, TypeError):
            self.fail("Could not start. Check the source and Downloads folder.")

    def begin(self):
        base = self.desk.folder / "Recordings"
        base.mkdir(parents=True, exist_ok=True)
        self.path = (
            base
            / f"{self.kind} {datetime.now():%Y-%m-%d %H.%M.%S} {uuid.uuid4().hex[:8]}.mp4"
        )
        self.error = ""
        rec = self.rec = QMediaRecorder(self.session)
        self.session.setRecorder(rec)
        fmt = QMediaFormat(QMediaFormat.FileFormat.MPEG4)
        fmt.setVideoCodec(QMediaFormat.VideoCodec.H264)
        if not fmt.isSupported(QMediaFormat.ConversionMode.Encode):
            self.fail("H.264 recording is unavailable on this system.")
            return
        rec.setMediaFormat(fmt)
        rec.setOutputLocation(QUrl.fromLocalFile(str(self.path)))
        rec.setVideoFrameRate(30)
        rec.setQuality(QMediaRecorder.Quality.HighQuality)
        rec.errorOccurred.connect(
            lambda *args: self.fail("Recording failed. Check free space.")
            if self.rec is rec
            else None
        )
        rec.recorderStateChanged.connect(
            lambda state: self.finish()
            if self.rec is rec and state == QMediaRecorder.RecorderState.StoppedState
            else None
        )

        def progress(ms):
            if self.rec is rec:
                if ms > 0:
                    self.timer.stop()
                self.elapsed.emit(int(ms // 1000))

        rec.durationChanged.connect(progress)
        self.elapsed.emit(0)
        self.recording.emit(True)
        self.timer.start(20000)
        if self.source:
            self.source.start()
        if self.rec is rec and not self.error:
            rec.record()

    def fail(self, msg):
        self.error = msg
        self.stop()

    @Slot()
    def stop(self):
        if not self.session:
            return
        self.timer.stop()
        if (
            self.rec
            and self.rec.recorderState() != QMediaRecorder.RecorderState.StoppedState
        ):
            self.rec.stop()
        else:
            self.finish()

    def finish(self):
        if not self.session:
            return
        session, self.session = self.session, None
        source, self.source = self.source, None
        rec, self.rec = self.rec, None
        self.timer.stop()
        if source:
            source.stop()
        session.deleteLater()
        self.recording.emit(False)
        try:
            if (
                not self.error
                and rec
                and self.path
                and self.path.is_file()
                and self.path.stat().st_size > 0
            ):
                self.desk.last = self.path
                self.message.emit("Saved to Downloads / Rewave / Recordings")
                return
        except OSError:
            pass
        if self.path:
            try:
                self.path.unlink(missing_ok=True)
            except OSError:
                pass
        self.message.emit(self.error or "No recording saved.")

    @Slot()
    def frame(self):
        if self.session or self.job:
            return
        self.clear()
        sink = self.deck.videoSink() if self.deck else None
        if sink and sink.videoFrame().isValid():
            self.setImage(sink.videoFrame().toImage())
        else:
            self.message.emit("Open a video and pause on a frame with text.")

    def setImage(self, image):
        if image.isNull():
            self.message.emit("This frame is unavailable.")
            return
        self.image = (
            image.scaled(2560, 1440, Qt.KeepAspectRatio, Qt.SmoothTransformation)
            if image.width() > 2560 or image.height() > 1440
            else image
        )
        try:
            self.folder = tempfile.TemporaryDirectory()
            file = Path(self.folder.name) / "frame.png"
            if self.image.save(str(file)):
                self.preview.emit(QUrl.fromLocalFile(str(file)).toString())
                self.message.emit("Drag over text or read the whole frame.")
                return
        except OSError:
            pass
        self.message.emit("Could not prepare this frame.")

    @Slot(float, float, float, float)
    def read(self, x, y, w, h):
        if self.job or not self.folder or self.image is None:
            return
        native_exe = native_ocr()
        exe = (
            native_exe
            or shutil.which("tesseract")
            or next(
                (
                    s
                    for s in (
                        "/opt/homebrew/bin/tesseract",
                        "/usr/local/bin/tesseract",
                    )
                    if Path(s).is_file()
                ),
                None,
            )
        )
        if not exe:
            self.message.emit("Install Tesseract with English data to read text.")
            return
        use_native = bool(native_exe)
        im = self.image
        file = Path(self.folder.name) / "region.png"
        if w < 0.01 or h < 0.01:
            x, y, w, h = 0, 0, 1, 1
        if not im.copy(
            int(x * im.width()),
            int(y * im.height()),
            max(1, int(w * im.width())),
            max(1, int(h * im.height())),
        ).save(str(file)):
            self.message.emit("Could not read the selection.")
            return
        job = self.job = QProcess(self)
        timer = QTimer(job)
        timer.setSingleShot(True)
        timer.timeout.connect(job.kill)
        timer.start(45000)
        self.reading.emit(True)
        self.message.emit(
            "Reading text on this Mac…"
            if use_native
            else "Reading English text on this device…"
        )

        def done(code, status=QProcess.NormalExit):
            timer.stop()
            job.deleteLater()
            if self.job is not job:
                return
            self.job = None
            self.reading.emit(False)
            failed = bool(code) or status != QProcess.NormalExit
            raw = bytes(job.readAllStandardOutput())
            if use_native:
                if failed:
                    self.message.emit("Could not read text from this frame.")
                    return
                try:
                    payload = json.loads(raw.decode("utf8"))
                    if not isinstance(payload, dict):
                        raise ValueError("Invalid OCR payload")
                    raw_text = payload.get("text", "")
                    raw_low = payload.get("low_confidence", 0)
                    if not isinstance(raw_text, str) or isinstance(raw_low, bool):
                        raise ValueError("Invalid OCR payload")
                    text = raw_text.strip()
                    n = max(0, int(raw_low))
                except (UnicodeDecodeError, ValueError, TypeError):
                    self.message.emit("Could not read text from this frame.")
                    return
                if not text:
                    self.message.emit("No words found. Try a smaller selection.")
                    return
            else:
                text, n = words(raw)
                if failed or not text:
                    self.message.emit(
                        "Check Tesseract and English data."
                        if failed
                        else "No words found. Try a smaller selection."
                    )
                    return
            self.result.emit(text, n)
            self.message.emit(
                f"Review before copying. Low confidence words · {n}"
                if n
                else "Review the text before copying."
            )

        job.finished.connect(done)
        job.errorOccurred.connect(
            lambda e: done(1) if e == QProcess.FailedToStart else None
        )
        if use_native:
            job.start(exe, [str(file)])
        else:
            job.start(exe, [str(file), "stdout", "-l", "eng", "--psm", "6", "tsv"])

    @Slot()
    def clear(self):
        self.generation += 1
        self.options = []
        self.choices.emit([])
        self.preview.emit("")
        self.result.emit("", 0)
        if self.job:
            job, self.job = self.job, None
            job.kill()
            self.reading.emit(False)
        self.image = None
        if self.folder:
            self.folder.cleanup()
            self.folder = None

    def shutdown(self):
        self.stop()
        if self.session:
            loop = QEventLoop()
            self.recording.connect(loop.quit)
            QTimer.singleShot(3000, loop.quit)
            loop.exec()
            self.finish()
        self.clear()
        for job in self.findChildren(QProcess):
            if job.state() != QProcess.NotRunning:
                job.waitForFinished(1000)
