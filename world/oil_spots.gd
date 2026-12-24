class_name OilSpots
extends Node3D
## Dark puddles where oil comes up. An oil pump works on top of one.

const REACH_CHUNKS: int = 4

var _gen: WorldGen
var _center: Vector2i = Vector2i.MAX
var _shown: Dictionary[Vector2i, Array] = {}
var _mesh: ArrayMesh


func setup(gen: WorldGen) -> void:
	_gen = gen
	var settings: Dictionary = gen.landmarks["oil_spots"]
	var wide: float = float(settings["radius_m"]) * 2.0
	_mesh = ShapeMeshes.build([
		{"shape": "ball", "size": [wide, 0.24, wide * 0.8], "at": [0, 0.02, 0], "color": settings["color"]},
		{"shape": "ball", "size": [wide * 0.5, 0.2, wide * 0.5], "at": [wide * 0.4, 0.02, wide * 0.2], "color": settings["color"]},
		{"shape": "ball", "size": [0.5, 0.34, 0.5], "at": [-0.3, 0.06, 0.2], "color": "#2A2433"},
	])
	(_mesh.surface_get_material(0) as StandardMaterial3D).roughness = 0.15


func update_around(at: Vector3) -> void:
	var center: Vector2i = _gen.chunk_at(at)
	if center == _center:
		return
	_center = center
	for chunk: Vector2i in _shown.keys():
		if maxi(absi(chunk.x - center.x), absi(chunk.y - center.y)) > REACH_CHUNKS:
			for node: Node in _shown[chunk]:
				node.queue_free()
			_shown.erase(chunk)
	for x: int in range(-REACH_CHUNKS, REACH_CHUNKS + 1):
		for z: int in range(-REACH_CHUNKS, REACH_CHUNKS + 1):
			var chunk: Vector2i = center + Vector2i(x, z)
			if _shown.has(chunk):
				continue
			_shown[chunk] = []
			for spot: Vector3 in _gen.oil_in_chunk(chunk):
				var node: MeshInstance3D = MeshInstance3D.new()
				node.mesh = _mesh
				node.position = spot
				add_child(node)
				_shown[chunk].append(node)
