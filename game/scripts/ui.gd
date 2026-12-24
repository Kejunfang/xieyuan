# 所有界面：左上角日期、对话框、选项、时段横幅、大地图、小地图、手机、摇杆、标题卡片、提示。
extends CanvasLayer

const Cast := preload("res://scripts/cast.gd")
const Places := preload("res://scripts/places.gd")
const Settings := preload("res://scripts/settings.gd")

signal advanced
signal picked(index: int)
signal button(name: String)   # "map" "phone" "time" "act" "skip_guide"

# 新外观：白纸、校服藏青、批改红。（手机、大地图、横幅、标题还是旧的配色，以后一起换）
const PAPER := Color("#ffffff")
const INK := Color("#1c2747")
const INK_DIM := Color("#76809a")
const RED := Color("#d93a32")
const RULE := Color("#d5dbe6")
const PALE := Color("#e6ecf7")        # 选中、悬停时的淡蓝底
const DESK := Color("#eef1f6")        # 全屏界面的底色
const SLANT := 0.22        # 斜切的角度
# 手机屏幕里的颜色（浅色）
const PH_GREEN := Color("#9be37a")

var stick := Vector2.ZERO
var mini_info := {}   # 小地图要画的：{map, people: [{who, pos}], player: Vector2}

var _root: Control
var _hud: Control
var _cal_week: Label
var _cal_where: Label
var _cal_left: Label
var _cal_slots: Array[Label] = []
var _cal_ring: Control      # 现在的时段上画的红圈
var _cal_slot := -1
var _ring_t := 1.0          # 红圈画到几成
var _phone_badge: Label
var _mini: Control
var _hud_buttons: Control
var _act: Button
var _act_hint: Label
var _stick_base: Control
var _stick_knob: Control
var _stick_touch := -1

var _dialog: PanelContainer
var _speaker: Label
var _name_tag: PanelContainer
var _next: Control          # 这句说完了的红色小三角
var _line: Label
var _choices: VBoxContainer
var _tap: Control
var _typing := false
var _waiting := false
var _choice_buttons: Array[Button] = []
var _choice_sel := 0
var auto := false            # 自动播放：一句话打完，停一会儿自动下一句（遇到选项停下）
var _auto_t := 0.0
var _auto_btn: Button

var _banner: Control
var _toast_box: VBoxContainer
var _overlay: Control = null   # 当前打开的全屏界面（地图、手机、卡片）
var _overlay_key: Callable
var _wipe: ColorRect
var _fade: ColorRect
var _rotate: Control
var _bars: Array[ColorRect] = []   # 过场时上下的黑边
var _cine := false                 # 正在过场（HUD 收起来了）
var _cine_menu: Button             # 过场时右上角黑边里的"菜单"（手机上没有 Esc）
var _banner_on := false
var _guide: PanelContainer
var _guide_step: Label
var _guide_text: Label


func _ready() -> void:
	layer = 5
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.theme = _make_theme()
	add_child(_root)
	_build_hud()
	_build_dialog()
	_build_misc()
	get_viewport().size_changed.connect(_on_resize)
	_on_resize()


# ---------- 外观 ----------
static func _panel(color := PAPER, radius := 2, border := Color.TRANSPARENT, bw := 0) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = color
	s.set_corner_radius_all(radius)
	s.border_color = border
	s.set_border_width_all(bw)
	s.content_margin_left = 14
	s.content_margin_right = 14
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s


func _make_theme() -> Theme:
	var t := Theme.new()
	t.default_font_size = 22
	t.set_stylebox("panel", "PanelContainer", _panel())
	t.set_stylebox("panel", "Panel", _panel())
	t.set_stylebox("normal", "Button", _panel(PAPER, 2, RULE, 1))
	t.set_stylebox("hover", "Button", _panel(PALE, 2, INK, 1))
	t.set_stylebox("pressed", "Button", _panel(PALE, 2, RED, 2))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_stylebox("disabled", "Button", _panel(Color(PAPER, 0.5), 2, RULE, 1))
	t.set_color("font_color", "Button", INK)
	t.set_color("font_hover_color", "Button", INK)
	t.set_color("font_pressed_color", "Button", RED)
	t.set_color("font_color", "Label", Color.WHITE)
	return t


# 白纸面板：直角、斜切，底下一道淡淡的影子
static func _sheet(color := PAPER, slant := 0.0, shadow := true) -> StyleBoxFlat:
	var s := _panel(color, 2)
	s.skew = Vector2(slant, 0)
	s.anti_aliasing_size = 0.6
	if shadow:
		s.shadow_color = Color(0.08, 0.12, 0.25, 0.22)
		s.shadow_size = 7
		s.shadow_offset = Vector2(0, 3)
	return s


# 粗体：用同一个字体描粗，不用再多带一个字体文件
func _bold(l: Control, amount := 0.7) -> void:
	var f := FontVariation.new()
	f.base_font = preload("res://assets/fonts/NotoSansSC-Game.otf")
	f.variation_embolden = amount
	l.add_theme_font_override("font", f)


# 贴边放置：按锚点预设，再用 offset 定位（不能直接设 position，父节点还没有尺寸）
static func _anchor(c: Control, preset: int, pos: Vector2, size: Vector2) -> void:
	c.set_anchors_preset(preset)
	c.offset_left = pos.x
	c.offset_top = pos.y
	c.offset_right = pos.x + size.x
	c.offset_bottom = pos.y + size.y


func _label(text := "", size := 22, color := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	return l


func _button(text: String, cb: Callable, size := 20) -> Button:
	var b := Button.new()
	b.text = text
	b.add_theme_font_size_override("font_size", size)
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	return b


# ---------- 常驻界面 ----------
func _build_hud() -> void:
	_hud = Control.new()
	_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_hud)

	# 左上角：一页撕历。左边是剩下的天数，右边是日期、地点和三个时段
	var cal := PanelContainer.new()
	cal.position = Vector2(20, 16)
	var cs := _sheet()
	cs.content_margin_left = 0
	cs.content_margin_top = 0
	cs.content_margin_bottom = 0
	cs.content_margin_right = 18
	cal.add_theme_stylebox_override("panel", cs)
	cal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(cal)
	var cal_row := HBoxContainer.new()
	cal_row.add_theme_constant_override("separation", 16)
	cal.add_child(cal_row)
	var left := PanelContainer.new()
	var ls := _sheet(INK, 0.0, false)
	ls.content_margin_left = 14
	ls.content_margin_right = 14
	ls.content_margin_top = 2
	ls.content_margin_bottom = 8
	left.add_theme_stylebox_override("panel", ls)
	cal_row.add_child(left)
	var lv := VBoxContainer.new()
	lv.add_theme_constant_override("separation", -8)
	left.add_child(lv)
	_cal_left = _label("", 46, PAPER)
	_cal_left.custom_minimum_size = Vector2(58, 0)
	_cal_left.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bold(_cal_left, 1.0)
	lv.add_child(_cal_left)
	var lt := _label("天后毕业", 14, Color(1, 1, 1, 0.8))
	lt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lv.add_child(lt)
	var rv := VBoxContainer.new()
	rv.add_theme_constant_override("separation", 2)
	rv.alignment = BoxContainer.ALIGNMENT_CENTER
	cal_row.add_child(rv)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 12)
	rv.add_child(top)
	_cal_week = _label("", 22, INK)
	_bold(_cal_week)
	top.add_child(_cal_week)
	_cal_where = _label("", 16, INK_DIM)
	_cal_where.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_cal_where)
	var slots := HBoxContainer.new()
	slots.add_theme_constant_override("separation", 14)
	rv.add_child(slots)
	for n in Cast.SLOT_NAMES:
		var sl := _label(n, 17, INK_DIM)
		slots.add_child(sl)
		_cal_slots.append(sl)
	_cal_ring = Control.new()
	_cal_ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cal_ring.draw.connect(_draw_ring)
	_hud.add_child(_cal_ring)

	# 右上角按钮
	var btns := HBoxContainer.new()
	_anchor(btns, Control.PRESET_TOP_RIGHT, Vector2(-16, 14), Vector2.ZERO)
	_hud_buttons = btns
	btns.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	btns.add_theme_constant_override("separation", 10)
	_hud.add_child(btns)
	btns.add_child(_icon_button("map", "地图", "M"))
	var phone := _icon_button("phone", "手机", "P")
	btns.add_child(phone)
	_phone_badge = _label("●", 18, RED)
	_phone_badge.position = Vector2(46, -10)
	_phone_badge.visible = false
	phone.add_child(_phone_badge)
	btns.add_child(_icon_button("time", "时间", "T"))
	btns.add_child(_icon_button("menu", "菜单", "Esc"))

	# 右下角小地图
	_mini = Control.new()
	_anchor(_mini, Control.PRESET_BOTTOM_RIGHT, Vector2(-226, -166), Vector2(210, 150))
	_mini.draw.connect(func(): draw_map(_mini, mini_info, false))
	_mini.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed: button.emit("map"))
	_hud.add_child(_mini)

	# 动作按钮（说话 / 查看 / 进入）
	_act = _button("说话", _emit_act, 26)
	# 一只手按着摇杆时，另一只手的触摸不会被模拟成鼠标点击，所以直接收触摸
	_act.gui_input.connect(func(e): if e is InputEventScreenTouch and e.pressed: _emit_act())
	_anchor(_act, Control.PRESET_BOTTOM_RIGHT, Vector2(-420, -116), Vector2(180, 80))
	var act_style := _sheet(INK, SLANT)
	_act.add_theme_stylebox_override("normal", act_style)
	_act.add_theme_stylebox_override("hover", act_style)
	_act.add_theme_stylebox_override("pressed", _sheet(RED, SLANT))
	for k in ["font_color", "font_hover_color", "font_pressed_color"]:
		_act.add_theme_color_override(k, PAPER)
	_act.visible = false
	_hud.add_child(_act)
	_act_hint = _label("", 19, PAPER)
	_act_hint.add_theme_color_override("font_outline_color", Color(INK, 0.85))
	_act_hint.add_theme_constant_override("outline_size", 8)
	_anchor(_act_hint, Control.PRESET_CENTER_BOTTOM, Vector2(-250, -52), Vector2(500, 32))
	_act_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hud.add_child(_act_hint)

	# 左下角摇杆（只在触屏上显示）
	_stick_base = Control.new()
	_anchor(_stick_base, Control.PRESET_BOTTOM_LEFT, Vector2(36, -206), Vector2(170, 170))
	_stick_base.draw.connect(func(): _stick_base.draw_circle(Vector2(85, 85), 84, Color(1, 1, 1, 0.14)); _stick_base.draw_arc(Vector2(85, 85), 84, 0, TAU, 48, Color(1, 1, 1, 0.3), 2))
	_stick_base.gui_input.connect(_stick_input)
	_hud.add_child(_stick_base)
	_stick_knob = Control.new()
	_stick_knob.size = Vector2(64, 64)
	_stick_knob.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stick_knob.draw.connect(func(): _stick_knob.draw_circle(Vector2(32, 32), 32, Color(1, 1, 1, 0.65)))
	_stick_base.add_child(_stick_knob)
	_stick_knob.position = Vector2(53, 53)
	_stick_base.visible = DisplayServer.is_touchscreen_available()

	# 新手引导：屏幕上方的一条提示，做到了才换下一条
	_guide = PanelContainer.new()
	var gs := _sheet(Color(PAPER, 0.97))
	gs.border_color = RED
	gs.border_width_left = 6
	gs.content_margin_left = 22
	gs.content_margin_bottom = 12
	_guide.add_theme_stylebox_override("panel", gs)
	_anchor(_guide, Control.PRESET_CENTER_TOP, Vector2(-250, 112), Vector2(500, 0))
	_guide.visible = false
	_hud.add_child(_guide)
	var gv := VBoxContainer.new()
	gv.add_theme_constant_override("separation", 4)
	_guide.add_child(gv)
	var gh := HBoxContainer.new()
	gv.add_child(gh)
	_guide_step = _label("", 16, RED)
	_bold(_guide_step)
	_guide_step.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gh.add_child(_guide_step)
	gh.add_child(_button("跳过引导", func(): button.emit("skip_guide"), 14))
	_guide_text = _label("", 21, INK)
	_guide_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_guide_text.custom_minimum_size = Vector2(470, 0)
	gv.add_child(_guide_text)


