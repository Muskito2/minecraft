class_name ClassicPlayer
extends CharacterBody3D

@onready var camera: Camera3D = $Camera3D

var mouse_sensitivity: float = 0.002
var rot_x: float = 0.0
var rot_y: float = 0.0

const JUMP_VELOCITY: float = 0.42 * 20.0
const GRAVITY: float = 0.08 * (20.0 * 20.0)
const MOVE_SPEED: float = 0.26 * 20.0
const REACH_DISTANCE: float = 5.0

var selected_tile: int = Tile.STONE
var level: Level

func _ready() -> void:
	# Désactiver la physique et les inputs pendant la génération
	set_physics_process(false)
	set_process_unhandled_input(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	
	level = get_tree().root.find_child("Level", true, false)
	if level:
		level.level_loaded.connect(_on_level_loaded)

func _on_level_loaded() -> void:
	# Trouver la hauteur de surface au centre de la carte
	var spawn_x: int = level.width / 2
	var spawn_z: int = level.depth / 2
	var spawn_y: int = level.height - 1
	
	while spawn_y > 0 and not level.is_solid(spawn_x, spawn_y, spawn_z):
		spawn_y -= 1
	
	# Positionner le joueur sur la terre ferme
	global_position = Vector3(float(spawn_x) + 0.5, float(spawn_y) + 2.0, float(spawn_z) + 0.5)
	velocity = Vector3.ZERO
	
	# Réactiver le joueur et capturer la souris
	set_physics_process(true)
	set_process_unhandled_input(true)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rot_y -= event.relative.x * mouse_sensitivity
		rot_x = clampf(rot_x - event.relative.y * mouse_sensitivity, -PI / 2.0, PI / 2.0)
		rotation.y = rot_y
		camera.rotation.x = rot_x
	
	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED

	# Sélection rapide du bloc (Touches 1-5)
	if event is InputEventKey and event.pressed:
		match event.keycode:
			KEY_1: selected_tile = Tile.STONE
			KEY_2: selected_tile = Tile.DIRT
			KEY_3: selected_tile = Tile.WOOD
			KEY_4: selected_tile = Tile.SAND
			KEY_5: selected_tile = Tile.GRAVEL

	# Clic gauche (Détruire) / Clic droit (Poser)
	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_LEFT:
			break_block()
		elif event.button_index == MOUSE_BUTTON_RIGHT:
			place_block()

func _physics_process(delta: float) -> void:
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		if Input.is_action_just_pressed("jump"):
			velocity.y = JUMP_VELOCITY

	var forward: float = 0.0
	var strafe: float = 0.0
	
	if Input.is_action_pressed("move_forward"): forward += 1.0
	if Input.is_action_pressed("move_backward"): forward -= 1.0
	if Input.is_action_pressed("move_left"): strafe -= 1.0
	if Input.is_action_pressed("move_right"): strafe += 1.0
	
	var input_dir := Vector2(strafe, -forward).normalized()
	var wish_dir := (transform.basis * Vector3(input_dir.x, 0, input_dir.y)).normalized()
	
	var accel: float = 10.0 if is_on_floor() else 2.0
	velocity.x = move_toward(velocity.x, wish_dir.x * MOVE_SPEED, accel * MOVE_SPEED * delta)
	velocity.z = move_toward(velocity.z, wish_dir.z * MOVE_SPEED, accel * MOVE_SPEED * delta)
	
	move_and_slide()

func get_targeted_voxel() -> Dictionary:
	var space_state := get_world_3d().direct_space_state
	var origin := camera.global_position
	var end := origin - camera.global_transform.basis.z * REACH_DISTANCE
	
	var query := PhysicsRayQueryParameters3D.create(origin, end)
	var result := space_state.intersect_ray(query)
	return result

func break_block() -> void:
	var hit := get_targeted_voxel()
	if hit.is_empty() or not level:
		return
	
	# Point légèrement rentré à l'intérieur du bloc touché
	var target_pos: Vector3 = hit.position - hit.normal * 0.1
	var bx: int = int(floor(target_pos.x))
	var by: int = int(floor(target_pos.y))
	var bz: int = int(floor(target_pos.z))
	
	if level.get_tile(bx, by, bz) != Tile.BEDROCK:
		level.set_tile_and_update(bx, by, bz, Tile.AIR)

func place_block() -> void:
	var hit := get_targeted_voxel()
	if hit.is_empty() or not level:
		return
	
	# Point positionné sur la face adjacente extérieure
	var target_pos: Vector3 = hit.position + hit.normal * 0.1
	var bx: int = int(floor(target_pos.x))
	var by: int = int(floor(target_pos.y))
	var bz: int = int(floor(target_pos.z))
	
	# Empêcher de poser un bloc à l'intérieur du joueur (AABB check)
	var block_box := AABB(Vector3(bx, by, bz), Vector3.ONE)
	var player_box := AABB(global_position - Vector3(0.3, 0.0, 0.3), Vector3(0.6, 1.8, 0.6))
	if block_box.intersects(player_box):
		return
		
	level.set_tile_and_update(bx, by, bz, selected_tile)
