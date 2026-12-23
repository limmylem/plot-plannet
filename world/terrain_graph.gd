class_name TerrainGraph
extends RefCounted
## Turns WorldGen's height and cave formulas into a graph that the terrain
## add-on can run quickly on its own threads.

var _graph: VoxelGraphFunction
var _x: int
var _y: int
var _z: int


static func build(gen: WorldGen) -> VoxelGeneratorGraph:
	return TerrainGraph.new()._build(gen)


func _build(gen: WorldGen) -> VoxelGeneratorGraph:
	var generator: VoxelGeneratorGraph = VoxelGeneratorGraph.new()
	_graph = generator.get_main_function()
	_graph.clear()
	_x = _node(VoxelGraphFunction.NODE_INPUT_X)
	_y = _node(VoxelGraphFunction.NODE_INPUT_Y)
	_z = _node(VoxelGraphFunction.NODE_INPUT_Z)

	var height: int = _build_height(gen)
	var caves: int = _build_caves(gen, height)
	var solid: int = _formula("max(y - h, 0.0 - c)", {"y": _y, "h": height, "c": caves})
	_graph.add_connection(solid, 0, _node(VoxelGraphFunction.NODE_OUTPUT_SDF), 0)

	var result: Dictionary = generator.compile()
	if not result.get("success", false):
		push_error("Terrain graph is broken: %s" % result)
	return generator


# Same steps as WorldGen.height_at.
func _build_height(gen: WorldGen) -> int:
	var shape: Dictionary = gen.planet["shape"]
	var center: int = _smoothstep(
		0.0, shape["center_radius_m"], _formula("sqrt(x * x + z * z)", {"x": _x, "z": _z})
	)
	var continent: int = _formula(
		"n + %s * (1.0 - c)",
		{"n": _noise_2d(gen, "continent"), "c": center},
		[shape["center_bias"]]
	)
	var land: int = _smoothstep(shape["land_from"], shape["land_to"], continent)
	var mountain_area: int = _smoothstep(
		shape["mountain_from"], shape["mountain_to"], _noise_2d(gen, "mountain_area")
	)
	var ground: int = _formula(
		"(hills * %s + %s) * land + %s",
		{"land": land, "hills": _noise_2d(gen, "hills")},
		[shape["hill_height_m"], shape["land_m"] - shape["ocean_floor_m"], shape["ocean_floor_m"]]
	)
	var mountains: int = _formula(
		"(ridges * 0.5 + 0.5) * %s * area * land",
		{"ridges": _noise_2d(gen, "ridges"), "area": mountain_area, "land": land},
		[shape["mountain_height_m"]]
	)
	var edge: int = _smoothstep(
		shape["edge_from_m"], gen.half_size, _formula("max(abs(x), abs(z))", {"x": _x, "z": _z})
	)
	return _formula(
		"(g + m) + (%s - (g + m)) * e",
		{"g": ground, "m": mountains, "e": edge},
		[shape["edge_floor_m"]]
	)


# Same steps as WorldGen.cave_distance.
func _build_caves(gen: WorldGen, height: int) -> int:
	var caves: Dictionary = gen.planet["caves"]
	var tunnel: int = _formula(
		"(sqrt(a * a + b * b) - %s) * %s",
		{"a": _noise_3d(gen, "cave_a"), "b": _noise_3d(gen, "cave_b")},
		[caves["tunnel_width"], caves["tunnel_scale_m"]]
	)
	var cavern: int = _formula(
		"max((%s - n) * %s, %s + y)",
		{"n": _noise_3d(gen, "cavern"), "y": _y},
		[caves["cavern_threshold"], caves["cavern_scale_m"], -caves["cavern_top_m"]]
	)
	var open: int = _smoothstep(caves["closed_below_height_m"], caves["open_above_height_m"], height)
	return _formula(
		"max(min(t, v), %s - y) + (1.0 - o) * 100.0",
		{"t": tunnel, "v": cavern, "y": _y, "o": open},
		[caves["floor_m"]]
	)


func _node(type: VoxelGraphFunction.NodeTypeID) -> int:
	return _graph.create_node(type, Vector2.ZERO)


# "numbers" fills in each %s. The formula reader has no negative numbers, so
# those are written as a subtraction. It also misreads a name followed by an
# operator and a bracket, such as "a - (b)", so put brackets first.
func _formula(text: String, inputs: Dictionary, numbers: Array = []) -> int:
	var written: Array[String] = []
	for number: float in numbers:
		written.append("%f" % number if number >= 0.0 else "(0.0 - %f)" % -number)
	text = text % written
	var node: int = _node(VoxelGraphFunction.NODE_EXPRESSION)
	var names: PackedStringArray = PackedStringArray(inputs.keys())
	_graph.set_node_param(node, 0, text)
	_graph.set_expression_node_inputs(node, names)
	for i: int in names.size():
		_graph.add_connection(inputs[names[i]], 0, node, i)
	return node


func _smoothstep(from: float, to: float, input: int) -> int:
	var node: int = _node(VoxelGraphFunction.NODE_SMOOTHSTEP)
	_graph.set_node_param_by_name(node, "edge0", from)
	_graph.set_node_param_by_name(node, "edge1", to)
	_graph.add_connection(input, 0, node, 0)
	return node


func _noise_2d(gen: WorldGen, id: String) -> int:
	var node: int = _node(VoxelGraphFunction.NODE_FAST_NOISE_2D)
	_graph.set_node_param(node, 0, gen.noise[id])
	_graph.add_connection(_x, 0, node, 0)
	_graph.add_connection(_z, 0, node, 1)
	return node


func _noise_3d(gen: WorldGen, id: String) -> int:
	var node: int = _node(VoxelGraphFunction.NODE_FAST_NOISE_3D)
	_graph.set_node_param(node, 0, gen.noise[id])
	_graph.add_connection(_x, 0, node, 0)
	_graph.add_connection(_y, 0, node, 1)
	_graph.add_connection(_z, 0, node, 2)
	return node
