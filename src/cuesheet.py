# SPDX-License-Identifier: GPL-3.0-or-later
"""Read only explicitly opened local audio sheets, keeping album files continuous."""
import re
from pathlib import Path

AUDIO = set("mp3 wav flac m4a ogg opus aac alac aiff aif m4b wma wv dsf dff ape wavpack ac3 dts".split())


def read(sheet):
    sheet = Path(sheet)
    if sheet.stat().st_size > 8 * 1024 * 1024:
        return []
    raw = sheet.read_bytes()
    try:
        text = raw.decode("utf-8-sig")
    except UnicodeDecodeError:
        text = raw.decode("cp1252", errors="replace")
    album = {}
    result = []
    current = track = None
    for line in text.splitlines():
        fields = line.strip().split(None, 1)
        if len(fields) != 2:
            continue
        command, value = fields
        command = command.upper()
        if command == "FILE":
            current = track = None
            match = re.fullmatch(r'(?:"([^"]+)"|(\S+))\s+\w+', value)
            if not match or len(result) >= 4096:
                continue
            name = (match[1] or match[2]).replace("\\", "/")
            if name.startswith("//") or "://" in name or "\0" in name:
                continue
            path = sheet.parent / name
            if path.suffix[1:].lower() not in AUDIO or not path.is_file():
                continue
            current = dict(path=path, tracks=[], **album)
            result.append(current)
        elif command == "TRACK":
            track = None
            match = re.fullmatch(r"(\d{1,3})\s+AUDIO", value, re.I)
            if current and match and 0 < int(match[1]) <= 999:
                track = dict(number=int(match[1]))
        elif command in ("TITLE", "PERFORMER"):
            name = value.strip('"')[:512]
            key = "title" if command == "TITLE" else "artist"
            if track is not None:
                track[key] = name
            elif not result:
                album[key] = name
        elif command == "INDEX" and track is not None:
            match = re.fullmatch(r"01\s+(\d{1,5}):(\d\d):(\d\d)", value)
            if not match:
                continue
            minutes, seconds, frames = map(int, match.groups())
            if seconds >= 60 or frames >= 75:
                continue
            start = (minutes * 60 + seconds) * 1000 + round(frames * 1000 / 75)
            rows = current["tracks"]
            if rows and (start <= rows[-1]["t"] or track["number"] <= rows[-1]["number"]):
                continue
            track["t"] = start
            rows.append(track)
            track = None
    for entry in result:
        for row in entry["tracks"]:
            row.setdefault("title", entry["path"].stem if len(entry["tracks"]) == 1
                           else f'Track {row["number"]:02}')
    return result
