# SPDX-License-Identifier: GPL-3.0-or-later
"""Native macOS daily-use helpers: KeepAwake, MediaPlayer Now Playing, frame clipboard, and window geometry."""
import atexit
from ctypes import CDLL, CFUNCTYPE, c_char_p, c_double, c_int32
import json
import math
from pathlib import Path
import sys
import threading
import weakref

from PySide6.QtCore import QObject, QRect, QUrl, Qt, Signal, Slot
from PySide6.QtGui import QGuiApplication, QImage, QWindow
from PySide6.QtMultimedia import QVideoFrame, QVideoFrameFormat, QtVideo
from PySide6.QtWidgets import QApplication

from macwindow import (
    DEFAULT_KEEP_AWAKE_REASON,
    KeepAwake as _CoreKeepAwake,
    _is_offscreen_qt,
)

try:
    from shiboken6 import isValid as _qt_is_valid
except Exception:

    def _qt_is_valid(_obj) -> bool:
        return True


DYLIB_NAME = "librewave_nowplaying.dylib"
WINDOW_GEOMETRY_KEY = "window/geometry"
MIN_WINDOW_WIDTH = 760
MIN_WINDOW_HEIGHT = 480
MAX_WINDOW_EXTENT = 16384

REMOTE_ACTION_PLAY = 1
REMOTE_ACTION_PAUSE = 2
REMOTE_ACTION_TOGGLE = 3
REMOTE_ACTION_NEXT = 4
REMOTE_ACTION_PREVIOUS = 5
REMOTE_ACTION_SEEK = 6

REMOTE_CALLBACK_TYPE = CFUNCTYPE(None, c_int32, c_double)

_ACTIVE_NOW_PLAYING: "weakref.WeakSet[NowPlaying]" = weakref.WeakSet()
_NP_REGISTRY_LOCK = threading.Lock()
_NP_ATEXIT_REGISTERED = False


def _cleanup_all_now_playing() -> None:
    with _NP_REGISTRY_LOCK:
        instances = list(_ACTIVE_NOW_PLAYING)
    for inst in instances:
        try:
            inst.shutdown()
        except Exception:
            pass


def _register_now_playing(instance: "NowPlaying") -> None:
    global _NP_ATEXIT_REGISTERED
    with _NP_REGISTRY_LOCK:
        _ACTIVE_NOW_PLAYING.add(instance)
        if not _NP_ATEXIT_REGISTERED:
            atexit.register(_cleanup_all_now_playing)
            _NP_ATEXIT_REGISTERED = True


def find_nowplaying_dylib() -> "Path | None":
    """Locate librewave_nowplaying.dylib across PyInstaller, dev, and app-bundle layouts."""
    candidates = []
    meipass = getattr(sys, "_MEIPASS", None)
    if meipass:
        mp = Path(meipass)
        candidates.append(mp / DYLIB_NAME)
        candidates.append(mp / "Frameworks" / DYLIB_NAME)
    candidates.append(Path(__file__).resolve().parent / DYLIB_NAME)
    exe_dir = Path(sys.executable).resolve().parent
    candidates.append(exe_dir / DYLIB_NAME)
    candidates.append(exe_dir.parent / "Frameworks" / DYLIB_NAME)

    seen = set()
    for candidate in candidates:
        key = str(candidate)
        if key in seen:
            continue
        seen.add(key)
        try:
            if candidate.is_file():
                return candidate
        except OSError:
            continue
    return None


def _normalize_artwork_path(artwork: str) -> str:
    if not artwork:
        return ""
    text = str(artwork).strip()
    if not text:
        return ""
    if text.startswith("file://"):
        return QUrl(text).toLocalFile() or ""
    if "://" in text:
        return ""
    return text


class KeepAwake(QObject):
    """QObject wrapper around macOS IOKit display sleep prevention."""

    activeChanged = Signal(bool)

    def __init__(
        self,
        parent=None,
        *,
        reason: str = DEFAULT_KEEP_AWAKE_REASON,
        allow_offscreen: bool = False,
    ):
        super().__init__(parent)
        self._backend = _CoreKeepAwake(
            reason=reason,
            allow_offscreen=allow_offscreen,
        )

    @property
    def is_active(self) -> bool:
        return self._backend.is_active

    @property
    def assertion_id(self):
        return self._backend.assertion_id

    @Slot(bool)
    def setActive(self, active: bool) -> None:
        before = self._backend.is_active
        after = self._backend.set_active(bool(active))
        if after != before:
            self.activeChanged.emit(after)

    def set_active(self, active: bool) -> bool:
        self.setActive(active)
        return self._backend.is_active

    @Slot()
    def release(self) -> None:
        self.setActive(False)

    @Slot()
    def shutdown(self) -> None:
        before = self._backend.is_active
        self._backend.shutdown()
        if before and _qt_is_valid(self):
            self.activeChanged.emit(False)


