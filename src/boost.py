# SPDX-License-Identifier: GPL-3.0-or-later
"""Real-time 0-300% soft-limited audio boost sharing the main deck's PCM tap.

Zero CPU and zero audio-sink overhead at <= 100% (native QAudioOutput path).
Above 100%: smooth +12 dB at 200% and +18 dB at 300%, followed by a C2-smooth
soft-knee tanh limiter with a -1 dBFS (~0.891) ceiling so quiet voices become
clear and loud peaks compress smoothly instead of hard-clipping.
"""
from array import array
import ctypes
import math
import sys
import time

from PySide6.QtCore import QObject, Signal, Slot
from PySide6.QtMultimedia import (
    QAudioDevice,
    QAudioFormat,
    QAudioSink,
    QMediaDevices,
    QMediaPlayer,
    QtAudio,
)

CEILING = 10.0 ** (-1.0 / 20.0)  # -1 dBFS (~0.89125 peak ceiling)
KNEE = 0.5  # -6 dBFS linear region before C2-smooth tanh soft-knee
HEADROOM = CEILING - KNEE
INV_HEADROOM = 1.0 / HEADROOM
SQRT1_2 = math.sqrt(0.5)


def boost_db(volume: float) -> float:
    """Smooth dB gain curve above 100%: 100% -> 0 dB, 200% -> +12 dB, 300% -> +18 dB."""
    if not math.isfinite(volume) or volume <= 1.0:
        return 0.0
    t = min(3.0, float(volume)) - 1.0
    return 15.0 * t - 3.0 * t * t


def boost_linear(volume: float) -> float:
    """Continuous linear multiplier across 0-300%."""
    if not math.isfinite(volume) or volume <= 0.0:
        return 0.0
    v = min(3.0, float(volume))
    if v <= 1.0:
        return v
    return 10.0 ** (boost_db(v) / 20.0)


def volume_to_slider(volume: float) -> float:
    """Map volume [0.0, 3.0] to slider position [0.0, 1.0] (60% normal / 40% boost)."""
    if not math.isfinite(volume) or volume <= 0.0:
        return 0.0
    v = min(3.0, float(volume))
    return v * 0.6 if v <= 1.0 else 0.6 + (v - 1.0) * 0.2


def slider_to_volume(pos: float, snap: bool = False) -> float:
    """Inverse non-linear slider mapping [0.0, 1.0] -> [0.0, 3.0] with optional 100% detent."""
    if not math.isfinite(pos) or pos <= 0.0:
        return 0.0
    p = min(1.0, float(pos))
    if snap and abs(p - 0.6) <= 0.025:
        return 1.0
    return p / 0.6 if p <= 0.6 else 1.0 + (p - 0.6) / 0.2


def _load_accelerate():
    if sys.platform != "darwin":
        return None
    try:
        lib = ctypes.CDLL("/System/Library/Frameworks/Accelerate.framework/Accelerate")
        c_f_p = ctypes.POINTER(ctypes.c_float)
        c_i_p = ctypes.POINTER(ctypes.c_int)
        c_vp = ctypes.c_void_p
        c_l = ctypes.c_long
        c_ul = ctypes.c_ulong

        lib.vDSP_vsmul.argtypes = [c_vp, c_l, c_f_p, c_vp, c_l, c_ul]
        lib.vDSP_vclip.argtypes = [c_vp, c_l, c_f_p, c_f_p, c_vp, c_l, c_ul]
        lib.vDSP_vsub.argtypes = [c_vp, c_l, c_vp, c_l, c_vp, c_l, c_ul]
        lib.vDSP_vsma.argtypes = [c_vp, c_l, c_f_p, c_vp, c_l, c_vp, c_l, c_ul]
        lib.vDSP_vmul.argtypes = [c_vp, c_l, c_vp, c_l, c_vp, c_l, c_ul]
        lib.vDSP_vadd.argtypes = [c_vp, c_l, c_vp, c_l, c_vp, c_l, c_ul]
        lib.vDSP_dotpr.argtypes = [c_vp, c_l, c_vp, c_l, c_f_p, c_ul]
        lib.vDSP_sve.argtypes = [c_vp, c_l, c_f_p, c_ul]
        lib.vDSP_maxmgv.argtypes = [c_vp, c_l, c_f_p, c_ul]
        lib.vDSP_vflt16.argtypes = [c_vp, c_l, c_vp, c_l, c_ul]
        lib.vDSP_vflt32.argtypes = [c_vp, c_l, c_vp, c_l, c_ul]
        lib.vDSP_vfltu8.argtypes = [c_vp, c_l, c_vp, c_l, c_ul]
        lib.vDSP_vfix16.argtypes = [c_vp, c_l, c_vp, c_l, c_ul]
        lib.vDSP_vsadd.argtypes = [c_vp, c_l, c_f_p, c_vp, c_l, c_ul]
        lib.vvtanhf.argtypes = [c_vp, c_vp, c_i_p]
        return lib
    except (OSError, AttributeError):
        return None


