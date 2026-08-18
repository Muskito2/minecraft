class_name Level
extends Node3D

signal level_loaded
signal chunks_progress_updated(built: int, total: int, remaining: int)

@export var width: int = 1024
@export var height: int = 64
@export var depth: int = 1024
@export var chunk_size: int = 16

# Chargement de la classe C#
const CHUNK_CS = preload("res://scripts/world/Chunk.cs")
const LEVEL_GEN_CS = preload("res://scripts/world/LevelGen.cs")

const FAST_INITIAL_CHUNKS: int = 90

# Cibles de Framerate
const FPS_MIN_TARGET: float = 60.0
const FPS_MAX_TARGET: float = 90.0
const EMERGENCY_FPS_DROP: float = 45.0

# Bornes pour l'intervalle adaptatif (appliqué à P1 et P2)
const MIN_INTERVAL: float = 0.0
const MAX_DYNAMIC_INTERVAL: float = 0.061

const ADAPT_STEP_ACCEL: float = 0.015
const ADAPT_STEP_BRAKE: float = 0.02

var blocks: PackedByteArray
var chunks: Array = []

var priority_1_chunks: Array = []
var priority_2_chunks: Array = []

var total_chunks: int = 0
var built_chunks_count: int = 0

var dynamic_interval: float = 0.05
var build_timer: float = 0.0

var shared_material: StandardMaterial3D
var load_thread: Thread
var player_ref: Node3D
var progress_label: Label

var current_title: String = "Generating level"
var current_status: String = "Loading..."
var current_progress: float = 0.0
var is_generating_voxels: bool = true

func _ready() -> void:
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
	# Phase 1 : Écran de chargement
	if is_generating_voxels:
		var loading_screen: LoadingScreen = get_tree().root.find_child("LoadingScreen", true, false)
		if loading_screen:
			loading_screen.set_progress(current_title, current_status, current_progress)
		return

	# Recherche du label d'UI si pas encore trouvé
	if not progress_label:
		progress_label = get_tree().root.find_child("ChunkProgressLabel", true, false)

	# Si tous les chunks sont construits
	if priority_1_chunks.is_empty() and priority_2_chunks.is_empty():
		return

	var current_fps: float = Engine.get_frames_per_second()
	
	# Régulation dynamique uniforme selon le FPS
	if current_fps > FPS_MAX_TARGET:
		dynamic_interval = maxf(MIN_INTERVAL, dynamic_interval - (ADAPT_STEP_ACCEL * delta * 60.0))
	elif current_fps < FPS_MIN_TARGET:
		dynamic_interval = minf(MAX_DYNAMIC_INTERVAL, dynamic_interval + (ADAPT_STEP_BRAKE * delta * 60.0))

	# P1 et P2 utilisent le même dynamisme adaptatif
	var target_interval: float = dynamic_interval

	build_timer += delta
	if build_timer >= target_interval:
		if current_fps < EMERGENCY_FPS_DROP:
			build_timer = target_interval * 0.5
			return
		
		build_timer = 0.0
		
		var chunk_to_build = null
		if not priority_1_chunks.is_empty():
			chunk_to_build = priority_1_chunks.pop_front()
		elif not priority_2_chunks.is_empty():
			chunk_to_build = priority_2_chunks.pop_front()
			
		if chunk_to_build:
			chunk_to_build.Rebuild() # Méthode C#
			built_chunks_count += 1
			_update_ui_progress()

func _update_ui_progress() -> void:
	var remaining: int = total_chunks - built_chunks_count
	chunks_progress_updated.emit(built_chunks_count, total_chunks, remaining)
	
	if progress_label:
		if remaining > 0:
			progress_label.text = "Chunks: %d / %d (Restants: %d)" % [built_chunks_count, total_chunks, remaining]
		else:
			progress_label.text = "Chunks: %d / %d (Complet)" % [built_chunks_count, total_chunks]


func _threaded_generate() -> void:
	var gen = LEVEL_GEN_CS.new()
	gen.Generate(self, Callable(self, "_on_gen_progress"), 1337)
	call_deferred("_on_voxels_ready")

func _on_gen_progress(title: String, status: String, percent: float) -> void:
	current_title = title
	current_status = status
	current_progress = percent

func _on_voxels_ready() -> void:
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
	
	var player_spawn := Vector3(center_x, spawn_y, center_z)
	
	for chunk in chunks:
		var cy: float = chunk.ChunkPos.y # Propriété C#
		if cy >= (spawn_y - 16) and cy <= (spawn_y + 64):
			priority_1_chunks.append(chunk)
		else:
			priority_2_chunks.append(chunk)
			
	var sort_by_dist = func(a, b) -> bool:
		return a.global_position.distance_squared_to(player_spawn) < b.global_position.distance_squared_to(player_spawn)
	
	priority_1_chunks.sort_custom(sort_by_dist)
	priority_2_chunks.sort_custom(sort_by_dist)
	
	# Générer immédiatement les FAST_INITIAL_CHUNKS premiers chunks en C#
	var fast_count: int = 0
	while fast_count < FAST_INITIAL_CHUNKS:
		var c = null
		if not priority_1_chunks.is_empty():
			c = priority_1_chunks.pop_front()
		elif not priority_2_chunks.is_empty():
			c = priority_2_chunks.pop_front()
		else:
			break
			
		c.Rebuild() # Méthode C#
		built_chunks_count += 1
		fast_count += 1
	
	_update_ui_progress()
	level_loaded.emit()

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
				chunk.InitChunk(self, c_pos, chunk_size, shared_material) # Init C#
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
		main_chunk.Rebuild() # Appel C#
	
	var lx: int = x % chunk_size
	var ly: int = y % chunk_size
	var lz: int = z % chunk_size
	
	if lx == 0:
		var c = get_chunk_at(cx - 1, cy, cz)
		if c: c.Rebuild()
	elif lx == chunk_size - 1:
		var c = get_chunk_at(cx + 1, cy, cz)
		if c: c.Rebuild()
		
	if ly == 0:
		var c = get_chunk_at(cx, cy - 1, cz)
		if c: c.Rebuild()
	elif ly == chunk_size - 1:
		var c = get_chunk_at(cx, cy + 1, cz)
		if c: c.Rebuild()
		
	if lz == 0:
		var c = get_chunk_at(cx, cy, cz - 1)
		if c: c.Rebuild()
	elif lz == chunk_size - 1:
		var c = get_chunk_at(cx, cy, cz + 1)
		if c: c.Rebuild()
