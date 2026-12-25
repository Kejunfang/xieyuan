# 背景音乐：两条轨交叉淡入淡出。
# 曲子放在 assets/music/，文件名就是曲名（.ogg / .wav / .mp3 都行，同名的按这个顺序挑）。
# 每首用在哪见 docs/ideas/bgm.md。新生成的曲子先用 tools/prepare_music.py 处理（统一音量、首尾接好、
# 转成 ogg、导入时打开循环）再放进来。mp3 首尾有编码器补的空白，循环时会顿一下，所以不用。
#   title 标题   day 白天学校   dusk 放学后   night 晚上   mall 商场   room 周末在家   after 晚会以后的早上
#   剧本里 > 音乐 名字 换的：quiet exam game rehearsal gala turn fireworks sea rain uneasy graduation ending ending_alone
# 网页版不把曲子打进数据包（20 首占一半体积，要等它下完才能开始玩），从网页旁边的 music/ 下载
# （tools/export_web.sh 导出时复制过去）：一开始就在后台按 ALL 的顺序一首一首下，要放的那首插到最前面，
# 下好了再淡入，下过的留着。新加曲子记得加进 ALL。
extends Node

const VOLUME_DB := -10.0
const FADE := 1.2
const ONCE := ["turn", "ending"]   # 只放一遍的（转折、片尾），其余都循环
# 网页版：跟着镜头走的曲子，晚到 8 秒以上就不放了，当它已经放完（转折那首从一半响起来，放完还会把下一场的音乐顶掉）
const TIMED := ["turn"]
# 网页版后台下载的顺序：大致是游戏里先听到的在前
const ALL := ["title", "day", "dusk", "night", "room", "mall", "quiet", "exam", "game", "rain", "uneasy",
	"rehearsal", "gala", "turn", "fireworks", "after", "sea", "graduation", "ending", "ending_alone"]

signal once_done(track: String)   # 只放一遍的曲子放完了（main.gd 接着放别的，不让它一直没声音）

var current := ""
var _a: AudioStreamPlayer
var _b: AudioStreamPlayer
var _tween: Tween
var _cache := {}      # 网页版：下载好的曲子
var _req: HTTPRequest # 网页版：正在下的那一首（每首一个，下完就扔，停下的那个回来了也不认）
var _loading := ""    # 网页版：正在下载哪首
var _queue := []      # 网页版：还没下载的，排在前面的先下
var _tries := {}      # 网页版：每首下失败了几次，三次就不再下（游戏再要放这首时重新算）
var _asked := 0       # 什么时候要放现在这首的（毫秒）


func _ready() -> void:
	_a = AudioStreamPlayer.new()
	_b = AudioStreamPlayer.new()
	add_child(_a)
	add_child(_b)
	for p in [_a, _b]:
		p.finished.connect(_on_finished.bind(p))
	if OS.has_feature("web"):
		_queue = ALL.duplicate()
		_next.call_deferred()


func _on_finished(p: AudioStreamPlayer) -> void:
	if p == _a and current in ONCE:
		var track := current
		current = ""
		once_done.emit(track)


func _find(name: String) -> AudioStream:
	if _cache.has(name):
		return _cache[name]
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
	_asked = Time.get_ticks_msec()
	_tries.erase(name)
	# 上一次交叉淡入淡出还没完：直接收尾，免得它晚些把正在放的这条停掉
	if _tween and _tween.is_valid():
		_tween.kill()
		_b.stop()
	var old := _a
	_a = _b
	_b = old
	var stream := _find(name) if name != "" else null
	if stream == null and name != "" and OS.has_feature("web"):
		_want.call_deferred(name)
	_tween = create_tween().set_parallel()
	_tween.tween_property(_b, "volume_db", -60.0, FADE)
	if stream:
		_a.stream = stream
		_a.volume_db = -60.0
		_a.play()
		_tween.tween_property(_a, "volume_db", VOLUME_DB, FADE)
	_tween.chain().tween_callback(_b.stop)


# 要放的这首插到最前面，后台正在下别的就先停下、排回去。等这一帧过完再看：同一帧里切了两回
# （标题先按教室切到 day 再切 title；剧情里换地方先切到地点的曲子再切回来），只下最后要放的那首
func _want(name: String) -> void:
	if name != current or _cache.has(name) or _loading == name:
		return
	if _req:
		_req.cancel_request()
		_req.queue_free()
		_req = null
		_queue.push_front(_loading)
		_loading = ""
	_queue.erase(name)
	_queue.push_front(name)
	_next()


func _next() -> void:
	if _req or _queue.is_empty():
		return
	var name: String = _queue.pop_front()
	var req := HTTPRequest.new()
	req.timeout = 300.0   # 卡死的才算超时：手机网慢，一首 2MB 下一两分钟也是有的
	add_child(req)
	req.request_completed.connect(_on_fetched.bind(name, req))
	var base: String = JavaScriptBridge.eval("new URL('music/', location.href).href")
	if req.request(base + name + ".ogg") != OK:
		req.queue_free()
		_failed(name)
		return
	_req = req
	_loading = name


func _on_fetched(result: int, code: int, _headers: PackedStringArray, body: PackedByteArray, name: String, req: HTTPRequest) -> void:
	req.queue_free()
	if req != _req:   # 已经停下不要的那个
		return
	_req = null
	_loading = ""
	var s: AudioStreamOggVorbis = null
	if result == HTTPRequest.RESULT_SUCCESS and code == 200:
		s = AudioStreamOggVorbis.load_from_buffer(body)
	if s == null:
		_failed(name)
		return
	s.loop = name not in ONCE
	_cache[name] = s
	_next()
	if name != current:   # 不是现在要放的：留着下次用
		return
	if name in TIMED and Time.get_ticks_msec() - _asked > 8000:
		current = ""
		once_done.emit(name)
		return
	if _tween and _tween.is_valid():   # 上一首还在淡出：直接停掉
		_tween.kill()
		_b.stop()
	_a.stream = s
	_a.volume_db = -60.0
	_a.play()
	_tween = create_tween()
	_tween.tween_property(_a, "volume_db", VOLUME_DB, FADE)


# 没下下来（断网、超时、服务器上没有）：排回去，过几秒再试；一首试三次不行就不下了，免得一直耗流量
func _failed(name: String) -> void:
	_tries[name] = _tries.get(name, 0) + 1
	if _tries[name] < 3:
		if name == current:
			_queue.push_front(name)
		else:
			_queue.append(name)
	get_tree().create_timer(3.0).timeout.connect(_next)
