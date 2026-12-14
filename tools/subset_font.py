"""裁剪中文字体，网页版不用下载整个 8MB 的字体。

保留：GB2312 里的全部汉字（常用字基本都在）+ 剧本和代码里用到的每一个字 + 常用符号。
剧本里用了生僻字、测试报"字体里缺这些字"时，重新运行一次：

    pip3 install fonttools
    python3 tools/subset_font.py
"""
import pathlib
import sys

from fontTools import subset

ROOT = pathlib.Path(__file__).resolve().parent.parent
SRC = ROOT / "tools/font_src/NotoSansSC-Regular.otf"
OUT = ROOT / "game/assets/fonts/NotoSansSC-Game.otf"


def gb2312_chars():
    chars = []
    for hi in range(0xB0, 0xF8):
        for lo in range(0xA1, 0xFF):
            try:
                chars.append(bytes([hi, lo]).decode("gb2312"))
            except UnicodeDecodeError:
                pass
    # 全角标点和符号区
    for hi in range(0xA1, 0xAA):
        for lo in range(0xA1, 0xFF):
            try:
                chars.append(bytes([hi, lo]).decode("gb2312"))
            except UnicodeDecodeError:
                pass
    return chars


def used_chars():
    text = []
    for pattern in ("game/story/*.txt", "game/**/*.gd", "game/story/*.md"):
        for p in ROOT.glob(pattern):
            text.append(p.read_text(encoding="utf-8"))
    return set("".join(text))


def main():
    chars = set(gb2312_chars()) | used_chars()
    chars |= {chr(c) for c in range(0x20, 0x7F)}
    chars |= set("·—…“”‘’「」『』【】《》〈〉～！？，。、；：（）·♪☆★♥▼▲◀▶←→↑↓＃／")
    options = subset.Options()
    options.layout_features = ["*"]
    options.name_IDs = ["*"]
    options.notdef_outline = True
    font = subset.load_font(str(SRC), options)
    sub = subset.Subsetter(options)
    sub.populate(text="".join(sorted(chars)))
    sub.subset(font)
    OUT.parent.mkdir(parents=True, exist_ok=True)
    subset.save_font(font, str(OUT), options)
    print(f"{len(chars)} 个字 -> {OUT.relative_to(ROOT)} ({OUT.stat().st_size // 1024} KB)")


if __name__ == "__main__":
    sys.exit(main())
