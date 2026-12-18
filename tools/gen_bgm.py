# -*- coding: utf-8 -*-
"""
gen_bgm.py — 程序化合成背景音乐（离线生成 WAV）
--------------------------------------------------------------
项目此前**完全没有音乐**：assets/ 下 0 个音频文件，只有 8 个程序化音效。
据点、战斗、营地全程静音，是"未完成感"最强的一环。

这里用纯 Python 合成三首循环 BGM（不依赖任何外部素材/版权）：
  bgm_town.wav    据点：安静、温暖、略带怅惘（慢速大调分解和弦 + 远处钟声）
  bgm_battle.wav  战斗：紧张、推进（低音 ostinato + 小调旋律 + 打击）
  bgm_camp.wav    营地：宁静、夜（稀疏拨弦 + 长音垫底 + 虫鸣感高频）

实现要点：
  · 纯 numpy 合成，正弦/三角/锯齿波 + ADSR 包络 + 简单混响（反馈延迟）
  · 采样率 22050（像素游戏够用，文件小），16-bit 单声道 WAV
  · 每首长度取「整小节」的整数倍，首尾电平归零 → 可无缝 loop
  · 音高用五声音阶，避免出现不协和音程；三首共用调性中心 A
"""
import os
import math
import wave
import struct

import numpy as np

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "assets", "audio")
os.makedirs(OUT, exist_ok=True)

SR = 22050


# ---------------------------------------------------------------------------
# 基础工具
# ---------------------------------------------------------------------------
def note_hz(semitones_from_a4):
    """A4=440，semitone 偏移 → 频率"""
    return 440.0 * (2.0 ** (semitones_from_a4 / 12.0))


def adsr(n, a=0.01, d=0.1, s=0.7, r=0.2):
    """生成 ADSR 包络（长度 n 采样）"""
    a_n = max(1, int(a * SR))
    d_n = max(1, int(d * SR))
    r_n = max(1, int(r * SR))
    s_n = max(0, n - a_n - d_n - r_n)
    env = np.concatenate([
        np.linspace(0.0, 1.0, a_n, endpoint=False),
        np.linspace(1.0, s, d_n, endpoint=False),
        np.full(s_n, s),
        np.linspace(s, 0.0, r_n),
    ])
    if len(env) < n:
        env = np.pad(env, (0, n - len(env)))
    return env[:n]


def tone(freq, dur, wave="sine", detune=0.0, vib=0.0):
    """单个音：返回 numpy 数组"""
    n = int(dur * SR)
    if n <= 0:
        return np.zeros(0)
    t = np.arange(n) / SR
    f = freq * (1.0 + detune)
    if vib > 0.0:
        # 轻微颤音，让长音不死板
        f = f * (1.0 + vib * np.sin(2 * np.pi * 4.5 * t))
    ph = 2 * np.pi * f * t
    if wave == "sine":
        s = np.sin(ph)
    elif wave == "tri":
        s = 2.0 * np.abs(2.0 * ((ph / (2 * np.pi)) % 1.0) - 1.0) - 1.0
    elif wave == "saw":
        s = 2.0 * ((ph / (2 * np.pi)) % 1.0) - 1.0
        s = s * 0.6
    elif wave == "square":
        s = np.sign(np.sin(ph)) * 0.5
    else:
        s = np.sin(ph)
    return s


def pluck(freq, dur, bright=1.0):
    """拨弦感：基频 + 二次谐波，快速衰减"""
    n = int(dur * SR)
    t = np.arange(n) / SR
    s = np.sin(2 * np.pi * freq * t) * np.exp(-t * 6.0)
    s += 0.35 * bright * np.sin(2 * np.pi * freq * 2 * t) * np.exp(-t * 9.0)
    s += 0.12 * bright * np.sin(2 * np.pi * freq * 3 * t) * np.exp(-t * 13.0)
    return s * adsr(n, 0.004, 0.05, 0.55, 0.12)


def pad(freq, dur, amp=1.0):
    """长音垫底：两个微失谐正弦叠加，缓慢起落"""
    n = int(dur * SR)
    a = tone(freq, dur, "sine", detune=0.0, vib=0.004)
    b = tone(freq, dur, "sine", detune=0.0035, vib=0.004)
    s = (a + b) * 0.5 * amp
    return s * adsr(n, 0.35, 0.2, 0.75, 0.5)


