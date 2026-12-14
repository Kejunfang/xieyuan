# 背景音乐：两条轨交叉淡入淡出。
# 曲子放在 assets/music/，文件名就是曲名（.ogg / .mp3 / .wav 都行）。想换音乐，放一个同名文件进去就好：
# .mp3 和 .wav 优先于自带的占位 .ogg，不用删旧文件。
#   title 标题   day 白天学校   dusk 放学后   night 晚上   mall 商场   quiet 安静的场景
extends Node

const VOLUME_DB := -10.0
const FADE := 1.2

var current := ""
var _a: AudioStreamPlayer
var _b: AudioStreamPlayer
var _tween: Tween


func _ready() -> void:
	_a = AudioStreamPlayer.new()
	_b = AudioStreamPlayer.new()
	add_child(_a)
	add_child(_b)


func _find(name: String) -> AudioStream:
	for ext in ["mp3", "wav", "ogg"]:
		var p := "res://assets/music/%s.%s" % [name, ext]
		if ResourceLoader.exists(p):
			var s: AudioStream = load(p)
			if s is AudioStreamWAV:
				s.loop_mode = AudioStreamWAV.LOOP_FORWARD
				s.loop_end = int(s.get_length() * s.mix_rate)
			elif "loop" in s:
				s.loop = true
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
