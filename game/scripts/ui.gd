# 所有界面：日历、对话框、选项、时段横幅、大地图、小地图、手机、摇杆、标题卡片、提示。
extends CanvasLayer

const Cast := preload("res://scripts/cast.gd")
const Places := preload("res://scripts/places.gd")

signal advanced
signal picked(index: int)
signal button(name: String)   # "map" "phone" "time" "act"

const BG := Color(0.078, 0.07, 0.11, 0.9)
const LINE := Color("#6d5f8f")
const YELLOW := Color("#ffd166")
const BLUE := Color("#3b57a3")
const CHAR_PER_SEC := 38.0

var stick := Vector2.ZERO
var mini_info := {}   # 小地图要画的：{map, people: [{who, pos}], player: Vector2}

var _root: Control
var _hud: Control
var _cal_week: Label
var _cal_slot: Label
var _cal_where: Label
var _cal_left: Label
var _dots: Array[ColorRect] = []
var _cal_bar: ColorRect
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
var _line: Label
var _choices: VBoxContainer
var _tap: Control
var _typing := false
var _waiting := false
var _choice_buttons: Array[Button] = []
var _choice_sel := 0

var _banner: Control
var _toast_box: VBoxContainer
var _overlay: Control = null   # 当前打开的全屏界面（地图、手机、卡片）
var _overlay_key: Callable
var _wipe: ColorRect
var _fade: ColorRect
var _rotate: Control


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
static func _panel(color := BG, radius := 12, border := Color.TRANSPARENT, bw := 0) -> StyleBoxFlat:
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
	t.set_stylebox("normal", "Button", _panel(Color("#2d2742"), 10, LINE, 1))
	t.set_stylebox("hover", "Button", _panel(Color("#443a63"), 10, LINE, 1))
	t.set_stylebox("pressed", "Button", _panel(Color("#443a63"), 10, YELLOW, 2))
	t.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	t.set_stylebox("disabled", "Button", _panel(Color("#2d2742", 0.5), 10, LINE, 1))
	t.set_color("font_color", "Button", Color.WHITE)
	t.set_color("font_hover_color", "Button", Color.WHITE)
	t.set_color("font_pressed_color", "Button", YELLOW)
	t.set_color("font_color", "Label", Color.WHITE)
	return t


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

	# 左上角日历
	var cal := PanelContainer.new()
	cal.position = Vector2(16, 14)
	cal.custom_minimum_size = Vector2(250, 0)
	_hud.add_child(cal)
	var cal_row := HBoxContainer.new()
	cal.add_child(cal_row)
	_cal_bar = ColorRect.new()
	_cal_bar.custom_minimum_size = Vector2(5, 0)
	_cal_bar.color = Cast.ME_COLOR
	cal_row.add_child(_cal_bar)
	var cal_box := VBoxContainer.new()
	cal_box.add_theme_constant_override("separation", 0)
	cal_row.add_child(cal_box)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 10)
	cal_box.add_child(top)
	_cal_week = _label("", 30)
	top.add_child(_cal_week)
	_cal_slot = _label("", 20, YELLOW)
	_cal_slot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	top.add_child(_cal_slot)
	var dots := HBoxContainer.new()
	dots.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	for i in 3:
		var d := ColorRect.new()
		d.custom_minimum_size = Vector2(10, 10)
		dots.add_child(d)
		_dots.append(d)
	top.add_child(dots)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 14)
	cal_box.add_child(bottom)
	_cal_where = _label("", 17, Color("#cfc8e6"))
	bottom.add_child(_cal_where)
	_cal_left = _label("", 17, Color("#cfc8e6"))
	bottom.add_child(_cal_left)

	# 右上角按钮
	var btns := HBoxContainer.new()
	_anchor(btns, Control.PRESET_TOP_RIGHT, Vector2(-16, 14), Vector2.ZERO)
	_hud_buttons = btns
	btns.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	btns.add_theme_constant_override("separation", 8)
	_hud.add_child(btns)
	btns.add_child(_button("地图 M", func(): button.emit("map"), 19))
	var phone := _button("手机 P", func(): button.emit("phone"), 19)
	btns.add_child(phone)
	_phone_badge = _label("●", 16, Color("#ff6b6b"))
	_phone_badge.position = Vector2(-4, -8)
	_phone_badge.visible = false
	phone.add_child(_phone_badge)
	btns.add_child(_button("时间 T", func(): button.emit("time"), 19))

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
	var act_style := _panel(YELLOW, 38)
	_act.add_theme_stylebox_override("normal", act_style)
	_act.add_theme_stylebox_override("hover", act_style)
	_act.add_theme_stylebox_override("pressed", _panel(YELLOW.darkened(0.15), 38))
	_act.add_theme_color_override("font_color", Color("#2a2238"))
	_act.add_theme_color_override("font_hover_color", Color("#2a2238"))
	_act.visible = false
	_hud.add_child(_act)
	_act_hint = _label("", 18, Color(1, 1, 1, 0.75))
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
	_cal_week.text = Cast.WEEK[weekday]
	_cal_slot.text = Cast.SLOT_NAMES[slot]
	_cal_where.text = where
	_cal_left.text = "距离毕业 %d 天" % left
	_cal_bar.color = Color("#ff8fa3") if weekday >= 5 else Cast.ME_COLOR
	for i in 3:
		_dots[i].color = YELLOW if i == slot else Color(1, 1, 1, 0.25)
	_phone_badge.visible = unread > 0


