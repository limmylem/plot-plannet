class_name TreeMeshes
extends RefCounted
## Builds low-poly tree models from the shapes listed in data/trees_*.json.

const NEAR_SIDES: int = 10
const FAR_SIDES: int = 4


## "near" trees have full detail; the others are for trees far away.
static func build(tree: Dictionary, near: bool) -> ArrayMesh:
	var surface: SurfaceTool = SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_smooth_group(-1)
	var sides: int = NEAR_SIDES if near else FAR_SIDES
	var trunk: Dictionary = tree["trunk"]
	var radius: float = trunk["radius"]
	var height: float = trunk["height"]
	surface.set_color(Color.html(trunk["color"]).srgb_to_linear())
	_add_tapered(surface, Transform3D.IDENTITY, radius, radius * 0.7, height, sides)
	for part: Dictionary in tree["leaves"]:
		surface.set_color(Color.html(part["color"]).srgb_to_linear())
		var tilt: Vector3 = DataFile.to_vector3(part.get("tilt", [0, 0, 0])) * (PI / 180.0)
		var basis: Basis = Basis.from_euler(tilt) * Basis.from_scale(DataFile.to_vector3(part["size"]))
		var at: Transform3D = Transform3D(basis, DataFile.to_vector3(part["at"]))
		if part["shape"] == "cone":
			_add_tapered(surface, at.translated_local(Vector3.DOWN * 0.5), 0.5, 0.0, 1.0, sides)
		else:
			_add_ball(surface, at, sides, 5 if near else 3)
	surface.generate_normals()
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 1.0
	surface.set_material(material)
	return surface.commit()


static func triangle_count(mesh: ArrayMesh) -> int:
	return mesh.surface_get_array_len(0) / 3


static func _add_tapered(
	surface: SurfaceTool, at: Transform3D, bottom: float, top: float, height: float, sides: int
) -> void:
	for i: int in sides:
		var a: Vector3 = _around(i, sides)
		var b: Vector3 = _around(i + 1, sides)
		var peak: Vector3 = Vector3.UP * height
		_add_triangle(surface, at, a * bottom, b * bottom, a * top + peak)
		if top > 0.0:
			_add_triangle(surface, at, b * bottom, b * top + peak, a * top + peak)
		else:
			_add_triangle(surface, at, b * bottom, a * bottom, Vector3.ZERO)


static func _add_ball(surface: SurfaceTool, at: Transform3D, sides: int, rings: int) -> void:
	for ring: int in rings:
		var low: float = PI * ring / rings
		var high: float = PI * (ring + 1) / rings
		for i: int in sides:
			var a: Vector3 = _on_ball(_around(i, sides), low)
			var b: Vector3 = _on_ball(_around(i + 1, sides), low)
			var c: Vector3 = _on_ball(_around(i + 1, sides), high)
			var d: Vector3 = _on_ball(_around(i, sides), high)
			if ring > 0:
				_add_triangle(surface, at, a, b, c)
			if ring < rings - 1:
				_add_triangle(surface, at, a, c, d)


static func _on_ball(around: Vector3, angle: float) -> Vector3:
	return (around * sin(angle) + Vector3.DOWN * cos(angle)) * 0.5


static func _around(i: int, sides: int) -> Vector3:
	var angle: float = TAU * i / sides
	return Vector3(cos(angle), 0.0, sin(angle))


static func _add_triangle(
	surface: SurfaceTool, at: Transform3D, a: Vector3, b: Vector3, c: Vector3
) -> void:
	surface.add_vertex(at * a)
	surface.add_vertex(at * b)
	surface.add_vertex(at * c)