_ACCEL = _load_accelerate()


def _sanitize_nonfinite(buf: array) -> None:
    isfinite = math.isfinite
    for i in range(len(buf)):
        if not isfinite(buf[i]):
            buf[i] = 0.0


def soft_limit_samples(
    samples: array,
    gain: float,
    *,
    prev_gain: float | None = None,
    ramp_frames: int = 0,
    channels: int = 2,
    use_accel: bool = True,
    scratch: list | None = None,
) -> array:
    """Apply linear gain + C2-smooth tanh soft-knee limiter with -1 dBFS ceiling.

    Below KNEE (0.5, -6 dBFS) after gain, the transfer curve is exact linear (0% THD).
    Above KNEE, y = sign(u) * (KNEE + (CEILING - KNEE) * tanh((|u| - KNEE) / (CEILING - KNEE))).
    Output is guaranteed finite and strictly bounded by |y| <= CEILING (~0.89125).
    """
    n = len(samples)
    if n == 0:
        return array("f")
    g = float(gain) if math.isfinite(gain) and gain > 0.0 else 0.0
    pg = g if prev_gain is None or not math.isfinite(prev_gain) or prev_gain < 0.0 else float(prev_gain)
    if g <= 0.0 and pg <= 0.0:
        return array("f", [0.0]) * n

    ch = max(1, int(channels))
    frames = n // ch
    do_ramp = ramp_frames > 0 and frames > 0 and abs(g - pg) > 1e-4

    if _ACCEL is not None and use_accel:
        u = array("f", samples)
        u_ptr = u.buffer_info()[0]
        if do_ramp:
            rf = min(frames, int(ramp_frames))
            step = (g - pg) / rf
            for f in range(rf):
                gf = pg + step * (f + 1)
                base = f * ch
                for c in range(ch):
                    u[base + c] *= gf
            rem = n - rf * ch
            if rem > 0:
                g_c = ctypes.c_float(g)
                _ACCEL.vDSP_vsmul(u_ptr + rf * ch * 4, 1, ctypes.byref(g_c), u_ptr + rf * ch * 4, 1, rem)
        else:
            g_c = ctypes.c_float(g)
            _ACCEL.vDSP_vsmul(u_ptr, 1, ctypes.byref(g_c), u_ptr, 1, n)

        if scratch is not None and len(scratch) == 2 and len(scratch[0]) >= n:
            core, excess = scratch
        else:
            core = array("f", [0.0]) * n
            excess = array("f", [0.0]) * n
            if scratch is not None:
                scratch[:] = [core, excess]

        c_ptr = core.buffer_info()[0]
        e_ptr = excess.buffer_info()[0]
        lo_c = ctypes.c_float(-KNEE)
        hi_c = ctypes.c_float(KNEE)
        inv_h = ctypes.c_float(INV_HEADROOM)
        h_c = ctypes.c_float(HEADROOM)
        n_c = ctypes.c_int(n)

        _ACCEL.vDSP_vclip(u_ptr, 1, ctypes.byref(lo_c), ctypes.byref(hi_c), c_ptr, 1, n)
        # Apple vDSP_vsub(B, IB, A, IA, C, IC, N) computes C = A - B.
        _ACCEL.vDSP_vsub(c_ptr, 1, u_ptr, 1, e_ptr, 1, n)
        _ACCEL.vDSP_vsmul(e_ptr, 1, ctypes.byref(inv_h), e_ptr, 1, n)
        _ACCEL.vvtanhf(e_ptr, e_ptr, ctypes.byref(n_c))
        _ACCEL.vDSP_vsma(e_ptr, 1, ctypes.byref(h_c), c_ptr, 1, u_ptr, 1, n)

        total = ctypes.c_float(0.0)
        _ACCEL.vDSP_sve(u_ptr, 1, ctypes.byref(total), n)
        if not math.isfinite(total.value):
            _sanitize_nonfinite(u)
        return u

    # Portable pure-Python fallback (identical math)
    out = array("f", [0.0]) * n
    tanh = math.tanh
    isnan = math.isnan
    rf = min(frames, int(ramp_frames)) if do_ramp else 0
    step = (g - pg) / rf if rf > 0 else 0.0
    for i, x in enumerate(samples):
        if isnan(x):
            continue
        if rf > 0:
            f = i // ch
            gi = pg + step * (f + 1) if f < rf else g
        else:
            gi = g
        if gi <= 0.0:
            continue
        v = x * gi
        if isnan(v):
            continue
        av = abs(v)
        if av <= KNEE:
            out[i] = v
        else:
            y = KNEE + HEADROOM * tanh((av - KNEE) * INV_HEADROOM)
            out[i] = y if v > 0.0 else -y
    return out


