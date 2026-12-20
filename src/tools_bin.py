# SPDX-License-Identifier: GPL-3.0-or-later
"""Resolve bundled helper binaries first, falling back to system PATH."""
import os
import shutil
import subprocess
import sys
from pathlib import Path

_FALLBACK_DIRS = ("/opt/homebrew/bin", "/usr/local/bin", "/opt/local/bin")
_FILTER_CACHE = {}


def _candidate_names(name):
    if sys.platform == "win32" and not name.lower().endswith(".exe"):
        return (name, f"{name}.exe")
    return (name,)


def _is_executable(path):
    return path.is_file() and os.access(path, os.X_OK)


def find_tool(name):
    if not name:
        return None
    names = _candidate_names(name)
    if os.environ.get("REWAVE_SYSTEM_TOOLS") != "1":
        roots = []
        meipass = getattr(sys, "_MEIPASS", "")
        if meipass:
            roots.append(Path(meipass))
        roots.append(Path(__file__).resolve().parent)
        if sys.executable:
            roots.append(Path(sys.executable).resolve().parent)
        for root in roots:
            for directory in (root / "bin", root):
                for item in names:
                    candidate = directory / item
                    if _is_executable(candidate):
                        return str(candidate)
    found = shutil.which(name)
    if found:
        return found
    for base in _FALLBACK_DIRS:
        for item in names:
            candidate = Path(base) / item
            if _is_executable(candidate):
                return str(candidate)
    return None


def has_filter(tool_path, filter_name):
    if not tool_path or not filter_name:
        return False
    key = (str(tool_path), str(filter_name))
    if key in _FILTER_CACHE:
        return _FILTER_CACHE[key]
    try:
        out = subprocess.check_output(
            [str(tool_path), "-hide_banner", "-filters"],
            stderr=subprocess.DEVNULL,
            text=True,
            timeout=5,
        )
        found = any(
            line.split()[1] == filter_name
            for line in out.splitlines()
            if len(line.split()) >= 2
        )
    except Exception:
        found = False
    _FILTER_CACHE[key] = found
    return found
