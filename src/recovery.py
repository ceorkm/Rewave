# SPDX-License-Identifier: GPL-3.0-or-later
"""One-shot recovery of an explicitly saved edit after unclean termination."""
import hashlib
import json
from pathlib import Path

from PySide6.QtCore import QIODevice, QLockFile, QSaveFile
from pairsession import LIMIT, decode, check


class Recovery:
    def __init__(self, directory):
        self.directory = Path(directory)
        self.marker = self.directory / "edit-recovery.json"
        self.owner = QLockFile(str(self.directory / "edit-recovery.lock"))
        # A long-running player isn't stale. Qt can still detect a dead local PID.
        self.owner.setStaleLockTime(0)

    def acquire(self):
        if self.owner.isLocked():
            return True
        try:
            self.directory.mkdir(mode=0o700, parents=True, exist_ok=True)
        except OSError:
            return False
        return self.owner.tryLock(0)

    def remember(self, path):
        if not self.acquire():
            return False
        try:
            with path.open("rb") as f:
                data = f.read(LIMIT + 1)
            check(0 < len(data) <= LIMIT)
            record = json.dumps([path.name, hashlib.sha256(data).hexdigest()]).encode()
            temp = QSaveFile(str(self.marker))
            if not temp.open(QIODevice.WriteOnly):
                return False
            return temp.write(record) == len(record) and temp.commit()
        except (OSError, ValueError):
            return False

    def clear(self):
        if self.owner.isLocked():
            self.marker.unlink(missing_ok=True)

    def take(self, sessions):
        if not self.marker.exists() or not self.acquire():
            return None
        # Consume before loading the decoder to avoid a repeated crash loop.
        try:
            check(not self.marker.is_symlink() and self.marker.is_file())
            with self.marker.open("rb") as f:
                raw = f.read(4097)
            check(len(raw) <= 4096)
            name, expected = json.loads(raw)
        finally:
            self.clear()
        check(isinstance(name, str) and name.endswith(".rewave") and
              Path(name).name == name and "/" not in name and "\\" not in name)
        plan = sessions / name
        check(not plan.is_symlink() and plan.is_file())
        with plan.open("rb") as f:
            data = f.read(LIMIT + 1)
        check(hashlib.sha256(data).hexdigest() == expected)
        paths, state = decode(data)
        check(len(paths) == 1)
        return paths[0], state

    def close(self):
        if self.owner.isLocked():
            try:
                self.clear()
            finally:
                self.owner.unlock()
