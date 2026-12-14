class_name CarSwarmRenderer
extends MultiMeshInstance2D
## Draws every native-simulated car in one draw call (MultiMesh).
## Motion is interpolated between physics ticks so cars glide smoothly at any
## monitor refresh rate. Status changes fade instead of popping.

const SNAP_DISTANCE := 160.0 ## Bigger jumps (resets) snap instead of sliding.
const FADE_RATE := 6.0
const CRASH_FLASH := 0.35 ## Seconds a crashed car glows red.

var backend: NativeBackend
var _count: int = 0
var _colors := PackedColorArray()
var _prev := PackedFloat32Array()
var _cur := PackedFloat32Array()
var _alpha := PackedFloat32Array()
var _flash := PackedFloat32Array()
var _shown := PackedFloat32Array() ## Interpolated x, y, rotation per car.


func setup(count: int) -> void:
	_count = count
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_2D
	mm.use_colors = true
	var quad := QuadMesh.new()
	quad.size = Vector2(54, 32)
	mm.mesh = quad
	mm.instance_count = count
	multimesh = mm
	texture = _make_texture()
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_colors.resize(count)
	_alpha.resize(count)
	_flash.resize(count)
	_shown.resize(count * 3)
	for i in count:
		_colors[i] = Color.from_hsv(fmod(i * 0.618034, 1.0), 0.62, 1.0)
		_alpha[i] = 1.0
	_cur = PackedFloat32Array()
	capture()
	_prev = _cur
	refresh()


## Call after every physics step: keeps the last two simulated states.
func capture() -> void:
	if backend == null:
		return
	_prev = _cur
	_cur = backend.core.get_transforms()
	if _prev.size() != _cur.size():
		_prev = _cur


func snap() -> void:
	capture()
	_prev = _cur


func _process(delta: float) -> void:
	if visible and _count > 0:
		_render(Engine.get_physics_interpolation_fraction(), delta)


func refresh() -> void:
	_render(1.0, 0.0)


func interpolated_position(i: int) -> Vector2:
	if i < 0 or i * 3 + 1 >= _shown.size():
		return Vector2.ZERO
	return Vector2(_shown[i * 3], _shown[i * 3 + 1])


func _render(f: float, delta: float) -> void:
	if multimesh == null or _cur.size() < _count * 4:
		return
	var fade: float = 1.0 - exp(-FADE_RATE * delta) if delta > 0.0 else 1.0
	for i in _count:
		var k: int = i * 4
		var status: int = int(_cur[k + 3])
		var x: float = _cur[k]
		var y: float = _cur[k + 1]
		var r: float = _cur[k + 2]
		var px: float = _prev[k]
		var py: float = _prev[k + 1]
		if (x - px) * (x - px) + (y - py) * (y - py) < SNAP_DISTANCE * SNAP_DISTANCE:
			x = lerpf(px, x, f)
			y = lerpf(py, y, f)
			r = lerp_angle(_prev[k + 2], r, f)
		_shown[i * 3] = x
		_shown[i * 3 + 1] = y
		_shown[i * 3 + 2] = r
		# Status 0 = running, 7 = parked, 1 = crashed into a wall.
		var target: float = 1.0 if status == 0 else (0.0 if status == 7 else 0.25)
		if status == 0 and _alpha[i] < 0.3:
			_alpha[i] = target # Reset: appear instantly.
		if int(_prev[k + 3]) == 0 and status == 1:
			_flash[i] = CRASH_FLASH
		_alpha[i] = lerpf(_alpha[i], target, fade)
		_flash[i] = maxf(_flash[i] - delta, 0.0)
		if _alpha[i] < 0.01:
			multimesh.set_instance_transform_2d(i, Transform2D(0.0, Vector2(-1e7, -1e7)))
			continue
		multimesh.set_instance_transform_2d(i, Transform2D(r, Vector2(x, y)))
		var c: Color = _colors[i]
		if status != 0:
			c = c.lerp(Color(0.55, 0.58, 0.65), 0.6)
		if _flash[i] > 0.0:
			c = c.lerp(Color(1.0, 0.25, 0.2), _flash[i] / CRASH_FLASH)
		c.a = _alpha[i]
		multimesh.set_instance_color(i, c)


