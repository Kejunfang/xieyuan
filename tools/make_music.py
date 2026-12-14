"""合成几段占位背景音乐（只用 Python 自带的库），放进 game/assets/music/。

这些只是临时的。想换成真正的音乐：把同名的 .mp3 或 .wav（title / day / dusk / night / mall / quiet）
放进 game/assets/music/，会优先于这里生成的 .ogg，不用删旧文件。
注意：再运行一次这个脚本会覆盖 game/assets/music/ 里同名的 .ogg，换成 .ogg 的真音乐别再运行它。

    python3 tools/make_music.py      # 需要 ffmpeg 转成 ogg
"""
import array
import math
import pathlib
import random
import subprocess
import wave

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "game/assets/music"
RATE = 22050

NOTE = {n: i for i, n in enumerate(["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"])}


def freq(name, octave):
    return 440.0 * 2 ** ((NOTE[name] + 12 * (octave + 1) - 69) / 12)


def chord(root, kind, octave=3):
    steps = {"maj": [0, 4, 7], "min": [0, 3, 7], "maj7": [0, 4, 7, 11], "min7": [0, 3, 7, 10], "7": [0, 4, 7, 10], "sus2": [0, 2, 7]}[kind]
    base = NOTE[root] + 12 * (octave + 1)
    return [440.0 * 2 ** ((base + s - 69) / 12) for s in steps]


class Track:
    def __init__(self, bpm, bars):
        self.beat = 60.0 / bpm
        self.length = int(RATE * self.beat * 4 * bars)
        self.buf = array.array("f", [0.0]) * self.length

    def note(self, start_beat, dur_beats, f, amp, shape="sine", attack=0.01, decay=None):
        """decay=None：持续音（包络是 attack + 结尾淡出）；decay=秒：像拨弦一样衰减"""
        start = int(start_beat * self.beat * RATE)
        n = int((dur_beats * self.beat + (decay or 0.15)) * RATE)
        att = max(1, int(attack * RATE))
        rel = int(0.15 * RATE)
        sustain_n = int(dur_beats * self.beat * RATE)
        w = 2 * math.pi * f / RATE
        buf, L = self.buf, self.length
        for i in range(n):
            t = i
            if decay:
                env = math.exp(-t / (decay * RATE))
            else:
                env = 1.0 if t < sustain_n else max(0.0, 1 - (t - sustain_n) / rel)
            if t < att:
                env *= t / att
            ph = w * t
            if shape == "sine":
                v = math.sin(ph)
            elif shape == "tri":
                x = (ph / (2 * math.pi)) % 1.0
                v = 4 * abs(x - 0.5) - 1
            else:  # 带一点泛音的"琴"
                v = math.sin(ph) + 0.3 * math.sin(2 * ph) + 0.1 * math.sin(3 * ph)
            buf[(start + i) % L] += v * env * amp  # 取模：尾音绕回开头，循环无缝

    def tick(self, start_beat, amp):
        start = int(start_beat * self.beat * RATE)
        rnd = random.Random(start)
        for i in range(int(0.05 * RATE)):
            self.buf[(start + i) % self.length] += (rnd.random() * 2 - 1) * math.exp(-i / (0.012 * RATE)) * amp

    def save(self, name):
        peak = max(abs(x) for x in self.buf) or 1
        pcm = array.array("h", (int(x / peak * 0.8 * 32767) for x in self.buf))
        wav = OUT / f"{name}.wav"
        with wave.open(str(wav), "wb") as w:
            w.setnchannels(1)
            w.setsampwidth(2)
            w.setframerate(RATE)
            w.writeframes(pcm.tobytes())
        ogg = OUT / f"{name}.ogg"
        subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(wav), "-ac", "2", "-c:a", "vorbis", "-strict", "-2", "-q:a", "3", str(ogg)], check=True)
        wav.unlink()
        print(f"{ogg.relative_to(ROOT)}  {self.length / RATE:.1f} 秒")


def make(name, bpm, progression, *, arp=True, bass=True, hats=False, melody=True, pad_amp=0.12, seed=1, arp_shape="pluck"):
    bars = len(progression)
    tr = Track(bpm, bars)
    rnd = random.Random(seed)
    for bar, (root, kind) in enumerate(progression):
        b0 = bar * 4
        tones = chord(root, kind)
        for f in tones:
            tr.note(b0, 4, f, pad_amp, "sine", attack=0.4)
            tr.note(b0, 4, f * 1.003, pad_amp * 0.5, "sine", attack=0.4)
        if bass:
            for k in range(0, 4, 2):
                tr.note(b0 + k, 1.6, tones[0] / 2, 0.22, "tri", attack=0.01)
        if arp:
            seq = tones + [tones[1] * 2, tones[0] * 2]
            for k in range(8):
                tr.note(b0 + k * 0.5, 0.4, seq[(k * 2 + bar) % len(seq)] * 2, 0.1, arp_shape, decay=0.35)
        if hats:
            for k in range(8):
                tr.tick(b0 + k * 0.5, 0.05 if k % 2 else 0.08)
        if melody:
            scale = tones + [t * 2 for t in tones]
            k = 0.0
            while k < 4:
                d = rnd.choice([0.5, 1, 1, 1.5])
                if rnd.random() < 0.8:
                    tr.note(b0 + k, d * 0.9, rnd.choice(scale) * 2, 0.13, "pluck", decay=0.6)
                k += d
    tr.save(name)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    make("title", 70, [("F", "maj7"), ("C", "maj"), ("D", "min7"), ("A#", "maj7")] * 2, bass=False, melody=True, seed=3)
    make("day", 96, [("C", "maj"), ("A", "min"), ("F", "maj"), ("G", "maj")] * 2, hats=True, seed=5)
    make("dusk", 84, [("A", "min7"), ("F", "maj7"), ("C", "maj"), ("G", "maj")] * 2, seed=8)
    make("night", 64, [("D", "min7"), ("G", "7"), ("C", "maj7"), ("A", "min7")] * 2, arp=False, bass=False, seed=11, pad_amp=0.1)
    make("mall", 108, [("A#", "maj"), ("G", "min"), ("D#", "maj"), ("F", "maj")] * 2, hats=True, seed=13, arp_shape="tri")
    make("quiet", 58, [("E", "sus2"), ("C", "maj7"), ("G", "maj"), ("D", "maj")], arp=False, bass=False, melody=False, pad_amp=0.14)


if __name__ == "__main__":
    main()
