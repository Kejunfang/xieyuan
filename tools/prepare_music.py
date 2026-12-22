"""把生成好的背景音乐处理成游戏用的文件。

    python3 tools/prepare_music.py            # 处理 assets/music/ 里所有的 mp3
    python3 tools/prepare_music.py day sea    # 只处理这几首

读根目录 assets/music/<名字>.mp3（原文件，不提交），写到 game/assets/music/<名字>.mp3：
- 去掉开头结尾的静音
- 统一响度（-14 LUFS，峰值不超过 -1.5 dB），每首听起来一样大，也不会爆音
- 循环的曲子把开头 3 秒叠到结尾上，放到最后正好接回开头，听不出断
- 压成 VBR 约 100 kbps 的 mp3（网页版要整包下载，原文件太大）

需要 ffmpeg（带 libmp3lame）。名字拼错的两个会自动改：rehersal → rehearsal、firework → fireworks。
"""
import json
import os
import subprocess
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "assets", "music")
DST = os.path.join(ROOT, "game", "assets", "music")
RENAME = {"rehersal": "rehearsal", "firework": "fireworks"}
ONCE = {"turn", "ending"}   # 只放一遍，不循环（和 game/scripts/music.gd 的 ONCE 一致）
XFADE = 3.0
MP3 = ["-c:a", "libmp3lame", "-q:a", "7"]


def run(args):
    return subprocess.run(args, capture_output=True, text=True, check=True)


def duration(path):
    return float(run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", path]).stdout)


def prepare(src, out, name, tmp):
    trim = os.path.join(tmp, "trim.wav")
    edges = "silenceremove=start_periods=1:start_threshold=-55dB,areverse,silenceremove=start_periods=1:start_threshold=-55dB,areverse"
    run(["ffmpeg", "-y", "-loglevel", "error", "-i", src, "-af", edges, trim])
    # 响度分两遍：先量，再按量出来的数整体调（linear，不压动态）
    log = run(["ffmpeg", "-hide_banner", "-nostats", "-i", trim, "-af", "loudnorm=I=-14:TP=-1.5:LRA=11:print_format=json", "-f", "null", "-"]).stderr
    m = json.loads(log[log.rindex("{"):log.rindex("}") + 1])
    norm = os.path.join(tmp, "norm.wav")
    run(["ffmpeg", "-y", "-loglevel", "error", "-i", trim, "-af",
         "loudnorm=I=-14:TP=-1.5:LRA=11:measured_I=%s:measured_TP=%s:measured_LRA=%s:measured_thresh=%s:offset=%s:linear=true,aresample=44100"
         % (m["input_i"], m["input_tp"], m["input_lra"], m["input_thresh"], m["target_offset"]), norm])
    if name in ONCE:
        d = duration(norm)
        run(["ffmpeg", "-y", "-loglevel", "error", "-i", norm, "-af", "afade=t=out:st=%.2f:d=1.5" % (d - 1.5)] + MP3 + [out])
    else:
        # 开头 3 秒（head）和后面的部分（body）交叉淡化：body 的结尾慢慢变成 head，循环回到 body 开头正好接上
        fc = ("[0:a]asplit=2[a][b];[a]atrim=0:%.2f,asetpts=PTS-STARTPTS[head];[b]atrim=%.2f,asetpts=PTS-STARTPTS[body];"
              "[body][head]acrossfade=d=%.2f:c1=qsin:c2=qsin" % (XFADE, XFADE, XFADE))
        run(["ffmpeg", "-y", "-loglevel", "error", "-i", norm, "-filter_complex", fc] + MP3 + [out])
    return m["input_i"]


def main():
    only = set(sys.argv[1:])
    os.makedirs(DST, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        for fn in sorted(os.listdir(SRC)):
            if not fn.endswith(".mp3"):
                continue
            name = RENAME.get(fn[:-4], fn[:-4])
            if only and name not in only and fn[:-4] not in only:
                continue
            src = os.path.join(SRC, fn)
            out = os.path.join(DST, name + ".mp3")
            lufs = prepare(src, out, name, tmp)
            print("%-14s %6.1f 秒 → %6.1f 秒  %5d KB  （原来 %s LUFS）" % (name, duration(src), duration(out), os.path.getsize(out) // 1024, lufs))


if __name__ == "__main__":
    main()