func set_hud(on: bool) -> void:
	_hud.visible = on


func set_action(label: String, target_name: String) -> void:
	_act.visible = label != "" and DisplayServer.is_touchscreen_available()
	_act.text = label if target_name == "" else "%s·%s" % [label, target_name]
	if label == "" or DisplayServer.is_touchscreen_available():
		_act_hint.text = ""
	else:
		_act_hint.text = "空格  %s%s" % [label, ("：" + target_name) if target_name != "" else ""]


func set_controls_visible(on: bool) -> void:
	_stick_base.visible = on and DisplayServer.is_touchscreen_available()
	if not on:
		release_stick()
		_act.visible = false
		_act_hint.text = ""


func _process(_delta: float) -> void:
	# 对话和全屏界面打开时，小地图和右上角按钮让位
	var calm := not _dialog.visible and _overlay == null
	_mini.visible = calm
	_hud_buttons.visible = _overlay == null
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
	c.draw_style_box(_panel(BG, 10, LINE, 2), Rect2(Vector2.ZERO, c.size))
	var pad := 26.0 if big else 10.0
	var sz: Vector2 = data.size
	var s := minf((W - pad * 2) / sz.x, (H - pad * 2) / sz.y)
	var o := Vector2((W - sz.x * s) / 2, (H - sz.y * s) / 2)
	c.draw_rect(Rect2(o, sz * s), Color(data.floor).darkened(0.1))
	for p in data.props:
		if p.k in ["window", "building"] or (p.k == "box" and p.get("solid", true) == false and p.box.y < 0.1):
			continue
		var fp := Places.footprint(p, sz)
		var r := Rect2(o + fp.position * s, (fp.size * s).max(Vector2(3, 3)))
		r = r.intersection(Rect2(o, sz * s))
		if r.size.x <= 0 or r.size.y <= 0:
			continue
		var is_exit: bool = p.has("to")
		c.draw_rect(r, YELLOW if is_exit else Color(0.16, 0.12, 0.24, 0.6))
		if big and is_exit:
			c.draw_string(get_theme_font(c), r.get_center() + Vector2(-40, 6), p.label, HORIZONTAL_ALIGNMENT_CENTER, 80, 15, Color("#2a2238"))
	c.draw_rect(Rect2(o, sz * s), Color(1, 1, 1, 0.85), false, 2)
	var dot := func(pos: Vector2, color: Color, r: float):
		c.draw_circle(o + pos * s, r, color)
		c.draw_arc(o + pos * s, r, 0, TAU, 16, Color.WHITE, 1.5)
	for p in info.get("people", []):
		dot.call(p.pos, Cast.PEOPLE[p.who].color, 7.0 if big else 4.5)
		if big:
			var name: String = Cast.short_name(p.who)
			c.draw_string_outline(get_theme_font(c), o + p.pos * s + Vector2(-30, -12), name, HORIZONTAL_ALIGNMENT_CENTER, 60, 15, 4, Color(0, 0, 0, 0.7))
			c.draw_string(get_theme_font(c), o + p.pos * s + Vector2(-30, -12), name, HORIZONTAL_ALIGNMENT_CENTER, 60, 15, Color.WHITE)
	if info.has("player"):
		var pp: Vector2 = o + info.player * s
		# 镜头看的方向：一个淡淡的扇形
		var cy: float = info.get("cam", 0.0)
		var look := Vector2(-sin(cy), -cos(cy))
		var fan := PackedVector2Array([pp])
		for i in 9:
			fan.append(pp + look.rotated(deg_to_rad(-35 + i * 70.0 / 8)) * (46.0 if big else 30.0))
		c.draw_colored_polygon(fan, Color(1, 1, 1, 0.16))
		var pulse := (sin(Time.get_ticks_msec() / 220.0) + 1) / 2
		c.draw_circle(pp, (9.0 if big else 6.0) + pulse * 5, Color(Cast.ME_COLOR, 0.35 - pulse * 0.25))
		dot.call(info.player, Cast.ME_COLOR, 7.0 if big else 5.0)
		# 朝向的小箭头
		var fy: float = info.get("facing", 0.0)
		var fd := Vector2(sin(fy), cos(fy))
		var tip := pp + fd * (13.0 if big else 10.0)
		c.draw_colored_polygon(PackedVector2Array([tip, pp + fd.rotated(2.5) * 6, pp + fd.rotated(-2.5) * 6]), Color.WHITE)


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
	_dialog.add_theme_stylebox_override("panel", _panel(Color(0.078, 0.07, 0.11, 0.95), 14, LINE, 2))
	_anchor(_dialog, Control.PRESET_CENTER_BOTTOM, Vector2(-430, -166), Vector2(860, 150))
	_dialog.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_dialog.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dialog.visible = false
	_root.add_child(_dialog)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_dialog.add_child(box)
	_speaker = _label("", 21, YELLOW)
	box.add_child(_speaker)
	_line = _label("", 25)
	_line.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	_line.custom_minimum_size = Vector2(820, 0)
	box.add_child(_line)

	_choices = VBoxContainer.new()
	_anchor(_choices, Control.PRESET_CENTER_BOTTOM, Vector2(-380, -184), Vector2(760, 0))
	_choices.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_choices.add_theme_constant_override("separation", 8)
	_root.add_child(_choices)


