class_name ClassicPlayer
extends CharacterBody3D

@onready var camera: Camera3D = $Camera3D

var mouse_sensitivity: float = 0.002
var rot_x: float = 0.0
var rot_y: float = 0.0

# Constantes Minecraft Classic adaptées à la seconde (20 ticks/sec)
const JUMP_VELOCITY: float = 0.42 * 20.0       # ~8.4 m/s
const GRAVITY: float = 0.08 * (20.0 * 20.0)    # ~32.0 m/s²
const MOVE_SPEED: float = 0.26 * 20.0          # ~5.2 m/s

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rot_y -= event.relative.x * mouse_sensitivity
		rot_x = clampf(rot_x - event.relative.y * mouse_sensitivity, -PI / 2.0, PI / 2.0)
		rotation.y = rot_y
		camera.rotation.x = rot_x
	
	if event.is_action_pressed("ui_cancel"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED else Input.MOUSE_MODE_CAPTURED

func _physics_process(delta: float) -> void:
	# Appliquer la gravité continue
	if not is_on_floor():
		velocity.y -= GRAVITY * delta
	else:
		# Saut déclenché à l'appui initial
		if Input.is_action_just_pressed("jump"):
			velocity.y = JUMP_VELOCITY

	# Déplacement horizontal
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
