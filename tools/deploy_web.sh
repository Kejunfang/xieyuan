#!/bin/sh
# 把网页版发布到 GitHub Pages：导出到 build/web/，再整个推到 gh-pages 分支（每次覆盖，不留历史）。
# 第一次要在仓库 Settings → Pages 里把来源设成 gh-pages 分支的根目录；网址是 https://<用户名>.github.io/<仓库名>/
#     sh tools/deploy_web.sh
set -e
cd "$(dirname "$0")/.."
sh tools/export_web.sh
REMOTE=$(git remote get-url origin)
cd build/web
rm -rf .git
touch .nojekyll
git init -q -b gh-pages
git add -A
git commit -q -m "网页版 $(date '+%Y-%m-%d %H:%M')"
git push -q -f "$REMOTE" gh-pages
rm -rf .git
