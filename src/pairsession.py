# SPDX-License-Identifier: GPL-3.0-or-later
"""User-saved comparison references. Sessions contain no media or player commands."""
import json
import os
import tempfile
from stat import S_ISREG
from pathlib import Path

LIMIT = 1024 * 1024


def check(condition):
    if not condition:
        raise ValueError("Invalid session")


def number(value, low, high):
    check(type(value) in (float, int) and low <= value <= high)


def validate(state):
    check(isinstance(state, dict))
    check(type(state.get("swapped", False)) is bool)
    check(state["layout"] in ("Split", "Stack", "Overlay", "Wipe", "Difference"))
    check(state["sound"] in ("A", "B", "Off", "Mix"))
    check(state["inspect"] in ("", "A", "B"))
    check(not state["inspect"] or state["layout"] in ("Split", "Stack"))
    for key in ("linked", "linkZoom"):
        check(type(state[key]) is bool)
    for key in ("blend", "mixA", "mixB"):
        number(state[key], 0, 1)
    check(state["mixA"] + state["mixB"] <= 1.000001)
    for key in ("a", "b", "origin", "manualOrigin"):
        number(state[key], 0, 2**44)
    number(state["delta"], -(2**44), 2**44)
    if state["anchor"] is not None:
        number(state["anchor"], -(2**44), 2**44)
    for key in ("zoomA", "zoomB"):
        zoom = state[key]
        check(isinstance(zoom, list) and len(zoom) == 3)
        number(zoom[0], 1, 8)
        for value in zoom[1:]:
            number(value, -0.5, 0.5)
    if "tracks" in state:
        tracks = state["tracks"]
        check(isinstance(tracks, list) and len(tracks) == 2)
        for pair in tracks:
            check(isinstance(pair, list) and len(pair) == 2)
            for index in pair:
                check(type(index) is int and -1 <= index <= 65535)
    marks = state["marks"]
    check(isinstance(marks, list) and len(marks) <= 5000)
    for mark in marks:
        check(isinstance(mark, dict))
        number(mark["ms"], 0, 2**44)
        check(isinstance(mark["name"], str) and len(mark["name"]) <= 512)


def reference(path):
    path = Path(path)
    check(path.is_absolute() and not str(path).startswith(("//", "\\\\")))
    check(path.suffix.lower() != ".rewave")
    stat = path.stat()
    if not S_ISREG(stat.st_mode):
        raise FileNotFoundError
    return dict(path=str(path), size=stat.st_size, modified=stat.st_mtime_ns)


def save(folder, a, b, state):
    validate(state)
    data = json.dumps(
        dict(version=1, files=[reference(a), reference(b)], state=state),
        allow_nan=False,
        ensure_ascii=False,
    ).encode()
    check(len(data) <= LIMIT)
    return write_session(folder, a.stem[:40] + " + " + b.stem[:40], data)


def validate_edit(state):
    check(isinstance(state, dict))
    check(state["mode"] in ("Clip", "Cut", "Crop", "GIF", "Frames"))
    for key, choices in (("exportSpeed", (.5, .75, 1, 1.25, 1.5, 2)), ("exportGain", (0, .5, 1)),
                         ("exportTurn", (0, 90, 180, 270)), ("exportFade", (0, .25, .5, 1))):
        value = state.get(key, 0 if key in ("exportTurn","exportFade") else 1)
        check(type(value) in (int, float) and value in choices)
    flip, tilt = state.get("exportFlip", 0), state.get("exportTilt", 0)
    check(type(flip) is int and flip in (0, 1, 2))
    number(tilt, -10, 10)
    if flip or tilt:
        check(state["mode"] in ("Clip", "Cut", "Crop") and state["video"] >= 0 and not state.get("exportFlac"))
    check(state.get("exportGain", 1) or state["video"] >= 0)
    check(not state.get("exportTurn") or state["video"] >= 0)
    if state["mode"] not in ("Clip", "Cut"):
        check((state["mode"] == "Crop" or not state.get("exportTurn")) and not state.get("exportFade"))
    check(type(state["rangeCrop"]) is bool)
    check(state["format"] in ("PNG", "JPG"))
    number(state["duration"], 1, 2**44)
    for key in ("audio", "video"):
        check(type(state[key]) is int and -1 <= state[key] < 10000)
    check(type(state.get("exportFlac", False)) is bool)
    if state.get("exportFlac"):
        check(state["mode"] in ("Clip", "Cut") and state["audio"] >= 0 and state.get("exportGain", 1) > 0)
    captions = state.get("exportCues", [])
    check(isinstance(captions, list) and len(captions) <= 20000)
    if captions:
        check(state["mode"] in ("Clip", "Cut") and state["video"] >= 0 and not state.get("exportFlac"))
        previous = 0
        for cue in captions:
            check(isinstance(cue, dict) and set(cue) == {"t", "end", "line"})
            number(cue["t"], previous, state["duration"])
            number(cue["end"], cue["t"], state["duration"])
            check(cue["end"] > cue["t"] and isinstance(cue["line"], str) and bool(cue["line"].strip()))
            previous = cue["t"]
    area = state["area"]
    check(isinstance(area, list) and len(area) == 4)
    for coord in area:
        number(coord, 0, 1)
    x, y, w, h = area
    check(w > 0 and h > 0 and x + w <= 1.000001 and y + h <= 1.000001)
    spans = state["previous"]
    check(isinstance(spans, list) and len(spans) <= 1000)
    for pair in [*spans, [state["from"], state["to"]]]:
        check(isinstance(pair, list) and len(pair) == 2)
        number(pair[0], 0, state["duration"])
        number(pair[1], 0, state["duration"])
        check(pair[0] < pair[1])


