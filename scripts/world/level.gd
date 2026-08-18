class_name Level
extends Node3D

signal level_loaded
signal chunks_progress_updated(built: int, total: int, remaining: int)

enum RenderDistance {
	VERY_SHORT = 4,  # Rayon de 4 chunks (~64m)
	SHORT = 8,       # Rayon de 8 chunks (~128m)
	NORMAL = 5,     # Rayon de 14 chunks (~224m)
	FAR = 22         # Rayon de 22 chunks (~352m)
}

@export var render_distance_preset: RenderDistance = RenderDistance.NORMAL
@export var width: int = 1500
@export var height: int = 64
@export var depth: int = 1500
@export var chunk_size: int = 16
@export var player_node: Node3D

var voxels_ready_time_ms: float = 0.0
var process_time_ms: float = 0.0
var rebuild_step_time_ms: float = 0.0

const CHUNK_CS = preload("res://scripts/world/Chunk.cs")
const LEVEL_GEN_CS = preload("res://scripts/world/LevelGen.cs")

const COLLISION_RADIUS_CHUNKS: int = 2 # Rayon de collision active autour du joueur

# Cibles de Framerate
const FPS_MIN_TARGET: float = 60.0
const FPS_MAX_TARGET: float = 90.0
const EMERGENCY_FPS_DROP: float = 45.0

# Bornes pour l'intervalle adaptatif
const MIN_INTERVAL: float = 0.0
const MAX_DYNAMIC_INTERVAL: float = 0.05

const ADAPT_STEP_ACCEL: float = 0.015
const ADAPT_STEP_BRAKE: float = 0.02

var blocks: PackedByteArray
var chunks: Array = []

var build_queue: Array = []
var built_chunks_set: Dictionary = {}

var total_chunks: int = 0
var built_chunks_count: int = 0

var dynamic_interval: float = 0.02
var build_timer: float = 0.0

var shared_material: StandardMaterial3D
var load_thread: Thread
var progress_label: Label
var last_player_chunk_pos: Vector3i = Vector3i(-9999, -9999, -9999)

var current_title: String = "Generating level"
var current_status: String = "Loading..."
var current_progress: float = 0.0
var is_generating_voxels: bool = true

func _ready() -> void:
	Performance.add_custom_monitor("Chrono/Level_Process_Time_ms", func(): return process_time_ms)
	Performance.add_custom_monitor("Chrono/Chunk_Rebuild_Step_ms", func(): return rebuild_step_time_ms)
	Performance.add_custom_monitor("Chrono/Voxels_Ready_Time_ms", func(): return voxels_ready_time_ms)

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

	# Phase 1 : Écran de chargement
	if is_generating_voxels:
		var loading_screen: LoadingScreen = get_tree().root.find_child("LoadingScreen", true, false)
		if loading_screen:
			loading_screen.set_progress(current_title, current_status, current_progress)
		process_time_ms = (Time.get_ticks_usec() - t_process_start) / 1000.0
		return

	if not progress_label:
		progress_label = get_tree().root.find_child("ChunkProgressLabel", true, false)

	# Mise à jour du suivi du joueur
	update_player_view_and_collision()

	# Régulation dynamique de cadence
	var current_fps: float = Engine.get_frames_per_second()
	if current_fps > FPS_MAX_TARGET:
		dynamic_interval = maxf(MIN_INTERVAL, dynamic_interval - (ADAPT_STEP_ACCEL * delta * 60.0))
	elif current_fps < FPS_MIN_TARGET:
		dynamic_interval = minf(MAX_DYNAMIC_INTERVAL, dynamic_interval + (ADAPT_STEP_BRAKE * delta * 60.0))

	var target_interval: float = dynamic_interval

	# Traitement progressif des chunks
	build_timer += delta
	if build_timer >= target_interval:
		if current_fps < EMERGENCY_FPS_DROP:
			build_timer = target_interval * 0.5
			process_time_ms = (Time.get_ticks_usec() - t_process_start) / 1000.0
			return
		
		build_timer = 0.0
		
		while build_queue.size() > 0:
			var chunk_to_build = build_queue.pop_front()
			if chunk_to_build and not built_chunks_set.has(chunk_to_build):
				var t_rebuild_start: int = Time.get_ticks_usec()
				
				var p_pos: Vector3 = _get_player_position()
				var c_center: Vector3 = Vector3(chunk_to_build.ChunkPos) + Vector3.ONE * (chunk_size * 0.5)
				var dist_to_player: float = c_center.distance_to(p_pos)
				var needs_col: bool = dist_to_player <= (COLLISION_RADIUS_CHUNKS * chunk_size * 1.5)
				
				chunk_to_build.Rebuild(needs_col)
				built_chunks_set[chunk_to_build] = true
				built_chunks_count += 1
				
				rebuild_step_time_ms = (Time.get_ticks_usec() - t_rebuild_start) / 1000.0
				_update_ui_progress()
				break

	process_time_ms = (Time.get_ticks_usec() - t_process_start) / 1000.0

