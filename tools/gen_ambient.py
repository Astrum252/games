# -*- coding: utf-8 -*-
"""
环境循环音（程序化合成，纯标准库）
================================================
为三个场景各生成一段 24 秒无缝循环的立体声 OGG/WAV：
  - camp_amb.ogg   营地：夜风低频 + 稀疏虫鸣 + 篝火噼啪（很轻）
  - town_amb.ogg   据点：白天微风 + 远处人声/鸟鸣（轻）
  - battle_amb.ogg 战斗：紧张的低频脉冲床 + 风声（比前两者稍重，但不盖过音效）

只依赖 Python 标准库（wave/math/random/struct），不装 numpy。
输出 32kHz 16-bit 立体声 WAV 到 assets/audio/，由 ambient.gd 用 AudioStreamPlayer 循环播放。
为控制体积/避免额外依赖，直接输出 WAV（24s×32k×2ch×2B ≈ 3MB）；导入时 Godot 会转成紧凑格式。

用法：
    python tools/gen_ambient.py
    godot --headless --path D:\\works\\games --import
"""
import math
import os
import random
import struct
import wave

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "audio")
SR = 22050          # 够用且体积小（环境音没有高频细节）
DUR = 20.0          # 秒（无缝循环）
N = int(SR * DUR)


def hz_freqs(base, ratio, n, detune=0.0):
    return [base * (ratio ** i) * (1.0 + detune * (i - n / 2)) for i in range(n)]


class Buf:
    """左右声道 float 缓冲"""

    def __init__(self, n):
        self.n = n
        self.L = [0.0] * n
        self.R = [0.0] * n

    def add(self, i, l, r):
        j = i % self.n
        self.L[j] += l
        self.R[j] += r


def noise_bed(buf, gain, lp_cut, seed, stereo_spread=0.0):
    """双通道相关噪声：两个一阶低通（不同 seed）→ 低频风声/底噪。lp_cut 越小越闷。"""
    rng = random.Random(seed)
    a = max(0.0005, min(0.5, lp_cut / SR))
    zL = zR = 0.0
    for i in range(buf.n):
        w = rng.random() * 2.0 - 1.0
        zL += a * (w - zL)
        zR += a * (w - zR)
        buf.add(i, zL * gain * (1.0 - stereo_spread), zR * gain * (1.0 + stereo_spread))


def wind_mod(buf, gain, lp_cut, seed, rate=0.07, depth=0.6):
    """起伏的风：包络是低频正弦（周期与循环时长成整数比以保证无缝）"""
    rng = random.Random(seed)
    a = max(0.0005, min(0.5, lp_cut / SR))
    zL = zR = 0.0
    cycles = max(1, int(round(rate * DUR)))
    for i in range(buf.n):
        w = rng.random() * 2.0 - 1.0
        zL += a * (w - zL)
        zR += a * (w - zR)
        ph = 2.0 * math.pi * i / buf.n
        env = 0.55 + depth * 0.45 * (0.5 + 0.5 * math.sin(ph * cycles)) * (0.7 + 0.3 * math.sin(ph * (cycles + 1) + 1.3))
        buf.add(i, zL * gain * env, zR * gain * env * 0.96)


def add_tone(buf, freq, gain, start_s, dur_s, attack=0.01, release=0.08, phase=0.0, pan=0.0, tremolo=0.0):
    start = int(start_s * SR)
    count = int(dur_s * SR)
    for k in range(count):
        t = k / SR
        env = 1.0
        if t < attack:
            env = t / attack
        elif t > dur_s - release:
            env = max(0.0, (dur_s - t) / release)
        # 颤音（虫鸣/鸟鸣的自然波动）
        if tremolo > 0.0:
            env *= 1.0 - tremolo * 0.5 * (0.5 + 0.5 * math.sin(2.0 * math.pi * 27.0 * t))
        v = math.sin(2.0 * math.pi * freq * t + phase) * gain * env
        buf.add(start + k, v * (1.0 - pan), v * (1.0 + pan))


def chirp(buf, f0, f1, gain, start_s, dur_s, pan=0.0):
    """短促上/下滑音（鸟鸣/虫鸣单声）"""
    start = int(start_s * SR)
    count = int(dur_s * SR)
    ph = 0.0
    for k in range(count):
        t = count and k / count
        env = math.sin(math.pi * t) ** 1.5
        f = f0 + (f1 - f0) * t
        ph += 2.0 * math.pi * f / SR
        v = math.sin(ph) * gain * env
        buf.add(start + k, v * (1.0 - pan), v * (1.0 + pan))


