# SPDX-License-Identifier: GPL-3.0-or-later
"""Explicit export recipes. Never insert filters in the playback path."""
FILTERS = {
    "Denoise": "hqdn3d=3:2:4:3",
    "Stabilize": "deshake=edge=mirror",
    "Brighten": "eq=gamma=1.2:contrast=1.03",
    "Upscale": "scale=iw*2:ih*2:flags=lanczos",
    "Smooth": "minterpolate=fps=60:mi_mode=blend",
    "Left eye": "crop=trunc(iw/4)*2:ih:0:0",
    "Right eye": "crop=trunc(iw/4)*2:ih:iw-ow:0",
    "Top eye": "crop=iw:trunc(ih/4)*2:0:0",
    "Bottom eye": "crop=iw:trunc(ih/4)*2:0:ih-oh",
    "Front": "v360=input=e:output=flat:w=1280:h=720:h_fov=90:v_fov=59:yaw=0",
    "Look left": "v360=input=e:output=flat:w=1280:h=720:h_fov=90:v_fov=59:yaw=-90",
    "Look right": "v360=input=e:output=flat:w=1280:h=720:h_fov=90:v_fov=59:yaw=90",
}


def pair_size(layout, height):
    if height not in (360, 720, 1080):
        raise ValueError("Unsupported comparison size")
    return (
        height * 16 // 9 * (2 if layout == "Split" else 1),
        height * (2 if layout == "Stack" else 1),
    )


def pair_filter(
    layout, ratio, height=360, crops=(None, None), tracks=(0, 0), swapped=False
):
    ratio = max(0, min(1, float(ratio)))
    width, height = pair_size("A", height)

    def source(i):
        track = int(tracks[i])
        if track < 0:
            raise ValueError("Missing video track")
        filters = f"[{i}:v:{track}]"
        if crops[i]:
            x, y, w, h = crops[i]
            if not (
                0 <= x < 1
                and 0 <= y < 1
                and 0 < w <= 1
                and 0 < h <= 1
                and x + w <= 1.000001
                and y + h <= 1.000001
            ):
                raise ValueError("Invalid comparison crop")
            filters += (
                f"crop=max(2\\,trunc(iw*{w:.9f}/2)*2):max(2\\,trunc(ih*{h:.9f}/2)*2):"
                f"iw*{x:.9f}:ih*{y:.9f},"
            )
        return filters + (
            f"scale={width}:{height}:force_original_aspect_ratio=decrease,"
            f"pad={width}:{height}:(ow-iw)/2:(oh-ih)/2,setsar=1,fps=30,setpts=PTS-STARTPTS"
        )

    if layout in ("A", "B"):
        return source(int(layout == "B")) + ",format=yuv420p[out]"
    # Avoid a full RGB conversion on the common tiled layouts.
    fmt = "yuv420p" if layout in ("Split", "Stack") else "gbrp"
    inputs = "[v1][v0]" if swapped else "[v0][v1]"
    operation = {
        "Stack": "vstack",
        "Split": "hstack",
        "Wipe": f"blend=all_expr='if(lt(X,W*{ratio}),B,A)'",
        "Overlay": f"blend=all_expr='A*(1-{ratio})+B*{ratio}'",
        "Difference": "blend=all_mode=difference",
    }[layout]
    return (
        f"{source(0)},format={fmt}[v0];{source(1)},format={fmt}[v1];"
        f"{inputs}{operation},format=yuv420p[out]"
    )


def pair_sound(tracks, gains):
    """Return comparison audio filters and explicit output mapping, independent of monitor volume."""
    filters, inputs = [], []
    for side, (track, gain) in enumerate(zip(tracks, gains)):
        if track < 0 or gain <= 0:
            continue
        stream = f"{side}:a:{int(track)}"
        if gain == 1:
            return "", ["-map", stream]
        label = f"[pair{side}]"
        filters.append(f"[{stream}]volume={gain:.9g}{label}")
        inputs.append(label)
    if not inputs:
        return "", ["-an"]
    output = inputs[0]
    if len(inputs) > 1:
        output = "[sound]"
        filters.append(
            "".join(inputs) + "amix=inputs=2:normalize=0:duration=longest" + output
        )
    return ";" + ";".join(filters), ["-map", output]