func _on_resize() -> void:
	var vs := get_viewport().get_visible_rect().size
	var w := minf(860, vs.x - 40)
	_dialog.offset_left = -w / 2
	_dialog.offset_right = w / 2
	_line.custom_minimum_size.x = w - 40
	_choices.offset_left = -minf(380, w / 2)
	_choices.offset_right = minf(380, w / 2)
	if _rotate:
		_rotate.visible = vs.y > vs.x * 1.05


func say(speaker: String, text: String) -> void:
	_dialog.visible = true
	_clear_choices()
	_speaker.text = speaker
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
		_line.visible_characters = int(t * CHAR_PER_SEC)
	_typing = false
	_line.visible_characters = -1
	if _waiting:
		await advanced
	_tap.visible = false


func advance() -> void:
	if _typing:
		_typing = false
		return
	if _waiting:
		_waiting = false
		advanced.emit()


func is_waiting() -> bool:
	return _dialog.visible and (_waiting or _choice_buttons.size() > 0)


func choose(prompt: String, texts: Array, speaker := "") -> int:
	_dialog.visible = true
	_speaker.text = speaker
	_line.text = prompt
	_line.visible_characters = -1
	_tap.visible = false
	_clear_choices()
	for i in texts.size():
		var b := _button("%d. %s" % [i + 1, texts[i]], func(): _pick(i), 22)
		b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.mouse_entered.connect(func(): _select_choice(i))
		_choices.add_child(b)
		_choice_buttons.append(b)
	_select_choice(0)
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
		var st := _panel(BLUE if j == i else Color("#2d2742"), 10, YELLOW if j == i else LINE, 2 if j == i else 1)
		b.add_theme_stylebox_override("normal", st)
		b.add_theme_stylebox_override("hover", st)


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
	if _choice_buttons.size() > 0:
		match key:
			KEY_UP, KEY_W:
				_select_choice((_choice_sel + _choice_buttons.size() - 1) % _choice_buttons.size())
			KEY_DOWN, KEY_S:
				_select_choice((_choice_sel + 1) % _choice_buttons.size())
			KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_F:
				_pick(_choice_sel)
			_:
				var n := key - KEY_1
				if n >= 0 and n < _choice_buttons.size():
					_pick(n)
		return true
	if _dialog.visible and _waiting:
		if key in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_F]:
			advance()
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

	_wipe = ColorRect.new()
	_wipe.color = YELLOW
	_wipe.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_wipe.visible = false
	var inner := ColorRect.new()
	inner.color = Color("#1d2a52")
	inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	inner.set_anchors_preset(Control.PRESET_FULL_RECT)
	inner.offset_left = 40
	_wipe.add_child(inner)
	_root.add_child(_wipe)

	_rotate = ColorRect.new()
	_rotate.color = Color("#14121c")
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


