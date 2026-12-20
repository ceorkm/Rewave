# SPDX-License-Identifier: GPL-3.0-or-later
"""Native macOS window styling, cross-Space PiP floating, and display sleep prevention."""
import atexit
from ctypes import (
    CDLL,
    CFUNCTYPE,
    POINTER,
    byref,
    c_bool,
    c_char_p,
    c_int32,
    c_long,
    c_uint32,
    c_ulong,
    c_void_p,
)
import os
import sys
import threading
import weakref

# AppKit NSWindow levels & NSWindowCollectionBehavior flags.
NORMAL_WINDOW_LEVEL = 0
FLOATING_WINDOW_LEVEL = 3
COLLECTION_BEHAVIOR_CAN_JOIN_ALL_SPACES = 1 << 0
COLLECTION_BEHAVIOR_FULL_SCREEN_AUXILIARY = 1 << 8
PIP_COLLECTION_BEHAVIOR = (
    COLLECTION_BEHAVIOR_CAN_JOIN_ALL_SPACES
    | COLLECTION_BEHAVIOR_FULL_SCREEN_AUXILIARY
)

# IOKit power management assertion constants.
ASSERTION_TYPE_PREVENT_DISPLAY_SLEEP = "PreventUserIdleDisplaySleep"
IOPM_ASSERTION_LEVEL_ON = 255
DEFAULT_KEEP_AWAKE_REASON = "Rewave video playback"
_CF_STRING_ENCODING_UTF8 = 0x08000100
_IORETURN_SUCCESS = 0

_ACTIVE_KEEP_AWAKE: "weakref.WeakSet[KeepAwake]" = weakref.WeakSet()
_REGISTRY_LOCK = threading.Lock()
_ATEXIT_REGISTERED = False


def _is_offscreen_qt() -> bool:
    """Return True when Qt is running headless/offscreen or minimal."""
    try:
        from PySide6.QtGui import QGuiApplication

        app = QGuiApplication.instance()
        if app is not None:
            return app.platformName() in ("offscreen", "minimal")
    except Exception:
        pass
    platform_env = os.environ.get("QT_QPA_PLATFORM", "").strip().lower()
    return platform_env in ("offscreen", "minimal")


def _cleanup_all_keep_awake() -> None:
    with _REGISTRY_LOCK:
        instances = list(_ACTIVE_KEEP_AWAKE)
    for inst in instances:
        try:
            inst.release()
        except Exception:
            pass


def _register_keep_awake(instance: "KeepAwake") -> None:
    global _ATEXIT_REGISTERED
    with _REGISTRY_LOCK:
        _ACTIVE_KEEP_AWAKE.add(instance)
        if not _ATEXIT_REGISTERED:
            atexit.register(_cleanup_all_keep_awake)
            _ATEXIT_REGISTERED = True


class KeepAwake:
    """Prevent macOS display idle sleep via IOKit IOPMAssertionCreateWithName."""

    def __init__(
        self,
        reason: str = DEFAULT_KEEP_AWAKE_REASON,
        *,
        allow_offscreen: bool = False,
    ):
        self._reason = reason or DEFAULT_KEEP_AWAKE_REASON
        self._allow_offscreen = bool(allow_offscreen)
        self._lock = threading.Lock()
        self._assertion_id = None
        self._iokit = None
        self._cf = None
        self._cf_create = None
        self._cf_release = None
        self._pm_create = None
        self._pm_release = None
        if sys.platform == "darwin":
            self._load_frameworks()
        _register_keep_awake(self)

    def _load_frameworks(self) -> None:
        try:
            iokit = CDLL("/System/Library/Frameworks/IOKit.framework/IOKit")
            cf = CDLL(
                "/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation"
            )
            cf_create = cf.CFStringCreateWithCString
            cf_create.argtypes = [c_void_p, c_char_p, c_uint32]
            cf_create.restype = c_void_p

            cf_release = cf.CFRelease
            cf_release.argtypes = [c_void_p]
            cf_release.restype = None

            pm_create = iokit.IOPMAssertionCreateWithName
            pm_create.argtypes = [c_void_p, c_uint32, c_void_p, POINTER(c_uint32)]
            pm_create.restype = c_int32

            pm_release = iokit.IOPMAssertionRelease
            pm_release.argtypes = [c_uint32]
            pm_release.restype = c_int32

            self._iokit = iokit
            self._cf = cf
            self._cf_create = cf_create
            self._cf_release = cf_release
            self._pm_create = pm_create
            self._pm_release = pm_release
        except OSError:
            self._iokit = None
            self._cf = None

    @property
    def is_active(self) -> bool:
        with self._lock:
            return self._assertion_id is not None

    @property
    def assertion_id(self):
        with self._lock:
            return self._assertion_id

    def set_active(self, active: bool) -> bool:
        want = bool(active)
        if want:
            return self._acquire()
        self.release()
        return False

    def _acquire(self) -> bool:
        with self._lock:
            if self._assertion_id is not None:
                return True
            if sys.platform != "darwin" or self._pm_create is None:
                return False
            if not self._allow_offscreen and _is_offscreen_qt():
                return False
            cf_type = self._cf_create(
                None,
                ASSERTION_TYPE_PREVENT_DISPLAY_SLEEP.encode("utf-8"),
                _CF_STRING_ENCODING_UTF8,
            )
            cf_reason = self._cf_create(
                None,
                self._reason.encode("utf-8"),
                _CF_STRING_ENCODING_UTF8,
            )
            try:
                if not cf_type or not cf_reason:
                    return False
                aid = c_uint32(0)
                rc = self._pm_create(
                    cf_type,
                    IOPM_ASSERTION_LEVEL_ON,
                    cf_reason,
                    byref(aid),
                )
                if rc == _IORETURN_SUCCESS:
                    self._assertion_id = int(aid.value)
                    return True
                return False
            finally:
                if cf_type:
                    self._cf_release(cf_type)
                if cf_reason:
                    self._cf_release(cf_reason)

    def release(self) -> None:
        with self._lock:
            aid = self._assertion_id
            if aid is None:
                return
            self._assertion_id = None
            pm_release = self._pm_release
        if pm_release is not None:
            try:
                pm_release(c_uint32(aid))
            except Exception:
                pass

    def shutdown(self) -> None:
        self.release()

    def __del__(self) -> None:
        try:
            self.release()
        except Exception:
            pass