class NowPlaying(QObject):
    """Bridge between Qt playback state and macOS MediaPlayer / Control Center / media keys."""

    playRequested = Signal()
    pauseRequested = Signal()
    toggleRequested = Signal()
    nextRequested = Signal()
    previousRequested = Signal()
    seekRequested = Signal(float)
    _remoteEvent = Signal(int, float)

    def __init__(
        self,
        parent=None,
        *,
        allow_offscreen: bool = False,
        dylib_path=None,
    ):
        super().__init__(parent)
        self._allow_offscreen = bool(allow_offscreen)
        self._lock = threading.Lock()
        self._lib = None
        self._dylib_path = None
        self._cb = None
        self._initialized = False
        self._shutdown = False
        self._remoteEvent.connect(
            self._dispatch_remote,
            Qt.ConnectionType.QueuedConnection,
        )
        if sys.platform == "darwin" and (
            self._allow_offscreen or not _is_offscreen_qt()
        ):
            self._init_native(dylib_path)
        _register_now_playing(self)

    @property
    def is_available(self) -> bool:
        with self._lock:
            return self._initialized and not self._shutdown

    @property
    def dylib_path(self):
        return self._dylib_path

    def _init_native(self, dylib_path=None) -> bool:
        path = Path(dylib_path) if dylib_path is not None else find_nowplaying_dylib()
        if path is None or not path.is_file():
            return False
        try:
            lib = CDLL(str(path))
            lib.rewave_np_init.argtypes = [REMOTE_CALLBACK_TYPE]
            lib.rewave_np_init.restype = c_int32
            lib.rewave_np_update.argtypes = [
                c_char_p,
                c_char_p,
                c_char_p,
                c_char_p,
                c_double,
                c_double,
                c_double,
                c_int32,
                c_int32,
                c_int32,
            ]
            lib.rewave_np_update.restype = None
            lib.rewave_np_clear.argtypes = []
            lib.rewave_np_clear.restype = None
            lib.rewave_np_shutdown.argtypes = []
            lib.rewave_np_shutdown.restype = None
        except (OSError, AttributeError):
            return False

        # Hold a strong reference on self before registering with native Swift.
        cb = REMOTE_CALLBACK_TYPE(self._on_remote)
        self._cb = cb
        rc = lib.rewave_np_init(cb)
        if rc != 0:
            self._lib = lib
            self._dylib_path = path
            self._initialized = True
            return True
        self._cb = None
        return False

    def _on_remote(self, action: int, value: float) -> None:
        if self._shutdown:
            return
        try:
            if not _qt_is_valid(self):
                return
            self._remoteEvent.emit(int(action), float(value))
        except RuntimeError:
            pass

    @Slot(int, float)
    def _dispatch_remote(self, action: int, value: float) -> None:
        if self._shutdown:
            return
        if action == REMOTE_ACTION_PLAY:
            self.playRequested.emit()
        elif action == REMOTE_ACTION_PAUSE:
            self.pauseRequested.emit()
        elif action == REMOTE_ACTION_TOGGLE:
            self.toggleRequested.emit()
        elif action == REMOTE_ACTION_NEXT:
            self.nextRequested.emit()
        elif action == REMOTE_ACTION_PREVIOUS:
            self.previousRequested.emit()
        elif action == REMOTE_ACTION_SEEK:
            pos_ms = max(0.0, float(value)) if math.isfinite(value) else 0.0
            self.seekRequested.emit(pos_ms)

    @Slot(str, str, str, str, float, float, float, bool, bool, bool)
    def update(
        self,
        title: str,
        artist: str,
        album: str,
        artwork: str,
        dur_ms: float,
        pos_ms: float,
        rate: float,
        playing: bool,
        can_next: bool,
        can_prev: bool,
    ) -> None:
        with self._lock:
            if self._shutdown or not self._initialized or self._lib is None:
                return
            lib = self._lib

        title_b = (title or "").encode("utf-8")
        artist_b = (artist or "").encode("utf-8")
        album_b = (album or "").encode("utf-8")
        art_norm = _normalize_artwork_path(artwork)
        art_b = art_norm.encode("utf-8") if art_norm else b""

        try:
            dur_val = float(dur_ms)
            dur_sec = max(0.0, dur_val / 1000.0) if math.isfinite(dur_val) else 0.0
        except (TypeError, ValueError):
            dur_sec = 0.0

        try:
            pos_val = float(pos_ms)
            pos_sec = max(0.0, pos_val / 1000.0) if math.isfinite(pos_val) else 0.0
        except (TypeError, ValueError):
            pos_sec = 0.0

        try:
            rate_val = float(rate)
            if not math.isfinite(rate_val) or rate_val <= 0:
                rate_val = 1.0
        except (TypeError, ValueError):
            rate_val = 1.0

        lib.rewave_np_update(
            title_b,
            artist_b,
            album_b,
            art_b,
            dur_sec,
            pos_sec,
            rate_val,
            1 if playing else 0,
            1 if can_next else 0,
            1 if can_prev else 0,
        )

    @Slot()
    def clear(self) -> None:
        with self._lock:
            if self._shutdown or not self._initialized or self._lib is None:
                return
            lib = self._lib
        lib.rewave_np_clear()

    @Slot()
    def shutdown(self) -> None:
        with self._lock:
            if self._shutdown:
                return
            self._shutdown = True
            lib = self._lib if self._initialized else None
            self._initialized = False
        if lib is not None:
            try:
                lib.rewave_np_shutdown()
            except Exception:
                pass
        with self._lock:
            self._cb = None