func toast(text: String, secs := 2.4) -> void:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _panel(Color(0.12, 0.1, 0.2, 0.92), 10, YELLOW, 1))
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var l := _label(text, 19)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	p.add_child(l)
	_toast_box.add_child(p)
	var tw := create_tween()
	tw.tween_interval(secs)
	tw.tween_property(p, "modulate:a", 0.0, 0.5)
	tw.tween_callback(p.queue_free)


# 换时段时从左边划过的横幅，约 1.5 秒，点一下可以跳过
func banner(top: String, main: String) -> void:
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.04, 0.03, 0.08, 0)
	_root.add_child(dim)
	var vs := get_viewport().get_visible_rect().size
	var bar := Panel.new()
	var st := _panel(BLUE, 0)
	st.border_color = YELLOW
	st.border_width_top = 4
	st.border_width_bottom = 4
	bar.add_theme_stylebox_override("panel", st)
	bar.size = Vector2(vs.x + 80, 130)
	bar.position = Vector2(-vs.x - 120, vs.y / 2 - 65)
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	dim.add_child(bar)
	var t1 := _label(top, 20, Color("#cfd8ff"))
	t1.position = Vector2(vs.x * 0.1 + 40, 16)
	bar.add_child(t1)
	var t2 := _label(main, 50)
	t2.position = Vector2(vs.x * 0.1 + 40, 42)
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


# 一道斜色块划过屏幕；mid 在盖满屏幕时调用（这时换地图）
func wipe(mid: Callable) -> void:
	var vs := get_viewport().get_visible_rect().size
	_wipe.size = Vector2(vs.x + 200, vs.y)
	_wipe.position = Vector2(-vs.x - 240, 0)
	_wipe.visible = true
	var tw := create_tween()
	tw.tween_property(_wipe, "position:x", -100.0, 0.28).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	await tw.finished
	mid.call()
	await get_tree().create_timer(0.08).timeout
	var tw2 := create_tween()
	tw2.tween_property(_wipe, "position:x", vs.x + 60, 0.32).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	await tw2.finished
	_wipe.visible = false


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


# 大地图。places: [{map, label, people: [who], here: bool}]。返回选中的地图，关掉返回 ""。
signal _atlas_done(map: String)


