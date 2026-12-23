class_name WorldGen
extends RefCounted
## Decides what is where on a planet. Everything comes from the seed and the
## planet's data file, so the same seed always gives the same world.
## Safe to use from several threads at once.

const PLANET_PATH: String = "res://data/planet_verda.json"
const TREES_PATH: String = "res://data/trees_verda.json"


## What the world is like at one point on the map.
class Column:
	extends RefCounted
	var height: float
	var temperature: float
	var rainfall: float
	var biome: int


var world_seed: int
var planet: Dictionary
var trees: Dictionary
var noise: Dictionary[String, ZN_FastNoiseLite] = {}
var biomes: Array = []
var size: int
var half_size: float
var chunk_size: int
var sea_level: float
var bedrock: float

var _continent: ZN_FastNoiseLite
var _hills: ZN_FastNoiseLite
var _mountain_area: ZN_FastNoiseLite
var _ridges: ZN_FastNoiseLite
var _temperature: ZN_FastNoiseLite
var _rainfall: ZN_FastNoiseLite
var _cave_a: ZN_FastNoiseLite
var _cave_b: ZN_FastNoiseLite
var _cavern: ZN_FastNoiseLite

var _ocean_floor: float
var _land: float
var _land_from: float
var _land_to: float
var _center_bias: float
var _center_radius: float
var _hill_height: float
var _mountain_from: float
var _mountain_to: float
var _mountain_height: float
var _edge_from: float
var _edge_floor: float
# One entry per biome: lowest and highest height, temperature and rainfall.
var _limits: Array[PackedFloat32Array] = []


func _init(p_seed: int) -> void:
	world_seed = p_seed
	planet = DataFile.load_dict(PLANET_PATH)
	trees = DataFile.load_dict(TREES_PATH)
	size = planet["size_m"]
	half_size = size / 2.0
	chunk_size = planet["chunk_m"]
	sea_level = planet["sea_level_m"]
	bedrock = planet["bedrock_m"]
	biomes = planet["biomes"]

	for id: String in planet["noise"]:
		noise[id] = _make_noise(id, planet["noise"][id])
	_continent = noise["continent"]
	_hills = noise["hills"]
	_mountain_area = noise["mountain_area"]
	_ridges = noise["ridges"]
	_temperature = noise["temperature"]
	_rainfall = noise["rainfall"]
	_cave_a = noise["cave_a"]
	_cave_b = noise["cave_b"]
	_cavern = noise["cavern"]

	var shape: Dictionary = planet["shape"]
	_ocean_floor = shape["ocean_floor_m"]
	_land = shape["land_m"]
	_land_from = shape["land_from"]
	_land_to = shape["land_to"]
	_center_bias = shape["center_bias"]
	_center_radius = shape["center_radius_m"]
	_hill_height = shape["hill_height_m"]
	_mountain_from = shape["mountain_from"]
	_mountain_to = shape["mountain_to"]
	_mountain_height = shape["mountain_height_m"]
	_edge_from = shape["edge_from_m"]
	_edge_floor = shape["edge_floor_m"]

	for biome: Dictionary in biomes:
		_limits.append(PackedFloat32Array([
			biome.get("min_height_m", -INF), biome.get("max_height_m", INF),
			biome.get("min_temperature", -INF), biome.get("max_temperature", INF),
			biome.get("min_rainfall", -INF), biome.get("max_rainfall", INF),
		]))


## Height of the ground before any digging. TerrainGraph repeats this formula
## for the terrain add-on, and a test checks that the two agree.
func height_at(x: float, z: float) -> float:
	var center: float = 1.0 - smoothstep(0.0, _center_radius, sqrt(x * x + z * z))
	var land: float = smoothstep(
		_land_from, _land_to, _continent.get_noise_2d(x, z) + _center_bias * center
	)
	var mountain: float = land * smoothstep(
		_mountain_from, _mountain_to, _mountain_area.get_noise_2d(x, z)
	)
	var height: float = lerpf(_ocean_floor, _land, land)
	height += _hills.get_noise_2d(x, z) * _hill_height * land
	if mountain > 0.0:
		height += (_ridges.get_noise_2d(x, z) * 0.5 + 0.5) * _mountain_height * mountain
	var edge: float = smoothstep(_edge_from, half_size, maxf(absf(x), absf(z)))
	return lerpf(height, _edge_floor, edge)


func column_at(x: float, z: float) -> Column:
	var column: Column = Column.new()
	column.height = height_at(x, z)
	column.temperature = _temperature.get_noise_2d(x, z)
	column.rainfall = _rainfall.get_noise_2d(x, z)
	column.biome = _find_biome(column.height, column.temperature, column.rainfall)
	return column


func biome_id(index: int) -> String:
	return biomes[index]["id"]


## Distance to the nearest cave wall: below zero inside a cave.
func cave_distance(position: Vector3, ground_height: float) -> float:
	var caves: Dictionary = planet["caves"]
	var a: float = _cave_a.get_noise_3dv(position)
	var b: float = _cave_b.get_noise_3dv(position)
	var tunnel: float = (sqrt(a * a + b * b) - caves["tunnel_width"]) * caves["tunnel_scale_m"]
	var cavern: float = (caves["cavern_threshold"] - _cavern.get_noise_3dv(position))
	cavern = maxf(cavern * caves["cavern_scale_m"], position.y - caves["cavern_top_m"])
	var closed: float = 1.0 - smoothstep(
		caves["closed_below_height_m"], caves["open_above_height_m"], ground_height
	)
	return maxf(minf(tunnel, cavern), caves["floor_m"] - position.y) + closed * 100.0


