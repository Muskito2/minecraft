class_name Level
extends Node3D

@export var width: int = 128
@export var height: int = 64
@export var depth: int = 128

var blocks: PackedByteArray = PackedByteArray()
var chunks: Array[Chunk] = []

func _ready() -> void:
	blocks.resize(width * height * depth)
	blocks.fill(Tile.AIR)
	
	var gen := LevelGen.new()
	gen.generate(self)
	_build_chunks()

func get_tile(x: int, y: int, z: int) -> int:
	if x < 0 or y < 0 or z < 0 or x >= width or y >= height or z >= depth:
		return Tile.AIR
	return blocks[(y * depth + z) * width + x]

func set_tile(x: int, y: int, z: int, id: int) -> void:
	if x < 0 or y < 0 or z < 0 or x >= width or y >= height or z >= depth:
		return
	blocks[(y * depth + z) * width + x] = id

func is_solid(x: int, y: int, z: int) -> bool:
	return Tile.is_solid(get_tile(x, y, z))

func _build_chunks() -> void:
	for cx in range(0, width, 16):
		for cy in range(0, height, 16):
			for cz in range(0, depth, 16):
				var chunk := Chunk.new()
				chunk.init_chunk(self, Vector3i(cx, cy, cz), 16)
				add_child(chunk)
				chunks.append(chunk)
				chunk.rebuild()
