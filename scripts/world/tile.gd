class_name Tile
extends RefCounted

const AIR: int = 0
const ROCK: int = 1
const GRASS: int = 2
const DIRT: int = 3
const STONE: int = 4
const WOOD: int = 5
const BUSH: int = 6
const BEDROCK: int = 7
const WATER: int = 8
const CALM_WATER: int = 9
const LAVA: int = 10
const CALM_LAVA: int = 11
const SAND: int = 12
const GRAVEL: int = 13
const LOG: int = 17
const LEAVES: int = 18

static func is_solid(id: int) -> bool:
	return id != AIR and id != WATER and id != CALM_WATER

static func is_opaque(id: int) -> bool:
	return id != AIR and id != WATER and id != CALM_WATER and id != LEAVES

static func get_texture_index(id: int, face_y: int) -> int:
	match id:
		ROCK, STONE:
			return 1
		GRASS:
			if face_y > 0:
				return 0   # Dessus (herbe)
			elif face_y < 0:
				return 2   # Dessous (terre)
			else:
				return 3   # Côtés (terre + bord herbe)
		DIRT:
			return 2
		WOOD:
			return 4
		BEDROCK:
			return 17
		WATER, CALM_WATER:
			return 14
		SAND:
			return 18
		GRAVEL:
			return 19
		LOG:
			if face_y != 0:
				return 21  # Haut/Bas de la bûche
			return 20      # Écorce sur les côtés
		LEAVES:
			return 22
		_:
			return 1
