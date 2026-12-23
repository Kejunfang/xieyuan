# 背景音乐：两条轨交叉淡入淡出。
# 曲子放在 assets/music/，文件名就是曲名（.ogg / .wav / .mp3 都行，同名的按这个顺序挑）。
# 每首用在哪见 docs/ideas/bgm.md。新生成的曲子先用 tools/prepare_music.py 处理（统一音量、首尾接好、
# 转成 ogg、导入时打开循环）再放进来。mp3 首尾有编码器补的空白，循环时会顿一下，所以不用。
#   title 标题   day 白天学校   dusk 放学后   night 晚上   mall 商场   room 周末在家   after 晚会以后的早上
#   剧本里 > 音乐 名字 换的：quiet exam game rehearsal gala turn fireworks sea rain uneasy graduation ending ending_alone
extends Node

const VOLUME_DB := -10.0
const FADE := 1.2
const ONCE := ["turn", "ending"]   # 只放一遍的（转折、片尾），其余都循环

signal once_done(track: String)   # 只放一遍的曲子放完了（main.gd 接着放别的，不让它一直没声音）

var current := ""
var _a: AudioStreamPlayer
var _b: AudioStreamPlayer
var _tween: Tween


func _ready() -> void:
	_a = AudioStreamPlayer.new()
	_b = AudioStreamPlayer.new()
	add_child(_a)
	add_child(_b)
	for p in [_a, _b]:
		p.finished.connect(_on_finished.bind(p))


func _on_finished(p: AudioStreamPlayer) -> void:
	if p == _a and current in ONCE:
		var track := current
		current = ""
		once_done.emit(track)


func _find(name: String) -> AudioStream:
	for ext in ["ogg", "wav", "mp3"]:
		var p := "res://assets/music/%s.%s" % [name, ext]
		if ResourceLoader.exists(p):
			var s: AudioStream = load(p)
			var loop: bool = name not in ONCE
			if s is AudioStreamWAV:
				s.loop_mode = AudioStreamWAV.LOOP_FORWARD if loop else AudioStreamWAV.LOOP_DISABLED
				s.loop_end = int(s.get_length() * s.mix_rate)
			elif "loop" in s:
				s.loop = loop
			return s
	return null


func play(name: String) -> void:
	if name == current:
		return
	current = name
	# 上一次交叉淡入淡出还没完：直接收尾，免得它晚些把正在放的这条停掉
	if _tween and _tween.is_valid():
		_tween.kill()
		_b.stop()
	var old := _a
	_a = _b
	_b = old
	var stream := _find(name) if name != "" else null
	_tween = create_tween().set_parallel()
	_tween.tween_property(_b, "volume_db", -60.0, FADE)
	if stream:
		_a.stream = stream
		_a.volume_db = -60.0
		_a.play()
		_tween.tween_property(_a, "volume_db", VOLUME_DB, FADE)
	_tween.chain().tween_callback(_b.stop)
