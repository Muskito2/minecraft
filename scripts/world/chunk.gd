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
	
	# --- ACTIVATION DE LA TRANSPARENCE POUR LES FEUILLES ---
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	mat.alpha_scissor_threshold = 0.5
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED # Affiche les deux côtés des faces à travers les trous
	mat.vertex_color_use_as_albedo = true        # Prend en compte l'ombrage par sommet (light)
	
	material_override = mat

func rebuild() -> void:
	# 1. Vérification rapide pour éviter de traiter les chunks 100% vides (ciel)
	var has_blocks := false
	for x in range(chunk_size):
		for y in range(chunk_size):
			for z in range(chunk_size):
				if level.get_tile(chunk_pos.x + x, chunk_pos.y + y, chunk_pos.z + z) != Tile.AIR:
					has_blocks = true
					break
			if has_blocks: break
		if has_blocks: break

	if not has_blocks:
		mesh = null
		_update_collision(null)
		return

	# 2. Construction du maillage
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
					var neighbor_id: int = level.get_tile(neighbor.x, neighbor.y, neighbor.z)
					
					# Si le voisin n'est pas opaque (ex: AIR, WATER ou LEAVES d'un autre type), on affiche la face
					var should_draw_face := false
					if not Tile.is_opaque(neighbor_id):
						# Évite d'afficher les faces internes entre deux blocs de feuilles identiques
						if id == Tile.LEAVES and neighbor_id == Tile.LEAVES:
							should_draw_face = false
						else:
							should_draw_face = true
					
					if should_draw_face:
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
		_update_collision(mesh)
	else:
		mesh = null
		_update_collision(null)

func _update_collision(new_mesh: ArrayMesh) -> void:
	var col_shape: CollisionShape3D = find_child("CollisionShape3D", true, false)
	
	if new_mesh == null:
		if col_shape:
			col_shape.shape = null
		return

	if col_shape:
		col_shape.shape = new_mesh.create_trimesh_shape()
	else:
		create_trimesh_collision()
