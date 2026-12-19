# 窗外的烟花（剧本里的 > 烟花 来 / 最后 / 停）。画在 window.gdshader 里，这里管什么时候放、放在哪、什么颜色，
# 炸开的时候屋里跟着亮一下。
extends Node

const COLORS := [Color("#ff5a4a"), Color("#59e08a"), Color("#ffc95c"), Color("#7fb4ff"), Color("#ffc95c")]
const COUNT := 5

var glass: ShaderMaterial
var env: Environment
var toward := 0.0           # 窗户在哪个方向（弧度）
var going := true

var _burst: Array[Vector4] = []
var _color: Array[Color] = []
var _next := 0.2
var _n := 0
var _ambient: Color


func _ready() -> void:
	_ambient = env.ambient_light_color
	for i in COUNT:
		_burst.append(Vector4.ZERO)
		_color.append(Color.WHITE)


func _exit_tree() -> void:
	env.ambient_light_color = _ambient
	glass.set_shader_parameter("burst", PackedVector4Array([Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO, Vector4.ZERO]))


func _fire(side: float, up: float, size: float, color: Color) -> void:
	_burst[_n % COUNT] = Vector4(wrapf(toward + side, -PI, PI), up, size, 0.001)
	_color[_n % COUNT] = color
	_n += 1


# 最后一朵特别大
func last() -> void:
	going = false
	_fire(0.1, 0.25, 0.3, Color("#ffd98a"))


func _process(delta: float) -> void:
	_next -= delta
	if going and _next <= 0:
		_next = randf_range(0.5, 1.1)
		_fire([0.2, -0.16, 0.06, 0.24, -0.05][_n % 5] + randf_range(-0.05, 0.05), randf_range(0.17, 0.3), randf_range(0.11, 0.17), COLORS[_n % COLORS.size()])
	var light := Color.BLACK
	for i in COUNT:
		if _burst[i].w > 0:
			_burst[i].w += delta
			light += _color[i] * exp(-_burst[i].w * 3.0) * _burst[i].z * 0.8
	env.ambient_light_color = _ambient + light
	glass.set_shader_parameter("burst", PackedVector4Array(_burst))
	glass.set_shader_parameter("burst_color", PackedColorArray(_color))
