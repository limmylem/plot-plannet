class_name SiteView
extends Node3D
## Shows blueprints that are being built as ghosts, and the pictures on parts.

const GHOST: Color = Color(0.4, 0.75, 1.0, 0.3)

var _world: GameWorld
var _library: Library
var _ghosts: Dictionary[int, MeshInstance3D] = {}
## The parts that each ghost still shows.
var _shown: Dictionary[int, PackedInt32Array] = {}
var _paintings: Dictionary[int, MeshInstance3D] = {}
var _material: StandardMaterial3D = StandardMaterial3D.new()


func setup(world: GameWorld) -> void:
	_world = world
	_library = world.state.library
	_material.albedo_color = GHOST
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.emission_enabled = true
	_material.emission = Color(GHOST, 1.0) * 0.35
	_library.changed.connect(func(kind: String, key: Variant, _value: Variant) -> void:
		if kind == "site":
			_show_site(key))
	world.state.builds.changed.connect(_on_built)
	_on_built([], world.state.builds.parts.values())
	for number: int in _library.sites:
		_show_site(number)


## The site that's in view within this reach, or 0.
func site_in_view(eye: Vector3, way: Vector3, reach: float) -> int:
	var best: int = 0
	var nearest: float = INF
	for number: int in _library.sites:
		var site: Dictionary = _library.sites[number]
		var back: Transform3D = Transform3D(Basis(site["rot"]), site["pos"]).affine_inverse()
		var box: AABB = ItemDesign.box_of(_library.prints[site["print"]]["parts"])
		var from: Vector3 = back * eye
		var at: Variant = from if box.has_point(from) else box.intersects_segment(from, back * (eye + way * reach))
		if at != null and from.distance_to(at) < nearest:
			nearest = from.distance_to(at)
			best = number
	return best


func _show_site(number: int) -> void:
	if not _library.sites.has(number):
		if _ghosts.has(number):
			_ghosts[number].queue_free()
			_ghosts.erase(number)
			_shown.erase(number)
		return
	var site: Dictionary = _library.sites[number]
	if _shown.has(number) and _shown[number] == site["ids"]:
		return
	_shown[number] = site["ids"]
	if not _ghosts.has(number):
		_ghosts[number] = MeshInstance3D.new()
		_ghosts[number].material_override = _material
		_ghosts[number].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ghosts[number].transform = Transform3D(Basis(site["rot"]), site["pos"])
		add_child(_ghosts[number])
	var parts: Array = []
	for i: int in site["ids"].size():
		if site["ids"][i] == 0:
			parts.append(_library.prints[site["print"]]["parts"][i])
	_ghosts[number].mesh = PartMeshes.to_mesh(PartMeshes.join(parts, Vector3.ZERO))


func _on_built(removed: Array, added: Array) -> void:
	for part: Dictionary in removed:
		if _paintings.has(part["id"]):
			_paintings[part["id"]].queue_free()
			_paintings.erase(part["id"])
	for part: Dictionary in added:
		if Pictures.painted_in(part).is_empty():
			continue
		var node: MeshInstance3D = MeshInstance3D.new()
		var mesh: ArrayMesh = ArrayMesh.new()
		Pictures.add_to(mesh, [part], Transform3D(Basis.IDENTITY, -Vector3(part["pos"])))
		node.mesh = mesh
		node.position = part["pos"]
		node.visibility_range_end = ItemDesign.rules()["pictures"]["shown_m"]
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		_paintings[part["id"]] = node
