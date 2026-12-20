# SPDX-License-Identifier: GPL-3.0-or-later
"""Local caption decoding. Times in milliseconds, end -1 means an open LRC line."""
import html
from pathlib import Path
import re

STAMP = r"(?:\d{1,5}:)?\d{1,4}:\d{2}(?:[.,]\d{1,3})?"
INTERVAL = re.compile(rf"^\s*({STAMP})\s*-->\s*({STAMP})(?:[ \t]+[^\n]*)?\s*$")
LYRIC = re.compile(r"\[(\d{1,5}:\d{2}(?:[.:]\d{1,3})?)\]")
MARKUP = re.compile(
    r"</?(?:b|i|u|font|c|v|lang|ruby|rt)(?:[. ][^>\n]*)?>|<\d[\d:.]*>", re.I
)


def milliseconds(value):
    parts = value.replace(",", ".").split(":")
    seconds = float(parts[-1])
    minutes = int(parts[-2])
    if seconds >= 60 or (len(parts) == 3 and minutes >= 60):
        raise ValueError("Invalid timestamp")
    return round(
        1000
        * (seconds + minutes * 60 + (int(parts[0]) * 3600 if len(parts) == 3 else 0))
    )


WORD = re.compile(r"<(\d{1,5}:\d{2}(?:[.]\d{1,3})?)>")


def word_cue(text, start, shift):
    row = dict(t=start, end=-1, line=text)
    stamps = list(WORD.finditer(text))
    if not stamps or len(stamps) > 512:
        return row
    parts = []
    if stamps[0].start():
        parts.append(dict(t=start, line=text[: stamps[0].start()]))
    previous = start
    for i, stamp in enumerate(stamps):
        try:
            time = max(0, milliseconds(stamp[1]) - shift)
        except ValueError:
            return row
        if time < previous:
            return row
        previous = time
        stop = stamps[i + 1].start() if i + 1 < len(stamps) else len(text)
        part = text[stamp.end() : stop]
        if part:
            if parts and parts[-1]["t"] == time:
                parts[-1]["line"] += part
            else:
                parts.append(dict(t=time, line=part))
        elif i == len(stamps) - 1 and time > start:
            row["end"] = time
    if parts:
        row.update(words=parts, line="".join(v["line"] for v in parts))
    return row


def ass_cues(s):
    """Read dialogue as text. Ignore embedded resources, drawings and style commands."""
    events = False
    fields = []
    rows = []
    for line in s.splitlines():
        line = line.strip()
        if line.startswith("["):
            events = line.lower() == "[events]"
            continue
        if not events:
            continue
        kind, _, body = line.partition(":")
        if kind.lower() == "format":
            fields = [v.strip().lower() for v in body.split(",")]
        if kind.lower() != "dialogue" or not fields or fields[-1] != "text":
            continue
        values = body.split(",", len(fields) - 1)
        if len(values) != len(fields):
            continue
        event = dict(zip(fields, values))
        try:
            if not all(
                re.fullmatch(STAMP, event[key].strip()) for key in ("start", "end")
            ):
                continue
            start, end = [milliseconds(event[key].strip()) for key in ("start", "end")]
        except (ValueError, KeyError):
            continue
        raw = event["text"]
        if re.search(r"\\p[1-9]", raw):
            continue
        text = (
            re.sub(r"\{[^{}]*\}", "", raw)
            .replace(r"\N", "\n")
            .replace(r"\n", "\n")
            .replace(r"\h", " ")
            .strip()
        )
        if end > start and text:
            rows.append(dict(t=start, end=end, line=text))
            if len(rows) > 100000:
                raise ValueError("Too many lines")
    return sorted(rows, key=lambda row: row["t"])


def cues(file, allow_plain=False, encoding="auto"):
    path = Path(file)
    if path.stat().st_size > 16000000:
        raise ValueError("Text file too large")
    raw = path.read_bytes()
    if encoding not in (
        "auto",
        "cp1252",
        "cp1251",
        "cp1256",
        "shift_jis",
        "gb18030",
        "big5",
        "euc_kr",
        "iso8859_7",
    ):
        raise ValueError("Unsupported text encoding")
    if encoding == "auto":
        if raw.startswith((b"\xff\xfe\x00\x00", b"\x00\x00\xfe\xff")):
            encoding = "utf-32"
        elif raw.startswith((b"\xff\xfe", b"\xfe\xff")):
            encoding = "utf-16"
        else:
            try:
                text = raw.decode("utf-8-sig")
            except UnicodeDecodeError:
                encoding = "cp1252"
    if encoding != "auto":
        text = raw.decode(encoding)
    s = text.replace("\r\n", "\n").replace("\r", "\n")
    return parse_text(s, path.suffix.lower(), allow_plain)