func guide(step: int, total: int, text: String) -> void:
	_guide.visible = text != ""
	_guide_step.text = "新手引导 %d / %d" % [step, total]
	_guide_text.text = text
	_guide.reset_size()


var _act_at := 0


func _emit_act() -> void:
	var now := Time.get_ticks_msec()
	if now - _act_at < 300:  # 同一次点击的触摸和鼠标只算一次
		return
	_act_at = now
	button.emit("act")


func _stick_input(e: InputEvent) -> void:
	if e is InputEventScreenTouch:
		if e.pressed and _stick_touch < 0:
			_stick_touch = e.index
			_stick_move(e.position)
		elif not e.pressed and e.index == _stick_touch:
			release_stick()
	elif e is InputEventScreenDrag and e.index == _stick_touch:
		_stick_move(e.position)


func _stick_move(p: Vector2) -> void:
	var v := (p - Vector2(85, 85)) / 70.0
	if v.length() > 1:
		v = v.normalized()
	stick = v
	_stick_knob.position = Vector2(53, 53) + v * 56


func stick_touch() -> int:
	return _stick_touch


func release_stick() -> void:
	_stick_touch = -1
	stick = Vector2.ZERO
	_stick_knob.position = Vector2(53, 53)


func update_hud(weekday: int, slot: int, where: String, left: int, unread: int) -> void:
	_cal_week.text = "%s %s" % [Cast.date_text(left), Cast.WEEK[weekday]]
	_cal_week.add_theme_color_override("font_color", RED if weekday >= 5 else INK)   # 周末是红字，和日历一样
	_cal_where.text = where
	_cal_left.text = str(left)
	for i in 3:
		_cal_slots[i].add_theme_color_override("font_color", INK if i == slot else Color(INK_DIM, 0.65))
	if slot != _cal_slot:
		_cal_slot = slot
		_ring_t = 0.0
	_phone_badge.visible = unread > 0


# 像老师批改那样，用红笔把现在的时段圈起来：不太圆，收笔超出去一点
func _draw_ring() -> void:
	if _cal_slot < 0:
		return
	var l := _cal_slots[_cal_slot]
	var c := l.global_position - _cal_ring.global_position + l.size / 2
	var r := Vector2(l.size.x / 2 + 8, l.size.y / 2 - 1)
	var pts := PackedVector2Array()
	var n := int(44 * _ring_t)
	for i in n + 1:
		var a := -2.5 + TAU * 1.1 * i / 44.0
		var k := 1.0 + 0.09 * sin(a * 1.5 + _cal_slot) - 0.05 * i / 44.0
		pts.append(c + Vector2(cos(a) * r.x, sin(a) * r.y) * k)
	if pts.size() > 1:
		_cal_ring.draw_polyline(pts, RED, 2.2, true)


# 右上角的图标按钮：斜切白底，图标是线条画的，右下角写着快捷键
func _icon_button(id: String, tip: String, key: String) -> Button:
	var b := _button("", func(): button.emit(id))
	b.custom_minimum_size = Vector2(64, 60)
	b.add_theme_stylebox_override("normal", _sheet(PAPER, SLANT * 0.5))
	b.add_theme_stylebox_override("hover", _sheet(Color("#e6ecf7"), SLANT * 0.5))
	b.add_theme_stylebox_override("pressed", _sheet(Color("#cbd6ea"), SLANT * 0.5))
	var touch := DisplayServer.is_touchscreen_available()
	b.draw.connect(func():
		var o := Vector2(32, 22)
		match id:
			"map":   # 三折的地图
				for i in 3:
					var x := -14.0 + i * 9.5
					var d := 3.0 if i % 2 else 0.0
					b.draw_polyline(PackedVector2Array([o + Vector2(x, -9 + d), o + Vector2(x + 9.5, -6 - d), o + Vector2(x + 9.5, 12 - d), o + Vector2(x, 9 + d), o + Vector2(x, -9 + d)]), INK, 2.0, true)
			"phone":
				b.draw_rect(Rect2(o + Vector2(-8, -13), Vector2(16, 27)), INK, false, 2.0)
				b.draw_line(o + Vector2(-3, 10), o + Vector2(3, 10), INK, 2.0)
			"menu":   # 三道横线
				for i in 3:
					b.draw_line(o + Vector2(-12, -8 + i * 8), o + Vector2(12, -8 + i * 8), INK, 2.2)
			"time":
				b.draw_arc(o, 12.5, 0, TAU, 32, INK, 2.0, true)
				b.draw_polyline(PackedVector2Array([o + Vector2(0, -7), o, o + Vector2(5, 3)]), INK, 2.0, true)
		var f := b.get_theme_font("font")
		b.draw_string(f, Vector2(0, 53), tip if touch else "%s %s" % [tip, key], HORIZONTAL_ALIGNMENT_CENTER, 64, 13, INK_DIM))
	return b


func set_hud(on: bool) -> void:
	_hud.visible = on


func set_action(label: String, target_name: String) -> void:
	_act.visible = label != "" and DisplayServer.is_touchscreen_available()
	_act.text = label if target_name == "" else "%s·%s" % [label, target_name]
	if label == "" or DisplayServer.is_touchscreen_available():
		_act_hint.text = ""
	else:
		_act_hint.text = "空格  %s%s" % [label, ("：" + target_name) if target_name != "" else ""]


# 转折点那一段玩家操控别人走：过场的黑边不收（HUD 藏着），摇杆暂时挪到 HUD 外面
func pilot_controls(on: bool) -> void:
	_stick_base.reparent(_root if on else _hud, false)
	set_controls_visible(on)


func set_controls_visible(on: bool) -> void:
	_stick_base.visible = on and DisplayServer.is_touchscreen_available()
	if not on:
		release_stick()
		_act.visible = false
		_act_hint.text = ""


func _process(delta: float) -> void:
	if _ring_t < 1.0 and _hud.visible:
		_ring_t = minf(1.0, _ring_t + delta * 2.2)
	_cal_ring.queue_redraw()
	_next.visible = _dialog.visible and _waiting and not _typing
	# 自动播放：这句打完了、没有选项、没开着别的界面，就数着时间往下走
	if auto and _next.visible and _overlay == null and _choice_buttons.is_empty() and not _skippable:
		_auto_t += delta
		if _auto_t >= Settings.v.auto_wait + 0.06 * _line.text.length():
			_auto_t = 0.0
			advance()
	else:
		_auto_t = 0.0
	if _next.visible:
		_next.queue_redraw()
	# 对话和全屏界面打开时，小地图和右上角按钮让位
	var calm := not _dialog.visible and _overlay == null
	_mini.visible = calm
	_hud_buttons.visible = _overlay == null
	_cine_menu.visible = _cine and _overlay == null and not transition_playing() and DisplayServer.is_touchscreen_available()
	if _hud.visible and _mini.visible:
		_mini.queue_redraw()
	if _overlay and _overlay.has_meta("map_canvas"):
		_overlay.get_meta("map_canvas").queue_redraw()


# 画一张地点的平面图：物件、出口、人、玩家角色
func draw_map(c: Control, info: Dictionary, big: bool) -> void:
	if info.is_empty():
		return
	var data: Dictionary = Places.PLACES[info.map]
	var W := c.size.x
	var H := c.size.y
	c.draw_style_box(_sheet(Color(PAPER, 1.0 if big else 0.92)), Rect2(Vector2.ZERO, c.size))
	var pad := 26.0 if big else 10.0
	var sz: Vector2 = data.size
	var s := minf((W - pad * 2) / sz.x, (H - pad * 2) / sz.y)
	var o := Vector2((W - sz.x * s) / 2, (H - sz.y * s) / 2)
	c.draw_rect(Rect2(o, sz * s), DESK)
	for p in Places.props_of(info.map, info.get("left", 0)):
		if p.k in ["window", "building", "decor", "block"] or (p.k == "box" and p.get("solid", true) == false and p.box.y < 0.1):
			continue
		# 现成模型只画挡路的（和 place_builder 里有碰撞的一样）：桌上的电脑、墙上的音箱、路边的红绿灯都不画
		if p.k == "m" and not (p.get("solid", true) and p.get("y", 0.0) < 0.5 and p.get("y", 0.0) > -1):
			continue
		var fp := Places.footprint(p, sz)
		var r := Rect2(o + fp.position * s, (fp.size * s).max(Vector2(3, 3)))
		r = r.intersection(Rect2(o, sz * s))
		if r.size.x <= 0 or r.size.y <= 0:
			continue
		var is_exit: bool = p.has("to")
		c.draw_rect(r, RED if is_exit else Color("#b9c4d8"))
		if big and is_exit:
			var at := (r.get_center() + Vector2(0, 6)).clamp(o + Vector2(62, 44), o + sz * s - Vector2(62, 32))   # 写在房间里面，不压着边框
			c.draw_string_outline(get_theme_font(c), at - Vector2(40, 0), p.label, HORIZONTAL_ALIGNMENT_CENTER, 80, 15, 5, PAPER)
			c.draw_string(get_theme_font(c), at - Vector2(40, 0), p.label, HORIZONTAL_ALIGNMENT_CENTER, 80, 15, INK)
	c.draw_rect(Rect2(o, sz * s), INK, false, 2)
	var dot := func(pos: Vector2, color: Color, r: float):
		c.draw_circle(o + pos * s, r, color)
		c.draw_arc(o + pos * s, r, 0, TAU, 16, Color.WHITE, 1.5)
	var blink := 0.45 + 0.55 * (sin(Time.get_ticks_msec() / 1000.0 * 5.5) + 1) / 2   # 和头顶的"!"一样闪
	for p in info.get("people", []):
		dot.call(p.pos, Cast.PEOPLE[p.who].color, 7.0 if big else 4.5)
		var name_y := -12.0
		if p.get("mark", false):   # 有新剧情：点上方一个闪烁的"!"
			var fs := 28 if big else 20
			var at: Vector2 = o + p.pos * s + Vector2(-10, -12 if big else -7)
			c.draw_string_outline(get_theme_font(c), at, "!", HORIZONTAL_ALIGNMENT_CENTER, 20, fs, 6, Color(PAPER, blink))
			c.draw_string(get_theme_font(c), at, "!", HORIZONTAL_ALIGNMENT_CENTER, 20, fs, Color(RED, blink))
			name_y = -38.0
		if big:
			var name: String = Cast.short_name(p.who)
			c.draw_string_outline(get_theme_font(c), o + p.pos * s + Vector2(-30, name_y), name, HORIZONTAL_ALIGNMENT_CENTER, 60, 15, 5, PAPER)
			c.draw_string(get_theme_font(c), o + p.pos * s + Vector2(-30, name_y), name, HORIZONTAL_ALIGNMENT_CENTER, 60, 15, INK)
	if info.has("player"):
		var pp: Vector2 = o + info.player * s
		# 镜头看的方向：一个淡淡的扇形
		var cy: float = info.get("cam", 0.0)
		var look := Vector2(-sin(cy), -cos(cy))
		var fan := PackedVector2Array([pp])
		for i in 9:
			fan.append(pp + look.rotated(deg_to_rad(-35 + i * 70.0 / 8)) * (46.0 if big else 30.0))
		c.draw_colored_polygon(fan, Color(INK, 0.12))
		var pulse := (sin(Time.get_ticks_msec() / 220.0) + 1) / 2
		c.draw_circle(pp, (9.0 if big else 6.0) + pulse * 5, Color(Cast.ME_COLOR, 0.35 - pulse * 0.25))
		dot.call(info.player, Cast.ME_COLOR, 7.0 if big else 5.0)
		# 朝向的小箭头
		var fy: float = info.get("facing", 0.0)
		var fd := Vector2(sin(fy), cos(fy))
		var tip := pp + fd * (13.0 if big else 10.0)
		c.draw_colored_polygon(PackedVector2Array([tip, pp + fd.rotated(2.5) * 6, pp + fd.rotated(-2.5) * 6]), INK)


