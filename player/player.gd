class_name Player
extends CharacterBody3D
## First-person movement: walk, sprint, crouch, jump and swim.
## PlayerTools does the digging and gathering.

const DATA_PATH: String = "res://data/player.json"
## Players have a physics layer of their own, so that what runs isn't stopped by
## someone who stands on it.
const LAYER: int = 16

static var _seated_eye: float = 0.0

var world: GameWorld
## False until the world has loaded, and for players nobody is controlling.
var is_active: bool = false
## Lets a test walk the player without a keyboard: x is right, y is back.
var auto_move: Vector2 = Vector2.ZERO
var auto_jump: bool = false
## Only in build mode, on land where the player may build.
var is_flying: bool = false
var _down_seconds: float = 0.0
## The seat this player sits in, or 0. Set by the host.
var seat: int = 0
## How the player steers what they sit in: x is right, y is back.
var steering: Vector2 = Vector2.ZERO
var is_braking: bool = false
var _seat_yaw: float = 0.0

var tools: PlayerTools = PlayerTools.new()
## Looking up is above 0.
var pitch: float:
	get:
		return _camera.rotation.x
	set(value):
		_camera.rotation.x = value

var _data: Dictionary
var _gravity: float
var _jump_speed: float
var _stand_height: float
var _crouch_height: float
var _capsule: CapsuleShape3D = CapsuleShape3D.new()

@onready var _collider: CollisionShape3D = $Collider
@onready var _camera: Camera3D = $Camera


func _ready() -> void:
	_data = DataFile.load_dict(DATA_PATH)
	_gravity = _data["gravity"]
	_jump_speed = sqrt(2.0 * _gravity * float(_data["jump_height_m"]))
	_stand_height = _data["height_m"]
	_crouch_height = _data["crouch_height_m"]
	floor_max_angle = deg_to_rad(_data["max_slope_deg"])
	floor_snap_length = 0.4
	_camera.fov = _data["field_of_view"]
	_capsule.radius = _data["radius_m"]
	_collider.shape = _capsule
	_set_height(_stand_height)
	collision_layer = LAYER
	# After everything that moves, so that a seat never runs ahead of who's in it.
	process_priority = 10
	tools.player = self
	_camera.add_child(tools)


func _unhandled_input(event: InputEvent) -> void:
	if not is_active:
		return
	if event is InputEventMouseButton and event.is_pressed():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var turn: Vector2 = event.relative * deg_to_rad(_data["mouse_degrees_per_pixel"])
		rotate_y(-turn.x)
		_camera.rotation.x = clampf(_camera.rotation.x - turn.y, -PI * 0.49, PI * 0.49)


## Where someone's feet are if they sit in a seat at this place.
static func feet_in(place: Transform3D) -> Vector3:
	if _seated_eye == 0.0:
		var data: Dictionary = DataFile.load_dict(DATA_PATH)
		_seated_eye = float(data["crouch_height_m"]) - float(data["eye_below_top_m"])
	return place * Vector3(0.0, float(Parts.moving()["seat_eye_m"]), 0.0) + Vector3.DOWN * _seated_eye


## Sits down in this seat, or with 0 gets up and stands at this place.
func set_seat(id: int, stand_at: Vector3) -> void:
	seat = id
	velocity = Vector3.ZERO
	steering = Vector2.ZERO
	is_flying = false
	_collider.disabled = id > 0
	_set_height(_crouch_height if id > 0 else _stand_height)
	if id == 0:
		position = stand_at
		return
	if world.build_tools.is_on:
		world.build_tools.set_on(false)
	_seat_yaw = world.builds.loose.place_of(id).basis.get_euler().y
	rotation.y = _seat_yaw
	_camera.rotation.x = 0.0
	_follow_seat()


# The view turns along with the seat, but stays level.
func _follow_seat() -> void:
	var place: Transform3D = world.builds.loose.place_of(seat)
	if place == Transform3D.IDENTITY:
		return
	position = feet_in(place)
	var yaw: float = place.basis.get_euler().y
	rotation.y += angle_difference(_seat_yaw, yaw)
	_seat_yaw = yaw


func _process(_delta: float) -> void:
	if seat > 0:
		_follow_seat()