def parse_text(s, suffix, allow_plain=False):
    rows = []
    if suffix in (".ass", ".ssa"):
        return ass_cues(s)
    if "-->" in s:
        for block in re.split(r"\n[ \t]*\n+", s):
            lines = block.strip().splitlines()
            if (
                not lines
                or lines[0].startswith(("NOTE ", "NOTE\t", "WEBVTT"))
                or lines[0] in ("STYLE", "REGION", "NOTE")
            ):
                continue
            for i, line in enumerate(lines[:2]):
                m = INTERVAL.fullmatch(line)
                if not m:
                    continue
                try:
                    start, end = map(milliseconds, m.groups())
                except ValueError:
                    break
                body = html.unescape(MARKUP.sub("", "\n".join(lines[i + 1 :]))).strip()
                if body and end > start:
                    rows.append(dict(t=start, end=end, line=body))
                    if len(rows) > 100000:
                        raise ValueError("Too many lines")
                break
    if not rows and suffix in (".lrc", ".txt"):
        offset = re.search(r"\[offset:\s*([+-]?\d{1,8})\]", s, re.I)
        shift = int(offset[1]) if offset else 0
        for rawline in s.splitlines():
            tags = LYRIC.findall(rawline)
            if not tags:
                continue
            if len(tags) + len(rows) > 100000:
                raise ValueError("Too many lines")
            text = LYRIC.sub("", rawline).strip()
            for value in tags:
                if value.count(":") == 2:
                    value = value[::-1].replace(":", ".", 1)[::-1]
                try:
                    t = milliseconds(value)
                except ValueError:
                    continue
                start = max(0, t - shift)
                rows.append(
                    word_cue(text, start, shift)
                    if len(tags) == 1
                    else dict(t=start, end=-1, line=WORD.sub("", text))
                )
    if not rows and allow_plain and suffix == ".txt" and s.strip():
        return [dict(t=0, end=-1, plain=True, line=s)]
    return sorted(rows, key=lambda row: row["t"])


def intervals(rows, duration, offset):
    """Clamp a delayed transcript to the media without zero-length cues."""
    for i, row in enumerate(rows):
        if not row["line"].strip():
            continue
        start = max(0, round(row["t"] + offset))
        if row["end"] >= 0:
            end = row["end"] + offset
        elif i + 1 < len(rows):
            end = rows[i + 1]["t"] + offset
        else:
            end = duration
        if duration > 0:
            end = min(duration, end)
        end = round(end)
        if end > start:
            yield start, end, row["line"]


def edit_cues(rows, sections, speed):
    """Intersect sorted captions with retained spans on the final playback clock."""
    from bisect import bisect_right
    ends = [end for _, end in sections]
    offsets = []
    elapsed = 0
    for start, end in sections:
        offsets.append(elapsed - start)
        elapsed += end - start
    result = []
    for row in rows:
        start, end = row["t"], row["end"]
        i = bisect_right(ends, start)
        if i == len(sections) or sections[i][0] >= end:
            continue
        # Partial cues crossing a removed section form one contiguous cue.
        j = bisect_right(ends, end, lo=i)
        if j == len(sections) or sections[j][0] >= end:
            j -= 1
        first = round((max(start, sections[i][0]) + offsets[i]) / speed)
        last = round((min(end, ends[j]) + offsets[j]) / speed)
        if first < last:
            result.append(dict(t=first, end=last, line=row["line"]))
    return result


def phrase_matches(texts, query):
    """Return inclusive cue pairs, one per matching start cue, in time order."""
    from unicodedata import normalize

    def fold(text):
        return " ".join(normalize("NFC", text).casefold().split())

    phrase = fold(query)
    if not phrase:
        return []
    parts, starts, indices = [], [], []
    offset = 0
    for index, text in enumerate(texts):
        part = fold(text)
        if part:
            parts.append(part)
            starts.append(offset)
            indices.append(index)
            offset += len(part) + 1
    document = " ".join(parts)
    matches = []
    start = end = 0
    at = document.find(phrase)
    while at >= 0:
        while start + 1 < len(starts) and starts[start + 1] <= at:
            start += 1
        end = max(start, end)
        while end + 1 < len(starts) and starts[end + 1] < at + len(phrase):
            end += 1
        matches.append([indices[start], indices[end]])
        if start + 1 == len(starts):
            break
        at = document.find(phrase, starts[start + 1])
    return matches
