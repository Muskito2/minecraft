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
	
	# Nombre de groupes d'arbres (Minecraft Classic)
	var patch_count: int = (w * d) / 4000
	
	for _patch in range(patch_count):
		var center_x: int = rng.randi_range(0, w - 1)
		var center_z: int = rng.randi_range(0, d - 1)
		
		# 20 tentatives par groupe
		for _attempt in range(20):
			var tx: int = center_x
			var tz: int = center_z
			
			# Marche aléatoire (jusqu'à 20 pas)
			for _step in range(20):
				tx += rng.randi_range(0, 5) - rng.randi_range(0, 5)
				tz += rng.randi_range(0, 5) - rng.randi_range(0, 5)
				
				if tx < 0 or tz < 0 or tx >= w or tz >= d:
					continue
				
				var ty: int = height_map[tx + tz * w] + 1
				var tree_height: int = rng.randi_range(0, 2) + 4 # 4 à 6 blocs
				var can_fit := true
				
				# 1. Vérification d'encombrement (boîte englobante)
				for check_y in range(ty, ty + 2 + tree_height):
					var check_radius: int = 1
					if check_y >= ty + 1 + tree_height - 2:
						check_radius = 2
					
					for check_x in range(tx - check_radius, tx + check_radius + 1):
						for check_z in range(tz - check_radius, tz + check_radius + 1):
							if check_x >= 0 and check_y >= 0 and check_z >= 0 and check_x < w and check_y < h and check_z < d:
								if level.get_tile(check_x, check_y, check_z) != Tile.AIR:
									can_fit = false
									break
							else:
								can_fit = false
								break
						if not can_fit: break
					if not can_fit: break
				
				# 2. Si l'espace est dégagé et posé sur de l'herbe valide
				if can_fit:
					var ground_tile: int = level.get_tile(tx, ty - 1, tz)
					if ground_tile == Tile.GRASS and ty < h - tree_height - 1:
						# L'herbe sous le tronc devient de la terre
						level.set_tile(tx, ty - 1, tz, Tile.DIRT)
						
						# Construction du feuillage
						for ly in range(ty - 3 + tree_height, ty + tree_height + 1):
							var y_rel: int = ly - (ty + tree_height) # de -3 à 0
							var radius: int = 1 - int(y_rel / 2)    # 1 au sommet, 2 en bas
							
							for lx in range(tx - radius, tx + radius + 1):
								var dx: int = lx - tx
								for lz in range(tz - radius, tz + radius + 1):
									var dz: int = lz - tz
									
									# Élimination des coins selon la règle de Notch
									if abs(dx) != radius or abs(dz) != radius or (rng.randi_range(0, 1) != 0 and y_rel != 0):
										level.set_tile(lx, ly, lz, Tile.LEAVES)
						
						# Construction du tronc en bois
						for th in range(tree_height):
							level.set_tile(tx, ty + th, tz, Tile.LOG)