func _physics_process(delta: float) -> void:
	if is_active and seat > 0:
		steering = _raw_input()
		is_braking = _pressed("jump") or auto_jump
		if world.host != null:
			world.host.rigs.drive(GameWorld.LOCAL_PLAYER, -steering.y, steering.x, is_braking)
		return
	# Waiting for the ground to load is what stops players falling through it.
	if not is_active or not world.is_ground_ready(position):
		return
	_update_crouch()
	if is_flying:
		_fly(delta)
	elif is_swimming():
		_swim(delta)
	else:
		_walk(delta)
	var push: Vector3 = world.push_out(position)
	if push != Vector3.ZERO:
		velocity.x = push.x
		velocity.z = push.z
	move_and_slide()
	_stay_on_map()


func eye_position() -> Vector3:
	return global_transform * _camera.position


## How high the eyes are above the feet.
func eye_height(crouched: bool) -> float:
	var height: float = _crouch_height if crouched else _stand_height
	return height - float(_data["eye_below_top_m"])


func radius() -> float:
	return _capsule.radius


func is_swimming() -> bool:
	return world.gen.is_water(position + Vector3.UP * _capsule.height * 0.6)


## Points the player's view at a place in the world.
func look_toward(target: Vector3) -> void:
	var way: Vector3 = eye_position().direction_to(target)
	rotation.y = atan2(-way.x, -way.z)
	_camera.rotation.x = asin(clampf(way.y, -1.0, 1.0))


func _walk(delta: float) -> void:
	var speed: float = _data["walk_speed"]
	if is_crouched():
		speed = _data["crouch_speed"]
	elif _pressed("sprint"):
		speed = _data["sprint_speed"]
	var way: Vector3 = basis * _move_input()
	var grip: float = _data["acceleration" if is_on_floor() else "air_acceleration"]
	var level: Vector3 = Vector3(velocity.x, 0.0, velocity.z).move_toward(way * speed, grip * delta)
	velocity.x = level.x
	velocity.z = level.z
	if not is_on_floor():
		velocity.y -= _gravity * delta
	elif _pressed("jump") or auto_jump:
		velocity.y = _jump_speed


func _fly(delta: float) -> void:
	var way: Vector3 = basis * _move_input()
	# Ctrl is also used to copy and undo, so only holding it goes down.
	_down_seconds = _down_seconds + delta if _pressed("crouch") else 0.0
	way.y = float(_pressed("jump")) - float(_down_seconds > 0.3)
	var speed: float = _data["fly_speed"]
	var grip: float = _data["acceleration"]
	if world.state.is_creative and _pressed("sprint"):
		speed *= float(_data["creative_speed_up"])
		grip *= float(_data["creative_speed_up"])
	velocity = velocity.move_toward(way.limit_length() * speed, grip * delta)


func _swim(delta: float) -> void:
	var speed: float = _data["swim_speed"]
	var way: Vector3 = _camera.global_basis * _move_input()
	if _pressed("jump") or auto_jump:
		way.y += 1.0
	elif _pressed("crouch"):
		way.y -= 1.0
	elif way.is_zero_approx():
		way.y = 0.15  # Float up gently.
	velocity = velocity.move_toward(way.limit_length() * speed, _data["air_acceleration"] * delta)


func _move_input() -> Vector3:
	var input: Vector2 = _raw_input()
	return Vector3(input.x, 0.0, input.y).limit_length()


# Left to right and front to back, each from -1 to 1.
func _raw_input() -> Vector2:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		return auto_move
	return auto_move + Vector2(
		Input.get_axis("move_left", "move_right"), Input.get_axis("move_forward", "move_back")
	)


func _pressed(action: String) -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED and Input.is_action_pressed(action)


func is_crouched() -> bool:
	return _capsule.height < _stand_height - 0.01


func _update_crouch() -> void:
	if _pressed("crouch") and not is_flying and not is_swimming() and not world.build_tools.is_on:
		_set_height(_crouch_height)
	elif is_crouched():
		var room: Vector3 = Vector3.UP * (_stand_height - _crouch_height)
		if not test_move(global_transform, room):
			_set_height(_stand_height)


func _set_height(height: float) -> void:
	_capsule.height = height
	_collider.position.y = height / 2.0
	_camera.position.y = height - float(_data["eye_below_top_m"])


func _stay_on_map() -> void:
	var limit: float = world.gen.half_size - 2.0
	position.x = clampf(position.x, -limit, limit)
	position.z = clampf(position.z, -limit, limit)
