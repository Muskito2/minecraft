class_name Level
extends Node3D

signal level_loaded
signal chunks_progress_updated(built: int, total: int, remaining: int)

enum RenderDistance {
	VERY_SHORT = 4,
	SHORT = 8,
	NORMAL = 14,
	FAR = 22
}

@export var render_distance_preset: RenderDistance = RenderDistance.SHORT
@export var width: int = 1024
@export var height: int = 64
@export var depth: int = 1024
@export var chunk_size: int = 16
@export var player_node: Node3D

# Hystérésis de la file de maillage
const FAST_QUEUE_TRIGGER: int = 200
const SLOW_QUEUE_TRIGGER: int = 30

# Budget temps par frame en microsecondes (Time-Slicing)
const FAST_TIME_BUDGET_USEC: int = 2500  # ~3.5 ms max allouées au dispatch en mode FAST
const SLOW_TIME_BUDGET_USEC: int = 500   # ~1.0 ms max allouées au dispatch en mode SLOW

# File de collisions (séparée et bridée pour éviter les freezes Trimesh)
const COLLISION_RADIUS_CHUNKS: int = 1
const COLLISION_BUILD_INTERVAL: float = 0.1

# Rayon de la couche grossière (en nombre de chunks)
const COARSE_VISIBILITY_RADIUS_CHUNKS: int = 8

var voxels_ready_time_ms: float = 0.0
var process_time_ms: float = 0.0

const CHUNK_CS = preload("res://scripts/world/Chunk.cs")
const LEVEL_GEN_CS = preload("res://scripts/world/LevelGen.cs")

var blocks: PackedByteArray
var chunks: Array = []

# Files d'attente
var mesh_build_queue: Array = []
var collision_build_queue: Array = []

# Dictionnaires O(1) pour éviter les scans linéaires .has()
var queued_mesh_set: Dictionary = {}
var queued_col_set: Dictionary = {}
var built_chunks_set: Dictionary = {}
var collided_chunks_set: Dictionary = {}

# Maintient uniquement les chunks actuellement passés à visible = true
var currently_visible_set: Dictionary = {}

var total_chunks: int = 0
var built_chunks_count: int = 0

var collision_timer: float = 0.0
var is_fast_mode: bool = true

var shared_material: StandardMaterial3D
var load_thread: Thread
var progress_label: Label
var last_player_chunk_pos: Vector3i = Vector3i(-9999, -9999, -9999)

var current_title: String = "Generating level"
var current_status: String = "Loading..."
var current_progress: float = 0.0
var is_generating_voxels: bool = true

func _ready() -> void:
	DisplayServer.window_set_vsync_mode(0)
	Engine.max_fps = 0
	
	blocks.resize(width * height * depth)
	_setup_shared_material()
	create_chunks()
	total_chunks = chunks.size()
	
	load_thread = Thread.new()
	load_thread.start(_threaded_generate)

func _setup_shared_material() -> void:
	shared_material = StandardMaterial3D.new()
	shared_material.albedo_texture = load("res://assets/textures/terrain.png")
	shared_material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	shared_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	shared_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	shared_material.alpha_scissor_threshold = 0.5
	shared_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	shared_material.vertex_color_use_as_albedo = true

