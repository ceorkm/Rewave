# SPDX-License-Identifier: GPL-3.0-or-later
"""Podlove chapter timing and local Podcasting 2.0 chapter files. Never fetch links."""
import json, re, stat

MAX_BYTES = 1024 * 1024


def embedded(entry):
    result = []
    for group in entry:
        if group.tag.rsplit("}", 1)[-1] != "chapters":
            continue
        for child in group:
            if child.tag.rsplit("}", 1)[-1] != "chapter":
                continue
            value = child.get("start", "").strip()
            if not re.fullmatch(
                r"(?:\d{1,5}:)?(?:[0-5]?\d:)?\d{1,8}(?:\.\d{1,6})?", value
            ):
                continue
            parts = value.split(":")
            if len(parts) > 1 and any(float(part) >= 60 for part in parts[1:]):
                continue
            seconds = 0
            for part in parts:
                seconds = seconds * 60 + float(part)
            result.append(dict(startTime=seconds, title=child.get("title", "")[:180]))
            if len(result) >= 1000:
                return result
    return result


def normalize(chapters, duration):
    if not isinstance(chapters, list) or len(chapters) > 5000 or duration <= 0:
        return []
    items = {}
    for ch in chapters:
        if not isinstance(ch, dict) or ch.get("toc") is False:
            continue
        start = ch.get("startTime")
        if type(start) not in (int, float) or not 0 <= start < duration / 1000:
            continue
        title = ch.get("title")
        if not isinstance(title, str):
            title = ""
        ms = round(start * 1000)
        if ms < duration:
            items.setdefault(ms, " ".join(title.split())[:180])
    times = sorted(items)
    return [
        dict(t=t, end=end, title=items[t] or f"Chapter {i+1}")
        for i, (t, end) in enumerate(zip(times, times[1:] + [duration]))
    ]


def sidecar(path):
    return path.with_name(path.name + ".chapters.json")


def read(path, duration):
    try:
        file = sidecar(path)
        meta = file.lstat()
        if not stat.S_ISREG(meta.st_mode) or meta.st_size > MAX_BYTES:
            return []
        with file.open("rb") as f:
            data = json.loads(f.read(MAX_BYTES + 1))
        if not isinstance(data, dict):
            return []
        if "rewaveSize" in data and data["rewaveSize"] != path.stat().st_size:
            return []
        return normalize(data.get("chapters"), duration)
    except (OSError, ValueError, OverflowError, RecursionError):
        return []


def write(path, chapters, duration):
    rows = normalize(chapters, duration)
    if not rows:
        return
    data = dict(
        version="1.2.0",
        rewaveSize=path.stat().st_size,
        chapters=[dict(startTime=row["t"] / 1000, title=row["title"]) for row in rows],
    )
    raw = json.dumps(data, ensure_ascii=False).encode()
    if len(raw) > MAX_BYTES:
        raise ValueError("Chapter data too large")
    file = sidecar(path)
    out = file.open("xb")
    try:
        with out:
            out.write(raw)
    except OSError:
        file.unlink(missing_ok=True)
        raise
