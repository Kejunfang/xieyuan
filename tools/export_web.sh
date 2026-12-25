#!/bin/sh
# 导出网页版到 build/web/：Godot 导出，再把背景音乐复制到 build/web/music/
# （网页版不把音乐打进数据包，放到哪首才下载哪首，见 game/scripts/music.gd）
#     sh tools/export_web.sh
set -e
cd "$(dirname "$0")/.."
mkdir -p build/web/music
rm -f build/web/music/*.ogg
/Applications/Godot.app/Contents/MacOS/Godot --headless --path game --export-release Web
cp game/assets/music/*.ogg build/web/music/
ls -l build/web/index.pck build/web/index.wasm
du -sh build/web/music