func get_theme_font(c: Control) -> Font:
	return c.get_theme_default_font()


# ---------- 对话 ----------
func _build_dialog() -> void:
	_tap = Control.new()
	_tap.set_anchors_preset(Control.PRESET_FULL_RECT)
	_tap.mouse_filter = Control.MOUSE_FILTER_STOP
	_tap.visible = false
	_tap.gui_input.connect(func(e):
		# 手指点一下会同时产生"触摸"和模拟出来的"鼠标点击"，只认鼠标点击，免得一次跳两句
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			advance())
	_root.add_child(_tap)

	_dialog = PanelContainer.new()
	var ds := _sheet(Color(PAPER, 0.96))
	ds.border_color = INK
	ds.border_width_bottom = 4
	ds.content_margin_left = 40
	ds.content_margin_right = 48
	ds.content_margin_top = 34
	ds.content_margin_bottom = 18
	_dialog.add_theme_stylebox_override("panel", ds)
	_anchor(_dialog, Control.PRESET_CENTER_BOTTOM, Vector2(-430, -172), Vector2(860, 150))
	_dialog.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_dialog.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dialog.visible = false
	_root.add_child(_dialog)
	_line = _label("", 25, INK)
	_line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_line.custom_minimum_size = Vector2(772, 0)
	_line.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_line.size_flags_vertical = Control.SIZE_FILL
	_line.add_theme_constant_override("line_spacing", 6)
	_dialog.add_child(_line)
	# 名牌和小三角骑在对话框边上，不参与排版
	var deco := Control.new()
	deco.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dialog.add_child(deco)
	_name_tag = PanelContainer.new()
	_name_tag.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ns := _sheet(INK, SLANT, false)
	ns.content_margin_left = 24
	ns.content_margin_right = 26
	ns.content_margin_top = 3
	ns.content_margin_bottom = 5
	_name_tag.add_theme_stylebox_override("panel", ns)
	_name_tag.position = Vector2(-18, -56)
	deco.add_child(_name_tag)
	_speaker = _label("", 22, PAPER)
	_bold(_speaker)
	_name_tag.add_child(_speaker)
	_next = Control.new()
	_next.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_next.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_next.draw.connect(func():
		var y := 2.0 + 3.0 * sin(Time.get_ticks_msec() / 180.0)
		_next.draw_colored_polygon(PackedVector2Array([Vector2(6, y - 10), Vector2(24, y - 10), Vector2(15, y + 2)]), RED))
	deco.add_child(_next)
	# 右上角骑在边上的"自动"按钮（和左边的名牌对称）。键盘 A 也能切换
	_auto_btn = _button("", func(): set_auto(not auto), 15)
	_auto_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_auto_btn.offset_left = -112
	_auto_btn.offset_right = 10
	_auto_btn.offset_top = -52
	_auto_btn.offset_bottom = -18
	deco.add_child(_auto_btn)
	set_auto(false)

	_choices = VBoxContainer.new()
	_anchor(_choices, Control.PRESET_CENTER_BOTTOM, Vector2(-380, -216), Vector2(760, 0))
	_choices.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_choices.add_theme_constant_override("separation", 10)
	_root.add_child(_choices)


func _on_resize() -> void:
	var vs := get_viewport().get_visible_rect().size
	var w := minf(860, vs.x - 40)
	_dialog.offset_left = -w / 2
	_dialog.offset_right = w / 2
	_line.custom_minimum_size.x = w - 88
	_choices.offset_left = -minf(380, w / 2)
	_choices.offset_right = minf(380, w / 2)
	if _rotate:
		_rotate.visible = vs.y > vs.x * 1.05


func set_auto(on: bool) -> void:
	auto = on
	var st := _sheet(RED if on else PAPER, SLANT, false)
	st.border_color = RULE
	st.set_border_width_all(0 if on else 1)
	for k in ["normal", "hover", "pressed"]:
		_auto_btn.add_theme_stylebox_override(k, st)
	for k in ["font_color", "font_hover_color", "font_pressed_color"]:
		_auto_btn.add_theme_color_override(k, PAPER if on else INK_DIM)
	_auto_btn.text = ("自动中" if on else "自动") + ("" if DisplayServer.is_touchscreen_available() else "  A")


# 名牌：谁在说话。旁白没有名牌
func _set_speaker(speaker: String) -> void:
	_speaker.text = speaker
	_name_tag.visible = speaker != ""
	_name_tag.reset_size()


func say(speaker: String, text: String) -> void:
	_dialog.visible = true
	_clear_choices()
	_set_speaker(speaker)
	_line.text = text
	_line.visible_characters = 0
	_typing = true
	_waiting = true
	_tap.visible = true
	var total := text.length()
	var t := 0.0
	while _typing and _line.visible_characters < total:
		await get_tree().process_frame
		t += get_process_delta_time()
		_line.visible_characters = int(t * Settings.v.text_speed)
	_typing = false
	_line.visible_characters = -1
	if _waiting:
		await advanced
	_tap.visible = false


func advance() -> void:
	if _skippable:
		_skip_wait = true
		return
	if _typing:
		_typing = false
		return
	if _waiting:
		_waiting = false
		advanced.emit()


func is_waiting() -> bool:
	return _skippable or _dialog.visible and (_waiting or _choice_buttons.size() > 0)


func choose(prompt: String, texts: Array, speaker := "") -> int:
	_dialog.visible = true
	_set_speaker(speaker)
	_line.text = prompt
	_line.visible_characters = -1
	_tap.visible = false
	_clear_choices()
	for i in texts.size():
		var b := _button(texts[i], func(): _pick(i), 22)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size.y = 50
		b.draw.connect(func():   # 左边的序号
			b.draw_string(b.get_theme_font("font"), Vector2(26, b.size.y / 2 + 7), str(i + 1), HORIZONTAL_ALIGNMENT_CENTER, 20, 19, PAPER if _choice_sel == i else RED))
		b.mouse_entered.connect(func(): _select_choice(i))
		_choices.add_child(b)
		_choice_buttons.append(b)
	_select_choice(0)
	# 一条条从右边滑进来
	for i in _choice_buttons.size():
		var b := _choice_buttons[i]
		b.modulate.a = 0.0
		var tw := b.create_tween()
		tw.tween_interval(0.05 * i)
		tw.tween_property(b, "modulate:a", 1.0, 0.16)
		var style := b.get_theme_stylebox("normal")
		b.create_tween().tween_method(func(v: float): style.expand_margin_left = v; style.expand_margin_right = -v, -70.0, style.expand_margin_left, 0.22 + 0.05 * i).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var i: int = await picked
	_clear_choices()
	return i


func _pick(i: int) -> void:
	if _choice_buttons.is_empty():
		return
	picked.emit(i)


func _select_choice(i: int) -> void:
	_choice_sel = i
	for j in _choice_buttons.size():
		var b := _choice_buttons[j]
		var on := j == i
		var st := _sheet(INK if on else Color(PAPER, 0.96), SLANT)
		st.content_margin_left = 64
		st.content_margin_right = 30
		st.border_color = RED
		st.border_width_left = 8 if on else 0
		st.expand_margin_left = 10 if on else 0
		for k in ["normal", "hover", "pressed"]:
			b.add_theme_stylebox_override(k, st)
		for k in ["font_color", "font_hover_color", "font_pressed_color"]:
			b.add_theme_color_override(k, PAPER if on else INK)
		b.queue_redraw()


func _clear_choices() -> void:
	for b in _choice_buttons:
		b.queue_free()
	_choice_buttons.clear()


func hide_dialog() -> void:
	_dialog.visible = false
	_tap.visible = false
	_clear_choices()


# 键盘：返回 true 表示界面已经处理了这个键
func handle_key(key: Key) -> bool:
	if _overlay:
		_overlay_key.call(key)
		return true
	if not _anim_skip.is_empty():   # 过夜动画：空格跳过
		if key in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_F]:
			_anim_skip[0] = true
		return true
	if _choice_buttons.size() > 0:
		match key:
			KEY_UP, KEY_W:
				_select_choice((_choice_sel + _choice_buttons.size() - 1) % _choice_buttons.size())
			KEY_DOWN, KEY_S:
				_select_choice((_choice_sel + 1) % _choice_buttons.size())
			KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_F:
				_pick(_choice_sel)
			KEY_A:
				set_auto(not auto)
			_:
				var n := key - KEY_1
				if n >= 0 and n < _choice_buttons.size():
					_pick(n)
		return true
	if _skippable or (_dialog.visible and _waiting):
		if key in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_F]:
			advance()
		elif key == KEY_A and _dialog.visible:
			set_auto(not auto)
		return true
	return false