def crackle(buf, gain, seed, count=70):
    """篝火噼啪：随机短促噪声爆点"""
    rng = random.Random(seed)
    for _ in range(count):
        start = rng.randrange(buf.n)
        dur = rng.randint(int(0.004 * SR), int(0.02 * SR))
        amp = gain * (0.4 + rng.random() * 0.6)
        pan = rng.uniform(-0.35, 0.35)
        a = 0.02 + rng.random() * 0.15
        z = 0.0
        for k in range(dur):
            w = rng.random() * 2.0 - 1.0
            z += a * (w - z)
            env = 1.0 - k / dur
            v = z * amp * env
            buf.add(start + k, v * (1.0 - pan), v * (1.0 + pan))


def normalize(buf, peak_target=0.42):
    pk = 0.0
    for i in range(buf.n):
        pk = max(pk, abs(buf.L[i]), abs(buf.R[i]))
    if pk <= 0.0:
        return
    k = peak_target / pk
    for i in range(buf.n):
        buf.L[i] *= k
        buf.R[i] *= k


def write_wav(buf, name):
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(2)
        w.setsampwidth(2)
        w.setframerate(SR)
        frames = bytearray()
        for i in range(buf.n):
            l = max(-1.0, min(1.0, buf.L[i]))
            r = max(-1.0, min(1.0, buf.R[i]))
            frames += struct.pack("<hh", int(l * 32767), int(r * 32767))
        w.writeframes(bytes(frames))
    print("wrote", path, "%.1fs" % DUR)


# ---------------------------------------------------------------------
def gen_camp():
    """营地夜：低沉夜风 + 缓缓起伏的松涛 + 偶尔的虫鸣 + 很轻的篝火火星。"""
    b = Buf(N)
    noise_bed(b, 1.0, 180.0, 11, 0.15)          # 夜风底噪
    wind_mod(b, 0.9, 420.0, 23, rate=0.07, depth=0.55)
    # 篝火低频呼呼声（低频噪声）
    noise_bed(b, 0.35, 90.0, 31, 0.05)
    # 稀疏虫鸣：两种频率（远处蟋蟀），每 2.5~4 s 一簇
    rng = random.Random(5)
    t = 0.4
    while t < DUR - 0.6:
        f = rng.choice([2600.0, 2900.0, 3300.0])
        pan = rng.uniform(-0.6, 0.6)
        for rep in range(rng.randint(2, 4)):
            add_tone(b, f, 0.035, t + rep * 0.11, 0.07, attack=0.005, release=0.03, pan=pan, tremolo=0.0)
        t += rng.uniform(1.6, 3.4)
    # 篝火噼啪
    crackle(b, 0.5, 77, 55)
    normalize(b, 0.42)
    write_wav(b, "camp_amb")


def gen_town():
    """据点白天：暖风 + 远处鸟鸣（稀疏短滑音）+ 轻微人声底噪。"""
    b = Buf(N)
    noise_bed(b, 0.8, 260.0, 101, 0.2)
    wind_mod(b, 0.7, 520.0, 113, rate=0.09, depth=0.45)
    rng = random.Random(17)
    t = 0.6
    while t < DUR - 1.0:
        f0 = rng.choice([1800.0, 2100.0, 2400.0])
        dur = rng.uniform(0.07, 0.15)
        pan = rng.uniform(-0.5, 0.5)
        chirp(b, f0, f0 * rng.uniform(1.25, 1.6), 0.035, t, dur, pan)
        if rng.random() < 0.4:
            chirp(b, f0 * 1.1, f0 * 0.9, 0.028, t + dur + 0.05, dur * 0.8, pan)
        t += rng.uniform(1.2, 2.8)
    normalize(b, 0.40)
    write_wav(b, "town_amb")


def gen_battle():
    """战斗：紧张的低频脉动床（每 1s 一拍低鼓感）+ 风声；不用旋律以免盖过音效。"""
    b = Buf(N)
    noise_bed(b, 0.55, 150.0, 201, 0.1)
    wind_mod(b, 0.50, 360.0, 213, rate=0.05, depth=0.35)
    # 低频脉冲：每 0.8s 一拍（20s 内 25 拍 → 无缝）
    beat = 0.8
    nbeats = int(round(DUR / beat))
    for k in range(nbeats):
        t0 = k * beat
        # 低鼓：从 68Hz 下扫到 46Hz 的短音 + 一点噪声瞬态
        start = int(t0 * SR)
        count = int(0.18 * SR)
        ph = 0.0
        for j in range(count):
            tt = j / SR
            f = 46.0 + 22.0 * math.exp(-tt * 26.0)
            ph += 2.0 * math.pi * f / SR
            env = math.exp(-tt * 14.0)
            v = math.sin(ph) * 0.16 * env
            b.add(start + j, v, v)
    # 加入低沉的持续张力线与微弱的金属高频沙沙
    noise_bed(b, 0.06, 5000.0, 231, 0.1)
    normalize(b, 0.36)
    write_wav(b, "battle_amb")


def main():
    gen_camp()
    gen_town()
    gen_battle()


if __name__ == "__main__":
    main()
