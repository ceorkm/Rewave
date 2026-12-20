"""Estimate a conservative low shelf from an 8 kHz mono preview."""
from array import array
from math import log10, sqrt, pi, exp
from tools_bin import find_tool, has_filter


def gain(raw):
    samples = array("h")
    samples.frombytes(raw[: len(raw) & ~1])
    low = total = energy = peak = 0.0
    alpha = 1 - exp(-2 * pi * 115 / 8000)
    for sample in samples:
        v = sample / 32768
        low += alpha * (v - low)
        total += v * v
        energy += low * low
        peak = max(peak, abs(v))
    if not samples or total < 1e-6 * len(samples):
        return 0.0
    ratio = sqrt(energy / total)
    return round(max(0, min(4, 8 * (0.65 - ratio), 20 * log10(0.94 / peak))), 2)


FREQUENCIES = (31, 63, 125, 250, 500, 1000, 2000, 4000, 8000, 16000)
ROUTES = {
    "Original": "",
    "Stereo": "aformat=channel_layouts=stereo",
    "Mono": "aformat=channel_layouts=mono",
    "Swap": "aformat=channel_layouts=stereo,pan=stereo|c0=c1|c1=c0",
    "Left": "aformat=channel_layouts=stereo,pan=stereo|c0=c0|c1=c0",
    "Right": "aformat=channel_layouts=stereo,pan=stereo|c0=c1|c1=c1",
}


def profile(data=None):
    """A preset can only describe bounded numbers and a known channel order."""
    if data is None:
        return dict(
            levels=[0] * 10,
            centers=list(FREQUENCIES),
            widths=[1.0] * 10,
            pitch=0,
            balance=0,
            route="Original",
        )
    if not isinstance(data, dict):
        raise ValueError("Expected sound settings")

    def number(v, minimum, maximum):
        if type(v) not in (int, float) or not minimum <= v <= maximum:
            raise ValueError("Invalid sound setting")
        return v

    result = {}
    for name, lo, hi in (
        ("levels", -9, 9),
        ("centers", 20, 20000),
        ("widths", 0.25, 5),
    ):
        values = data.get(name)
        if not isinstance(values, list) or len(values) != 10:
            raise ValueError("Invalid band count")
        result[name] = [number(v, lo, hi) for v in values]
    if data.get("route") not in ROUTES:
        raise ValueError("Invalid channel order")
    result.update(
        pitch=number(data.get("pitch"), -12, 12),
        balance=number(data.get("balance"), -100, 100),
        route=data["route"],
    )
    return result


def filters(data, rubberband=None):
    p = profile(data)
    chain = []
    route = ROUTES[p["route"]]
    if route:
        chain.append(route)
    if p["pitch"]:
        ratio = 2 ** (p["pitch"] / 12)
        if rubberband is None:
            rubberband = has_filter(find_tool("ffmpeg"), "rubberband")
        if rubberband:
            chain.append(f"rubberband=pitch={ratio:.9f}:pitchq=quality")
        else:
            chain.append(
                f"aresample=48000,asetrate={48000 * ratio:.3f},"
                f"aresample=48000,atempo={1 / ratio:.9f}"
            )
    for hz, q, db in zip(p["centers"], p["widths"], p["levels"]):
        if db:
            chain.append(f"equalizer=f={hz}:t=q:w={q}:g={db}")
    if p["balance"]:
        pan = p["balance"] / 100
        chain.extend(
            [
                "aformat=channel_layouts=stereo",
                f"pan=stereo|c0={min(1,1-pan):.4f}*c0|c1={min(1,1+pan):.4f}*c1",
            ]
        )
    return ",".join(chain)