# ---------- 横幅、提示、转场 ----------
func _build_misc() -> void:
	_toast_box = VBoxContainer.new()
	_anchor(_toast_box, Control.PRESET_CENTER_TOP, Vector2(-240, 96), Vector2(480, 0))
	_toast_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_toast_box)

	_fade = ColorRect.new()
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade.color = Color(0.05, 0.04, 0.08, 0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_fade)
	_root.move_child(_fade, _tap.get_index())   # 黑屏时对话框和选项还要看得见

	for i in 2:
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.set_anchors_preset(Control.PRESET_BOTTOM_WIDE if i else Control.PRESET_TOP_WIDE)
		_root.add_child(bar)
		_root.move_child(bar, _tap.get_index())   # 在对话框后面
		_bars.append(bar)

	_cine_menu = _button("菜单", func(): button.emit("menu"), 16)
	_anchor(_cine_menu, Control.PRESET_TOP_RIGHT, Vector2(-104, 12), Vector2(88, 38))
	var cm := _sheet(Color(PAPER, 0.15), SLANT, false)
	for k in ["normal", "hover", "pressed"]:
		_cine_menu.add_theme_stylebox_override(k, cm)
	for k in ["font_color", "font_hover_color", "font_pressed_color"]:
		_cine_menu.add_theme_color_override(k, PAPER)
	_cine_menu.visible = false
	_root.add_child(_cine_menu)

	_wipe = ColorRect.new()
	_wipe.color = RED
	_wipe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wipe.visible = false
	var inner := ColorRect.new()
	inner.color = INK
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.set_anchors_preset(Control.PRESET_FULL_RECT)
	inner.offset_left = 24
	_wipe.add_child(inner)
	_root.add_child(_wipe)

	_rotate = ColorRect.new()
	_rotate.color = INK
	_rotate.set_anchors_preset(Control.PRESET_FULL_RECT)
	var rl := _label("把手机横过来玩", 30)
	_anchor(rl, Control.PRESET_CENTER, Vector2(-150, -24), Vector2(300, 48))
	rl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_rotate.add_child(rl)
	_rotate.visible = false
	_rotate.theme = _root.theme
	# 单独一层放在最上面，标题卡片、地图、手机、横幅都盖不住它
	var top := CanvasLayer.new()
	top.layer = layer + 1
	add_child(top)
	top.add_child(_rotate)


static func _toast_style() -> StyleBoxFlat:
	var s := _sheet(Color(PAPER, 0.96), SLANT)
	s.border_color = RED
	s.border_width_left = 6
	return s


func toast(text: String, secs := 2.4) -> void:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _toast_style())
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := _label(text, 19, INK)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	_toast_box.add_child(p)
	var tw := create_tween()
	tw.tween_interval(secs)
	tw.tween_property(p, "modulate:a", 0.0, 0.5)
	tw.tween_callback(p.queue_free)


# 换时段时从左边划过的横幅，约 1.5 秒，点一下可以跳过
func banner(top: String, main: String) -> void:
	_banner_on = true
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.04, 0.03, 0.08, 0)
	_root.add_child(dim)
	var vs := get_viewport().get_visible_rect().size
	var bar := Panel.new()
	bar.add_theme_stylebox_override("panel", _sheet(PAPER))
	bar.size = Vector2(vs.x + 80, 136)
	bar.position = Vector2(-vs.x - 120, vs.y / 2 - 68)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.add_child(bar)
	var x := vs.x * 0.1 + 40
	bar.draw.connect(func():   # 左边一块藏青斜角，旁边一道批改红
		bar.draw_colored_polygon(PackedVector2Array([Vector2(0, 0), Vector2(x - 34, 0), Vector2(x - 64, 136), Vector2(0, 136)]), INK)
		bar.draw_colored_polygon(PackedVector2Array([Vector2(x - 26, 0), Vector2(x - 16, 0), Vector2(x - 46, 136), Vector2(x - 56, 136)]), RED))
	var t1 := _label(top, 20, RED)
	_bold(t1)
	t1.position = Vector2(x + 6, 16)
	bar.add_child(t1)
	var t2 := _label(main, 50, INK)
	_bold(t2)
	t2.position = Vector2(x, 44)
	bar.add_child(t2)
	var skip := [false]
	dim.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed: skip[0] = true)
	var tw := create_tween().set_parallel()
	tw.tween_property(dim, "color:a", 0.55, 0.25)
	tw.tween_property(bar, "position:x", -40.0, 0.35).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	var t := 0.0
	while t < 1.4 and not skip[0]:
		await get_tree().process_frame
		t += get_process_delta_time()
	var out := create_tween().set_parallel()
	out.tween_property(dim, "color:a", 0.0, 0.25)
	out.tween_property(bar, "position:x", vs.x + 40, 0.3).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	await out.finished
	dim.queue_free()
	_banner_on = false


# 横幅、转场、过夜动画正在播：这时不开暂停菜单（下面的流程还在往下走）
func transition_playing() -> bool:
	return _banner_on or _wipe.visible or not _anim_skip.is_empty()


# 一道斜色块划过屏幕；mid 在盖满屏幕时调用（这时换地图）。
# caption：盖满时停一下，写一行字（"放学后，你和小满一起去了操场。"）
func wipe(mid: Callable, caption := "") -> void:
	var vs := get_viewport().get_visible_rect().size
	_wipe.size = Vector2(vs.x + 200, vs.y)
	_wipe.position = Vector2(-vs.x - 240, 0)
	_wipe.visible = true
	var tw := create_tween()
	tw.tween_property(_wipe, "position:x", -100.0, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await tw.finished
	mid.call()
	var cap: Label = null
	if caption != "":
		cap = _label(caption, 30, PAPER)
		_bold(cap)
		cap.set_anchors_preset(Control.PRESET_FULL_RECT)
		cap.offset_left = 100   # 色块比屏幕宽 200，盖满时左边 100 在屏幕外
		cap.offset_right = -100
		cap.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cap.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		_wipe.add_child(cap)
	await get_tree().create_timer(1.4 if cap else 0.08).timeout
	var tw2 := create_tween()
	tw2.tween_property(_wipe, "position:x", vs.x + 60, 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	await tw2.finished
	_wipe.visible = false
	if cap:
		cap.queue_free()


# 过场：上下黑边滑进来，别的界面收起来
func cinema(on: bool) -> void:
	_cine = on
	_hud.visible = not on
	var tw := create_tween().set_parallel()
	tw.tween_property(_bars[0], "offset_bottom", 62.0 if on else 0.0, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(_bars[1], "offset_top", -62.0 if on else 0.0, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


# 过场走位时等一会儿；点一下屏幕（或按空格）就不等了。返回 true 表示被点掉了
var _skip_wait := false
var _skippable := false


func skippable_wait(done: Callable) -> bool:
	_skip_wait = false
	_skippable = true
	_tap.visible = true
	while not _skip_wait and not done.call():
		await get_tree().process_frame
	_skippable = false
	_tap.visible = false
	return _skip_wait


func fade(to_black: bool, time := 0.6) -> void:
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0 if to_black else 0.0, time)
	await tw.finished


# ---------- 全屏界面 ----------
func _open_overlay(node: Control, on_key: Callable) -> void:
	_overlay = node
	_overlay_key = on_key
	_root.add_child(node)
	node.modulate.a = 0
	create_tween().tween_property(node, "modulate:a", 1.0, 0.18)


func _close_overlay() -> void:
	if _overlay:
		_overlay.queue_free()
	_overlay = null


func overlay_open() -> bool:
	return _overlay != null


# 大地图。places: [{map, label, people: [who], marks: [有新剧情的 who], here: bool}]。返回选中的地图，关掉返回 ""。
signal _atlas_done(map: String)


func atlas(places: Array, info_for: Callable, subtitle: String) -> String:
	var bg := ColorRect.new()
	bg.color = DESK
	bg.draw.connect(func():   # 方格纸
		for i in int(bg.size.x / 40) + 1:
			bg.draw_line(Vector2(i * 40, 0), Vector2(i * 40, bg.size.y), Color(RULE, 0.5), 1.0)
		for i in int(bg.size.y / 40) + 1:
			bg.draw_line(Vector2(0, i * 40), Vector2(bg.size.x, i * 40), Color(RULE, 0.5), 1.0))
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_FULL_RECT)
	row.offset_left = 24
	row.offset_right = -24
	row.offset_top = 20
	row.offset_bottom = -20
	row.add_theme_constant_override("separation", 20)
	bg.add_child(row)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(left)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	left.add_child(head)
	var title := _label("", 36, INK)
	_bold(title, 0.9)
	head.add_child(title)
	var sub := _label(subtitle, 19, RED)
	sub.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(sub)
	var canvas := Control.new()
	canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.add_child(canvas)
	bg.set_meta("map_canvas", canvas)
	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(400, 0)
	right.add_theme_constant_override("separation", 6)
	row.add_child(right)
	var hint := HBoxContainer.new()
	right.add_child(hint)
	var hl := _label("点地点前往，或 ↑↓ 选择、回车前往", 15, INK_DIM)
	hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hint.add_child(hl)
	hint.add_child(_button("关闭 M", func(): _atlas_done.emit(""), 17))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 6)
	scroll.add_child(list)

	var rows: Array[Button] = []
	var sel := [0]
	var select := func(i: int):
		sel[0] = i
		title.text = places[i].label
		var info: Dictionary = info_for.call(places[i].map)
		canvas.set_meta("info", info)
		for j in rows.size():
			var on := j == i
			var st := _sheet(INK if on else PAPER)
			rows[j].add_theme_stylebox_override("normal", st)
			rows[j].add_theme_stylebox_override("hover", st)
			for c in rows[j].get_children():
				if c is HBoxContainer:
					c.get_child(0).add_theme_color_override("font_color", PAPER if on else INK)
	canvas.draw.connect(func(): if canvas.has_meta("info"): draw_map(canvas, canvas.get_meta("info"), true))
	for i in places.size():
		var p: Dictionary = places[i]
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 52)
		b.pressed.connect(func(): _atlas_done.emit(p.map))
		b.mouse_entered.connect(func(): select.call(i))
		var h := HBoxContainer.new()
		h.set_anchors_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 14
		h.offset_right = -10
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_theme_constant_override("separation", 6)
		b.add_child(h)
		var name := _label(p.label, 21, INK)
		name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(name)
		for who in p.people:
			var chip := PanelContainer.new()
			var cs := _panel(Cast.PEOPLE[who].color, 2)
			cs.content_margin_top = 1
			cs.content_margin_bottom = 1
			cs.content_margin_left = 8
			cs.content_margin_right = 8
			chip.add_theme_stylebox_override("panel", cs)
			chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			chip.add_child(_label(Cast.short_name(who) + (" !" if who in p.get("marks", []) else ""), 15, PAPER))
			h.add_child(chip)
		if p.here:
			var here := _label("现在在这里", 14, INK_DIM)
			here.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			here.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			here.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(here)
		list.add_child(b)
		rows.append(b)
	var legend := _label("名字后面有「!」：有新的剧情。没有就是平常的相处。", 15, INK_DIM)
	legend.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	right.add_child(legend)
	var start := 0
	for i in places.size():
		if places[i].here:
			start = i
	select.call(start)
	var on_key := func(key: Key):
		match key:
			KEY_DOWN, KEY_S:
				select.call((sel[0] + 1) % places.size())
			KEY_UP, KEY_W:
				select.call((sel[0] + places.size() - 1) % places.size())
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_F:
				_atlas_done.emit(places[sel[0]].map)
			KEY_M, KEY_ESCAPE:
				_atlas_done.emit("")
	_open_overlay(bg, on_key)
	var picked_map: String = await _atlas_done
	_close_overlay()
	return picked_map


