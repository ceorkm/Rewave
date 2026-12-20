# SPDX-License-Identifier: GPL-3.0-or-later
"""Opt-in local subtitle references. Resolve only when opening timed text."""
import hashlib
import json
from pathlib import Path

from pairsession import reference
from timedtext import cues

GROUP = "captionLinks/v1"
SUFFIXES = {".srt", ".lrc", ".vtt", ".ass", ".ssa", ".txt"}


def key(url):
    if (not url.isLocalFile() or url.authority() or url.hasQuery() or url.hasFragment()
            or not Path(url.toLocalFile()).is_absolute() or url.toLocalFile().startswith(("//", "\\\\"))):
        return ""
    return GROUP + "/" + hashlib.sha256(url.toLocalFile().encode()).hexdigest()


def source(url, codec, temporary):
    if not key(url):
        return None
    path = Path(url.toLocalFile())
    if path.suffix.lower() not in SUFFIXES or path.resolve().is_relative_to(Path(temporary).resolve()):
        return None
    return dict(file=reference(path), codec=codec)


def timing(delay, rate):
    if not (type(delay) in (int, float) and -2**44 <= delay <= 2**44
            and type(rate) in (int, float) and .5 <= rate <= 2):
        raise ValueError("Bad timing")


def save(settings, url, links, delay, rate, second_delay=0):
    slot = key(url)
    timing(delay, rate)
    timing(second_delay, 1)
    if not slot or not links or not all(links):
        return False
    media = reference(url.toLocalFile())
    for item in links:
        if reference(item["file"]["path"]) != item["file"]:
            return False
    data = json.dumps(dict(size=media["size"], modified=media["modified"],
                           links=links, delay=delay, rate=rate, secondDelay=second_delay if len(links) == 2 else 0))
    if len(data) > 65536:
        return False
    settings.setValue(slot, data)
    settings.sync()
    return settings.status() == settings.Status.NoError


def restore(settings, url, temporary):
    slot = key(url)
    if not slot:
        return None
    raw = settings.value(slot, "")
    if not raw:
        return None
    if not isinstance(raw, str) or len(raw) > 65536:
        raise ValueError
    data = json.loads(raw)
    media = reference(url.toLocalFile())
    if media["size"] != data["size"] or media["modified"] != data["modified"]:
        raise ValueError
    timing(data["delay"], data["rate"])
    second_delay = data.get("secondDelay", 0)
    timing(second_delay, 1)
    links = data["links"]
    if not isinstance(links, list) or len(links) not in (1, 2):
        raise ValueError
    rows = []
    for item in links:
        file = item["file"]
        path = file["path"]
        if (not isinstance(path, str) or not Path(path).is_absolute()
                or path.startswith(("//", "\\\\")) or Path(path).suffix.lower() not in SUFFIXES
                or Path(path).resolve().is_relative_to(Path(temporary).resolve())
                or reference(path) != file):
            raise ValueError
        parsed = cues(path, encoding=item["codec"])
        if not parsed:
            raise ValueError
        rows.append(parsed)
    return rows, links, data["delay"], data["rate"], second_delay if len(links) == 2 else 0
