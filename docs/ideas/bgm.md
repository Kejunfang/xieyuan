# 背景音乐清单和生成用的 prompt

> 放法：生成好的 mp3 改成下面的名字，放进根目录 **`assets/music/`**（原文件，不提交），然后运行 `python3 tools/prepare_music.py`（只换一首就在后面写名字，比如 `python3 tools/prepare_music.py sea`）。
> 它会去掉首尾静音、统一音量、把循环的曲子首尾接好、转成 ogg 压小（mp3 首尾有编码器补的空白，循环时会顿一下），输出到 `game/assets/music/`，再让 Godot 导入一遍、把循环的曲子设成导入时就循环。要装 ffmpeg 和 Blender（用 Blender 自带的 Vorbis 编码器）。
> 20 首都已经接好：第一组按地点和时段自动换（`room` 是周末在家，`after` 是晚会以后的早上），第二组由剧本里的 `> 音乐 名字` 切换。`turn`、`ending` 只放一遍，其余循环。

## 每条 prompt 后面都接上这一段（让整张原声听起来是一套）

```
Instrumental only, no vocals, no lyrics. Warm, gentle East Asian slice-of-life game soundtrack about the last month of high school before graduation. Clean acoustic production: soft felt piano, acoustic guitar, light strings, occasional glockenspiel. Background music that sits under dialogue, not too busy. Seamless loop: no intro, no fade-in, no fade-out, the ending flows back into the beginning.
```

（`turn`、`ending` 两首不循环，这两首把最后一句"Seamless loop…"去掉。）

## 第一组：现在就会用到

| 文件名 | 用在哪 | prompt |
| --- | --- | --- |
| `title` | 标题画面 | Title screen theme. A simple, memorable felt piano melody over soft strings and a quiet music-box line. Bittersweet but hopeful, early summer, the last days of school. 72 BPM, D major. |
| `day` | 上学日早上，在学校 | Ordinary school morning during exam review season. Light pizzicato strings, soft acoustic guitar, piano, small glockenspiel accents. Relaxed, bright, steady walking pace. Sunlight through classroom windows. 100 BPM, C major. |
| `dusk` | 下午、放学后 | After school, golden late afternoon, the classroom slowly empties. Warm fingerpicked acoustic guitar, soft electric piano, distant strings. Unhurried and a little wistful. 84 BPM, F major. |
| `night` | 晚上：放学路上、回家 | Walking home after evening self-study. Quiet street, a convenience store still lit. Soft piano, warm pad, gentle upright bass, sparse. Calm, a little lonely, comforting. 70 BPM, A minor moving to C major. |
| `mall` | 周末的商场 | Weekend at a small shopping mall: bubble tea shop, bookstore, claw machine. Bouncy acoustic guitar, marimba, brushed drums, light bass. Casual and cheerful. 108 BPM, G major. |
| `quiet` | 安静的、说心里话的场景 | Very sparse and intimate. Solo felt piano with soft reverb, an occasional low cello note. Tender, holding back emotion, lots of space between notes. 60 BPM, free and slow. |

## 第二组：以后的剧情用（写到那里我接上）

| 文件名 | 用在哪 | prompt |
| --- | --- | --- |
| `room` | 周末一个人在家 | An empty apartment on a weekend morning, parents away at work. Solo nylon-string guitar and soft piano, a muted clock-like tick. Slightly lonely but not sad. 66 BPM, E major. |
| `exam` | 三模（第 23、22 天） | Mock exam hall. A steady muted ticking pulse, low sustained strings, a repeating piano figure. Focused and anxious but restrained, no big drums. 90 BPM, D minor. |
| `game` | 高三篮球赛（第 20 天） | School basketball game on a sunny afternoon. Driving acoustic guitar strums, hand claps, upbeat light drums, bright plucked strings. Youthful energy, sneakers on the court, classmates cheering. 128 BPM, E major. |
| `rehearsal` | 彩排夜、小满生日（第 13 天） | The whole class staying late to rehearse in the classroom at night. Warm, cozy and playful, a secret birthday surprise. Celesta, pizzicato strings, soft piano, gentle shaker. 92 BPM, G major. |
| `gala` | 毕业晚会（第 12 天，转折前） | Outdoor graduation gala at night on the school sports field. Festive and warm: string ensemble, piano, light percussion. Everyone together for the last time, celebratory with a bittersweet undertone. 104 BPM, B-flat major. |
| `turn` | **转折点**：你停在楼梯口，镜头跟着他们走远 | The moment you realize you are not the main character of the story. Starts with one sustained piano note and a fragile melody; strings slowly swell, but the music feels like it is moving away, heard from the far end of a hallway. Quietly heartbreaking, no drums. 64 BPM, E minor. About two minutes: slow build, then thins out and fades. Not a loop. |
| `fireworks` | 天台看烟花（转折点，操控周野那一分钟） | Fireworks over a river city at night, two people on a school rooftop, the sea faintly visible. Shimmering and airy: piano arpeggios, soft strings, chimes, gentle pads. Romantic but seen from far away. 76 BPM, D-flat major. |
| `after` | 转折以后的日常 | The same school days, but something is missing. A thinner, slower everyday theme: solo piano and muted acoustic guitar, more space, slightly out of focus, minor chords creeping in. 80 BPM, C major. |
| `rain` | 下雨天 | Rainy afternoon at school, students waiting at the door without umbrellas. Soft piano, warm strings, brushed percussion like light rain. Melancholy and tender. 72 BPM, G minor. |
| `uneasy` | 阻挠线：做了亏心事 | Uneasy, guilty feeling, like keeping a secret you shouldn't. Low pulsing synth, slightly detuned piano, sparse plucked strings, a melody that never resolves. Tense but small. 84 BPM, C minor. |
| `sea` | 骑车去找海（第 4 天，帮忙线） | Riding bicycles toward the sea on an early summer morning. Open and free, slowly building: strummed acoustic guitar, soaring strings, light drums, piano. Wind and sunlight, the feeling of finally arriving. 116 BPM, A major. |
| `graduation` | 毕业照、毕业典礼 | Graduation day. Gentle piano and strings, nostalgic and grateful, slowly rising. Saying goodbye to classmates in the school courtyard. 76 BPM, F major. |
| `ending` | 真结局、片尾 | End credits theme. Begins with solo piano playing a simple bittersweet melody, then acoustic guitar and strings join and it becomes warm and full, ending calm and at peace. The feeling: sad first, then released. 80 BPM, D major. Two to three minutes, not a loop. |
| `ending_alone` | 阻挠、退出的结局 | A quiet ending, standing at the edge of the class photo. Solo piano, slow, the last chord left unresolved. Lonely but gentle. 62 BPM, B minor. |

## 生成时注意

- 循环用的曲子尽量生成长一点。太短的话一直重复，很快会听出来
- 每首可以多生成几次挑一首。挑的时候放在游戏里听：对话框出来时它会不会太吵
- prompt 里不要写真实的歌手、乐队、游戏名，避免生成出来像别人的作品
- 放进去以后告诉我，我来检查音量是否一致、接到剧本里