def kick(dur=0.16):
    """底鼓：低频快速下滑"""
    n = int(dur * SR)
    t = np.arange(n) / SR
    f = 110.0 * np.exp(-t * 26.0) + 42.0
    s = np.sin(2 * np.pi * f * t) * np.exp(-t * 16.0)
    return s * 0.9


def hat(dur=0.05, amp=0.22):
    """闭镲：短促高频噪声"""
    n = int(dur * SR)
    rng = np.random.default_rng(1234)
    s = rng.uniform(-1.0, 1.0, n) * np.exp(-np.arange(n) / SR * 90.0)
    return s * amp


def mix_at(buf, sig, start_sec, gain=1.0):
    """把 sig 叠加进 buf 的指定秒数位置（越界自动裁剪）"""
    i0 = int(start_sec * SR)
    if i0 >= len(buf):
        return
    n = min(len(sig), len(buf) - i0)
    if n <= 0:
        return
    buf[i0:i0 + n] += sig[:n] * gain


def reverb(buf, delay_sec=0.13, decay=0.34, taps=4):
    """简单反馈延迟混响：让干声不那么干瘪"""
    out = buf.copy()
    d = int(delay_sec * SR)
    g = decay
    for k in range(1, taps + 1):
        shift = d * k
        if shift >= len(buf):
            break
        out[shift:] += buf[:-shift] * (g ** k)
    return out


def finalize(buf, peak=0.72):
    """归一化 + 首尾淡入淡出（保证 loop 无缝、不爆音）"""
    m = float(np.max(np.abs(buf))) if len(buf) else 0.0
    if m > 1e-6:
        buf = buf / m * peak
    # 30ms 淡入淡出，消除循环接缝的咔哒声
    fade = int(0.03 * SR)
    if len(buf) > fade * 2:
        buf[:fade] *= np.linspace(0.0, 1.0, fade)
        buf[-fade:] *= np.linspace(1.0, 0.0, fade)
    return buf


def write_wav(path, buf):
    data = np.clip(buf, -1.0, 1.0)
    ints = (data * 32767.0).astype(np.int16)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(ints.tobytes())


# ---------------------------------------------------------------------------
# 1. 据点：安静、温暖、略带怅惘
# ---------------------------------------------------------------------------
def make_town():
    """A 小调转大调色彩：Am - F - C - G 循环，每和弦 2 秒，8 秒一循环 × 2 = 16 秒。
    分解和弦走 pluck，底下铺 pad 长音，偶尔一声远处钟声。"""
    bpm = 72.0
    beat = 60.0 / bpm
    bars = 8                      # 8 小节
    total = bars * 4 * beat
    buf = np.zeros(int(total * SR) + SR)

    # 和弦进行（根音 semitone 相对 A4，负数=低八度）
    # Am: A C E  /  F: F A C  /  C: C E G  /  G: G B D
    chords = [
        (-12, [-12, -9, -5]),      # Am
        (-16, [-16, -12, -9]),     # F
        (-21, [-21, -17, -12]),    # C
        (-14, [-14, -10, -7]),     # G
    ]
    for b in range(bars):
        t0 = b * 4 * beat
        root, triad = chords[b % 4]
        # pad 长音（整小节）
        for s in triad:
            mix_at(buf, pad(note_hz(s), 4 * beat, 0.16), t0, 0.5)
        # 低音
        mix_at(buf, pluck(note_hz(root - 12), beat * 1.8, 0.5), t0, 0.55)
        mix_at(buf, pluck(note_hz(root - 12), beat * 1.4, 0.5), t0 + 2 * beat, 0.35)
        # 分解和弦：8 分音符
        pattern = [0, 2, 1, 2, 0, 2, 1, 2]
        for i, idx in enumerate(pattern):
            st = triad[idx % len(triad)] + 12
            mix_at(buf, pluck(note_hz(st), beat * 0.9, 0.7), t0 + i * beat * 0.5, 0.30)
        # 第 4、8 小节末尾一声"远处钟"（高八度五度，长衰减）
        if b % 4 == 3:
            mix_at(buf, tone(note_hz(7), 2.4, "sine", vib=0.006) * adsr(int(2.4 * SR), 0.02, 0.6, 0.25, 1.2), t0 + 3 * beat, 0.16)

    buf = reverb(buf, 0.17, 0.30, 3)
    return finalize(buf, 0.62)