func atlas(places: Array, info_for: Callable, subtitle: String) -> String:
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.03, 0.08, 0.9)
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
	var title := _label("", 36)
	head.add_child(title)
	var sub := _label(subtitle, 19, YELLOW)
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
	var hl := _label("点地点前往，或 ↑↓ 选择、回车前往", 15, Color("#a79fc4"))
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
			var st := _panel(YELLOW if on else Color("#2d2742"), 8, YELLOW if on else LINE, 1)
			rows[j].add_theme_stylebox_override("normal", st)
			rows[j].add_theme_stylebox_override("hover", st)
			for c in rows[j].get_children():
				if c is HBoxContainer:
					c.get_child(0).add_theme_color_override("font_color", Color("#2a2238") if on else Color.WHITE)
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
		var name := _label(p.label, 21)
		name.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		h.add_child(name)
		for who in p.people:
			var chip := PanelContainer.new()
			var cs := _panel(Cast.PEOPLE[who].color, 12, Color.WHITE, 1)
			cs.content_margin_top = 1
			cs.content_margin_bottom = 1
			cs.content_margin_left = 8
			cs.content_margin_right = 8
			chip.add_theme_stylebox_override("panel", cs)
			chip.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			chip.mouse_filter = Control.MOUSE_FILTER_IGNORE
			chip.add_child(_label(Cast.short_name(who), 15, Color("#1c1830")))
			h.add_child(chip)
		if p.here:
			var here := _label("现在在这里", 14, Color("#a79fc4"))
			here.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			here.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			here.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			h.add_child(here)
		list.add_child(b)
		rows.append(b)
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


# 手机：通讯录 / 短信 / 日历
signal _phone_done


func phone(state, calendar: Array) -> void:
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.03, 0.08, 0.75)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.gui_input.connect(func(e): if e is InputEventMouseButton and e.pressed: _phone_done.emit())
	var body := PanelContainer.new()
	body.add_theme_stylebox_override("panel", _panel(Color("#1b1828"), 28, Color("#4a4166"), 6))
	_anchor(body, Control.PRESET_CENTER, Vector2(-240, -330), Vector2(480, 660))
	bg.add_child(body)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 10)
	body.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	var clock := _label("距离毕业 %d 天" % state.left(), 16, Color("#a79fc4"))
	clock.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(clock)
	top.add_child(_button("收起 P", func(): _phone_done.emit(), 16))
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 6)
	v.add_child(tabs)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	var content := VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 10)
	scroll.add_child(content)

	var names := ["通讯录", "短信", "日历"]
	var tab_buttons: Array[Button] = []
	var cur := [0]
	var show := func(i: int):
		cur[0] = i
		for c in content.get_children():
			c.queue_free()
		for j in tab_buttons.size():
			tab_buttons[j].add_theme_stylebox_override("normal", _panel(BLUE if j == i else Color("#2d2742"), 10, YELLOW if j == i else LINE, 1))
		match i:
			0:
				_phone_contacts(content, state)
			1:
				_phone_messages(content, state)
				tab_buttons[1].text = names[1]   # 看过了，去掉未读数
			2:
				_phone_calendar(content, state, calendar)
	for i in names.size():
		var b := _button(names[i] + ("（%d）" % state.unread if i == 1 and state.unread > 0 else ""), func(): show.call(i), 18)
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		tabs.add_child(b)
		tab_buttons.append(b)
	show.call(1 if state.unread > 0 else 0)
	var on_key := func(key: Key):
		match key:
			KEY_P, KEY_ESCAPE:
				_phone_done.emit()
			KEY_LEFT, KEY_A:
				show.call((cur[0] + 2) % 3)
			KEY_RIGHT, KEY_D, KEY_TAB:
				show.call((cur[0] + 1) % 3)
	_open_overlay(bg, on_key)
	await _phone_done
	_close_overlay()


func _card_box(parent: Control, title: String, color: Color) -> VBoxContainer:
	var p := PanelContainer.new()
	p.add_theme_stylebox_override("panel", _panel(Color("#2a2540"), 12, color, 2))
	parent.add_child(p)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	p.add_child(v)
	v.add_child(_label(title, 21, color))
	return v


