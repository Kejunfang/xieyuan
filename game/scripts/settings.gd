# 设置：存在 user://settings.cfg，和存档分开（读档、重开都不影响）。
# 用到的地方直接读 Settings.v.xxx（ui.gd 的打字速度、自动播放，main.gd 的音量、镜头、画质），改了以后调 save_cfg()。
extends RefCounted

const PATH := "user://settings.cfg"

static var v := {
	"volume": 0.8,       # 音乐音量 0～1
	"text_speed": 38.0,  # 打字速度：每秒几个字
	"auto_wait": 1.0,    # 自动播放：一句话打完后等几秒（再加上每个字 0.06 秒）
	"cam": 1.0,          # 镜头灵敏度（倍数）
	"invert": false,     # 镜头上下反过来
	"fullscreen": false, # 只有电脑版有
	"shadows": true,     # 关掉影子，配置低的手机会快一点
	"scale": 1.0,        # 3D 画面的渲染倍率（0.5～1，越小越糊越快）
}


static func load_cfg() -> void:
	var c := ConfigFile.new()
	if c.load(PATH) != OK:
		return
	for k in v:
		v[k] = c.get_value("s", k, v[k])


static func save_cfg() -> void:
	var c := ConfigFile.new()
	for k in v:
		c.set_value("s", k, v[k])
	c.save(PATH)