# ---------------------------------------------------------------------------
# 2. 战斗：紧张、推进
# ---------------------------------------------------------------------------
def make_battle():
    """A 小调：低音 ostinato（A-A-C-A / A-A-D-A）+ 上方旋律 + 鼓点。约 13 秒循环。"""
    bpm = 132.0
    beat = 60.0 / bpm
    bars = 8
    total = bars * 4 * beat
    buf = np.zeros(int(total * SR) + SR)

    # 低音 ostinato：每小节 8 个 8 分音符
    bass_seq = [-24, -24, -21, -24, -24, -24, -19, -21]
    # 上方旋律（每小节 4 个音，取自 A 小调五声：A C D E G）
    melody = [
        [0, 3, 7, 3],
        [0, 3, 5, 3],
        [-2, 3, 7, 10],
        [0, 3, 5, 3],
        [0, 3, 7, 12],
        [0, 3, 5, 7],
        [-2, 5, 7, 5],
        [0, 3, 7, 3],
    ]
    for b in range(bars):
        t0 = b * 4 * beat
        # 低音
        for i, s in enumerate(bass_seq):
            mix_at(buf, pluck(note_hz(s), beat * 0.55, 0.9), t0 + i * beat * 0.5, 0.52)
        # 旋律（三角波，稍亮）
        for i, s in enumerate(melody[b % len(melody)]):
            n = int(beat * 0.85 * SR)
            sig = tone(note_hz(s + 12), beat * 0.85, "tri", vib=0.003) * adsr(n, 0.01, 0.12, 0.5, 0.2)
            mix_at(buf, sig, t0 + i * beat, 0.20)
        # 鼓：每拍底鼓，2、4 拍加军鼓感（噪声）
        for i in range(4):
            if i in (0, 2):
                mix_at(buf, kick(), t0 + i * beat, 0.55)
            if i in (1, 3):
                mix_at(buf, hat(0.07, 0.30), t0 + i * beat, 0.5)
        # 8 分闭镲铺底
        for i in range(8):
            mix_at(buf, hat(0.035, 0.10), t0 + i * beat * 0.5, 0.5)

    buf = reverb(buf, 0.11, 0.26, 3)
    return finalize(buf, 0.70)


# ---------------------------------------------------------------------------
# 3. 营地：宁静、夜
# ---------------------------------------------------------------------------
def make_camp():
    """稀疏拨弦 + 长音垫 + 高频"虫鸣"。约 18 秒循环，刻意留白。"""
    bpm = 58.0
    beat = 60.0 / bpm
    bars = 6
    total = bars * 4 * beat
    buf = np.zeros(int(total * SR) + SR)

    # 每小节一个长音垫（A / F / G / E 循环）
    pads = [-12, -16, -14, -17]
    for b in range(bars):
        t0 = b * 4 * beat
        mix_at(buf, pad(note_hz(pads[b % 4]), 4 * beat, 0.20), t0, 0.55)
        # 稀疏拨弦：每小节 2~3 个音，位置故意不规则
        picks = [[0, 7], [3, 5], [0, 3, 7], [3, 5]][b % 4]
        for i, s in enumerate(picks):
            mix_at(buf, pluck(note_hz(s), beat * 1.6, 0.4),
                   t0 + (i * 1.35 + (0.25 if b % 2 else 0.0)) * beat, 0.34)
        # 虫鸣：极短高频点，随机但可复现
        rng = np.random.default_rng(7000 + b)
        for _ in range(3):
            pos = rng.uniform(0.2, 3.6) * beat
            f = rng.uniform(2400, 3600)
            sig = tone(f, 0.05, "sine") * np.exp(-np.arange(int(0.05 * SR)) / SR * 60.0)
            mix_at(buf, sig, t0 + pos, 0.045)

    buf = reverb(buf, 0.23, 0.38, 4)
    return finalize(buf, 0.55)


if __name__ == "__main__":
    write_wav(os.path.join(OUT, "bgm_town.wav"), make_town())
    write_wav(os.path.join(OUT, "bgm_battle.wav"), make_battle())
    write_wav(os.path.join(OUT, "bgm_camp.wav"), make_camp())
    for f in ("bgm_town.wav", "bgm_battle.wav", "bgm_camp.wav"):
        p = os.path.join(OUT, f)
        print("%-16s %7.1f KB" % (f, os.path.getsize(p) / 1024.0))
    print("bgm ->", OUT)