# ---------- 手机：短信 / 日历 ----------
signal _phone_done
signal _replied(index: int)

const TAB_NAMES := ["短信", "日历"]

var _ph_state                        # 手机打开时的 game_state
var _ph_title: Label
var _ph_back: Button
var _ph_close: Button
var _ph_tabs: HBoxContainer
var _ph_tab := 0
var _ph_scroll: ScrollContainer
var _ph_content: VBoxContainer
var _ph_footer: VBoxContainer        # 聊天页底部：回复选项
var _ph_chat := ""                   # 正在看哪个会话，空 = 会话列表
var _ph_live := false                # 正在当场收短信（邀约），不能切走
var _ph_last := {}                   # 聊天页最后一条，用来判断要不要写日期
var _ph_month := 5
var _ph_rows: Array[Button] = []     # 会话列表 / 回复选项，键盘上下选
var _ph_sel := 0


# 自己打开手机，关掉才返回
func phone(state) -> void:
	_open_phone(state)
	_phone_show(0)
	await _phone_done
	close_phone()


func _open_phone(state) -> void:
	_ph_state = state
	var bg := ColorRect.new()
	bg.color = Color(INK, 0.6)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed and not _ph_live: _phone_done.emit())
	var body := PanelContainer.new()
	var frame := _panel(DESK, 30, Color("#121a33"), 8)
	frame.set_content_margin_all(22)
	body.add_theme_stylebox_override("panel", frame)
	_anchor(body, Control.PRESET_CENTER, Vector2(-240, -344), Vector2(480, 688))
	bg.add_child(body)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	body.add_child(v)
	var top := HBoxContainer.new()
	top.custom_minimum_size = Vector2(0, 40)
	v.add_child(top)
	_ph_back = _phone_button("← 返回", func(): _phone_show(0))
	top.add_child(_ph_back)
	_ph_title = _label("", 21, INK)
	_bold(_ph_title)
	_ph_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(_ph_title)
	_ph_close = _phone_button("收起 P", func(): _phone_done.emit())
	top.add_child(_ph_close)
	_ph_scroll = ScrollContainer.new()
	_ph_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_ph_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(_ph_scroll)
	_ph_content = VBoxContainer.new()
	_ph_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ph_scroll.add_child(_ph_content)
	_ph_footer = VBoxContainer.new()
	_ph_footer.add_theme_constant_override("separation", 6)
	v.add_child(_ph_footer)
	_ph_tabs = HBoxContainer.new()
	_ph_tabs.add_theme_constant_override("separation", 6)
	v.add_child(_ph_tabs)
	for i in TAB_NAMES.size():
		var b := _phone_button("", func(): _phone_show(i))
		b.custom_minimum_size = Vector2(0, 46)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_ph_tabs.add_child(b)
	_ph_month = Cast.date_of(state.left())[0]
	_open_overlay(bg, _phone_key)


func close_phone() -> void:
	_ph_live = false
	_ph_rows.clear()
	_close_overlay()


func _phone_button(text: String, cb: Callable, size := 17) -> Button:
	var b := _button(text, cb, size)
	_phone_button_style(b, Color.WHITE, INK)
	return b


func _phone_button_style(b: Button, color: Color, font: Color, border := RULE) -> void:
	for st in ["normal", "hover", "pressed", "disabled"]:
		b.add_theme_stylebox_override(st, _panel(color, 4, border, 1))
	for c in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(c, font)
	b.add_theme_color_override("font_disabled_color", RULE)


func _phone_key(key: Key) -> void:
	var n := key - KEY_1
	match key:
		KEY_UP, KEY_W:   # 会话列表、回复选项：选上一个；聊天记录、日历：往上翻
			if _ph_rows.is_empty():
				_phone_scroll(-90)
			else:
				_phone_select(_ph_sel - 1)
		KEY_DOWN, KEY_S:
			if _ph_rows.is_empty():
				_phone_scroll(90)
			else:
				_phone_select(_ph_sel + 1)
		KEY_PAGEUP:
			_phone_scroll(-400)
		KEY_PAGEDOWN:
			_phone_scroll(400)
		KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_F:
			if not _ph_rows.is_empty():
				_ph_rows[_ph_sel].pressed.emit()
			elif _ph_live:
				_skip_wait = true
		_:
			if _ph_live:
				if n >= 0 and n < _ph_rows.size():
					_ph_rows[n].pressed.emit()
				return
			if n >= 0 and n < TAB_NAMES.size():
				_phone_show(n)
			elif key == KEY_P or (key == KEY_ESCAPE and _ph_chat == ""):
				_phone_done.emit()
			elif key == KEY_ESCAPE or key == KEY_BACKSPACE:
				_phone_show(0)
			elif key in [KEY_LEFT, KEY_A, KEY_RIGHT, KEY_D, KEY_TAB]:
				_phone_show((_ph_tab + 1) % TAB_NAMES.size())


func _phone_scroll(dy: int) -> void:
	_ph_scroll.scroll_vertical += dy


func _phone_select(i: int) -> void:
	if _ph_rows.is_empty():
		return
	_ph_sel = posmod(i, _ph_rows.size())
	for j in _ph_rows.size():
		_phone_button_style(_ph_rows[j], PALE if j == _ph_sel else Color.WHITE, INK, INK if j == _ph_sel else RULE)
	if _ph_content.is_ancestor_of(_ph_rows[_ph_sel]):
		_ph_scroll.ensure_control_visible(_ph_rows[_ph_sel])


func _phone_clear(title: String) -> void:
	for box in [_ph_content, _ph_footer]:
		for c in box.get_children():
			box.remove_child(c)
			c.queue_free()
	_ph_rows.clear()
	_ph_sel = 0
	_ph_last = {}
	_ph_title.text = title
	_ph_scroll.scroll_vertical = 0
	_ph_back.visible = _ph_chat != "" and not _ph_live
	_ph_close.visible = not _ph_live
	_ph_tabs.visible = _ph_chat == ""


func _phone_show(tab: int) -> void:
	_ph_tab = tab
	_ph_chat = ""
	_phone_clear(TAB_NAMES[tab])
	_ph_content.add_theme_constant_override("separation", 8)
	var unread: int = _ph_state.unread_total()
	for i in TAB_NAMES.size():
		var b: Button = _ph_tabs.get_child(i)
		b.text = "%d %s%s" % [i + 1, TAB_NAMES[i], "（%d）" % unread if i == 0 and unread > 0 else ""]
		_phone_button_style(b, INK if i == tab else Color.WHITE, Color.WHITE if i == tab else INK)
	match tab:
		0: _phone_chats()
		1: _phone_calendar()


# 圆角头像。群和没有模型的人用一个色块加第一个字
func _avatar(who: String, size: float) -> Control:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(size, size)
	p.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.clip_children = CanvasItem.CLIP_CHILDREN_AND_DRAW
	p.add_theme_stylebox_override("panel", _panel(Color("#7f9ad1"), 4))
	var path := "res://assets/avatars/%s.png" % who
	if who == "me" or Cast.PEOPLE.has(who):
		var t := TextureRect.new()
		t.texture = load(path)
		t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		t.set_anchors_preset(Control.PRESET_FULL_RECT)
		t.mouse_filter = Control.MOUSE_FILTER_IGNORE
		p.add_child(t)
	else:
		var l := _label(Cast.display_name(who).left(1) if who.begins_with("extra:") else "群", int(size * 0.5))
		l.set_anchors_preset(Control.PRESET_FULL_RECT)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		p.add_child(l)
	return p


# ---- 短信
static func chat_name(chat: String) -> String:
	var n := Cast.display_name(chat)
	return n if n != "" else chat


static func _when(m: Dictionary) -> String:
	return "%s %s" % [Cast.date_text(m.day), Cast.SLOT_NAMES[m.slot]]


# 会话列表：最近有消息的在最上面
func _phone_chats() -> void:
	var last := {}
	var order := []
	for m in _ph_state.messages:
		last[m.chat] = m
		order.erase(m.chat)
		order.push_front(m.chat)
	if order.is_empty():
		_ph_content.add_child(_label("还没有消息。", 18, INK_DIM))
		return
	for chat in order:
		var m: Dictionary = last[chat]
		var b := _phone_button("", func(): _phone_open_chat(chat))
		b.custom_minimum_size = Vector2(0, 74)
		_ph_content.add_child(b)
		_ph_rows.append(b)
		var h := HBoxContainer.new()
		h.set_anchors_preset(Control.PRESET_FULL_RECT)
		h.offset_left = 12
		h.offset_right = -12
		h.offset_top = 11
		h.offset_bottom = -11
		h.mouse_filter = Control.MOUSE_FILTER_IGNORE
		h.add_theme_constant_override("separation", 12)
		b.add_child(h)
		h.add_child(_avatar(chat, 52))
		var v := VBoxContainer.new()
		v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_theme_constant_override("separation", 0)
		h.add_child(v)
		var line := HBoxContainer.new()
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(line)
		var name := _label(chat_name(chat), 19, INK)
		name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		line.add_child(name)
		line.add_child(_label(_when(m), 13, INK_DIM))
		var line2 := HBoxContainer.new()
		line2.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(line2)
		var preview := _label(m.text, 15, INK_DIM)
		preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		preview.clip_text = true
		preview.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		line2.add_child(preview)
		var n: int = _ph_state.unread.get(chat, 0)
		if n > 0:
			line2.add_child(_badge(str(n)))
	_phone_select(0)


func _badge(text: String) -> PanelContainer:
	var p := PanelContainer.new()
	var st := _panel(RED, 10)
	st.content_margin_left = 7
	st.content_margin_right = 7
	st.content_margin_top = 0
	st.content_margin_bottom = 0
	p.add_theme_stylebox_override("panel", st)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_child(_label(text, 13))
	return p


# 聊天页：旧的在上，新的在下
func _phone_open_chat(chat: String) -> void:
	_ph_chat = chat
	_phone_clear(chat_name(chat))
	_ph_content.add_theme_constant_override("separation", 12)
	_ph_state.unread.erase(chat)
	for m in _ph_state.messages:
		if m.chat == chat:
			_bubble(m)
	_scroll_down()


