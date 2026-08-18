class_name FPSCounter
extends CanvasLayer

@onready var label: Label = $Label
@onready var chunk_progress_label: Label = $ChunkProgressLabel
@onready var uv_info_label: Label = $TexturePreview/UVInfoLabel
@onready var leaves_icon: TextureRect = $TexturePreview/LeavesIcon

func _ready() -> void:
	_setup_leaves_preview()

func _process(_delta: float) -> void:
	var fps: int = int(Engine.get_frames_per_second())
	label.text = "%d fps" % fps

func _setup_leaves_preview() -> void:
	var tex_idx: int = Tile.get_texture_index(Tile.LEAVES, 0) # Index 22
	var uv_step: float = 1.0 / 16.0
	
	var col: int = tex_idx % 16 # Colonne 6
	var row: int = tex_idx / 16 # Ligne 1
	
	var u0: float = float(col) * uv_step
	var v0: float = float(row) * uv_step
	var u1: float = u0 + uv_step
	var v1: float = v0 + uv_step
	
	# Mise à jour du découpage de l'AtlasTexture
	var atlas_tex: AtlasTexture = leaves_icon.texture as AtlasTexture
	if atlas_tex:
		atlas_tex.region = Rect2(col * 16, row * 16, 16, 16)
	
	# Affichage des coordonnées UV réelles envoyées au shader / SurfaceTool
	uv_info_label.text = "Tile.LEAVES (Idx: %d)\nUV0: (%.4f, %.4f)\nUV1: (%.4f, %.4f)" % [
		tex_idx,
		u0, v0,
		u1, v1
	]
