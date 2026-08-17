class_name LevelGen
extends RefCounted

const WATER_LEVEL: int = 32

# Signature mise à jour avec on_progress en 2e paramètre :
func generate(level: Level, on_progress: Callable = Callable(), seed_val: int = 1337) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_val
	
	var w: int = level.width
	var d: int = level.depth
	var h: int = level.height
	
	if on_progress.is_valid():
		on_progress.call("Generating level", "Raising terrain...", 10.0)
	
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
			height_map[x + z * w] = int(val) + 36
			
	if on_progress.is_valid():
		on_progress.call("Generating level", "Soiling...", 40.0)
		
	var soil_noise := PerlinNoise.new(rng, 8)
	for x in range(w):
		for z in range(d):
			var dirt_depth: int = int(soil_noise.get_value(float(x), float(z)) / 24.0) - 4
			var surface_h: int = height_map[x + z * w]
			var dirt_h: int = surface_h + dirt_depth
			
			for y in range(h):
				var block_id: int = Tile.AIR
				if y == 0:
					block_id = Tile.BEDROCK
				elif y < dirt_h:
					block_id = Tile.ROCK
				elif y < surface_h:
					block_id = Tile.DIRT
				elif y == surface_h:
					if surface_h <= WATER_LEVEL + 1:
						block_id = Tile.SAND
					else:
						block_id = Tile.GRASS
				elif y <= WATER_LEVEL:
					block_id = Tile.WATER
				
				level.set_tile(x, y, z, block_id)

	if on_progress.is_valid():
		on_progress.call("Generating level", "Planting trees...", 70.0)
		
	plant_trees(level, rng, height_map)

func plant_trees(level: Level, rng: RandomNumberGenerator, height_map: Array[int]) -> void:
	var w: int = level.width
	var d: int = level.depth
	var h: int = level.height
	var tree_count: int = (w * d) / 80
	
	for _i in range(tree_count):
		var tx: int = rng.randi_range(4, w - 5)
		var tz: int = rng.randi_range(4, d - 5)
		var ty: int = height_map[tx + tz * w] + 1
		
		if ty <= WATER_LEVEL + 1 or level.get_tile(tx, ty - 1, tz) != Tile.GRASS:
			continue
		
		var tree_height: int = rng.randi_range(4, 6)
		if ty + tree_height + 2 >= h:
			continue
		
		for ly in range(ty + tree_height - 3, ty + tree_height + 2):
			var radius: int = 1 if ly >= ty + tree_height else 2
			for lx in range(tx - radius, tx + radius + 1):
				for lz in range(tz - radius, tz + radius + 1):
					if abs(lx - tx) == radius and abs(lz - tz) == radius and (rng.randf() < 0.3 or ly >= ty + tree_height):
						continue
					if level.get_tile(lx, ly, lz) == Tile.AIR:
						level.set_tile(lx, ly, lz, Tile.LEAVES)
		
		for th in range(tree_height):
			level.set_tile(tx, ty + th, tz, Tile.LOG)