def peak_abs(samples: array) -> float:
    n = len(samples)
    if n == 0:
        return 0.0
    if _ACCEL is not None:
        m = ctypes.c_float(0.0)
        _ACCEL.vDSP_maxmgv(samples.buffer_info()[0], 1, ctypes.byref(m), n)
        return float(m.value) if math.isfinite(m.value) else 0.0
    top = 0.0
    for x in samples:
        ax = abs(x)
        if ax > top:
            top = ax
    return top if math.isfinite(top) else 0.0


def pcm_to_float(buf) -> array:
    """Convert any Qt PCM QAudioBuffer (UInt8, Int16, Int32, Float) to interleaved float32."""
    count = buf.sampleCount()
    if count <= 0:
        return array("f")
    sf = buf.format().sampleFormat()
    raw = buf.constData()

    if sf == QAudioFormat.Float:
        out = array("f")
        out.frombytes(raw[: count * 4])
        return out

    if sf == QAudioFormat.Int16:
        src = array("h")
        src.frombytes(raw[: count * 2])
        if _ACCEL is not None:
            out = array("f", [0.0]) * count
            scale = ctypes.c_float(1.0 / 32768.0)
            _ACCEL.vDSP_vflt16(src.buffer_info()[0], 1, out.buffer_info()[0], 1, count)
            _ACCEL.vDSP_vsmul(out.buffer_info()[0], 1, ctypes.byref(scale), out.buffer_info()[0], 1, count)
            return out
        inv = 1.0 / 32768.0
        return array("f", (x * inv for x in src))

    if sf == QAudioFormat.Int32:
        src = array("i")
        src.frombytes(raw[: count * 4])
        if _ACCEL is not None:
            out = array("f", [0.0]) * count
            scale = ctypes.c_float(1.0 / 2147483648.0)
            _ACCEL.vDSP_vflt32(src.buffer_info()[0], 1, out.buffer_info()[0], 1, count)
            _ACCEL.vDSP_vsmul(out.buffer_info()[0], 1, ctypes.byref(scale), out.buffer_info()[0], 1, count)
            return out
        inv = 1.0 / 2147483648.0
        return array("f", (x * inv for x in src))

    if sf == QAudioFormat.UInt8:
        src = array("B")
        src.frombytes(raw[:count])
        if _ACCEL is not None:
            out = array("f", [0.0]) * count
            neg = ctypes.c_float(-128.0)
            scale = ctypes.c_float(1.0 / 128.0)
            _ACCEL.vDSP_vfltu8(src.buffer_info()[0], 1, out.buffer_info()[0], 1, count)
            _ACCEL.vDSP_vsadd(out.buffer_info()[0], 1, ctypes.byref(neg), out.buffer_info()[0], 1, count)
            _ACCEL.vDSP_vsmul(out.buffer_info()[0], 1, ctypes.byref(scale), out.buffer_info()[0], 1, count)
            return out
        inv = 1.0 / 128.0
        return array("f", ((x - 128.0) * inv for x in src))

    return array("f")


