class_name ImprovedNoise
extends RefCounted

var p: Array[int] = []

func _init(rng: RandomNumberGenerator = null) -> void:
	if rng == null:
		rng = RandomNumberGenerator.new()
		rng.randomize()
	p.resize(512)
	for i in range(256):
		p[i] = i
	for i in range(256):
		var j := rng.randi_range(i, 255)
		var tmp := p[i]
		p[i] = p[j]
		p[j] = tmp
		p[i + 256] = p[i]

func _fade(t: float) -> float:
	return t * t * t * (t * (t * 6.0 - 15.0) + 10.0)

func _lerp(t: float, a: float, b: float) -> float:
	return a + t * (b - a)

func _grad(hash_val: int, x: float, y: float, z: float) -> float:
	var h := hash_val & 15
	var u := x if h < 8 else y
	var v := y if h < 4 else (x if (h == 12 or h == 14) else z)
	return (u if (h & 1) == 0 else -u) + (v if (h & 2) == 0 else -v)

func get_value(x: float, y: float) -> float:
	var x_floor: int = int(floorf(x)) & 255
	var y_floor: int = int(floorf(y)) & 255
	var z_floor: int = 0
	var fx: float = x - floorf(x)
	var fy: float = y - floorf(y)
	var fz: float = 0.0
	var u: float = _fade(fx)
	var v: float = _fade(fy)
	var w: float = _fade(fz)
	var a: int = p[x_floor] + y_floor
	var aa: int = p[a] + z_floor
	var ab: int = p[a + 1] + z_floor
	var b: int = p[x_floor + 1] + y_floor
	var ba: int = p[b] + z_floor
	var bb: int = p[b + 1] + z_floor
	return _lerp(w, _lerp(v, _lerp(u, _grad(p[aa], fx, fy, fz), _grad(p[ba], fx - 1.0, fy, fz)), _lerp(u, _grad(p[ab], fx, fy - 1.0, fz), _grad(p[bb], fx - 1.0, fy - 1.0, fz))), _lerp(v, _lerp(u, _grad(p[aa + 1], fx, fy, fz - 1.0), _grad(p[ba + 1], fx - 1.0, fy, fz - 1.0)), _lerp(u, _grad(p[ab + 1], fx, fy - 1.0, fz - 1.0), _grad(p[bb + 1], fx - 1.0, fy - 1.0, fz - 1.0))))