## Supersampled top-down car sprite with a soft drop shadow. White body is
## tinted per instance; dark parts stay dark because tint multiplies.
static func _make_texture() -> ImageTexture:
	const S := 4 # Supersampling: 4x4 samples per pixel.
	var w: int = 108
	var h: int = 64
	var scale: float = 2.0 # Texture pixels per world unit (quad 54x32).
	var img := Image.create(w, h, false, Image.FORMAT_RGBA8)
	for py in h:
		for px in w:
			var acc := Color(0, 0, 0, 0)
			for sy in S:
				for sx in S:
					var u: float = (px + (sx + 0.5) / S) / scale - 27.0
					var v: float = (py + (sy + 0.5) / S) / scale - 16.0
					acc += _sample(u, v)
			acc /= float(S * S)
			if acc.a > 0.0:
				acc = Color(acc.r / acc.a, acc.g / acc.a, acc.b / acc.a, acc.a)
			img.set_pixel(px, py, acc)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


## Colour at car-local point (u forward, v sideways), premultiplied alpha.
static func _sample(u: float, v: float) -> Color:
	var col := Color(0, 0, 0, 0)
	# Soft shadow, offset down-right.
	var sd: float = _body_sdf(u - 1.5, v - 2.0)
	var sa: float = clampf(0.5 - sd / 4.0, 0.0, 1.0) * 0.45
	col = Color(0, 0, 0, sa)
	var c := Color(0, 0, 0, 0)
	var av: float = absf(v)
	var body: float = _body_sdf(u, v)
	# Wheels: rounded tyres, partly tucked under the body.
	var wheel: float = minf(_box_sdf(u + 13.0, av - 9.6, 4.2, 2.3), _box_sdf(u - 12.0, av - 9.0, 3.8, 2.0))
	if wheel < 0.0:
		c = Color(0.07, 0.07, 0.08) if wheel < -0.6 else Color(0.2, 0.2, 0.22)
	elif body < 0.0:
		var shade: float = 1.0 - pow(av / 10.0, 2.0) * 0.35 # Rounded body highlight.
		c = Color(shade, shade, shade)
		var cockpit: float = pow((u + 2.0) / 6.5, 2.0) + pow(v / 4.3, 2.0)
		if body > -1.1:
			c = Color(0.45, 0.45, 0.48) # Outline.
		elif cockpit < 1.0:
			var g: float = 0.12 + maxf(0.0, (u + 2.0) / 6.5) * 0.1
			c = Color(g, g + 0.03, g + 0.1) # Tinted windscreen.
			if cockpit < 0.35 and u > -1.0 and v < 0.0:
				c = Color(0.55, 0.6, 0.7) # Glass reflection.
		elif u < -19.5:
			c = Color(0.22, 0.22, 0.24) # Rear wing.
		elif u > 18.5 and av > 3.0 and av < 6.5:
			c = Color(1.0, 0.96, 0.75) # Headlights.
		elif u < -17.0 and av > 5.0 and av < 8.0:
			c = Color(0.95, 0.15, 0.12) # Tail lights.
		elif av < 1.4 and (u > 5.0 or u < -9.0):
			c = Color(0.25, 0.25, 0.28) # Racing stripe (stays dark under tint).
	if c.a > 0.0:
		return Color(c.r, c.g, c.b, 1.0)
	return col


## Signed distance to a tapered, rounded car body (negative inside).
static func _body_sdf(u: float, v: float) -> float:
	var half_w: float = 9.5 if u < 10.0 else 9.5 - (u - 10.0) * 0.45
	var dx: float = absf(u) - 22.0
	var dy: float = absf(v) - half_w
	return Vector2(maxf(dx, 0.0), maxf(dy, 0.0)).length() + minf(maxf(dx, dy), 0.0) - 1.5


static func _box_sdf(u: float, v: float, hx: float, hy: float) -> float:
	var dx: float = absf(u) - hx
	var dy: float = absf(v) - hy
	return Vector2(maxf(dx, 0.0), maxf(dy, 0.0)).length() + minf(maxf(dx, dy), 0.0) - 1.0
