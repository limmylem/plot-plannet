class_name PartMeshes
extends RefCounted
## Joins many parts into one mesh. "join" is safe to run on another thread.

const FINISHES: Array[String] = ["matte", "gloss", "metal", "glass", "glow"]
const GRAINS: Array[String] = ["plain", "wood", "stone"]

static var _materials: Array[ShaderMaterial] = []


## Vertex data for these parts, measured from "origin": [solid ones, glass ones].
## A list is empty if there are no such parts.
static func join(parts: Array, origin: Vector3) -> Array[Array]:
	var result: Array[Array] = [[], []]
	for is_glass: bool in [false, true]:
		var points: PackedVector3Array = []
		var normals: PackedVector3Array = []
		var grain: PackedVector2Array = []
		var kinds: PackedVector2Array = []
		var colors: PackedColorArray = []
		for part: Dictionary in parts:
			if (part["finish"] == "glass") != is_glass:
				continue
			var shape: PartShape = PartShape.of(part)
			var turn: Basis = Basis(part["rot"])
			var count: int = shape.look.size()
			# Where walls share a corner, their sides are exactly level and would
			# flicker. So each is drawn a hair larger than the next, up to 1 mm.
			var extra: float = 0.0005 * (int(part.get("id", 0)) % 5)
			var stretch: Basis = Basis.from_scale(Vector3.ONE + Vector3.ONE * extra / Vector3(part["size"]))
			points.append_array(Transform3D(turn * stretch, part["pos"] - origin) * shape.look)
			normals.append_array(Transform3D(turn, Vector3.ZERO) * shape.look_normals)
			grain.append_array(shape.look_grain)
			if not shape.look_colors.is_empty():
				kinds.append_array(shape.look_kinds)
				colors.append_array(shape.look_colors)
				continue
			var kind: PackedVector2Array = []
			kind.resize(count)
			kind.fill(Vector2(
				GRAINS.find(Items.materials()[part["mat"]]["grain"]), FINISHES.find(part["finish"])
			))
			kinds.append_array(kind)
			var color: PackedColorArray = []
			color.resize(count)
			color.fill(Color.hex((int(part["color"]) << 8) | 0xFF).srgb_to_linear())
			colors.append_array(color)
		if points.is_empty():
			continue
		var arrays: Array = []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = grain
		arrays[Mesh.ARRAY_TEX_UV2] = kinds
		arrays[Mesh.ARRAY_COLOR] = colors
		result[int(is_glass)] = arrays
	return result


static func to_mesh(joined: Array[Array]) -> ArrayMesh:
	if _materials.is_empty():
		for path: String in ["res://assets/shaders/parts.gdshader", "res://assets/shaders/glass.gdshader"]:
			var material: ShaderMaterial = ShaderMaterial.new()
			material.shader = load(path)
			_materials.append(material)
	var mesh: ArrayMesh = ArrayMesh.new()
	for i: int in 2:
		if not joined[i].is_empty():
			mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, joined[i])
			mesh.surface_set_material(mesh.get_surface_count() - 1, _materials[i])
	return mesh