func update_player_view_and_collision() -> void:
	var p_pos: Vector3 = _get_player_position()
	var current_cx: int = int(floor(p_pos.x / float(chunk_size)))
	var current_cy: int = int(floor(p_pos.y / float(chunk_size)))
	var current_cz: int = int(floor(p_pos.z / float(chunk_size)))
	var current_chunk_coord := Vector3i(current_cx, current_cy, current_cz)

	# 1. Activation immédiate des collisions pour tous les chunks voisins (même non encore traités)
	for dx in range(-COLLISION_RADIUS_CHUNKS, COLLISION_RADIUS_CHUNKS + 1):
		for dy in range(-COLLISION_RADIUS_CHUNKS, COLLISION_RADIUS_CHUNKS + 1):
			for dz in range(-COLLISION_RADIUS_CHUNKS, COLLISION_RADIUS_CHUNKS + 1):
				var chunk = get_chunk_at(current_cx + dx, current_cy + dy, current_cz + dz)
				if chunk:
					if not built_chunks_set.has(chunk):
						chunk.Rebuild(true)
						built_chunks_set[chunk] = true
						built_chunks_count += 1
					else:
						chunk.EnsureCollision()

	# 2. Rafraîchissement du champ de vision si le joueur change de chunk
	if current_chunk_coord == last_player_chunk_pos:
		return

	last_player_chunk_pos = current_chunk_coord
	_refresh_build_queue_around_player(current_cx, current_cy, current_cz)

func _refresh_build_queue_around_player(cx: int, cy: int, cz: int) -> void:
	var render_rad: int = int(render_distance_preset)
	var new_queue: Array = []
	var p_pos: Vector3 = _get_player_position()

	for dx in range(-render_rad, render_rad + 1):
		for dy in range(-render_rad, render_rad + 1):
			for dz in range(-render_rad, render_rad + 1):
				if (dx * dx + dy * dy + dz * dz) <= (render_rad * render_rad):
					var chunk = get_chunk_at(cx + dx, cy + dy, cz + dz)
					if chunk and not built_chunks_set.has(chunk) and not build_queue.has(chunk):
						new_queue.append(chunk)

	var sort_by_dist = func(a, b) -> bool:
		var pos_a: Vector3 = Vector3(a.ChunkPos)
		var pos_b: Vector3 = Vector3(b.ChunkPos)
		return pos_a.distance_squared_to(p_pos) < pos_b.distance_squared_to(p_pos)

	new_queue.sort_custom(sort_by_dist)
	build_queue = new_queue + build_queue

func _get_player_position() -> Vector3:
	if not player_node:
		# Détection automatique par nom ou type
		player_node = get_tree().root.find_child("ClassicPlayer", true, false)
		if not player_node:
			player_node = get_tree().root.find_child("Player", true, false)
		if not player_node:
			return Vector3(width * 0.5, height * 0.5, depth * 0.5)
	return player_node.global_position

func _update_ui_progress() -> void:
	var in_queue: int = build_queue.size()
	chunks_progress_updated.emit(built_chunks_count, total_chunks, in_queue)
	if progress_label:
		progress_label.text = "Chunks: %d bâtis (En attente: %d)" % [built_chunks_count, in_queue]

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

	# 1. Construction IMMÉDIATE de la zone de sécurité autour du spawn (3x3x3 chunks avec collision)
	for dx in range(-1, 2):
		for dy in range(-2, 2):
			for dz in range(-1, 2):
				var chunk = get_chunk_at(spawn_cx + dx, spawn_cy + dy, spawn_cz + dz)
				if chunk:
					chunk.Rebuild(true)
					built_chunks_set[chunk] = true
					built_chunks_count += 1

	# 2. Remplissage de la file d'attente pour le reste du champ de vision
	_refresh_build_queue_around_player(spawn_cx, spawn_cy, spawn_cz)
	
	_update_ui_progress()
	level_loaded.emit()

	voxels_ready_time_ms = (Time.get_ticks_usec() - t_start) / 1000.0
	print("[Perf] _on_voxels_ready terminé en : ", voxels_ready_time_ms, " ms")

func get_block_index(x: int, y: int, z: int) -> int:
	return (y * depth + z) * width + x

func set_tile(x: int, y: int, z: int, type: int) -> void:
	if x < 0 or x >= width or y < 0 or y >= height or z < 0 or z >= depth:
		return
	blocks[get_block_index(x, y, z)] = type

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
	
	var lx: int = x % chunk_size
	var ly: int = y % chunk_size
	var lz: int = z % chunk_size
	
	if lx == 0:
		var c = get_chunk_at(cx - 1, cy, cz)
		if c: 
			c.Rebuild(true)
			built_chunks_set[c] = true
	elif lx == chunk_size - 1:
		var c = get_chunk_at(cx + 1, cy, cz)
		if c: 
			c.Rebuild(true)
			built_chunks_set[c] = true
		
	if ly == 0:
		var c = get_chunk_at(cx, cy - 1, cz)
		if c: 
			c.Rebuild(true)
			built_chunks_set[c] = true
	elif ly == chunk_size - 1:
		var c = get_chunk_at(cx, cy + 1, cz)
		if c: 
			c.Rebuild(true)
			built_chunks_set[c] = true
		
	if lz == 0:
		var c = get_chunk_at(cx, cy, cz - 1)
		if c: 
			c.Rebuild(true)
			built_chunks_set[c] = true
	elif lz == chunk_size - 1:
		var c = get_chunk_at(cx, cy, cz + 1)
		if c: 
			c.Rebuild(true)
			built_chunks_set[c] = true