def _frame_to_qimage(frame) -> QImage:
    """Convert a QVideoFrame (or compatible mock) to QImage cleanly."""
    if isinstance(frame, QVideoFrame):
        try:
            fmt = QVideoFrameFormat.imageFormatFromPixelFormat(frame.pixelFormat())
            if (
                frame.handleType() == QVideoFrame.HandleType.NoHandle
                and fmt != QImage.Format.Format_Invalid
                and frame.rotation() == QtVideo.Rotation.None_
                and not frame.mirrored()
                and frame.width() > 0
                and frame.height() > 0
                and frame.map(QVideoFrame.MapMode.ReadOnly)
            ):
                try:
                    bpl = frame.bytesPerLine(0)
                    w, h = frame.width(), frame.height()
                    plane = frame.bits(0)
                    needed = bpl * h
                    if bpl > 0 and plane is not None and len(plane) >= needed:
                        img = QImage(bytes(plane[:needed]), w, h, bpl, fmt).copy()
                        if not img.isNull():
                            return img
                finally:
                    frame.unmap()
        except Exception:
            pass
    to_image = getattr(frame, "toImage", None)
    if callable(to_image):
        return to_image()
    return QImage()


def copy_frame_to_clipboard(deck) -> "tuple[bool, str]":
    """Copy the deck's current video frame onto the system clipboard."""
    if deck is None:
        return (False, "No video frame to copy")
    sink_fn = getattr(deck, "videoSink", None)
    if not callable(sink_fn):
        return (False, "No video frame to copy")
    sink = sink_fn()
    if sink is None:
        return (False, "No video frame to copy")
    frame_fn = getattr(sink, "videoFrame", None)
    if not callable(frame_fn):
        return (False, "No video frame to copy")
    frame = frame_fn()
    if frame is None or not frame.isValid():
        return (False, "No video frame to copy")
    img = _frame_to_qimage(frame)
    if img is None or img.isNull():
        return (False, "No video frame to copy")
    clipboard = QApplication.clipboard()
    if clipboard is None:
        return (False, "No video frame to copy")
    clipboard.setImage(img)
    return (True, "Frame copied to clipboard")


def _active_screen_rects() -> "tuple[list[QRect], QRect | None]":
    screens = list(QGuiApplication.screens())
    avails = []
    for screen in screens:
        if screen is None:
            continue
        geom = screen.availableGeometry()
        if geom.isValid() and geom.width() > 0 and geom.height() > 0:
            avails.append(geom)
    primary = QGuiApplication.primaryScreen()
    primary_rect = None
    if primary is not None:
        geom = primary.availableGeometry()
        if geom.isValid() and geom.width() > 0 and geom.height() > 0:
            primary_rect = geom
    if primary_rect is None and avails:
        primary_rect = avails[0]
    return avails, primary_rect