func _phone_contacts(content: Control, state) -> void:
	for who in Cast.PEOPLE:
		var notes: Array = state.notes.get(who, [])
		if state.rel[who] == 0 and notes.is_empty():
			continue
		var v := _card_box(content, Cast.PEOPLE[who].full, Cast.PEOPLE[who].color)
		if notes.is_empty():
			v.add_child(_label("（还没写什么）", 17, Color("#8a83a3")))
		for n in notes:
			var l := _label("· " + n, 18)
			l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
			v.add_child(l)
	# 你自己的那一栏：一直是空的
	var me := _card_box(content, "我", Cast.ME_COLOR)
	for k in ["生日：", "喜欢的东西：", "想去的地方：", "备注："]:
		me.add_child(_label(k, 18, Color("#8a83a3")))


func _phone_messages(content: Control, state) -> void:
	state.unread = 0
	_phone_badge.visible = false
	if state.messages.is_empty():
		content.add_child(_label("没有新消息。", 18, Color("#8a83a3")))
		return
	var last_day := -1
	for i in range(state.messages.size() - 1, -1, -1):
		var m: Dictionary = state.messages[i]
		if int(m.day) != last_day:
			last_day = int(m.day)
			content.add_child(_label("— 距离毕业 %d 天 —" % last_day, 15, Color("#8a83a3")))
		var mine: bool = m.who == "me"
		var p := PanelContainer.new()
		var color: Color = Cast.ME_COLOR if mine else (Cast.PEOPLE[m.who].color if Cast.PEOPLE.has(m.who) else LINE)
		p.add_theme_stylebox_override("panel", _panel(color.darkened(0.55), 12, color, 1))
		p.size_flags_horizontal = Control.SIZE_SHRINK_END if mine else Control.SIZE_SHRINK_BEGIN
		var v := VBoxContainer.new()
		p.add_child(v)
		if not mine:
			v.add_child(_label(Cast.display_name(m.who), 15, color.lightened(0.3)))
		var l := _label(m.text, 19)
		l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		l.custom_minimum_size = Vector2(min(360, 22 * m.text.length()), 0)
		v.add_child(l)
		content.add_child(p)


func _phone_calendar(content: Control, state, calendar: Array) -> void:
	for c in calendar:
		var past: bool = c.left > state.left()
		var today: bool = c.left == state.left()
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		var d := _label("第 %d 天" % c.left, 19, YELLOW if today else (Color("#6b6585") if past else Color.WHITE))
		d.custom_minimum_size = Vector2(110, 0)
		row.add_child(d)
		row.add_child(_label(Cast.WEEK[(30 - c.left) % 7], 17, Color("#a79fc4")))
		row.add_child(_label(c.text, 19, Color("#6b6585") if past else Color.WHITE))
		content.add_child(row)
	content.add_child(_label("（倒数计日。第 30 天是周一。）", 15, Color("#8a83a3")))


# 全屏卡片（标题、结尾）。buttons: [[文字, 值]]，返回被点的值
signal _card_done(value)


func card(title: String, lines: Array, buttons: Array):
	var bg := ColorRect.new()
	bg.color = Color("#14121c")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	var v := VBoxContainer.new()
	v.set_anchors_preset(Control.PRESET_CENTER)
	v.grow_horizontal = Control.GROW_DIRECTION_BOTH
	v.grow_vertical = Control.GROW_DIRECTION_BOTH
	v.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_theme_constant_override("separation", 14)
	bg.add_child(v)
	var h := _label(title, 46)
	h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(h)
	for t in lines:
		var l := _label(t, 21, Color("#cfc8e6"))
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		l.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
		l.custom_minimum_size = Vector2(700, 0)
		v.add_child(l)
	var first: Button = null
	for b in buttons:
		var btn := _button(b[0], func(): _card_done.emit(b[1]), 24)
		btn.custom_minimum_size = Vector2(260, 60)
		btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		v.add_child(btn)
		if first == null:
			first = btn
	var on_key := func(key: Key):
		if key in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE, KEY_F]:
			_card_done.emit(buttons[0][1])
	_open_overlay(bg, on_key)
	var value = await _card_done
	_close_overlay()
	return value