func _scroll_down() -> void:
	# 新加的气泡要过两帧才算好高度
	for i in 2:
		await get_tree().process_frame
	if is_instance_valid(_ph_scroll):
		_ph_scroll.scroll_vertical = int(_ph_scroll.get_v_scroll_bar().max_value)


func _bubble(m: Dictionary) -> void:
	if _ph_last.is_empty() or _ph_last.day != m.day or _ph_last.slot != m.slot:
		_gray_line("%s %s" % [Cast.WEEK[(30 - m.day) % 7], _when(m)])
	_ph_last = m
	if m.who == "":
		_gray_line(m.text)
		return
	var mine: bool = m.who == "me"
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.alignment = BoxContainer.ALIGNMENT_END if mine else BoxContainer.ALIGNMENT_BEGIN
	_ph_content.add_child(row)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	if not mine and not Cast.PEOPLE.has(_ph_chat) and not _ph_chat.begins_with("extra:"):
		v.add_child(_label(Cast.display_name(m.who), 13, INK_DIM))   # 群里要写是谁说的
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _panel(PH_GREEN if mine else PAPER, 4))
	v.add_child(p)
	var l := _label(m.text, 19, INK)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART   # 标点不会单独掉到下一行开头
	var w := l.get_theme_font("font").get_string_size(m.text, HORIZONTAL_ALIGNMENT_LEFT, -1, 19).x
	l.custom_minimum_size = Vector2(minf(w + 4, 270), 0)
	p.add_child(l)
	if mine:
		row.add_child(v)
		row.add_child(_avatar("me", 42))
	else:
		row.add_child(_avatar(m.who, 42))
		row.add_child(v)


func _gray_line(text: String) -> Label:
	var l := _label(text, 13, INK_DIM)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ph_content.add_child(l)
	return l


# ---- 当场收短信（邀约）：手机自己打开，一条一条弹出来，要选一个回复
func live_chat(state, chat: String) -> void:
	_open_phone(state)
	_ph_live = true
	_phone_open_chat(chat)


func live_bubble(m: Dictionary) -> void:
	if m.who != "me" and m.who != "":
		var typing := _gray_line("对方正在输入……")
		_scroll_down()
		await _live_wait(0.5 + m.text.length() * 0.03)
		_ph_content.remove_child(typing)
		typing.queue_free()
	_bubble(m)
	_scroll_down()
	await _live_wait(0.5)


# 当场收短信时，点屏幕任何地方都能快一点（气泡会挡住点击，所以在这里接）
func _input(event: InputEvent) -> void:
	if _ph_live and event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_skip_wait = true


# 等几秒；按空格或点手机可以快一点
func _live_wait(secs: float) -> void:
	_skip_wait = false
	var t := 0.0
	while t < secs and not _skip_wait:
		await get_tree().process_frame
		t += get_process_delta_time()


func live_replies(texts: Array) -> int:
	for i in texts.size():
		var b := _phone_button("%d  %s" % [i + 1, texts[i]], func(): _replied.emit(i), 19)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.custom_minimum_size = Vector2(0, 48)
		b.mouse_entered.connect(func(): _phone_select(i))
		_ph_footer.add_child(b)
		_ph_rows.append(b)
	_phone_select(0)
	_scroll_down()
	var i: int = await _replied
	for c in _ph_footer.get_children():
		_ph_footer.remove_child(c)
		c.queue_free()
	_ph_rows.clear()
	return i


# 自动试玩用：随便按一下
func auto_press() -> void:
	if _ph_live and not _ph_rows.is_empty():
		_ph_rows[randi() % _ph_rows.size()].pressed.emit()
	elif _overlay:
		handle_key(KEY_ENTER)


func live_end() -> void:
	await live_replies(["收起手机"])
	close_phone()


# ---- 日历
func _phone_calendar() -> void:
	var today: Array = Cast.date_of(_ph_state.left())
	var head := HBoxContainer.new()
	_ph_content.add_child(head)
	var flip := func(): _ph_month = 11 - _ph_month; _phone_show(1)   # 只有 5 月和 6 月
	var prev := _phone_button("←", flip, 22)
	prev.disabled = _ph_month == 5
	head.add_child(prev)
	var title := _label("%d 月" % _ph_month, 26, INK)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.add_child(title)
	var next := _phone_button("→", flip, 22)
	next.disabled = _ph_month == 6
	head.add_child(next)
	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 0)
	grid.add_theme_constant_override("v_separation", 2)
	_ph_content.add_child(grid)
	for i in 7:
		var w := _label("一二三四五六日"[i], 15, RED if i >= 5 else INK_DIM)
		w.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		w.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(w)
	# 5 月 4 日是周一
	var before: int = 0 if _ph_month == Cast.FIRST_MONTH else Cast.MONTH_DAYS[Cast.FIRST_MONTH]
	for i in posmod(before + 1 - Cast.FIRST_DATE, 7):
		grid.add_child(Control.new())
	for d in range(1, Cast.MONTH_DAYS[_ph_month] + 1):
		var key := [_ph_month, d]
		var past: bool = _ph_month < today[0] or (_ph_month == today[0] and d < today[1])
		grid.add_child(_calendar_cell(d, key == today, past, Cast.SCHOOL_DAYS.get(key, ""), Cast.FESTIVALS.get(key, "")))
	var foot := _label("今天 %s，距离毕业 %d 天" % [Cast.date_text(_ph_state.left()), _ph_state.left()], 16, INK_DIM)
	foot.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ph_content.add_child(foot)


func _calendar_cell(d: int, today: bool, past: bool, school: String, festival: String) -> Control:
	var v := VBoxContainer.new()
	v.custom_minimum_size = Vector2(0, 70)
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	v.add_theme_constant_override("separation", 0)
	var circle := PanelContainer.new()
	var st := _panel(RED if today else Color.TRANSPARENT, 19)
	st.set_content_margin_all(0)
	circle.add_theme_stylebox_override("panel", st)
	circle.custom_minimum_size = Vector2(38, 38)
	circle.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	v.add_child(circle)
	var n := _label(str(d), 20, Color.WHITE if today else (Color(INK_DIM, 0.5) if past else INK))
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	n.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	circle.add_child(n)
	var text := school if school != "" else festival
	var l := _label(text, 14, Color(INK_DIM, 0.5) if past else (INK if school != "" else Color("#3f9a6c")))
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(l)
	return v


# 全屏卡片（标题、暂停菜单、结尾）。buttons: [[文字, 值]]，第三项写 false 是灰掉不能点的。
# ↑↓ 选、回车确定，返回被点的值；按 Esc 返回 cancel（不写就是 Esc 不管用）
signal _card_done(value)


func card(title: String, lines: Array, buttons: Array, cancel = null):
	# 左边一张斜切的白纸（从左边滑出来），右边露出后面的场景
	var grow := [0.0]
	var bg := Control.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.draw.connect(func():
		var w := bg.size.x * 0.5
		var h := bg.size.y
		var o := Vector2(-(1.0 - grow[0]) * (w + 40), 0)
		bg.draw_colored_polygon(PackedVector2Array([o, o + Vector2(w, 0), o + Vector2(w - h * SLANT, h), o + Vector2(0, h)]), Color(PAPER, 0.96))
		bg.draw_colored_polygon(PackedVector2Array([o + Vector2(w + 12, 0), o + Vector2(w + 22, 0), o + Vector2(w + 22 - h * SLANT, h), o + Vector2(w + 12 - h * SLANT, h)]), RED))
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	v.offset_left = 90
	v.grow_vertical = Control.GROW_DIRECTION_BOTH
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 14)
	bg.add_child(v)
	var h := _label(title, 56, INK)
	_bold(h, 1.1)
	v.add_child(h)
	for t in lines:
		var l := _label(t, 20, INK_DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size = Vector2(380, 0)
		v.add_child(l)
	var gap := Control.new()
	gap.custom_minimum_size = Vector2(0, 20)
	v.add_child(gap)
	var btns: Array[Button] = []
	var sel := [-1]
	var usable := func(i: int) -> bool: return buttons[i].size() < 3 or buttons[i][2]
	var paint := func():   # 选中的那个：藏青底、左边一道红，往外探出一点
		for i in btns.size():
			var on: bool = i == sel[0]
			var st := _sheet(INK if on else PAPER, SLANT)
			st.content_margin_left = 30
			st.border_color = RED
			st.border_width_left = 8 if on else 0
			st.expand_margin_left = 14 if on else 0
			for k in ["normal", "hover", "pressed", "disabled"]:
				btns[i].add_theme_stylebox_override(k, st)
			var fc := PAPER if on else (INK if usable.call(i) else Color(INK_DIM, 0.55))
			for k in ["font_color", "font_hover_color", "font_pressed_color", "font_disabled_color"]:
				btns[i].add_theme_color_override(k, fc)
	for i in buttons.size():
		var b: Array = buttons[i]
		var btn := _button(b[0], func(): _card_done.emit(b[1]), 24)
		btn.custom_minimum_size = Vector2(260, 56)
		btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.disabled = not usable.call(i)
		btn.mouse_entered.connect(func():
			if usable.call(i):
				sel[0] = i
				paint.call())
		v.add_child(btn)
		btns.append(btn)
		if sel[0] < 0 and usable.call(i):
			sel[0] = i
	paint.call()
	var step := func(d: int):
		var i: int = sel[0]
		for _n in btns.size():
			i = (i + d + btns.size()) % btns.size()
			if usable.call(i):
				break
		sel[0] = i
		paint.call()
	var on_key := func(key: Key):
		match key:
			KEY_UP, KEY_W:
				step.call(-1)
			KEY_DOWN, KEY_S:
				step.call(1)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_F:
				if sel[0] >= 0:
					_card_done.emit(buttons[sel[0]][1])
			KEY_ESCAPE:
				if cancel != null:
					_card_done.emit(cancel)
	_open_overlay(bg, on_key)
	# 进场：纸从左边滑出来，字和按钮一个接一个淡进来
	var tw := bg.create_tween().set_parallel()
	tw.tween_method(func(t: float): grow[0] = t; bg.queue_redraw(), 0.0, 1.0, 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	v.modulate.a = 0.0
	tw.tween_property(v, "modulate:a", 1.0, 0.25).set_delay(0.1)
	tw.tween_property(v, "offset_left", 90.0, 0.35).from(40.0).set_delay(0.1).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	for i in btns.size():
		btns[i].modulate.a = 0.0
		tw.tween_property(btns[i], "modulate:a", 1.0, 0.18).set_delay(0.2 + 0.05 * i)
	var value = await _card_done
	await _leave(bg)
	return value


# 全屏界面退场：淡出一下再关，切到下一个界面时不会一闪
func _leave(node: Control) -> void:
	_overlay_key = func(_k): pass
	var out := node.create_tween()
	out.tween_property(node, "modulate:a", 0.0, 0.12)
	await out.finished
	_close_overlay()


# ---------- 小游戏：罚球（剧本 > 罚球 10）----------
# 红线在条上来回走，走到藏青那一段里按空格（或点屏幕）出手。返回进了几个
# on_shot(进没进, 是不是用力大了)：画面上把球投出去，播完再往下
func free_throw(shots: int, on_shot := Callable()) -> int:
	var bg := Control.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _sheet(PAPER, SLANT))
	card.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	card.grow_horizontal = Control.GROW_DIRECTION_BOTH
	card.grow_vertical = Control.GROW_DIRECTION_BEGIN
	card.offset_bottom = -60
	bg.add_child(card)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 12)
	card.add_child(v)
	var head := _label("", 22, INK)
	_bold(head)
	v.add_child(head)
	var s := {"t": 0.0, "dir": 1.0, "speed": 1.0, "z": 0.5, "w": 0.16, "frozen": true, "shoot": false}
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(560, 34)
	bar.draw.connect(func():
		var w := bar.size.x
		var h := bar.size.y
		bar.draw_rect(Rect2(0, 0, w, h), DESK)
		bar.draw_rect(Rect2((s.z - s.w * 0.9) * w, 0, s.w * 1.8 * w, h), PALE)   # 擦边：一半一半
		bar.draw_rect(Rect2((s.z - s.w * 0.5) * w, 0, s.w * w, h), INK)
		bar.draw_rect(Rect2(0, 0, w, h), RULE, false, 2.0)
		bar.draw_rect(Rect2(s.t * w - 3, -6, 6, h + 12), RED))
	v.add_child(bar)
	var said := _label("", 20, INK_DIM)
	v.add_child(said)
	bg.gui_input.connect(func(e: InputEvent):
		if (e is InputEventMouseButton or e is InputEventScreenTouch) and e.pressed:
			s.shoot = true)
	for c in [card, v, head, bar, said]:   # 点在卡片、横条上也算（只有底下的 bg 接点击）
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_open_overlay(bg, func(key: Key):
		if key in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_F]:
			s.shoot = true)
	var made := 0
	for i in shots:
		head.text = "罚球　第 %d / %d 个　　进了 %d 个" % [i + 1, shots, made]
		said.text = "红线走到藏青那一段，按空格或点一下屏幕出手"
		said.add_theme_color_override("font_color", INK_DIM)
		s.w = lerpf(0.17, 0.1, float(i) / maxf(shots - 1, 1))
		s.z = randf_range(0.2 + s.w, 0.8 - s.w)
		s.speed = 0.9 + 0.07 * i
		s.t = 0.0
		s.dir = 1.0
		s.shoot = false
		while not s.shoot:
			s.t += s.dir * s.speed * get_process_delta_time()
			if s.t > 1.0 or s.t < 0.0:
				s.dir = -s.dir
				s.t = clampf(s.t, 0.0, 1.0)
			bar.queue_redraw()
			await get_tree().process_frame
		var off: float = absf(s.t - s.z) / (s.w * 0.5)   # 1 以内是藏青那一段
		var line := ""
		if off <= 0.4:
			line = "空心，进了。"
		elif off <= 1.0:
			line = "进了。"
		elif off <= 1.8 and randf() < 0.5:
			line = "在筐上转了两圈，掉进去了。"
			off = 0.0
		elif off <= 1.8:
			line = "砸在筐沿上，弹出来了。"
		elif s.t > s.z:
			line = "太大力了，砸在篮板上面。"
		else:
			line = "太轻了，连筐都没碰到。"
		said.text = "……"
		if on_shot.is_valid():
			await on_shot.call(off <= 1.0, s.t > s.z)
		if off <= 1.0:
			made += 1
		said.text = line
		said.add_theme_color_override("font_color", RED if off <= 1.0 else INK)
		head.text = "罚球　第 %d / %d 个　　进了 %d 个" % [i + 1, shots, made]
		await get_tree().create_timer(0.6).timeout
	said.text = "%d 个进了 %d 个。" % [shots, made]
	await get_tree().create_timer(1.2).timeout
	await _leave(bg)
	return made