def downmix_channels(samples: array, in_ch: int, out_ch: int) -> array:
    """Fold multi-channel surround (e.g. 5.1/7.1) to stereo/mono or upmix mono->stereo."""
    if in_ch == out_ch or not samples:
        return samples
    frames = len(samples) // in_ch
    if frames <= 0:
        return array("f")

    if in_ch == 1 and out_ch == 2:
        out = array("f", [0.0]) * (frames * 2)
        out[0::2] = samples[:frames]
        out[1::2] = samples[:frames]
        return out

    if out_ch == 2 and in_ch == 6:
        # ITU-R BS.775 5.1 -> stereo (FL, FR, FC, LFE, BL, BR)
        out = array("f", [0.0]) * (frames * 2)
        if _ACCEL is not None:
            s_ptr = samples.buffer_info()[0]
            o_ptr = out.buffer_info()[0]
            c_mix = ctypes.c_float(SQRT1_2)
            half = ctypes.c_float(0.5)
            # L = 0.5 * (FL + 0.707*FC + 0.707*BL)
            _ACCEL.vDSP_vsma(s_ptr + 2 * 4, 6, ctypes.byref(c_mix), s_ptr, 6, o_ptr, 2, frames)
            _ACCEL.vDSP_vsma(s_ptr + 4 * 4, 6, ctypes.byref(c_mix), o_ptr, 2, o_ptr, 2, frames)
            # R = 0.5 * (FR + 0.707*FC + 0.707*BR)
            _ACCEL.vDSP_vsma(s_ptr + 2 * 4, 6, ctypes.byref(c_mix), s_ptr + 4, 6, o_ptr + 4, 2, frames)
            _ACCEL.vDSP_vsma(s_ptr + 5 * 4, 6, ctypes.byref(c_mix), o_ptr + 4, 2, o_ptr + 4, 2, frames)
            _ACCEL.vDSP_vsmul(o_ptr, 1, ctypes.byref(half), o_ptr, 1, frames * 2)
            return out
        for f in range(frames):
            b = f * 6
            fc = samples[b + 2] * SQRT1_2
            out[f * 2] = 0.5 * (samples[b] + fc + samples[b + 4] * SQRT1_2)
            out[f * 2 + 1] = 0.5 * (samples[b + 1] + fc + samples[b + 5] * SQRT1_2)
        return out

    if out_ch == 2 and in_ch == 8:
        # 7.1 -> stereo (FL, FR, FC, LFE, BL, BR, SL, SR)
        out = array("f", [0.0]) * (frames * 2)
        for f in range(frames):
            b = f * 8
            fc = samples[b + 2] * SQRT1_2
            out[f * 2] = 0.4 * (samples[b] + fc + (samples[b + 4] + samples[b + 6]) * SQRT1_2)
            out[f * 2 + 1] = 0.4 * (samples[b + 1] + fc + (samples[b + 5] + samples[b + 7]) * SQRT1_2)
        return out

    if out_ch == 1:
        inv = 1.0 / in_ch
        out = array("f", [0.0]) * frames
        for f in range(frames):
            b = f * in_ch
            acc = 0.0
            for c in range(in_ch):
                acc += samples[b + c]
            out[f] = acc * inv
        return out

    # General N -> M channel mapping
    out = array("f", [0.0]) * (frames * out_ch)
    scale = 1.0 / max(1, (in_ch + out_ch - 1) // out_ch)
    for f in range(frames):
        ib = f * in_ch
        ob = f * out_ch
        for c in range(in_ch):
            out[ob + (c % out_ch)] += samples[ib + c] * scale
    return out


def resample_linear(samples: array, in_rate: int, out_rate: int, channels: int) -> array:
    """Linear resampler for rare devices rejecting the source sample rate."""
    if in_rate == out_rate or not samples:
        return samples
    in_frames = len(samples) // channels
    if in_frames < 2:
        return samples
    out_frames = max(1, round(in_frames * out_rate / in_rate))
    ratio = (in_frames - 1) / max(1, out_frames - 1)
    out = array("f", [0.0]) * (out_frames * channels)
    for of in range(out_frames):
        pos = of * ratio
        i0 = int(pos)
        i1 = min(i0 + 1, in_frames - 1)
        frac = pos - i0
        inv = 1.0 - frac
        b0, b1, ob = i0 * channels, i1 * channels, of * channels
        for c in range(channels):
            out[ob + c] = samples[b0 + c] * inv + samples[b1 + c] * frac
    return out


def float_to_pcm_bytes(samples: array, sample_format) -> bytes:
    """Pack float32 samples into the sink's target QAudioFormat sample type."""
    if sample_format == QAudioFormat.Float:
        return samples.tobytes()
    n = len(samples)
    if sample_format == QAudioFormat.Int16:
        if _ACCEL is not None and n > 0:
            scaled = array("f", [0.0]) * n
            out = array("h", [0]) * n
            s = ctypes.c_float(32767.0)
            _ACCEL.vDSP_vsmul(samples.buffer_info()[0], 1, ctypes.byref(s), scaled.buffer_info()[0], 1, n)
            _ACCEL.vDSP_vfix16(scaled.buffer_info()[0], 1, out.buffer_info()[0], 1, n)
            return out.tobytes()
        return array("h", (max(-32767, min(32767, int(x * 32767.0))) for x in samples)).tobytes()
    if sample_format == QAudioFormat.Int32:
        return array("i", (max(-2147483647, min(2147483647, int(x * 2147483647.0))) for x in samples)).tobytes()
    if sample_format == QAudioFormat.UInt8:
        return array("B", (max(0, min(255, int(x * 127.0 + 128.0))) for x in samples)).tobytes()
    return samples.tobytes()


class TimeScaler:
    """Pitch-preserving WSOLA time-scaler used only when playbackRate != 1.0."""

    def __init__(self, sample_rate: int, channels: int):
        self.sr = sample_rate
        self.ch = channels
        self.W = max(256, int(sample_rate * 0.024) & ~1)
        self.H = self.W // 2
        self.search = min(64, self.H // 4)
        self.dot_len = min(256, self.H) * channels
        w = [0.5 * (1.0 - math.cos(math.tau * i / self.W)) for i in range(self.W)]
        self.win = array("f", [v for v in w for _ in range(channels)])
        self._tmp = array("f", [0.0]) * (self.W * channels)
        self._sum = array("f", [0.0]) * (self.H * channels)
        self.reset()

    def reset(self):
        self.buf = array("f")
        self.tail = array("f", [0.0]) * (self.H * self.ch)
        self.ref = None
        self.pos = 0.0

    def process(self, samples: array, rate: float) -> array:
        if not samples:
            return array("f")
        self.buf.extend(samples)
        ch = self.ch
        W, H, S = self.W, self.H, self.search
        w_len = W * ch
        h_len = H * ch
        out = array("f")
        buf_frames = len(self.buf) // ch

        if _ACCEL is not None:
            win_ptr = self.win.buffer_info()[0]
            tmp_ptr = self._tmp.buffer_info()[0]
            sum_ptr = self._sum.buffer_info()[0]
            dot_res = ctypes.c_float(0.0)
            dot_len = self.dot_len

            while True:
                target = int(round(self.pos))
                if target + W + S > buf_frames:
                    break
                best = target
                buf_ptr = self.buf.buffer_info()[0]
                if self.ref is not None:
                    ref_ptr = self.ref.buffer_info()[0]
                    best_score = -1e30
                    lo = max(0, target - S)
                    hi = min(buf_frames - W, target + S)
                    for cand in range(lo, hi + 1, 4):
                        _ACCEL.vDSP_dotpr(ref_ptr, 1, buf_ptr + cand * ch * 4, 1, ctypes.byref(dot_res), dot_len)
                        if dot_res.value > best_score:
                            best_score = dot_res.value
                            best = cand
                tail_ptr = self.tail.buffer_info()[0]
                _ACCEL.vDSP_vmul(buf_ptr + best * ch * 4, 1, win_ptr, 1, tmp_ptr, 1, w_len)
                _ACCEL.vDSP_vadd(tail_ptr, 1, tmp_ptr, 1, sum_ptr, 1, h_len)
                out.extend(self._sum)
                self.tail = self._tmp[h_len:]
                ref_start = (best + H) * ch
                if ref_start + dot_len <= len(self.buf):
                    self.ref = self.buf[ref_start : ref_start + dot_len]
                else:
                    self.ref = None
                self.pos += H * rate
        else:
            win = self.win
            while True:
                target = int(round(self.pos))
                if target + W > buf_frames:
                    break
                start = target * ch
                segment = self.buf[start : start + w_len]
                tail = self.tail
                for i in range(h_len):
                    out.append(tail[i] + segment[i] * win[i])
                self.tail = array("f", (segment[h_len + i] * win[h_len + i] for i in range(h_len)))
                self.pos += H * rate

        keep_from = max(0, int(self.pos) - S)
        if keep_from > 0:
            del self.buf[: keep_from * ch]
            self.pos -= keep_from
        return out


class AudioBooster(QObject):
    """Real-time soft-limited audio boost engine attached to Waveform's shared tap."""

    stateChanged = Signal(bool)

    def __init__(self, deck: QMediaPlayer, waveform, headless: bool = False, sink_factory=None):
        super().__init__()
        self.deck = deck
        self.waveform = waveform
        self.headless = headless
        self._sink_factory = sink_factory or QAudioSink
        self._device = QAudioDevice()
        self.active = False
        self.gain = 0.0
        self._prev_gain = 0.0
        self._fade_in = True
        self._sink = None
        self._sink_io = None
        self._sink_fmt = None
        self._sink_dev_id = b""
        self._scaler = None
        self._last_pts_us = None
        self._scratch = []

        # Diagnostic telemetry (used by tests and performance checks)
        self.processedBuffers = 0
        self.lastPeak = 0.0
        self.lastGain = 0.0
        self.lastProcessMs = 0.0
        self.flushCount = 0

        deck.playbackStateChanged.connect(self._on_playback_state)
        deck.sourceChanged.connect(self.flush)
        deck.activeTracksChanged.connect(self.flush)
        deck.playbackRateChanged.connect(self._on_rate_changed)

    def setDevice(self, device: QAudioDevice):
        """Called by Listening.route() whenever the user switches or disconnects outputs."""
        self._device = device if device is not None else QAudioDevice()
        self._stop_sink()

    @Slot()
    def checkDefaultDevice(self):
        """If following system default, reopen sink when macOS changes the default output."""
        if not self.active or not self._device.isNull() or self._sink is None:
            return
        current_id = bytes(QMediaDevices.defaultAudioOutput().id())
        if current_id and current_id != self._sink_dev_id:
            self._stop_sink()

    @Slot(bool, float)
    def configure(self, active: bool, gain: float):
        want = bool(active)
        new_gain = float(gain) if want and math.isfinite(gain) and gain > 0.0 else 0.0
        if want == self.active:
            self.gain = new_gain
            return
        self.active = want
        self.gain = new_gain
        if want:
            self._prev_gain = 0.0
            self._fade_in = True
            self._last_pts_us = None
            self.waveform.setConsumer("boost", self.consume)
        else:
            self.waveform.setConsumer("boost", None)
            self._stop_sink()
            self._prev_gain = 0.0
            self._last_pts_us = None
            if self._scaler is not None:
                self._scaler.reset()
        self.stateChanged.emit(self.active)

    @Slot(float)
    def setGain(self, gain: float):
        if self.active and math.isfinite(gain) and gain >= 0.0:
            self.gain = float(gain)

    @Slot()
    def flush(self):
        """Immediately discard any queued audio tail (on seek, pause, stop, source/track switch)."""
        self.flushCount += 1
        self._last_pts_us = None
        self._fade_in = True
        self._prev_gain = 0.0
        if self._scaler is not None:
            self._scaler.reset()
        if self._sink is not None:
            self._sink.reset()
            self._sink_io = None

    def _on_playback_state(self, state):
        if state != QMediaPlayer.PlayingState:
            self.flush()
        elif self.active:
            self._fade_in = True
            self._prev_gain = 0.0

    def _on_rate_changed(self, _rate):
        if self.active:
            self.flush()

    def _resolved_device(self) -> QAudioDevice:
        if not self._device.isNull():
            return self._device
        return QMediaDevices.defaultAudioOutput()

    @staticmethod
    def _choose_format(device: QAudioDevice, in_fmt: QAudioFormat) -> QAudioFormat:
        in_rate = max(8000, in_fmt.sampleRate())
        in_ch = max(1, in_fmt.channelCount())
        pref = device.preferredFormat()
        pref_rate = max(8000, pref.sampleRate()) if pref.isValid() else 48000
        pref_ch = max(1, pref.channelCount()) if pref.isValid() else 2

        candidates = [
            (in_rate, in_ch, QAudioFormat.Float),
            (in_rate, min(in_ch, 2), QAudioFormat.Float),
            (in_rate, pref_ch, QAudioFormat.Float),
            (pref_rate, min(in_ch, 2), QAudioFormat.Float),
            (pref_rate, pref_ch, QAudioFormat.Float),
            (in_rate, min(in_ch, 2), QAudioFormat.Int16),
            (pref_rate, pref_ch, QAudioFormat.Int16),
        ]
        for sr, ch, sf in candidates:
            fmt = QAudioFormat()
            fmt.setSampleRate(sr)
            fmt.setChannelCount(ch)
            fmt.setSampleFormat(sf)
            if device.isNull() or device.isFormatSupported(fmt):
                return fmt
        return pref if pref.isValid() else in_fmt

    def _ensure_sink(self, in_fmt: QAudioFormat, chunk_bytes: int = 0) -> QAudioFormat:
        dev = self._resolved_device()
        dev_id = bytes(dev.id()) if not dev.isNull() else b""
        target = self._choose_format(dev, in_fmt)

        if self.headless and self._sink_factory is QAudioSink:
            self._sink_fmt = target
            self._sink_dev_id = dev_id
            return target

        if (
            self._sink is not None
            and self._sink_fmt == target
            and self._sink_dev_id == dev_id
            and self._sink.error() == QtAudio.Error.NoError
        ):
            if self._sink_io is None or self._sink.state() == QtAudio.State.StoppedState:
                self._sink_io = self._sink.start()
            return target

        self._stop_sink()
        sink = self._sink_factory(dev, target, self)
        bytes_per_sec = max(1, target.bytesForDuration(1_000_000))
        sink.setBufferSize(max(16384, int(bytes_per_sec * 0.35), chunk_bytes * 4))
        sink.setVolume(1.0)
        self._sink = sink
        self._sink_fmt = target
        self._sink_dev_id = dev_id
        self._sink_io = sink.start()
        return target

    def _stop_sink(self):
        sink, self._sink = self._sink, None
        self._sink_io = None
        self._sink_fmt = None
        self._sink_dev_id = b""
        if sink is not None:
            sink.reset()
            sink.stop()
            sink.deleteLater()

    def consume(self, buf):
        if not self.active or not self.deck.isPlaying() or not buf.isValid() or not buf.frameCount():
            return

        t0 = time.perf_counter()
        in_fmt = buf.format()
        start_us = buf.startTime()
        if start_us >= 0 and self._last_pts_us is not None and abs(start_us - self._last_pts_us) > 100_000:
            self.flush()
        self._last_pts_us = start_us + buf.duration() if start_us >= 0 else None

        target_fmt = self._ensure_sink(in_fmt, buf.frameCount() * max(1, in_fmt.channelCount()) * 4)
        in_ch = max(1, in_fmt.channelCount())
        out_ch = max(1, target_fmt.channelCount())
        in_rate = max(8000, in_fmt.sampleRate())
        out_rate = max(8000, target_fmt.sampleRate())

        samples = pcm_to_float(buf)
        if not samples:
            return
        if in_ch != out_ch:
            samples = downmix_channels(samples, in_ch, out_ch)

        rate = float(self.deck.playbackRate())
        if math.isfinite(rate) and abs(rate - 1.0) > 0.001:
            if self._scaler is None or self._scaler.sr != in_rate or self._scaler.ch != out_ch:
                self._scaler = TimeScaler(in_rate, out_ch)
            samples = self._scaler.process(samples, max(0.25, min(4.0, rate)))
            if not samples:
                return
        elif self._scaler is not None:
            self._scaler.reset()

        if in_rate != out_rate:
            samples = resample_linear(samples, in_rate, out_rate, out_ch)

        target_gain = self.gain
        if self._fade_in:
            ramp = max(32, int(out_rate * 0.003))  # 3 ms click-free fade-in
            prev = 0.0
            self._fade_in = False
        elif abs(target_gain - self._prev_gain) > 1e-4:
            ramp = max(32, int(out_rate * 0.010))  # 10 ms anti-zipper gain ramp
            prev = self._prev_gain
        else:
            ramp = 0
            prev = target_gain

        limited = soft_limit_samples(
            samples,
            target_gain,
            prev_gain=prev,
            ramp_frames=ramp,
            channels=out_ch,
            scratch=self._scratch,
        )
        self._prev_gain = target_gain
        self.processedBuffers += 1
        self.lastGain = target_gain
        self.lastPeak = peak_abs(limited)
        self.lastProcessMs = (time.perf_counter() - t0) * 1000.0

        if self._sink is None or self._sink_io is None:
            return

        payload = float_to_pcm_bytes(limited, target_fmt.sampleFormat())
        frame_bytes = max(1, target_fmt.bytesPerFrame())
        free = self._sink.bytesFree()
        buf_size = self._sink.bufferSize()
        queued = max(0, buf_size - free)
        max_queue = max(len(payload) * 3, frame_bytes * 512, int(target_fmt.bytesForDuration(280_000)))

        # Bound queued latency if clock drift ever accumulates past ~220ms.
        if queued > max_queue:
            self._sink.reset()
            self._sink_io = self._sink.start()
            free = self._sink.bytesFree()

        if free <= 0:
            return
        writable = min(len(payload), (free // frame_bytes) * frame_bytes)
        if writable > 0:
            self._sink_io.write(payload[:writable])

    def shutdown(self):
        self.active = False
        self.waveform.setConsumer("boost", None)
        self._stop_sink()
        if self._scaler is not None:
            self._scaler.reset()