class MacWindow:
    def __init__(self, view):
        self.view = view
        self._saved_collection_behavior = None
        self.lib = None
        self.sel = None
        self.query = None
        self.setFlag = None
        self.setEnum = None
        self.getULong = None
        self.setULong = None
        self.button = None
        if sys.platform != "darwin":
            return
        lib = CDLL("/usr/lib/libobjc.A.dylib")
        self.lib = lib
        self.sel = lib.sel_registerName
        self.sel.argtypes = [c_char_p]
        self.sel.restype = c_void_p
        self.query = CFUNCTYPE(c_void_p, c_void_p, c_void_p)(("objc_msgSend", lib))
        self.setFlag = CFUNCTYPE(None, c_void_p, c_void_p, c_bool)(
            ("objc_msgSend", lib)
        )
        self.setEnum = CFUNCTYPE(None, c_void_p, c_void_p, c_long)(
            ("objc_msgSend", lib)
        )
        self.getULong = CFUNCTYPE(c_ulong, c_void_p, c_void_p)(("objc_msgSend", lib))
        self.setULong = CFUNCTYPE(None, c_void_p, c_void_p, c_ulong)(
            ("objc_msgSend", lib)
        )
        self.button = CFUNCTYPE(c_void_p, c_void_p, c_void_p, c_long)(
            ("objc_msgSend", lib)
        )

    def native(self):
        if self.view is None or self.lib is None or _is_offscreen_qt():
            return None
        try:
            wid = int(self.view.winId())
        except Exception:
            return None
        if not wid:
            return None
        return self.query(wid, self.sel(b"window"))

    def style(self):
        win = self.native()
        if win:
            self.setEnum(win, self.sel(b"setTitleVisibility:"), 1)
            self.setFlag(win, self.sel(b"setTitlebarAppearsTransparent:"), True)
            self.setEnum(win, self.sel(b"setTitlebarSeparatorStyle:"), 1)

    def floating(self, enabled):
        # Changing Qt window flags recreates the Cocoa window and drops keyboard focus.
        enabled = bool(enabled)
        win = self.native()
        if not win:
            return
        self.setEnum(
            win,
            self.sel(b"setLevel:"),
            FLOATING_WINDOW_LEVEL if enabled else NORMAL_WINDOW_LEVEL,
        )
        if enabled:
            if self._saved_collection_behavior is None:
                self._saved_collection_behavior = int(
                    self.getULong(win, self.sel(b"collectionBehavior"))
                )
            self.setULong(
                win,
                self.sel(b"setCollectionBehavior:"),
                PIP_COLLECTION_BEHAVIOR,
            )
        else:
            restored = (
                0
                if self._saved_collection_behavior is None
                else self._saved_collection_behavior
            )
            self.setULong(win, self.sel(b"setCollectionBehavior:"), restored)

    def controls(self, visible):
        win = self.native()
        if win:
            for index in range(3):
                btn = self.button(win, self.sel(b"standardWindowButton:"), index)
                if btn:
                    self.setFlag(btn, self.sel(b"setHidden:"), not visible)