func chunk_at(position: Vector3) -> Vector2i:
	return Vector2i(floori(position.x / chunk_size), floori(position.z / chunk_size))


func is_inside(x: float, z: float) -> bool:
	return absf(x) < half_size and absf(z) < half_size


## Sea, lakes dug below sea level next to it, and nothing inland.
func is_water(position: Vector3) -> bool:
	return position.y < sea_level and height_at(position.x, position.z) < sea_level


## Where each kind of tree stands in a chunk.
func trees_in_chunk(chunk: Vector2i) -> Dictionary[String, Array]:
	var result: Dictionary[String, Array] = {}
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([world_seed, "trees", chunk.x, chunk.y])
	var per_chunk: Dictionary = trees["per_chunk"]
	var most: float = _most_trees_per_chunk()
	var blend: float = planet["border_blend_m"] / 2.0
	for i: int in ceili(most):
		# Draw every random number first, so one tree never changes the next.
		var x: float = (chunk.x + rng.randf()) * chunk_size
		var z: float = (chunk.y + rng.randf()) * chunk_size
		var nudge: Vector2 = Vector2(rng.randf_range(-blend, blend), rng.randf_range(-blend, blend))
		var pick: float = rng.randf() * most
		var angle: float = rng.randf() * TAU
		var tree_scale: float = rng.randf_range(trees["scale_min"], trees["scale_max"])

		# Looking a few metres away mixes the trees where two biomes meet.
		var near: Column = column_at(x + nudge.x, z + nudge.y)
		var type: String = ""
		var choices: Dictionary = per_chunk.get(biome_id(near.biome), {})
		for choice: String in choices:
			pick -= choices[choice]
			if pick < 0.0:
				type = choice
				break
		if type.is_empty():
			continue
		var ground: float = height_at(x, z)
		if ground < sea_level + 0.5 or _slope_at(x, z, ground) > trees["max_slope"]:
			continue
		if cave_distance(Vector3(x, ground - 1.0, z), ground) < 2.0:
			continue
		var basis: Basis = Basis(Vector3.UP, angle).scaled(Vector3.ONE * tree_scale)
		if not result.has(type):
			result[type] = []
		result[type].append(Transform3D(basis, Vector3(x, ground - trees["sink_m"], z)))
	return result


## Middle of the nearest flat start-biome chunk to the centre of the map.
func find_start() -> Vector3:
	var start: Dictionary = planet["start"]
	var radius: int = start["search_radius_chunks"]
	for ring: int in radius + 1:
		for cx: int in range(-ring, ring + 1):
			for cz: int in range(-ring, ring + 1):
				if maxi(absi(cx), absi(cz)) == ring and _is_good_start(cx, cz, start):
					var x: float = (cx + 0.5) * chunk_size
					var z: float = (cz + 0.5) * chunk_size
					return Vector3(x, height_at(x, z), z)
	push_error("Seed %d has no good starting chunk" % world_seed)
	return Vector3(0, height_at(0, 0), 0)


func _is_good_start(cx: int, cz: int, start: Dictionary) -> bool:
	var lowest: float = INF
	var highest: float = -INF
	for ix: int in 3:
		for iz: int in 3:
			var x: float = (cx + ix / 2.0) * chunk_size
			var z: float = (cz + iz / 2.0) * chunk_size
			var column: Column = column_at(x, z)
			if biome_id(column.biome) != start["biome"]:
				return false
			lowest = minf(lowest, column.height)
			highest = maxf(highest, column.height)
			if cave_distance(Vector3(x, column.height, z), column.height) < 2.0:
				return false
	return highest - lowest <= start["max_slope_m"]


func _slope_at(x: float, z: float, ground: float) -> float:
	var dx: float = height_at(x + 1.0, z) - ground
	var dz: float = height_at(x, z + 1.0) - ground
	return sqrt(dx * dx + dz * dz)


func _most_trees_per_chunk() -> float:
	var most: float = 0.0
	for choices: Dictionary in trees["per_chunk"].values():
		var total: float = 0.0
		for count: float in choices.values():
			total += count
		most = maxf(most, total)
	return most


func _find_biome(height: float, temperature: float, rainfall: float) -> int:
	for i: int in _limits.size():
		var limit: PackedFloat32Array = _limits[i]
		if (
			height >= limit[0] and height < limit[1]
			and temperature >= limit[2] and temperature < limit[3]
			and rainfall >= limit[4] and rainfall < limit[5]
		):
			return i
	return _limits.size() - 1


func _make_noise(id: String, settings: Dictionary) -> ZN_FastNoiseLite:
	# The add-on's own noise. It can run Godot's too, but many times slower.
	var result: ZN_FastNoiseLite = ZN_FastNoiseLite.new()
	result.seed = hash([world_seed, id]) & 0x7fffffff
	result.noise_type = ZN_FastNoiseLite.TYPE_OPEN_SIMPLEX_2S
	result.period = settings["wavelength_m"]
	result.fractal_octaves = settings["octaves"]
	result.fractal_type = (
		ZN_FastNoiseLite.FRACTAL_RIDGED
		if settings.get("ridged", false)
		else ZN_FastNoiseLite.FRACTAL_FBM
	)
	return result
