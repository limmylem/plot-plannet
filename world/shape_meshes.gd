class_name ShapeMeshes
extends RefCounted
## Builds low-poly models from the lists of shapes in the data files.

const NEAR_SIDES: int = 10
const FAR_SIDES: int = 4


## "near" trees have full detail; the others are for trees far away.
static func build_tree(tree: Dictionary, near: bool) -> ArrayMesh:
	var surface: SurfaceTool = _start()
	var trunk: Dictionary = tree["trunk"]
	var radius: float = trunk["radius"]
	surface.set_color(Color.html(trunk["color"]).srgb_to_linear())
	_add_tapered(
		surface, Transform3D.IDENTITY, radius, radius * 0.7, trunk["height"],
		NEAR_SIDES if near else FAR_SIDES
	)
	_add_parts(surface, tree["leaves"], near)
	return _finish(surface)


## Builds a model from a list of shapes.
static func build(parts: Array) -> ArrayMesh:
	var surface: SurfaceTool = _start()
	_add_parts(surface, parts, true)
	return _finish(surface)


static func triangle_count(mesh: ArrayMesh) -> int:
	return mesh.surface_get_array_len(0) / 3


static func _start() -> SurfaceTool:
	var surface: SurfaceTool = SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	surface.set_smooth_group(-1)
	return surface


static func _finish(surface: SurfaceTool) -> ArrayMesh:
	surface.generate_normals()
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 1.0
	surface.set_material(material)
	return surface.commit()


static func _add_parts(surface: SurfaceTool, parts: Array, near: bool) -> void:
	var sides: int = NEAR_SIDES if near else FAR_SIDES
	for part: Dictionary in parts:
		surface.set_color(Color.html(part["color"]).srgb_to_linear())
		var tilt: Vector3 = DataFile.to_vector3(part.get("tilt", [0, 0, 0])) * (PI / 180.0)
		var basis: Basis = Basis.from_euler(tilt) * Basis.from_scale(DataFile.to_vector3(part["size"]))
		var at: Transform3D = Transform3D(basis, DataFile.to_vector3(part["at"]))
		var bottom: Transform3D = at.translated_local(Vector3.DOWN * 0.5)
		match part["shape"]:
			"ball":
				_add_ball(surface, at, sides, 5 if near else 3)
			"cone":
				_add_tapered(surface, bottom, 0.5, 0.0, 1.0, sides)
			"cylinder":
				_add_tapered(surface, bottom, 0.5, 0.5, 1.0, sides)
				_add_lid(surface, bottom.translated_local(Vector3.UP), 0.5, sides)
			"box":
				# Four sides turned an eighth of the way round make a square.
				var square: Transform3D = bottom * Transform3D(Basis(Vector3.UP, PI / 4.0), Vector3.ZERO)
				_add_tapered(surface, square, sqrt(0.5), sqrt(0.5), 1.0, 4)
				_add_lid(surface, square.translated_local(Vector3.UP), sqrt(0.5), 4)
				_add_lid(surface, square * Transform3D(Basis(Vector3.RIGHT, PI), Vector3.ZERO), sqrt(0.5), 4)


static func _add_lid(surface: SurfaceTool, at: Transform3D, radius: float, sides: int) -> void:
	for i: int in sides:
		_add_triangle(surface, at, _around(i, sides) * radius, _around(i + 1, sides) * radius, Vector3.ZERO)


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
