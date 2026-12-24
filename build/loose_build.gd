class_name LooseBuild
extends RigidBody3D
## One section that fell, or one piece of something that runs. Its parts keep
## their places in it.

## The collider of a wheel is this much smaller, because the wheel's own spring
## keeps it off the ground.
const WHEEL_SHARE: float = 0.65

var parts: Array = []
var is_running: bool = false

var _pivot: Vector3
## What shows it. Things that move along with it on the screen belong in here.
var model: MeshInstance3D = MeshInstance3D.new()
# Where it was after the last two physics steps. The screen shows it in between,
# because screens and physics are rarely exactly in step.
var _steps: Array[Transform3D] = []
var _shown: Transform3D


func setup(section: Dictionary) -> void:
	parts = section["parts"]
	is_running = section.has("rig")
	for part: Dictionary in parts:
		_pivot += Vector3(part["pos"]) / parts.size()
	var total: float = 0.0
	var balance: Vector3 = Vector3.ZERO
	for part: Dictionary in parts:
		total += Parts.mass_of(part)
		balance += (Vector3(part["pos"]) - _pivot) * Parts.mass_of(part)
		var collider: CollisionShape3D = CollisionShape3D.new()
		collider.shape = PartShape.of(part).hull()
		collider.transform = Transform3D(Basis(part["rot"]), part["pos"] - _pivot)
		if Parts.is_device(part) and Device.info_of(part["mat"])["kind"] == "wheel":
			var small: BoxShape3D = BoxShape3D.new()
			small.size = Vector3(part["size"]) * Vector3(WHEEL_SHARE, 1.0, WHEEL_SHARE)
			collider.shape = small
		add_child(collider)
	mass = maxf(total, 0.1)
	center_of_mass_mode = RigidBody3D.CENTER_OF_MASS_MODE_CUSTOM
	center_of_mass = balance / maxf(total, 0.001)
	collision_layer = 1 | Builds.LOOSE_LAYER
	collision_mask = 1 if is_running else 1 | Player.LAYER
	continuous_cd = true
	linear_damp = 0.1
	angular_damp = 0.6
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	# What runs has doors, lamps and wheels that MachineView shows by themselves.
	var joined: Array = parts
	if is_running:
		joined = parts.filter(func(part: Dictionary) -> bool: return not Parts.is_live(part))
	model.mesh = PartMeshes.to_mesh(PartMeshes.join(joined, _pivot))
	Pictures.add_to(model.mesh, parts, Transform3D(Basis.IDENTITY, -_pivot))
	model.visibility_range_end = Parts.rules()["shown_m"]
	add_child(model)
	show_at(section["move"])


## The part with this collision shape.
func part_at(shape: int) -> Dictionary:
	return parts[shape] if shape < parts.size() else {}


## The point in the built parts that this body turns around.
func pivot() -> Vector3:
	return _pivot


func show_at(move: Transform3D) -> void:
	transform = move * Transform3D(Basis.IDENTITY, _pivot)
	_steps.clear()


## Remembers where this physics step put it.
func note_step() -> void:
	if _steps.size() > 1 and _steps[1].is_equal_approx(_steps[0]) and _steps[1].is_equal_approx(transform):
		return
	_steps.append(transform)
	if _steps.size() > 2:
		_steps.pop_front()


## Shows it this far between the last two physics steps.
func show_between(share: float) -> void:
	if _steps.size() < 2:
		model.transform = Transform3D.IDENTITY
		return
	_shown = _steps[0].interpolate_with(_steps[1], share)
	model.transform = transform.affine_inverse() * _shown


## The same as move_now, but for where it's on the screen.
func shown_now() -> Transform3D:
	if _steps.size() < 2:
		return move_now()
	return _shown.orthonormalized() * Transform3D(Basis.IDENTITY, -_pivot)


## How the parts have moved since they were built.
func move_now() -> Transform3D:
	return transform.orthonormalized() * Transform3D(Basis.IDENTITY, -_pivot)
