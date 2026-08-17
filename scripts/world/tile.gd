class_name Tile
extends RefCounted

# Identifiants numériques des blocs
const AIR = 0
const ROCK = 1
const GRASS = 2
const DIRT = 3

# Mapping des index de textures (0 à 255) sur l'atlas terrain.png (grille 16x16)
# 0 = Dessus de l'herbe, 1 = Roche, 2 = Terre, 3 = Côté de l'herbe
static var textures := {
	ROCK: {"all": 1},
	DIRT: {"all": 2},
	GRASS: {"top": 0, "bottom": 2, "side": 3}
}

# Détermine si un bloc est solide (bloque la vue et les mouvements)
static func is_solid(id: int) -> bool:
	return id != AIR

# Renvoie l'index de texture de l'atlas en fonction de la face du cube
# face_dir_y correspond à la direction verticale de la normale (1 = UP, -1 = DOWN, 0 = CÔTÉS)
static func get_texture_index(id: int, face_dir_y: int) -> int:
	if not textures.has(id):
		return 0
	var tex_map: Dictionary = textures[id]
	if tex_map.has("all"):
		return tex_map["all"]
	if face_dir_y == 1 and tex_map.has("top"):
		return tex_map["top"]
	if face_dir_y == -1 and tex_map.has("bottom"):
		return tex_map["bottom"]
	return tex_map.get("side", 0)