def clamp_window_rect(
    rect: QRect,
    screen_rects: "list[QRect]",
    primary_rect: "QRect | None" = None,
) -> "QRect | None":
    """Clamp a saved window rect into active monitor bounds while preserving minimum size."""
    valid_screens = [
        s for s in screen_rects if s is not None and s.isValid() and s.width() > 0 and s.height() > 0
    ]
    if not valid_screens:
        return None

    w = max(MIN_WINDOW_WIDTH, int(rect.width()))
    h = max(MIN_WINDOW_HEIGHT, int(rect.height()))
    candidate = QRect(int(rect.x()), int(rect.y()), w, h)

    best_screen = None
    best_area = 0
    for screen in valid_screens:
        if candidate.intersects(screen):
            inter = candidate.intersected(screen)
            area = inter.width() * inter.height()
            if area > best_area:
                best_area = area
                best_screen = screen

    if best_screen is not None:
        target = best_screen
        min_w = min(MIN_WINDOW_WIDTH, target.width())
        min_h = min(MIN_WINDOW_HEIGHT, target.height())
        w = max(min_w, min(w, target.width()))
        h = max(min_h, min(h, target.height()))
        max_x = target.x() + target.width() - w
        max_y = target.y() + target.height() - h
        x = max(target.x(), min(candidate.x(), max_x))
        y = max(target.y(), min(candidate.y(), max_y))
        return QRect(x, y, w, h)

    target = (
        primary_rect
        if (
            primary_rect is not None
            and primary_rect.isValid()
            and primary_rect.width() > 0
            and primary_rect.height() > 0
        )
        else valid_screens[0]
    )
    min_w = min(MIN_WINDOW_WIDTH, target.width())
    min_h = min(MIN_WINDOW_HEIGHT, target.height())
    w = max(min_w, min(w, target.width()))
    h = max(min_h, min(h, target.height()))
    x = target.x() + (target.width() - w) // 2
    y = target.y() + (target.height() - h) // 2
    return QRect(x, y, w, h)


def save_window_geometry(view, settings) -> None:
    """Persist normal window geometry as JSON [x, y, w, h] under window/geometry."""
    if view is None or settings is None:
        return
    try:
        vis = view.visibility()
        if vis in (
            QWindow.Visibility.FullScreen,
            QWindow.Visibility.Maximized,
            QWindow.Visibility.Minimized,
        ):
            return
    except Exception:
        pass
    try:
        states = view.windowStates()
        if states & (
            Qt.WindowState.WindowFullScreen
            | Qt.WindowState.WindowMaximized
            | Qt.WindowState.WindowMinimized
        ):
            return
    except Exception:
        pass

    # Ignore mini-player mode where minimum size was lowered below normal bounds.
    try:
        min_w = int(view.minimumWidth())
        min_h = int(view.minimumHeight())
        if (0 < min_w < MIN_WINDOW_WIDTH) or (0 < min_h < MIN_WINDOW_HEIGHT):
            return
    except Exception:
        pass

    rect = view.geometry()
    if rect is None or not rect.isValid():
        return
    x, y, w, h = int(rect.x()), int(rect.y()), int(rect.width()), int(rect.height())
    if (
        w < MIN_WINDOW_WIDTH
        or h < MIN_WINDOW_HEIGHT
        or w > MAX_WINDOW_EXTENT
        or h > MAX_WINDOW_EXTENT
    ):
        return

    avails, _ = _active_screen_rects()
    if avails and not any(rect.intersects(screen) for screen in avails):
        return

    settings.setValue(WINDOW_GEOMETRY_KEY, json.dumps([x, y, w, h]))
    settings.sync()


def restore_window_geometry(view, settings) -> bool:
    """Restore saved window geometry, clamping to active monitors and >= 760x480."""
    if view is None or settings is None:
        return False
    raw = settings.value(WINDOW_GEOMETRY_KEY)
    if raw is None or raw == "":
        return False

    try:
        if isinstance(raw, (bytes, bytearray)):
            data = json.loads(raw.decode("utf-8"))
        elif isinstance(raw, str):
            data = json.loads(raw)
        elif isinstance(raw, (list, tuple)):
            data = list(raw)
        else:
            return False
    except (ValueError, TypeError, UnicodeDecodeError):
        return False

    if not isinstance(data, (list, tuple)) or len(data) != 4:
        return False

    parsed = []
    for item in data:
        if isinstance(item, bool) or not isinstance(item, (int, float)):
            return False
        if not math.isfinite(item):
            return False
        parsed.append(int(round(item)))

    x, y, w, h = parsed
    if w <= 0 or h <= 0 or w > MAX_WINDOW_EXTENT or h > MAX_WINDOW_EXTENT:
        return False

    avails, primary = _active_screen_rects()
    clamped = clamp_window_rect(QRect(x, y, w, h), avails, primary)
    if clamped is None:
        return False

    view.setGeometry(clamped)
    return True
