class_name LooseBuild
extends RigidBody3D
## One section that fell. Its parts keep their places in it.

var parts: Array = []

var _pivot: Vector3


func setup(section: Dictionary) -> void:
	parts = section["parts"]
	for part: Dictionary in parts:
		_pivot += Vector3(part["pos"]) / parts.size()
	var total: float = 0.0
	for part: Dictionary in parts:
		total += Parts.mass_of(part)
		var collider: CollisionShape3D = CollisionShape3D.new()
		collider.shape = PartShape.of(part).hull()
		collider.transform = Transform3D(Basis(part["rot"]), part["pos"] - _pivot)
		add_child(collider)
	mass = maxf(total, 0.1)
	collision_layer = 1 | Builds.LOOSE_LAYER
	collision_mask = 1
	continuous_cd = true
	linear_damp = 0.1
	angular_damp = 0.6
	freeze_mode = RigidBody3D.FREEZE_MODE_KINEMATIC
	freeze = true
	var model: MeshInstance3D = MeshInstance3D.new()
	model.mesh = PartMeshes.to_mesh(PartMeshes.join(parts, _pivot))
	model.visibility_range_end = Parts.rules()["shown_m"]
	add_child(model)
	show_at(section["move"])


## The part with this collision shape.
func part_at(shape: int) -> Dictionary:
	return parts[shape] if shape < parts.size() else {}


func show_at(move: Transform3D) -> void:
	transform = move * Transform3D(Basis.IDENTITY, _pivot)


## How the parts have moved since they were built.
func move_now() -> Transform3D:
	return transform.orthonormalized() * Transform3D(Basis.IDENTITY, -_pivot)
