class_name Level
extends Node3D

signal level_loaded

@export var width: int = 128
@export var height: int = 64
@export var depth: int = 128
@export var chunk_size: int = 16

var blocks: PackedByteArray
var chunks: Array = []
var load_thread: Thread

# Données partagées avec l'UI
var current_title: String = "Generating level"
var current_status: String = "Loading..."
var current_progress: float = 0.0
var is_loading: bool = true

func _ready() -> void:
	blocks.resize(width * height * depth)
	create_chunks()
	
	load_thread = Thread.new()
	load_thread.start(_threaded_generate)

func _process(_delta: float) -> void:
	if not is_loading:
		return
	
	var loading_screen: LoadingScreen = get_tree().root.find_child("LoadingScreen", true, false)
	if loading_screen:
		loading_screen.set_progress(current_title, current_status, current_progress)

func _threaded_generate() -> void:
	var gen := LevelGen.new()
	gen.generate(self, Callable(self, "_on_gen_progress"))
	
	_on_gen_progress("Building world", "Building chunks...", 80.0)
	
	call_deferred("_finalize_chunks")

func _on_gen_progress(title: String, status: String, percent: float) -> void:
	current_title = title
	current_status = status
	current_progress = percent

func _finalize_chunks() -> void:
	for i in range(chunks.size()):
		var chunk: Chunk = chunks[i]
		chunk.rebuild()
		current_progress = 80.0 + (float(i) / float(chunks.size())) * 20.0
	
	if load_thread.is_started():
		load_thread.wait_to_finish()
		
	is_loading = false
	level_loaded.emit()
	
	var loading_screen: LoadingScreen = get_tree().root.find_child("LoadingScreen", true, false)
	if loading_screen:
		loading_screen.visible = false
		
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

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
				var chunk := Chunk.new()
				var c_pos := Vector3i(cx * chunk_size, cy * chunk_size, cz * chunk_size)
				chunk.init_chunk(self, c_pos, chunk_size)
				add_child(chunk)
				chunks.append(chunk)

func get_chunk_at(cx: int, cy: int, cz: int) -> Chunk:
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
	
	var main_chunk := get_chunk_at(cx, cy, cz)
	if main_chunk:
		main_chunk.rebuild()
	
	var lx: int = x % chunk_size
	var ly: int = y % chunk_size
	var lz: int = z % chunk_size
	
	if lx == 0:
		var c := get_chunk_at(cx - 1, cy, cz)
		if c: c.rebuild()
	elif lx == chunk_size - 1:
		var c := get_chunk_at(cx + 1, cy, cz)
		if c: c.rebuild()
		
	if ly == 0:
		var c := get_chunk_at(cx, cy - 1, cz)
		if c: c.rebuild()
	elif ly == chunk_size - 1:
		var c := get_chunk_at(cx, cy + 1, cz)
		if c: c.rebuild()
		
	if lz == 0:
		var c := get_chunk_at(cx, cy, cz - 1)
		if c: c.rebuild()
	elif lz == chunk_size - 1:
		var c := get_chunk_at(cx, cy, cz + 1)
		if c: c.rebuild()