func _process(delta: float) -> void:
	var t_process_start: int = Time.get_ticks_usec()

	if is_generating_voxels:
		var loading_screen: LoadingScreen = get_tree().root.find_child("LoadingScreen", true, false)
		if loading_screen:
			loading_screen.set_progress(current_title, current_status, current_progress)
		process_time_ms = (Time.get_ticks_usec() - t_process_start) / 1000.0
		return

	if not progress_label:
		progress_label = get_tree().root.find_child("ChunkProgressLabel", true, false)

	var changed_chunk: bool = update_player_view_and_queues()

	# OPTIMISATION 2 : Si on vient de franchir un chunk, on saute le dispatching lourd de mesh
	# pour cette frame unique afin d'éviter le cumul de charge.
	if changed_chunk:
		process_time_ms = (Time.get_ticks_usec() - t_process_start) / 1000.0
		return

	# Logique d'hystérésis pour le mode FAST / SLOW
	var in_queue: int = mesh_build_queue.size()
	if is_fast_mode:
		if in_queue < SLOW_QUEUE_TRIGGER:
			is_fast_mode = false
	else:
		if in_queue >= FAST_QUEUE_TRIGGER:
			is_fast_mode = true

	# 1. Dépilage de la file Mesh par Time-Slicing (Budget strict par frame)
	var time_budget: int = FAST_TIME_BUDGET_USEC if is_fast_mode else SLOW_TIME_BUDGET_USEC
	var t_mesh_start: int = Time.get_ticks_usec()
	var processed_meshes: bool = false

	while mesh_build_queue.size() > 0:
		if (Time.get_ticks_usec() - t_mesh_start) >= time_budget:
			break

		var chunk = mesh_build_queue.pop_front()
		queued_mesh_set.erase(chunk)
		
		if chunk and not built_chunks_set.has(chunk):
			chunk.RebuildAsync(false)
			built_chunks_set[chunk] = true
			built_chunks_count += 1
			processed_meshes = true
			
			# FIX : Si ce chunk qui vient d'être maillé est dans notre rayon de visibilité, on le rend visible immédiatement !
			var p_pos: Vector3 = _get_player_position()
			var dist_sq: float = Vector3(chunk.ChunkPos).distance_squared_to(p_pos)
			var max_vis_dist: float = float(COARSE_VISIBILITY_RADIUS_CHUNKS * chunk_size)
			if dist_sq <= (max_vis_dist * max_vis_dist):
				chunk.visible = true
				currently_visible_set[chunk] = true

	if processed_meshes:
		_update_ui_progress()

	# 2. Dépilage de la file Collisions (Trimesh lissé à 0.1s)
	collision_timer += delta
	if collision_timer >= COLLISION_BUILD_INTERVAL:
		collision_timer = 0.0
		while collision_build_queue.size() > 0:
			var chunk = collision_build_queue.pop_front()
			queued_col_set.erase(chunk)
			
			if chunk and not collided_chunks_set.has(chunk):
				if not built_chunks_set.has(chunk):
					chunk.Rebuild(true)
					built_chunks_set[chunk] = true
					built_chunks_count += 1
				else:
					chunk.EnsureCollision()
				
				collided_chunks_set[chunk] = true
				break

	process_time_ms = (Time.get_ticks_usec() - t_process_start) / 1000.0

func update_player_view_and_queues() -> bool:
	var p_pos: Vector3 = _get_player_position()
	var cx: int = int(floor(p_pos.x / float(chunk_size)))
	var cy: int = int(floor(p_pos.y / float(chunk_size)))
	var cz: int = int(floor(p_pos.z / float(chunk_size)))
	var current_chunk_coord := Vector3i(cx, cy, cz)

	# A. File des collisions : Rayon = 1 (Voisinage immédiat du joueur)
	for dx in range(-COLLISION_RADIUS_CHUNKS, COLLISION_RADIUS_CHUNKS + 1):
		for dy in range(-COLLISION_RADIUS_CHUNKS, COLLISION_RADIUS_CHUNKS + 1):
			for dz in range(-COLLISION_RADIUS_CHUNKS, COLLISION_RADIUS_CHUNKS + 1):
				var chunk = get_chunk_at(cx + dx, cy + dy, cz + dz)
				if chunk and not collided_chunks_set.has(chunk) and not queued_col_set.has(chunk):
					collision_build_queue.append(chunk)
					queued_col_set[chunk] = true

	# B. Si le joueur n'a pas changé de chunk, on évite tout recalcul
	if current_chunk_coord == last_player_chunk_pos:
		return false

	last_player_chunk_pos = current_chunk_coord
	
	# Mise à jour différentielle de la visibilité grossière et actualisation de la queue de maillage
	_update_chunk_visibility_ring(cx, cy, cz)
	_refresh_mesh_queue(cx, cy, cz)
	return true

