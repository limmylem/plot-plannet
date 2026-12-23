extends GutTest

const SEEDS: Array[int] = [1, 2, 3, 42, 1234, 99999]
const POINTS: int = 2000


func _points(count: int, span: float) -> Array[Vector2]:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	var points: Array[Vector2] = []
	for i: int in count:
		points.append(Vector2(rng.randf_range(-span, span), rng.randf_range(-span, span)))
	return points


func _fingerprint(gen: WorldGen) -> int:
	var values: Array = [gen.find_start()]
	for point: Vector2 in _points(500, 4096.0):
		var column: WorldGen.Column = gen.column_at(point.x, point.y)
		values.append_array([column.height, column.biome])
		values.append(gen.cave_distance(Vector3(point.x, -30, point.y), column.height))
	for i: int in 5:
		var chunk: Vector2i = Vector2i(i * 9 - 20, i * 5 - 12)
		for plant: WorldGen.Plant in gen.plants_in_chunk(chunk):
			values.append_array([plant.id, plant.type, plant.transform, plant.amount])
		for vein: WorldGen.Vein in gen.veins_in_chunk(chunk):
			values.append_array([vein.material, vein.center, vein.radius])
	return hash(values)


func test_same_seed_gives_the_same_world() -> void:
	assert_eq(_fingerprint(WorldGen.new(42)), _fingerprint(WorldGen.new(42)))


func test_different_seeds_give_different_worlds() -> void:
	assert_ne(_fingerprint(WorldGen.new(42)), _fingerprint(WorldGen.new(43)))


func test_terrain_graph_matches_the_formulas() -> void:
	var gen: WorldGen = WorldGen.new(42)
	var graph: VoxelGeneratorGraph = TerrainGraph.build(gen)
	var buffer: VoxelBuffer = VoxelBuffer.new()
	buffer.create(16, 16, 16)
	buffer.set_channel_depth(VoxelBuffer.CHANNEL_SDF, VoxelBuffer.DEPTH_32_BIT)
	var near_surface: int = 0
	var worst: float = 0.0
	var wrong_side: int = 0
	for point: Vector2 in _points(60, 4000.0):
		var x: int = floori(point.x)
		var z: int = floori(point.y)
		for base: int in [-80, -40, floori(gen.height_at(x, z)) - 8]:
			var origin: Vector3i = Vector3i(x, base, z)
			graph.generate_block(buffer, origin, 0)
			for i: int in 150:
				var cell: Vector3i = Vector3i(i % 16, (i * 7) % 16, (i * 11) % 16)
				var at: Vector3i = origin + cell
				var height: float = gen.height_at(at.x, at.z)
				var wanted: float = maxf(at.y - height, -gen.cave_distance(Vector3(at), height))
				var got: float = buffer.get_voxel_f(
					cell.x, cell.y, cell.z, VoxelBuffer.CHANNEL_SDF
				)
				if absf(wanted) < 1.0:
					near_surface += 1
					worst = maxf(worst, absf(got - wanted))
				elif signf(wanted) != signf(got):
					wrong_side += 1
	assert_gt(near_surface, 500, "enough points near a surface to compare")
	assert_lt(worst, 0.02, "biggest difference in metres")
	assert_eq(wrong_side, 0, "points solid in one and empty in the other")


func test_every_biome_exists_and_none_takes_over() -> void:
	for world_seed: int in SEEDS:
		var gen: WorldGen = WorldGen.new(world_seed)
		var counts: PackedInt32Array = PackedInt32Array()
		counts.resize(gen.biomes.size())
		var land: int = 0
		for point: Vector2 in _points(POINTS, 3300.0):
			var column: WorldGen.Column = gen.column_at(point.x, point.y)
			if column.height > gen.sea_level:
				counts[column.biome] += 1
				land += 1
		var report: String = "seed %d: land %d%%" % [world_seed, 100 * land / POINTS]
		for i: int in counts.size():
			report += ", %s %d%%" % [gen.biome_id(i), 100 * counts[i] / land]
		gut.p(report)
		assert_gt(land, POINTS / 3, "enough land for seed %d" % world_seed)
		for i: int in counts.size():
			assert_gt(counts[i], 0, "%s, seed %d" % [gen.biome_id(i), world_seed])
			assert_lt(counts[i], land / 2, "%s, seed %d" % [gen.biome_id(i), world_seed])


