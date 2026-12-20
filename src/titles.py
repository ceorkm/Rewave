# SPDX-License-Identifier: GPL-3.0-or-later
"""Queue labels derived from filenames only. Never rename or probe a file."""
import re
from pathlib import Path

VIDEO = frozenset("mp4 mkv m4v webm mov avi flv wmv ts m2ts mpg mpeg mxf ogv".split())
EPISODE = re.compile(
    r"(?<![^\W_])(?:s(\d{1,3})[ ._-]*e(\d{1,4})|(\d{1,2})x(\d{2,3}))"
    r"((?:e\d{1,4})*)(?![^\W_])",
    re.I,
)
TECH = re.compile(
    r"(?:^|[ ._\[(\-])(?:480p|576p|720p|1080[pi]|2160p|4320p|web[ ._-]?dl|"
    r"web[ ._-]?rip|blu[ ._-]?ray|bdrip|[xh]\.?26[45]|hevc|av1)(?=$|[ ._\])\-])",
    re.I,
)
NUMBERS = re.compile(r"(\d+)")


def natural(value):
    return tuple(
        (len(part.lstrip("0")), part.lstrip("0")) if i % 2 else part.casefold()
        for i, part in enumerate(NUMBERS.split(value))
    )


def tidy(value):
    return " ".join(
        re.sub(r"_+|(?<!\d)\.|\.(?!\d)", " ", value).strip(" -–—[]()").split()
    )


def video_label(stem):
    marker = TECH.search(stem)
    base = stem[: marker.start()] if marker and marker.start() else stem
    match = EPISODE.search(base)
    if match:
        season, first, alt, second, rest = match.groups()
        season, episode = int(season or alt), int(first or second)
        if alt and (season > 50 or episode > 199):
            return {}
        code = f"S{season:02}E{episode:02}" + "".join(
            f"E{int(n):02}" for n in re.findall(r"\d+", rest)
        )
        series = tidy(base[: match.start()])
        title = tidy(base[match.end() :])
        return dict(
            title=title or series or code,
            episode=code,
            series=series,
            caption="  ·  ".join(filter(None, [code, series if title else ""])),
            sortTitle=" ".join([series, code, title]),
            filename=stem,
        )
    if (marker and marker.start()) or "_" in stem:
        title = tidy(base)
        if title and title != stem:
            return dict(title=title, filename=stem)
    return {}


def file_key(path):
    p = Path(path)
    label = video_label(p.stem) if p.suffix[1:].lower() in VIDEO else {}
    return natural(label.get("sortTitle", label.get("title", p.name)))


def selected(paths):
    # Never reinterpret an explicit playlist, a folder group or a mixed drop.
    if len(paths) > 1 and all(Path(p).suffix[1:].lower() in VIDEO for p in paths):
        return sorted(paths, key=file_key)
    return paths