func _update_chunk_visibility_ring(player_cx: int, player_cy: int, player_cz: int) -> void:
	var next_visible_set: Dictionary = {}
	var rad: int = COARSE_VISIBILITY_RADIUS_CHUNKS
	
	# Plage verticale tronquée
	var min_dy: int = -2
	var max_dy: int = 1

	# 1. Parcours de la zone locale (cylindre tronqué)
	for dx in range(-rad, rad + 1):
		for dz in range(-rad, rad + 1):
			if (dx * dx + dz * dz) <= (rad * rad):
				for dy in range(min_dy, max_dy + 1):
					var chunk = get_chunk_at(player_cx + dx, player_cy + dy, player_cz + dz)
					if chunk and built_chunks_set.has(chunk):
						next_visible_set[chunk] = true
						if not currently_visible_set.has(chunk):
							chunk.visible = true

	# 2. Extinction différentielle des chunks sortis de la zone
	for old_chunk in currently_visible_set.keys():
		if not next_visible_set.has(old_chunk):
			if is_instance_valid(old_chunk):
				old_chunk.visible = false

	# 3. Remplacement de l'ensemble actif
	currently_visible_set = next_visible_set

func _refresh_mesh_queue(cx: int, cy: int, cz: int) -> void:
	var render_rad: int = int(render_distance_preset)
	var new_queue: Array = []

	# Balayage cylindrique tronqué : 2 chunks en dessous, 1 au-dessus
	var min_dy: int = -2
	var max_dy: int = 1

	# OPTIMISATION 1 : Insertion directe sans passer par sort_custom / lambdas
	for dx in range(-render_rad, render_rad + 1):
		for dz in range(-render_rad, render_rad + 1):
			if (dx * dx + dz * dz) <= (render_rad * render_rad):
				for dy in range(min_dy, max_dy + 1):
					var chunk = get_chunk_at(cx + dx, cy + dy, cz + dz)
					if chunk and not built_chunks_set.has(chunk) and not queued_mesh_set.has(chunk):
						new_queue.append(chunk)
						queued_mesh_set[chunk] = true

	mesh_build_queue = new_queue + mesh_build_queue

func _get_player_position() -> Vector3:
	if not player_node:
		player_node = get_tree().root.find_child("ClassicPlayer", true, false)
		if not player_node:
			player_node = get_tree().root.find_child("Player", true, false)
		if not player_node:
			return Vector3(width * 0.5, height * 0.5, depth * 0.5)
	return player_node.global_position

func _update_ui_progress() -> void:
	var in_mesh: int = mesh_build_queue.size()
	var in_col: int = collision_build_queue.size()
	var mode_txt: String = "FAST (Budget 3.5ms)" if is_fast_mode else "SLOW (Budget 1.0ms)"
	chunks_progress_updated.emit(built_chunks_count, total_chunks, in_mesh)
	if progress_label:
		progress_label.text = "Chunks: %d bâtis (Mesh: %d | Col: %d) [%s]" % [built_chunks_count, in_mesh, in_col, mode_txt]

func _threaded_generate() -> void:
	var gen = LEVEL_GEN_CS.new()
	gen.Generate(self, Callable(self, "_on_gen_progress"), 1337)
	call_deferred("_on_voxels_ready")

func _on_gen_progress(title: String, status: String, percent: float) -> void:
	current_title = title
	current_status = status
	current_progress = percent

func _on_voxels_ready() -> void:
	var t_start: int = Time.get_ticks_usec()

	if load_thread.is_started():
		load_thread.wait_to_finish()
	
	is_generating_voxels = false
	
	# Partage direct du buffer de blocs via une instance de chunk
	if chunks.size() > 0:
		chunks[0].SetBlockBuffer(blocks)
	
	var loading_screen: LoadingScreen = get_tree().root.find_child("LoadingScreen", true, false)
	if loading_screen:
		loading_screen.visible = false
	
	var center_x: int = width / 2
	var center_z: int = depth / 2
	var spawn_y: int = height - 1
	while spawn_y > 0 and not is_solid(center_x, spawn_y, center_z):
		spawn_y -= 1
	
	var spawn_cx: int = center_x / chunk_size
	var spawn_cy: int = spawn_y / chunk_size
	var spawn_cz: int = center_z / chunk_size
	
	last_player_chunk_pos = Vector3i(spawn_cx, spawn_cy, spawn_cz)

	# 3 chunks verticaux sous le joueur construits immédiatement au spawn
	for dy in range(-2, 1):
		var chunk = get_chunk_at(spawn_cx, spawn_cy + dy, spawn_cz)
		if chunk:
			chunk.Rebuild(true)
			built_chunks_set[chunk] = true
			collided_chunks_set[chunk] = true
			built_chunks_count += 1

	is_fast_mode = true
	_refresh_mesh_queue(spawn_cx, spawn_cy, spawn_cz)
	_update_chunk_visibility_ring(spawn_cx, spawn_cy, spawn_cz)
	
	_update_ui_progress()
	level_loaded.emit()

	voxels_ready_time_ms = (Time.get_ticks_usec() - t_start) / 1000.0
	print("[Perf] _on_voxels_ready terminé en : ", voxels_ready_time_ms, " ms")

