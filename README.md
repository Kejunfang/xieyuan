<div align="center">

# 斜缘

**距离毕业还有 30 天。放学后，你想约谁一起走？**

一个可以在手机和电脑上玩的 3D 校园恋爱小游戏。

[![在线试玩](https://img.shields.io/badge/%E5%9C%A8%E7%BA%BF%E8%AF%95%E7%8E%A9-kejunfang.github.io-2b3356?style=for-the-badge)](https://kejunfang.github.io/xieyuan/)

![Godot](https://img.shields.io/badge/Godot-4.8-478cbf?logo=godotengine&logoColor=white)
![平台](https://img.shields.io/badge/%E5%B9%B3%E5%8F%B0-Web%20%7C%20Windows%20%7C%20Android-2b3356)
![游戏时长](https://img.shields.io/badge/%E6%B8%B8%E6%88%8F%E6%97%B6%E9%95%BF-2--3%20%E5%B0%8F%E6%97%B6-2b3356)
![License](https://img.shields.io/badge/License-MIT-2b3356)

</div>

> **准备自己玩？** 这一页没有剧透，但仓库有：`docs/ideas/` 的企划书、剧情圣经、事件表，以及 `game/story/` 里的 `#` 注释，都写着设定和走向。先通关，再回来看。
> 想把游戏分享给朋友，发 [在线试玩](https://kejunfang.github.io/xieyuan/) 就好，别发仓库。

## 关于《斜缘》

《斜缘》是一款用 [Godot 4](https://godotengine.org/) 做的 3D 校园恋爱游戏，故事发生在高三毕业前的最后一个月。发同学录、三模、体检、篮球赛、拍毕业照、毕业晚会——所有人都在备考，恋爱、心事、友情都夹在卷子缝里。

每天有早上、下午、晚上三个时段。你可以自己决定去哪儿、找谁，把这段时间给谁；可以操控主角在校园和城市里自由走动、找同学闲聊，再决定要不要和 TA「一起度过」。游戏没有属性面板，也没有任务清单——你把时间给了谁，就会看见谁的故事。一周目大约 2–3 小时，有多个结局；目前 30 天流程已经可以完整通关。

## 在线试玩

**<https://kejunfang.github.io/xieyuan/>**

- 安卓手机也可以下载 [GitHub Release v1.0 的 APK](https://github.com/Kejunfang/xieyuan/releases/tag/v1.0)。
- 手机、平板请横屏；电脑浏览器也能玩。
- 第一次打开要下载引擎和数据包；背景音乐不打进数据包，而是按需逐首下载，请稍等片刻。
- 存档和设置保存在浏览器本地。无痕模式等存不住档的浏览器，游戏里会提醒你。

如果打不开，可以按下面的说明把游戏跑在本地。

## 玩法与特色

- **30 天，每天三个时段。** 游戏内从 5 月 4 日倒数到 6 月 2 日。每个时段可以四处走动，或按 `M` 打开地图直接去别处（换地点不花时间；学校周末和晚上不开门，商场有的晚上打烊）。找同学闲聊不耗时间；聊完可以选「一起度过」——选了这个时段就归 TA。
- **可以走动的 3D 校园。** 第三人称、卡通渲染。10 个可自由走动的地点：教室、走廊、食堂、图书馆、操场、天台、礼堂、放学路上、商场、自己的房间；另有 5 处只在剧情里出现的地方。天色、灯光和校园里的布置会随日期、时段变化。
- **事件与选择。** 固定剧情日、关系事件、偶发事件三类。头顶闪「!」的人有新的剧情；错过就错过。有些事做不做、有些话说不说，会一路影响到结局。
- **同学的故事。** 除了小满和周野，沈听雨、陈大壮、苏晚也各有自己的烦恼和故事线。
- **手机。** 按 `P` 打开：短信是一人一个会话的聊天界面，邀约要当场回复；日历是月历，当天画了红圈。
- **小游戏。** 和大壮比罚球：红线走到藏青那一段时按空格或点屏幕出手，一共十球。
- **存档。** 每个时段开始、换地点、事件结束都会自动存档，另有 6 个手动存档位（有日期、时段、地点、时间和一张小截图）。
- **演出与音乐。** 重要事件有黑边、走位、镜头和分幕；20 首背景音乐按地点、时段和剧情切换。
- **新手引导。** 第一天早上开始一步一步教，可以跳过；学到哪一步会记在存档里。
- **手机和电脑都能玩。** 一套工程带网页、Windows、Android 三套导出预设。触屏用虚拟摇杆和拖动镜头，电脑用键盘和鼠标；设置里可以调音乐音量、文字速度、自动播放停顿、镜头速度、反转上下、影子、画面清晰度和全屏（电脑版）。

## 登场人物

| | 角色 | 简介 |
| :---: | :--- | :--- |
| ![你](game/assets/avatars/me.png) | **你** | 高三学生。这个月，你决定把时间花在谁身上。 |
| ![林小满](game/assets/avatars/xiaoman.png) | **林小满** | 班长。什么都替大家安排，口头禅是「都行，你们定」。 |
| ![周野](game/assets/avatars/zhouye.png) | **周野** | 你的挚友。嘴贫，总能出主意。 |
| ![沈听雨](game/assets/avatars/tingyu.png) | **沈听雨** | 常待在图书馆的同学。 |
| ![陈大壮](game/assets/avatars/dazhuang.png) | **陈大壮** | 篮球队长，正在打高中最后一个赛季。 |
| ![苏晚](game/assets/avatars/suwan.png) | **苏晚** | 美术生，总在迟到和找东西。 |

还有班主任老唐、大壮的奶奶，以及背景里的同学们。

## 操作方式

### 电脑（键盘、鼠标）

| 操作 | 按键 |
| --- | --- |
| 走动 | `W` `A` `S` `D` 或方向键 |
| 跑 | 按住 `Shift` 再走 |
| 转镜头 | 按住鼠标拖动；或用 `J` / `L` 左右转、`I` / `K` 上下看 |
| 说话 / 交互 / 继续对话 | 空格、`Enter` 或 `F` |
| 打开地图 | `M` |
| 打开手机 | `P`；手机里 `1` / `2` 切换短信、日历，`W` / `S` 上下翻 |
| 结束当前时段 | `T` |
| 自动播放对话 | `A`，或点对话框右上角的「自动」 |
| 暂停菜单 | `Esc`（继续、存档、读取存档、设置、回到标题） |

剧情里也能打开暂停菜单，但只有自由走动时才能存档。

### 手机、平板（触屏）

- 左下角虚拟摇杆走动，推到底是跑。
- 拖动屏幕右半边转动镜头。
- 点右下角的互动按钮（「说话」/「进入」/「查看」）和人或物件互动。
- 右上角「地图」「手机」「时间」按钮，对应电脑上的 `M` / `P` / `T`。
- 点屏幕继续对话、跳过过场等待；选项直接点。
- 比罚球时，红线走到藏青段点一下屏幕出手。

菜单、存档、设置等界面大多也能用方向键 / `W` `S` 选择、回车或空格确认、`Esc` 返回；鼠标和手指可以直接点。

## 运行游戏

### 环境

- [Godot 4.8](https://godotengine.org/download)（`game/project.godot` 里写的版本是 `4.8`；本次验证用的是 `4.8.stable.official`）。
- 运行所需的角色、场景、音乐和字体都已经提交在 `game/assets/` 里，克隆仓库后不需要另外下载素材。根目录的 `assets/` 和 `tools/vroid/` 是未提交的素材原件，只有重新生成素材时才会用到。
- 仓库里的脚本按 macOS 写死了 Godot 路径 `/Applications/Godot.app/Contents/MacOS/Godot`；其它系统请换成自己的 Godot 可执行文件。

### 直接运行

用 Godot 4.8 打开 `game/` 目录，按 `F5`；或在仓库根目录执行：

```sh
godot --path game
```

（macOS 上如果没把 Godot 加进 `PATH`，把 `godot` 换成 `/Applications/Godot.app/Contents/MacOS/Godot`。下文命令同理。）

### 改台词

台词都在 `game/story/` 下的 `.txt` 里。格式、事件写法和每个文件管什么，见 [`game/story/怎么改.md`](game/story/怎么改.md)；改完保存，重新运行游戏即可。地图、地点和站位在 [`game/scripts/places.gd`](game/scripts/places.gd) 开头有说明。

## 导出与发布

[`game/export_presets.cfg`](game/export_presets.cfg) 里有三套导出预设，导出前先在 Godot 里装好 4.8 的导出模板：

| 预设 | 平台 | 导出路径 |
| --- | --- | --- |
| `Web` | 网页 | `build/web/index.html` |
| `Windows` | Windows 桌面 | `build/windows/graduation30.exe` |
| `Android` | Android（arm64-v8a） | `build/android/xieyuan.apk` |

`build/` 不提交；源码树里也没有导出的 APK / EXE（Android 安装包放在 [Releases](https://github.com/Kejunfang/xieyuan/releases)，目前没有发布 Windows EXE）。

### 网页版

```sh
sh tools/export_web.sh
```

导出到 `build/web/`，并把 `game/assets/music/*.ogg` 复制到 `build/web/music/`。网页版不把音乐打进数据包，而是放到哪首才下载哪首。

本地预览：

```sh
cd build/web
python3 -m http.server 8000
```

手机和电脑连同一个 Wi‑Fi，打开 `http://电脑的IP:8000`。网页版要走 HTTP，不能直接双击 `index.html`。

发布到 GitHub Pages：

```sh
sh tools/deploy_web.sh
```

脚本会先导出，再把 `build/web/` 整个推到 `gh-pages` 分支（**每次覆盖，不留历史**）。第一次发布前，要在仓库 Settings → Pages 里把来源设为 `gh-pages` 分支的根目录。线上地址：<https://kejunfang.github.io/xieyuan/>。

### Android / Windows

Android 需要 Android SDK、JDK 和 Godot 的 Android 导出模板（预设包名 `com.xieyuan.game`，只导 arm64-v8a）。在 macOS 上可以这样导调试包（路径按本机安装位置改）：

```sh
mkdir -p build/android
ANDROID_HOME=~/Library/Android/sdk \
JAVA_HOME="/Applications/Android Studio.app/Contents/jbr/Contents/Home" \
/Applications/Godot.app/Contents/MacOS/Godot --headless --path game \
  --export-debug Android ../build/android/xieyuan.apk
```

Windows 用 Godot 编辑器里的「项目 → 导出」选 `Windows` 预设即可。

## 测试

剧本、流程和模型的无头测试：

```sh
godot --headless --path game -s res://tests/run_tests.gd
```

它会检查脚本编译、剧本格式与引用、存档读写、字体缺字、地图站位、过场走位、角色模型，并让机器人随机把游戏玩 200 遍，看流程会不会卡住。当前提交跑下来是「全部通过」（404 个事件、25 行日程，随机走完 200 遍）；测试用临时目录读写存档，不碰你的真实存档。

其它开发工具（用法见 `game/scripts/main.gd` 和 `game/tests/view_models.gd` 里的注释）：

- 自动随机试玩、检查流程：`godot --path game -- --autoplay`（用单独的 `user://autoplay_save.json`）。
- 截图巡览：`godot --path game -- --shots=目录`；加 `--menus` 截菜单和存档，`--event=d30 --shots=目录` 播一个事件并逐句截图。
- 角色摆拍 / 重新生成手机头像：`godot --path game -s res://tests/view_models.gd -- --out=目录`，加 `--avatars` 只重生成 `game/assets/avatars/*.png`（需要图形环境）。
- 调试：网页版网址后加 `?debug`（或启动参数 `-- --debug`），结局卡片会显示隐藏数值——**会剧透**，谨慎使用。

## 项目结构

```
.
├── game/                     # 正式版，Godot 4 工程（用 Godot 4.8 打开这个目录）
│   ├── project.godot         # 工程设置：1280×720、GL Compatibility、主场景 main.tscn
│   ├── export_presets.cfg    # Web / Windows / Android 导出预设
│   ├── scripts/              # GDScript：main.gd 流程、world.gd 规则、ui.gd 界面、story_parser.gd 剧本解析、places.gd / place_builder.gd / scenery.gd 场景、camera_rig.gd 镜头……
│   ├── story/                # 剧本 .txt；写法见 怎么改.md
│   ├── assets/               # 角色模型、头像、场景模型、音乐、着色器、字体子集
│   ├── tests/                # run_tests.gd 无头测试；view_models.gd 角色摆拍与头像
│   └── addons/               # strip_story_comments 编辑器插件：导出时去掉剧本里的 # 注释（注释里有剧透）
├── demo/                     # 早期 2D 色块试玩版，双击 demo/index.html 打开
├── docs/
│   ├── ideas/                # 企划、剧情设定、写法讨论、BGM 清单（含全部剧透）
│   └── process/              # 写代码与提交的约定
├── tools/                    # 导出 / 发布脚本；角色导入、字体裁剪、音乐处理工具
├── build/                    # 导出产物（不提交）
└── assets/                   # 素材原包、音乐原文件、角色备份（不提交）
```

未提交的还有 `tools/vroid/`（VRoid 原始工程）。这些都不影响运行游戏，只有重新生成角色或音乐时才用得到。

## 文档

> `docs/ideas/` 和 `docs/process/` 是开发过程中的笔记，**含全部剧透**；其中既有现行设定，也有早期草稿和讨论稿。若与游戏内容或 `story-bible.md` 不一致，以游戏和 `story-bible.md` 为准。

| 文档 | 内容 |
| --- | --- |
| [`docs/ideas/overview.md`](docs/ideas/overview.md) | 企划书：一句话主题、角色、玩法、做过的决定、现状与下一步 |
| [`docs/ideas/story-bible.md`](docs/ideas/story-bible.md) | 剧情圣经：30 天全貌、人物设定、伏笔与结局 |
| [`docs/ideas/story-drafts.md`](docs/ideas/story-drafts.md) | 早期的故事与玩法骨架（草稿，部分设定已被取代） |
| [`docs/ideas/event-pool.md`](docs/ideas/event-pool.md) | 早期事件池（草稿，部分事件名和日期已变化） |
| [`docs/ideas/剧情整顿.md`](docs/ideas/剧情整顿.md) | 台词问题清单、写法讨论和重写样稿 |
| [`docs/ideas/补完计划.md`](docs/ideas/补完计划.md) | 剧情补完计划、写作笔记 |
| [`docs/ideas/bgm.md`](docs/ideas/bgm.md) | 20 首背景音乐的用途、生成 prompt 与处理方式 |
| [`game/story/怎么改.md`](game/story/怎么改.md) | 剧本格式：事件怎么写、每天在哪、每个文件是什么 |
| [`docs/process/writecode.md`](docs/process/writecode.md) | 写代码的原则（Karpathy Guidelines） |
| [`docs/process/submit.md`](docs/process/submit.md) | 提交代码前的约定 |

## 制作与授权

《斜缘》由 Kejunfang 制作：负责设计、剧本与台词定稿；角色在 VRoid Studio 里制作，背景音乐由 AI 生成后筛选、处理；代码和台词初稿由 Claude（AI 编程助手）协助完成。

**第三方素材**（授权文件随仓库附带）：

| 素材 | 作者 / 来源 | 授权 |
| --- | --- | --- |
| 城市与家具模型 | [Kenney](https://kenney.nl) — City Kit（Commercial / Roads / Industrial）、Furniture Kit | CC0 1.0 |
| 城市、家具、餐厅模型 | [Kay Lousberg / KayKit](https://kaylousberg.com) — City Builder Bits、Furniture Bits、Restaurant Bits | CC0 1.0 |
| 字体 | [Noto Sans SC](https://fonts.google.com/noto/specimen/Noto+Sans+SC)（游戏内使用裁剪子集） | SIL OFL 1.1 |
| 引擎 | [Godot Engine](https://godotengine.org/) 4.8 | MIT |

- 授权文件在 [`game/assets/models/kenney/`](game/assets/models/kenney/)、[`game/assets/models/kaykit/`](game/assets/models/kaykit/) 和 [`game/assets/fonts/OFL.txt`](game/assets/fonts/OFL.txt)。
- 20 首背景音乐先用 `tools/prepare_music.py` 统一响度、接好循环并转成 Ogg；每首的用途与 prompt 见 [`docs/ideas/bgm.md`](docs/ideas/bgm.md)。
- **开源许可**：项目采用 [MIT License](LICENSE)（Copyright (c) 2026 Zhang JunYi）。第三方素材按各自的授权使用，见上表。

## 说明与限制

- 只做男生视角，没有女生视角；没有 iOS 原生版，iPhone / iPad 请玩网页版。
- 网页版存档存在浏览器本地，换设备或清站点数据不会同步。
- 源码树不带导出的 APK / EXE；Android 安装包请在 [Releases](https://github.com/Kejunfang/xieyuan/releases) 下载，Android 导出预设已配好，自己导出需要本机装 Android SDK 和 Godot 导出模板。
- `build/`、根目录 `assets/`、`tools/vroid/` 不提交（见 [`.gitignore`](.gitignore)）。`build/` 是导出产物，另外两个是素材原件，运行游戏不需要。

玩到 bug、有想法，或者发现文档和游戏对不上：欢迎去 [Issues](https://github.com/Kejunfang/xieyuan/issues) 说一声。