def save_edit(folder, source, state):
    validate_edit(state)
    data = json.dumps(
        dict(version=1, kind="edit", files=[reference(source)], state=state),
        allow_nan=False,
        ensure_ascii=False,
    ).encode()
    check(len(data) <= LIMIT)
    return write_session(folder, source.stem[:48] + " · " + state["mode"], data)


def write_session(folder, name, data):
    folder.mkdir(parents=True, exist_ok=True)
    title = name.encode()[:210].decode(errors="ignore")
    # Commit only complete bytes, without replacing a concurrently saved plan.
    with tempfile.NamedTemporaryFile(dir=folder, prefix=".plan-", delete=False) as f:
        temp = Path(f.name)
        try:
            f.write(data)
            f.flush()
            os.fsync(f.fileno())
            f.close()
            for n in range(1, 10001):
                out = folder / (title + (f" ({n})" if n > 1 else "") + ".rewave")
                try:
                    os.link(temp, out)
                    return out
                except FileExistsError:
                    continue
                except OSError:
                    # Volumes without hard links still require exclusive creation.
                    try:
                        target = out.open("xb")
                    except FileExistsError:
                        continue
                    try:
                        with target:
                            target.write(data)
                            target.flush()
                            os.fsync(target.fileno())
                        return out
                    except OSError:
                        out.unlink(missing_ok=True)
                        raise
            raise OSError("Too many copies")
        finally:
            f.close()
            temp.unlink(missing_ok=True)


def load(path, locate=None):
    with Path(path).open("rb") as f:
        data = f.read(LIMIT + 1)
    return decode(data, locate)


def decode(data, locate=None):
    check(len(data) <= LIMIT)
    obj = json.loads(data)
    check(isinstance(obj, dict) and obj["version"] == 1)
    edit = obj.get("kind") == "edit"
    (validate_edit if edit else validate)(obj["state"])
    files = obj["files"]
    check(isinstance(files, list) and len(files) == (1 if edit else 2))
    missing = []
    for index, item in enumerate(files):
        check(isinstance(item, dict) and set(item) == {"path", "size", "modified"})
        check(isinstance(item["path"], str) and type(item["size"]) is int and
              item["size"] >= 0 and type(item["modified"]) is int)
        try:
            actual = reference(item["path"])
        except FileNotFoundError:
            if locate is None:
                raise
            missing.append(index)
        else:
            if actual != item:
                raise FileNotFoundError
    # Resolve only after every reference and the edit state have passed validation.
    for index in missing:
        item = files[index]
        replacement = locate(Path(item["path"]), index)
        if not replacement:
            raise FileNotFoundError
        updated = dict(item, path=str(replacement))
        if reference(replacement) != updated:
            raise FileNotFoundError
        files[index] = updated
    if missing:
        # A volume could have disappeared while the user chose the other source.
        for item in files:
            if reference(item["path"]) != item:
                raise FileNotFoundError
    return [item["path"] for item in files], obj["state"]