func get_block_index(x: int, y: int, z: int) -> int:
	return (y * depth + z) * width + x

func set_tile(x: int, y: int, z: int, type: int) -> void:
	if x < 0 or x >= width or y < 0 or y >= height or z < 0 or z >= depth:
		return
	
	# 1. Mise à jour côté GDScript
	blocks[get_block_index(x, y, z)] = type
	
	# 2. Mise à jour immédiate du buffer partagé C#
	if chunks.size() > 0:
		chunks[0].SetBlock(x, y, z, width, depth, type)

func get_tile(x: int, y: int, z: int) -> int:
	if x < 0 or x >= width or y < 0 or y >= height or z < 0 or z >= depth:
		return Tile.AIR
	return blocks[get_block_index(x, y, z)]

func is_solid(x: int, y: int, z: int) -> bool:
	return Tile.is_solid(get_tile(x, y, z))

func create_chunks() -> void:
	var chunks_x: int = width / chunk_size
	var chunks_y: int = height / chunk_size
	var chunks_z: int = depth / chunk_size
	
	for cx in range(chunks_x):
		for cy in range(chunks_y):
			for cz in range(chunks_z):
				var chunk = CHUNK_CS.new()
				var c_pos := Vector3i(cx * chunk_size, cy * chunk_size, cz * chunk_size)
				chunk.InitChunk(self, c_pos, chunk_size, shared_material)
				add_child(chunk)
				chunks.append(chunk)

func get_chunk_at(cx: int, cy: int, cz: int):
	var chunks_x: int = width / chunk_size
	var chunks_y: int = height / chunk_size
	var chunks_z: int = depth / chunk_size
	
	if cx < 0 or cx >= chunks_x or cy < 0 or cy >= chunks_y or cz < 0 or cz >= chunks_z:
		return null
	var idx: int = (cx * chunks_y + cy) * chunks_z + cz
	if idx >= 0 and idx < chunks.size():
		return chunks[idx]
	return null

func set_tile_and_update(x: int, y: int, z: int, type: int) -> void:
	if x < 0 or x >= width or y < 0 or y >= height or z < 0 or z >= depth:
		return
	
	set_tile(x, y, z, type)
	
	var cx: int = x / chunk_size
	var cy: int = y / chunk_size
	var cz: int = z / chunk_size
	
	var main_chunk = get_chunk_at(cx, cy, cz)
	if main_chunk:
		main_chunk.Rebuild(true)
		built_chunks_set[main_chunk] = true
		collided_chunks_set[main_chunk] = true
	
	var lx: int = x % chunk_size
	var ly: int = y % chunk_size
	var lz: int = z % chunk_size
	
	if lx == 0:
		var c = get_chunk_at(cx - 1, cy, cz)
		if c: 
			c.Rebuild(true)
			built_chunks_set[c] = true
			collided_chunks_set[c] = true
	elif lx == chunk_size - 1:
		var c = get_chunk_at(cx + 1, cy, cz)
		if c: 
			c.Rebuild(true)
			built_chunks_set[c] = true
			collided_chunks_set[c] = true
		
	if ly == 0:
		var c = get_chunk_at(cx, cy - 1, cz)
		if c: 
			c.Rebuild(true)
			built_chunks_set[c] = true
			collided_chunks_set[c] = true
	elif ly == chunk_size - 1:
		var c = get_chunk_at(cx, cy + 1, cz)
		if c: 
			c.Rebuild(true)
			built_chunks_set[c] = true
			collided_chunks_set[c] = true
		
	if lz == 0:
		var c = get_chunk_at(cx, cy, cz - 1)
		if c: 
			c.Rebuild(true)
			built_chunks_set[c] = true
			collided_chunks_set[c] = true
	elif lz == chunk_size - 1:
		var c = get_chunk_at(cx, cy, cz + 1)
		if c: 
			c.Rebuild(true)
			built_chunks_set[c] = true
			collided_chunks_set[c] = true
