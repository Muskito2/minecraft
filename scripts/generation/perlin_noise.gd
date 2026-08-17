class_name PerlinNoise
extends RefCounted

var noise_levels: Array[ImprovedNoise] = []
var levels: int = 8

func _init(rng: RandomNumberGenerator, octaves: int = 8) -> void:
	levels = octaves
	for i in range(levels):
		noise_levels.append(ImprovedNoise.new(rng))

func get_value(x: float, y: float) -> float:
	var val := 0.0
	var step := 1.0
	for i in range(levels):
		val += noise_levels[i].get_value(x / step, y / step) * step
		step *= 2.0
	return val