func test_start_is_dry_meadow_near_the_middle() -> void:
	for world_seed: int in SEEDS:
		var gen: WorldGen = WorldGen.new(world_seed)
		var start: Vector3 = gen.find_start()
		assert_eq(gen.biome_id(gen.column_at(start.x, start.z).biome), "meadow")
		assert_gt(start.y, gen.sea_level)


func test_map_edge_is_deep_ocean() -> void:
	var gen: WorldGen = WorldGen.new(42)
	for i: int in range(-4096, 4097, 256):
		for point: Vector2 in [Vector2(i, 4096), Vector2(i, -4096), Vector2(4096, i), Vector2(-4096, i)]:
			assert_lt(gen.height_at(point.x, point.y), -40.0)


func test_there_are_caves_but_the_sea_never_leaks_in() -> void:
	var gen: WorldGen = WorldGen.new(42)
	var inside: int = 0
	for point: Vector2 in _points(POINTS, 3300.0):
		var height: float = gen.height_at(point.x, point.y)
		var is_cave: bool = gen.cave_distance(Vector3(point.x, height - 30.0, point.y), height) < 0.0
		if is_cave:
			inside += 1
			assert_gt(height, gen.sea_level)
	gut.p("%d of %d points are in a cave" % [inside, POINTS])
	assert_between(inside, POINTS / 200, POINTS / 5)


func test_plants_stand_on_dry_land_in_their_own_chunk() -> void:
	var gen: WorldGen = WorldGen.new(42)
	var counts: Dictionary[String, int] = {}
	for cx: int in range(-30, 30, 6):
		for cz: int in range(-30, 30, 6):
			var ids: Dictionary[int, bool] = {}
			for plant: WorldGen.Plant in gen.plants_in_chunk(Vector2i(cx, cz)):
				counts[plant.type] = counts.get(plant.type, 0) + 1
				ids[plant.id] = true
				var at: Vector3 = plant.transform.origin
				if gen.chunk_at(at) != Vector2i(cx, cz) or at.y < 0.0:
					fail_test("Misplaced %s at %s" % [plant.type, at])
				if not plant.is_tree and (plant.amount < 1 or plant.amount > 3):
					fail_test("%s gives %d" % [plant.type, plant.amount])
			assert_eq(ids.size(), gen.plants_in_chunk(Vector2i(cx, cz)).size(), "no id used twice")
	gut.p(counts)
	for type: String in gen.loose["types"]:
		assert_gt(counts.get(type, 0), 50, type)


func test_ore_veins_follow_the_plan() -> void:
	for world_seed: int in [42, 7]:
		var gen: WorldGen = WorldGen.new(world_seed)
		var counts: Dictionary[String, int] = {}
		for cx: int in range(-100, 100, 5):
			for cz: int in range(-100, 100, 5):
				for vein: WorldGen.Vein in gen.veins_in_chunk(Vector2i(cx, cz)):
					counts[vein.material] = counts.get(vein.material, 0) + 1
					var column: WorldGen.Column = gen.column_at(vein.center.x, vein.center.z)
					var depth: float = column.height - vein.center.y
					var biome: String = gen.biome_id(column.biome)
					if vein.material == "iron":
						assert_gte(depth, 14.9, "iron is below 15 m")
					if vein.material == "aluminium":
						assert_gte(depth, 29.9, "aluminium is below 30 m")
					if vein.material == "titanium":
						assert_gte(depth, 79.9, "titanium is below 80 m")
						assert_eq(biome, "mountains")
					if vein.material == "lithium":
						assert_true(biome in ["mountains", "desert"], biome)
		gut.p("seed %d: %s" % [world_seed, counts])
		for kind: Dictionary in gen.ores["veins"]:
			assert_true(Items.is_material(kind["material"]))
			assert_gt(counts.get(kind["material"], 0), 10, kind["material"])