# ---------- 存档、读档 ----------
signal _slots_done(index: int)


# entries：每个存档位一项 {name, empty, date, place, at, thumb（Texture2D，可以没有）}。返回点的是第几项，-1 = 返回。
# saving：存档时空格子也能点；已经有内容的格子要再点一下才覆盖。读档时空格子点不了
func slots(heading: String, entries: Array, saving: bool) -> int:
	var bg := ColorRect.new()
	bg.color = DESK
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.draw.connect(func():   # 方格纸
		for i in int(bg.size.x / 40) + 1:
			bg.draw_line(Vector2(i * 40, 0), Vector2(i * 40, bg.size.y), Color(RULE, 0.5), 1.0)
		for i in int(bg.size.y / 40) + 1:
			bg.draw_line(Vector2(0, i * 40), Vector2(bg.size.x, i * 40), Color(RULE, 0.5), 1.0))
	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 40
	col.offset_right = -40
	col.offset_top = 26
	col.offset_bottom = -26
	col.add_theme_constant_override("separation", 18)
	bg.add_child(col)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	col.add_child(head)
	var t := _label(heading, 36, INK)
	_bold(t, 0.9)
	head.add_child(t)
	var touch := DisplayServer.is_touchscreen_available()   # 手机上没有方向键和 Esc，不提
	var hint := _label("点一个格子%s%s" % ["存进去" if saving else "读档", "" if touch else "，或用方向键选、回车确定"], 16, INK_DIM)
	hint.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(hint)
	head.add_child(_button("返回" if touch else "返回 Esc", func(): _slots_done.emit(-1), 17))
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 18)
	grid.add_theme_constant_override("v_separation", 14)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(grid)

	var cells: Array[Button] = []
	var names: Array[Label] = []
	var sel := [0]
	var armed := [-1]   # 存档时第一次点了有内容的格子：再点一下才覆盖
	var paint := func():
		for i in cells.size():
			var on: bool = i == sel[0]
			var st := _sheet(INK if on else PAPER, 0.0)
			st.border_color = RED
			st.border_width_left = 8 if on else 0
			st.content_margin_left = 14
			for k in ["normal", "hover", "pressed", "disabled"]:
				cells[i].add_theme_stylebox_override(k, st)
			for c in cells[i].find_children("*", "Label", true, false):
				var role: String = c.get_meta("role", "")
				var colr := (PAPER if on else INK) if role == "date" else (RED if role == "name" else (Color(PAPER, 0.75) if on else INK_DIM))
				c.add_theme_color_override("font_color", colr)
			names[i].text = "再点一下覆盖这个存档" if armed[0] == i else entries[i].name
	var press := func(i: int):
		var e: Dictionary = entries[i]
		if e.empty and not saving:
			return
		if saving and not e.empty and armed[0] != i:
			armed[0] = i
			sel[0] = i
			paint.call()
			return
		_slots_done.emit(i)
	for i in entries.size():
		var e: Dictionary = entries[i]
		var b := Button.new()
		b.focus_mode = Control.FOCUS_NONE
		b.custom_minimum_size = Vector2(0, 126)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.pressed.connect(func(): press.call(i))
		b.mouse_entered.connect(func(): sel[0] = i; paint.call())
		var row := HBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.set_anchors_preset(Control.PRESET_FULL_RECT)
		row.offset_left = 18
		row.offset_top = 9
		row.offset_bottom = -9
		row.add_theme_constant_override("separation", 18)
		b.add_child(row)
		var pic := TextureRect.new()
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.custom_minimum_size = Vector2(192, 108)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		pic.texture = e.get("thumb")
		pic.draw.connect(func():   # 没有截图（自动存档、空格子）：画一块底色，空的写"空"
			if pic.texture == null:
				pic.draw_rect(Rect2(Vector2.ZERO, pic.size), PALE)
				var f := pic.get_theme_default_font()
				pic.draw_string(f, Vector2(0, pic.size.y / 2 + 9), "空" if e.empty else e.get("place", ""), HORIZONTAL_ALIGNMENT_CENTER, pic.size.x, 24, INK_DIM if e.empty else INK))
		row.add_child(pic)
		var info := VBoxContainer.new()
		info.mouse_filter = Control.MOUSE_FILTER_IGNORE
		info.alignment = BoxContainer.ALIGNMENT_CENTER
		info.add_theme_constant_override("separation", 2)
		row.add_child(info)
		var nl := _label(e.name, 15, RED)
		nl.set_meta("role", "name")
		_bold(nl)
		info.add_child(nl)
		names.append(nl)
		var dl := _label("（空）" if e.empty else e.date, 25, INK)
		dl.set_meta("role", "date")
		_bold(dl)
		info.add_child(dl)
		if not e.empty:
			info.add_child(_label("%s　%s" % [e.get("place", ""), e.get("at", "")], 16, INK_DIM))
		grid.add_child(b)
		cells.append(b)
		b.modulate.a = 0.0
		b.create_tween().tween_property(b, "modulate:a", 1.0, 0.18).set_delay(0.04 * i)
	paint.call()
	var on_key := func(key: Key):
		var n := cells.size()
		match key:
			KEY_LEFT, KEY_A:
				sel[0] = maxi(sel[0] - 1, 0)
			KEY_RIGHT, KEY_D:
				sel[0] = mini(sel[0] + 1, n - 1)
			KEY_UP, KEY_W:
				sel[0] = maxi(sel[0] - 2, 0) if sel[0] >= 2 else sel[0]
			KEY_DOWN, KEY_S:
				sel[0] = sel[0] + 2 if sel[0] + 2 < n else sel[0]
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_F:
				press.call(sel[0])
				return
			KEY_ESCAPE:
				_slots_done.emit(-1)
				return
		if armed[0] != sel[0]:
			armed[0] = -1
		paint.call()
	_open_overlay(bg, on_key)
	var i: int = await _slots_done
	await _leave(bg)
	return i


# ---------- 设置 ----------
signal _settings_done


