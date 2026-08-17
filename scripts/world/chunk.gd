class_name Chunk
extends MeshInstance3D

var level: Level
var chunk_pos: Vector3i
var chunk_size: int = 16

# Définition des 6 faces (sens horaire pour Godot)
const FACES = [
	# HAUT (Y+)
	{
		"dir": Vector3i(0, 1, 0),
		"v": [Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3(1, 1, 1), Vector3(0, 1, 1)],
		"light": 1.0
	},
	# BAS (Y-)
	{
		"dir": Vector3i(0, -1, 0),
		"v": [Vector3(0, 0, 1), Vector3(1, 0, 1), Vector3(1, 0, 0), Vector3(0, 0, 0)],
		"light": 0.5
	},
	# NORD (Z-)
	{
		"dir": Vector3i(0, 0, -1),
		"v": [Vector3(1, 1, 0), Vector3(0, 1, 0), Vector3(0, 0, 0), Vector3(1, 0, 0)],
		"light": 0.8
	},
	# SUD (Z+)
	{
		"dir": Vector3i(0, 0, 1),
		"v": [Vector3(0, 1, 1), Vector3(1, 1, 1), Vector3(1, 0, 1), Vector3(0, 0, 1)],
		"light": 0.8
	},
	# OUEST (X-)
	{
		"dir": Vector3i(-1, 0, 0),
		"v": [Vector3(0, 1, 0), Vector3(0, 1, 1), Vector3(0, 0, 1), Vector3(0, 0, 0)],
		"light": 0.6
	},
	# EST (X+)
	{
		"dir": Vector3i(1, 0, 0),
		"v": [Vector3(1, 1, 1), Vector3(1, 1, 0), Vector3(1, 0, 0), Vector3(1, 0, 1)],
		"light": 0.6
	}
]

func init_chunk(p_level: Level, p_pos: Vector3i, p_size: int) -> void:
	level = p_level
	chunk_pos = p_pos
	chunk_size = p_size
	position = Vector3(p_pos)
	
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load("res://assets/textures/terrain.png")
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material_override = mat

func rebuild() -> void:
	# 1. Supprimer l'ancienne géométrie de collision
	for child in get_children():
		if child is StaticBody3D:
			child.free()

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	
	var uv_size: float = 1.0 / 16.0
	var has_geometry := false
	
	for x in range(chunk_size):
		for y in range(chunk_size):
			for z in range(chunk_size):
				var wx: int = chunk_pos.x + x
				var wy: int = chunk_pos.y + y
				var wz: int = chunk_pos.z + z
				var id: int = level.get_tile(wx, wy, wz)
				if id == Tile.AIR:
					continue
				
				var pos := Vector3(x, y, z)
				for f in FACES:
					var neighbor: Vector3i = Vector3i(wx, wy, wz) + f["dir"]
					if not level.is_solid(neighbor.x, neighbor.y, neighbor.z):
						has_geometry = true
						var tex_idx: int = Tile.get_texture_index(id, f["dir"].y)
						var u0: float = float(tex_idx % 16) * uv_size
						var v0: float = float(tex_idx / 16) * uv_size
						var u1: float = u0 + uv_size
						var v1: float = v0 + uv_size
						
						var l: float = f["light"]
						var c := Color(l, l, l, 1.0)
						
						var v_tl: Vector3 = pos + f["v"][0]
						var v_tr: Vector3 = pos + f["v"][1]
						var v_br: Vector3 = pos + f["v"][2]
						var v_bl: Vector3 = pos + f["v"][3]
						
						# Triangle 1 (TL -> TR -> BR)
						st.set_color(c); st.set_uv(Vector2(u0, v0)); st.add_vertex(v_tl)
						st.set_color(c); st.set_uv(Vector2(u1, v0)); st.add_vertex(v_tr)
						st.set_color(c); st.set_uv(Vector2(u1, v1)); st.add_vertex(v_br)
						
						# Triangle 2 (TL -> BR -> BL)
						st.set_color(c); st.set_uv(Vector2(u0, v0)); st.add_vertex(v_tl)
						st.set_color(c); st.set_uv(Vector2(u1, v1)); st.add_vertex(v_br)
						st.set_color(c); st.set_uv(Vector2(u0, v1)); st.add_vertex(v_bl)
						
	if has_geometry:
		mesh = st.commit()
		create_trimesh_collision()
	else:
		mesh = null
