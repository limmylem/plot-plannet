class_name RemotePlayer
extends Node3D
## Shows another player: a simple figure with their name and what they hold.
## It glides between the positions that arrive a few times a second.

const DATA_PATH: String = "res://data/player_look.json"
## Further than this in one step is a jump to a new place, not a walk.
const SNAP_DISTANCE_M: float = 6.0

var player_name: String = ""
var color_index: int = 0
var is_crouched: bool = false
## The seat they sit in, or 0.
var seat: int = 0
var world: GameWorld

var _look: Dictionary
var _to: Vector3
var _to_yaw: float = 0.0
var _pitch: float = 0.0
var _held_id: String = ""
var _body: MeshInstance3D = MeshInstance3D.new()
var _head: Node3D = Node3D.new()
var _held: MeshInstance3D = MeshInstance3D.new()
var _light: OmniLight3D = OmniLight3D.new()
## The bag on their back, or "".
var worn_id: String = ""
var _worn: MeshInstance3D = MeshInstance3D.new()


func _ready() -> void:
	# After everything that moves, so that they stay exactly in their seat.
	process_priority = 10
	_look = DataFile.load_dict(DATA_PATH)
	var shirts: Array = _look["shirt_colors"]
	var parts: Array = _look["body"].duplicate(true)
	for part: Dictionary in parts:
		if part["color"] == "shirt":
			part["color"] = shirts[color_index % shirts.size()]
	_body.mesh = ShapeMeshes.build(parts)
	add_child(_body)
	_head.position = DataFile.to_vector3(_look["head_at"])
	add_child(_head)
	var face: MeshInstance3D = MeshInstance3D.new()
	face.mesh = ShapeMeshes.build(_look["head"])
	_head.add_child(face)
	_held.position = DataFile.to_vector3(_look["hand_at"])
	_held.rotation = Vector3(-0.9, 0.0, 0.0)
	add_child(_held)
	_worn.position = DataFile.to_vector3(ItemDesign.rules()["items"]["worn_on_back"])
	add_child(_worn)
	_light.position = _held.position + Vector3(0.0, 0.4, -0.3)
	_light.hide()
	add_child(_light)
	var tag: Label3D = Label3D.new()
	tag.text = player_name
	tag.position = Vector3.UP * float(_look["name_height_m"])
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.font_size = 48
	tag.pixel_size = 0.005
	tag.outline_size = 12
	add_child(tag)


func _process(delta: float) -> void:
	var share: float = 1.0 - exp(-15.0 * delta)
	var place: Transform3D = Transform3D.IDENTITY
	if seat > 0:
		place = world.builds.loose.seat_of(seat)
	if place != Transform3D.IDENTITY:
		position = Player.feet_in(place)
		_to = position
	else:
		position = position.lerp(_to, share)
	rotation.y = lerp_angle(rotation.y, _to_yaw, share)
	_head.rotation.x = lerp_angle(_head.rotation.x, _pitch, share)
	scale.y = lerpf(scale.y, float(_look["crouch_scale"]) if is_crouched else 1.0, share)


func show_at(at: Vector3, yaw: float, pitch: float, crouched: bool, held_id: String) -> void:
	if _to.distance_to(at) > SNAP_DISTANCE_M or _to == Vector3.ZERO:
		position = at
	_to = at
	_to_yaw = yaw
	_pitch = pitch
	is_crouched = crouched
	# News about a new design can come a moment after this.
	if held_id != _held_id and (held_id.is_empty() or Items.exists(held_id)):
		_held_id = held_id
		_held.mesh = null if held_id.is_empty() else Drops.mesh_for(held_id)
		PlayerTools.set_light(_light, held_id)


## Shows this bag on their back, or none.
func set_worn(id: String) -> void:
	worn_id = id
	_worn.mesh = DesignLook.worn_mesh(id) if Items.is_design(id) else null
