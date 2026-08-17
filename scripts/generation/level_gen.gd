class_name LevelGen
extends RefCounted

func generate(level: Level, seed_val: int = 1337) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	
	var w: int = level.width
	var d: int = level.depth
	var h: int = level.height
	
	var d1 := Distort.new(PerlinNoise.new(rng, 8), PerlinNoise.new(rng, 8))
	var d2 := Distort.new(PerlinNoise.new(rng, 8), PerlinNoise.new(rng, 8))
	var p1 := PerlinNoise.new(rng, 8)
	
	var height_map: Array[int] = []
	height_map.resize(w * d)
	
	var scale: float = 1.3
	for x in range(w):
		for z in range(d):
			var n1: float = d1.get_value(float(x) * scale, float(z) * scale) / 8.0 - 8.0
			var n2: float = d2.get_value(float(x) * scale, float(z) * scale) / 6.0 + 6.0
			var n3: float = p1.get_value(float(x), float(z)) / 8.0
			if n3 > 0.0:
				n2 = n1
			var val: float = maxf(n1, n2) / 2.0
			if val < 0.0:
				val *= 0.8
			height_map[x + z * w] = int(val)
			
	var soil_noise := PerlinNoise.new(rng, 8)
	for x in range(w):
		for z in range(d):
			var dirt_depth: int = int(soil_noise.get_value(float(x), float(z)) / 24.0) - 4
			var rock_h: int = height_map[x + z * w] + h / 2
			var dirt_h: int = rock_h + dirt_depth
			var surface_h: int = maxi(rock_h, dirt_h)
			
			for y in range(h):
				var block_id: int = Tile.AIR
				if y <= rock_h:
					block_id = Tile.ROCK
				if y <= dirt_h:
					block_id = Tile.DIRT
				if y == surface_h and y > 0:
					block_id = Tile.GRASS
				level.set_tile(x, y, z, block_id)