# 改了马上生效（每改一项调一次 changed(键)），关掉时由调用的人存起来。pc：电脑版才有"全屏"
func settings(changed: Callable, pc: bool) -> void:
	var rows := [
		["volume", "音乐音量", 0.0, 1.0, 0.05, func(x): return "%d%%" % roundi(x * 100)],
		["text_speed", "文字速度", 15.0, 90.0, 1.0, func(x): return "慢" if x < 30 else ("快" if x > 55 else "中")],
		["auto_wait", "自动播放的停顿", 0.3, 3.0, 0.1, func(x): return "%.1f 秒" % x],
		["cam", "镜头转动速度", 0.3, 2.5, 0.1, func(x): return "×%.1f" % x],
		["invert", "镜头上下反过来"],
		["shadows", "影子"],
		["scale", "画面清晰度", 0.5, 1.0, 0.05, func(x): return "%d%%" % roundi(x * 100)],
	]
	if pc:
		rows.insert(4, ["fullscreen", "全屏"])
	var bg := ColorRect.new()
	bg.color = Color(DESK, 0.97)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var col := VBoxContainer.new()
	_anchor(col, Control.PRESET_CENTER, Vector2(-380, -300), Vector2(760, 600))
	col.add_theme_constant_override("separation", 10)
	bg.add_child(col)
	var head := HBoxContainer.new()
	col.add_child(head)
	var t := _label("设置", 36, INK)
	_bold(t, 0.9)
	t.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(t)
	head.add_child(_button("好了 Esc", func(): _settings_done.emit(), 17))
	col.add_child(_label("↑↓ 选，←→ 调，回车切换开关", 15, INK_DIM))

	var lines: Array[PanelContainer] = []
	var ctrls := []   # 每一行的滑条或开关按钮
	var vals: Array[Label] = []
	var sel := [0]
	var paint := func():
		for i in lines.size():
			var st := _sheet(PAPER if i == sel[0] else Color(PAPER, 0.55), 0.0, i == sel[0])
			st.border_color = RED
			st.border_width_left = 6 if i == sel[0] else 0
			lines[i].add_theme_stylebox_override("panel", st)
	var put := func(i: int):   # 把现在的值写到右边
		var r: Array = rows[i]
		var x = Settings.v[r[0]]
		if r.size() > 2:
			vals[i].text = r[5].call(x)
		else:
			ctrls[i].text = "开" if x else "关"
			var on_style := _sheet(INK if x else PAPER, SLANT, false)
			for k in ["normal", "hover", "pressed"]:
				ctrls[i].add_theme_stylebox_override(k, on_style)
			for k in ["font_color", "font_hover_color", "font_pressed_color"]:
				ctrls[i].add_theme_color_override(k, PAPER if x else INK)
	var set_to := func(i: int, x):
		Settings.v[rows[i][0]] = x
		put.call(i)
		changed.call(rows[i][0])
	for i in rows.size():
		var r: Array = rows[i]
		var line := PanelContainer.new()
		line.mouse_entered.connect(func(): sel[0] = i; paint.call())
		col.add_child(line)
		lines.append(line)
		var hb := HBoxContainer.new()
		hb.add_theme_constant_override("separation", 16)
		line.add_child(hb)
		var nm := _label(r[1], 21, INK)
		nm.custom_minimum_size = Vector2(220, 0)
		hb.add_child(nm)
		var val := _label("", 19, RED)
		if r.size() > 2:
			var sl := HSlider.new()
			sl.min_value = r[2]
			sl.max_value = r[3]
			sl.step = r[4]
			sl.value = Settings.v[r[0]]
			sl.focus_mode = Control.FOCUS_NONE
			sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			var track := StyleBoxFlat.new()
			track.bg_color = RULE
			track.content_margin_top = 3
			track.content_margin_bottom = 3
			sl.add_theme_stylebox_override("slider", track)
			var filled := track.duplicate()
			filled.bg_color = RED
			sl.add_theme_stylebox_override("grabber_area", filled)
			sl.add_theme_stylebox_override("grabber_area_highlight", filled)
			sl.value_changed.connect(func(x): set_to.call(i, x))
			hb.add_child(sl)
			ctrls.append(sl)
			val.custom_minimum_size = Vector2(80, 0)
			hb.add_child(val)
		else:
			var gap := Control.new()
			gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			hb.add_child(gap)
			var tb := _button("", func(): set_to.call(i, not Settings.v[r[0]]), 19)
			tb.custom_minimum_size = Vector2(96, 40)
			hb.add_child(tb)
			ctrls.append(tb)
		vals.append(val)
		put.call(i)
	paint.call()
	var on_key := func(key: Key):
		var r: Array = rows[sel[0]]
		match key:
			KEY_UP, KEY_W:
				sel[0] = (sel[0] + rows.size() - 1) % rows.size()
			KEY_DOWN, KEY_S:
				sel[0] = (sel[0] + 1) % rows.size()
			KEY_LEFT, KEY_A, KEY_RIGHT, KEY_D:
				var d := -1.0 if key in [KEY_LEFT, KEY_A] else 1.0
				if r.size() > 2:
					ctrls[sel[0]].value += d * r[4]
				else:
					set_to.call(sel[0], d > 0)
			KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_F:
				if r.size() <= 2:
					set_to.call(sel[0], not Settings.v[r[0]])
			KEY_ESCAPE:
				_settings_done.emit()
		paint.call()
	_open_overlay(bg, on_key)
	await _settings_done
	await _leave(bg)


# ---------- 过夜 ----------
const NIGHT := Color("#141c36")
const DAWN := Color("#e3ebf7")   # 清晨的淡蓝（从藏青过来不会经过发灰的颜色）


# 一天结束：撕历放大到屏幕中间，天从夜里的藏青慢慢变成早上的颜色，撕掉一页露出明天。约 2.5 秒，点一下（或按空格）跳过。
# 播完屏幕是黑的（_fade 盖着），接着由 start_slot 亮起来
func new_day(old_left: int, new_left: int) -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(NIGHT, 0.0)
	_root.add_child(bg)
	var skip := [false]
	bg.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed: skip[0] = true)
	_anim_skip = skip
	var vs := get_viewport().get_visible_rect().size
	var pages := []
	for left in [new_left, old_left]:   # 后加的盖在上面：先看到的是今天
		var pg := _day_page(left)
		pg.modulate.a = 0.0
		bg.add_child(pg)
		pg.size = pg.get_combined_minimum_size().max(Vector2(300, 380))
		pg.position = vs / 2 - pg.size / 2
		pages.append(pg)
	var top: Control = pages[1]
	var tw := create_tween().set_parallel()
	tw.tween_property(bg, "color:a", 1.0, 0.3)
	for pg in pages:
		tw.tween_property(pg, "modulate:a", 1.0, 0.3)
		tw.tween_property(pg, "scale", Vector2.ONE, 0.35).from(Vector2(0.85, 0.85)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await _anim_wait(0.75, skip)
	# 撕下来：绕左上角转着往右下掉，同时天亮起来
	var tear := create_tween().set_parallel()
	tear.tween_property(top, "rotation", 0.55, 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tear.tween_property(top, "position", top.position + Vector2(160, vs.y * 0.9), 0.7).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tear.tween_property(top, "modulate:a", 0.0, 0.7).set_delay(0.2)
	tear.tween_property(bg, "color", DAWN, 1.2)
	await _anim_wait(1.5, skip)
	_fade.color.a = 1.0
	var out := create_tween()
	out.tween_property(bg, "modulate:a", 0.0, 0.25)
	await out.finished
	tw.kill()
	tear.kill()
	bg.queue_free()
	_anim_skip = []


var _anim_skip := []   # 正在播的动画能不能被空格跳过（[false]：还没跳过）


func _anim_wait(secs: float, skip: Array) -> void:
	var t := 0.0
	while t < secs and not skip[0]:
		await get_tree().process_frame
		t += get_process_delta_time()


# 一页撕历：上面一道红色装订边，大大的天数，下面是日期和这天学校里的事
func _day_page(left: int) -> PanelContainer:
	var pg := PanelContainer.new()
	var st := _sheet(PAPER)
	st.content_margin_left = 0
	st.content_margin_right = 0
	st.content_margin_top = 0
	st.content_margin_bottom = 26
	pg.add_theme_stylebox_override("panel", st)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 0)
	pg.add_child(v)
	var bind := ColorRect.new()
	bind.color = RED
	bind.custom_minimum_size = Vector2(300, 28)
	v.add_child(bind)
	var n := _label(str(left), 150, INK)
	_bold(n, 1.2)
	n.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(n)
	var u := _label("天后毕业", 22, INK_DIM)
	u.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(u)
	var md: Array = Cast.date_of(left)
	var d := _label("%s %s" % [Cast.date_text(left), Cast.WEEK[(30 - left) % 7]], 28, INK)   # 和 game_state.gd 的 weekday() 一样：第 30 天是周一
	_bold(d)
	d.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(d)
	var note: String = Cast.SCHOOL_DAYS.get(md, Cast.FESTIVALS.get(md, ""))
	var nl := _label(note, 21, RED)
	nl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(nl)
	return pg


# 尾声前的日期卡：黑底上一行白字，淡进淡出
func date_card(text: String) -> void:
	_fade.color.a = 1.0
	var l := _label(text, 40, PAPER)
	_bold(l)
	l.set_anchors_preset(Control.PRESET_FULL_RECT)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.modulate.a = 0.0
	_root.add_child(l)
	var tw := create_tween()
	tw.tween_property(l, "modulate:a", 1.0, 0.6)
	tw.tween_interval(1.6)
	tw.tween_property(l, "modulate:a", 0.0, 0.5)
	await tw.finished
	l.queue_free()


# 新的开始以后的开场字卡（story/开场.txt）：黑底，上面一行粗的标题，下面是正文。
# 点一下（或空格）翻到下一张，右上角"跳过"全跳过。播完屏幕是黑的（_fade 盖着），接着由 start_slot 亮起来
func intro_cards(cards: Array) -> void:
	var bg := ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.color = Color(_fade.color, 0.0)
	_root.add_child(bg)
	var next := [false]
	var all := [false]
	bg.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed: next[0] = true)
	_anim_skip = next
	var skip := _button("跳过", func(): all[0] = true, 18)
	_anchor(skip, Control.PRESET_TOP_RIGHT, Vector2(-110, 24), Vector2(86, 40))
	bg.add_child(skip)
	await create_tween().tween_property(bg, "color:a", 1.0, 0.4).finished
	var w := minf(get_viewport().get_visible_rect().size.x * 0.7, 860.0)
	for c: Dictionary in cards:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 26)
		var t := _label(c.title, 34, PAPER)
		_bold(t)
		t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		t.custom_minimum_size.x = w
		box.add_child(t)
		for s: String in c.lines:
			var l := _label(s, 24, Color(PAPER, 0.82))
			l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			l.add_theme_constant_override("line_spacing", 10)
			l.custom_minimum_size.x = w
			box.add_child(l)
		var more := _label("▼", 18, RED)   # 和对话框一样：点一下往下
		more.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		box.add_child(more)
		var center := CenterContainer.new()
		center.set_anchors_preset(Control.PRESET_FULL_RECT)
		center.mouse_filter = Control.MOUSE_FILTER_IGNORE
		center.modulate.a = 0.0
		center.add_child(box)
		bg.add_child(center)
		bg.move_child(skip, -1)
		await create_tween().tween_property(center, "modulate:a", 1.0, 0.5).finished
		next[0] = false   # 淡进来的时候点的不算，免得一下翻过两张
		while not next[0] and not all[0]:
			await get_tree().process_frame
		await create_tween().tween_property(center, "modulate:a", 0.0, 0.3).finished
		center.queue_free()
		if all[0]:
			break
	_anim_skip = []
	_fade.color.a = 1.0
	bg.queue_free()
