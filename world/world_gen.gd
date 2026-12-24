class_name WorldGen
extends RefCounted
## Decides what is where on a planet. Everything comes from the seed and the
## planet's data file, so the same seed always gives the same world.
## Safe to use from several threads at once.

const PLANET_PATH: String = "res://data/planet_verda.json"
const TREES_PATH: String = "res://data/trees_verda.json"
const LOOSE_PATH: String = "res://data/loose_verda.json"
const ORES_PATH: String = "res://data/ores_verda.json"
const LANDMARKS_PATH: String = "res://data/landmarks.json"
## Loose things are numbered from here, so they never share a number with a tree.
const FIRST_LOOSE_ID: int = 10000


## What the world is like at one point on the map.
class Column:
	extends RefCounted
	var height: float
	var temperature: float
	var rainfall: float
	var biome: int


## A tree, or something loose to pick up. The id is always the same for the same
## seed, so a save only has to list the ids that are gone.
class Plant:
	extends RefCounted
	var id: int
	var type: String
	var is_tree: bool
	var transform: Transform3D
	## Units given when picked up. Trees use the number in gathering.json.
	var amount: int = 0


## A lump of ore under the ground.
class Vein:
	extends RefCounted
	var material: String
	var center: Vector3
	var radius: float


var world_seed: int
var planet: Dictionary
var trees: Dictionary
var loose: Dictionary
var ores: Dictionary
var landmarks: Dictionary
## Where the trading posts stand, with the one at the start first.
var posts: Array[Transform3D] = []
var noise: Dictionary[String, ZN_FastNoiseLite] = {}
var biomes: Array = []
var size: int
var half_size: float
var chunk_size: int
var sea_level: float
var bedrock: float

var _start: Vector3
## The chunks with a trading post, and where it stands.
var _post_chunks: Dictionary[Vector2i, Vector3] = {}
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
	loose = DataFile.load_dict(LOOSE_PATH)
	ores = DataFile.load_dict(ORES_PATH)
	landmarks = DataFile.load_dict(LANDMARKS_PATH)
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
	_start = _look_for_start()
	_place_posts()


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


## Every tree and loose thing that naturally belongs in a chunk.
func plants_in_chunk(chunk: Vector2i) -> Array[Plant]:
	var result: Array[Plant] = []
	_add_plants(result, chunk, "trees", trees["per_chunk"])
	_add_plants(result, chunk, "loose", loose["per_chunk"])
	return result


func _add_plants(
	result: Array[Plant], chunk: Vector2i, group: String, per_chunk: Dictionary
) -> void:
	var is_tree: bool = group == "trees"
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([world_seed, group, chunk.x, chunk.y])
	var most: float = _most_per_chunk(per_chunk)
	var blend: float = planet["border_blend_m"] / 2.0
	for i: int in ceili(most):
		# Draw every random number first, so one plant never changes the next.
		var x: float = (chunk.x + rng.randf()) * chunk_size
		var z: float = (chunk.y + rng.randf()) * chunk_size
		var nudge: Vector2 = Vector2(rng.randf_range(-blend, blend), rng.randf_range(-blend, blend))
		var pick: float = rng.randf() * most
		var angle: float = rng.randf() * TAU
		var tree_scale: float = rng.randf_range(trees["scale_min"], trees["scale_max"])
		var amount: float = rng.randf()

		# Looking a few metres away mixes the plants where two biomes meet.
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
		if is_near_post(x, z):
			continue
		if cave_distance(Vector3(x, ground - 1.0, z), ground) < 2.0:
			continue
		var plant: Plant = Plant.new()
		plant.type = type
		plant.is_tree = is_tree
		var basis: Basis = Basis(Vector3.UP, angle)
		if is_tree:
			plant.id = i
			basis = basis.scaled(Vector3.ONE * tree_scale)
			plant.transform = Transform3D(basis, Vector3(x, ground - trees["sink_m"], z))
		else:
			plant.id = FIRST_LOOSE_ID + i
			var kind: Dictionary = loose["types"][type]
			plant.amount = roundi(lerpf(kind["min"] - 0.499, kind["max"] + 0.499, amount))
			plant.transform = Transform3D(basis, Vector3(x, ground, z))
		result.append(plant)


## Every ore vein whose middle is in this chunk.
func veins_in_chunk(chunk: Vector2i) -> Array[Vein]:
	var result: Array[Vein] = []
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([world_seed, "ores", chunk.x, chunk.y])
	for kind: Dictionary in ores["veins"]:
		var expected: float = kind["per_chunk"]
		for i: int in ceili(expected):
			var is_here: bool = rng.randf() < expected / ceilf(expected)
			var x: float = (chunk.x + rng.randf()) * chunk_size
			var z: float = (chunk.y + rng.randf()) * chunk_size
			var depth: float = rng.randf_range(kind["min_depth_m"], kind["max_depth_m"])
			var radius: float = rng.randf_range(kind["min_radius_m"], kind["max_radius_m"])
			if not is_here:
				continue
			var column: Column = column_at(x, z)
			if column.height < kind.get("min_height_m", sea_level):
				continue
			if kind.has("biomes") and not biome_id(column.biome) in kind["biomes"]:
				continue
			if column.height - depth < bedrock + radius + 2.0:
				continue
			var vein: Vein = Vein.new()
			vein.material = kind["material"]
			vein.center = Vector3(x, column.height - depth, z)
			vein.radius = radius
			result.append(vein)
	return result


## Places on the ground in this chunk where oil comes up.
func oil_in_chunk(chunk: Vector2i) -> Array[Vector3]:
	var result: Array[Vector3] = []
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([world_seed, "oil", chunk.x, chunk.y])
	var luck: float = rng.randf()
	var x: float = (chunk.x + rng.randf_range(0.1, 0.9)) * chunk_size
	var z: float = (chunk.y + rng.randf_range(0.1, 0.9)) * chunk_size
	if not is_inside(x, z) or is_near_post(x, z):
		return result
	var column: Column = column_at(x, z)
	if luck >= landmarks["oil_spots"]["per_chunk"].get(biome_id(column.biome), 0.0):
		return result
	if column.height > sea_level + 0.5 and _slope_at(x, z, column.height) < 0.25:
		result.append(Vector3(x, column.height, z))
	return result


## True if a pump here would stand on an oil spot.
func is_oil_near(at: Vector3) -> bool:
	var reach: float = landmarks["oil_spots"]["radius_m"]
	var near: Vector2i = chunk_at(at)
	for x: int in range(-1, 2):
		for z: int in range(-1, 2):
			for spot: Vector3 in oil_in_chunk(near + Vector2i(x, z)):
				if Vector2(spot.x - at.x, spot.z - at.z).length() < reach and absf(spot.y - at.y) < 4.0:
					return true
	return false


## True inside the lumpy shape of a vein. The ground shader repeats this formula
## to colour the ore, so change both together.
func is_in_vein(position: Vector3, vein: Vein) -> bool:
	var offset: Vector3 = position - vein.center
	var wobble: float = sin(offset.x * 1.7) * sin(offset.y * 1.9) * sin(offset.z * 1.5)
	return offset.length() < vein.radius * (1.0 + ores["shape_wobble"] * wobble)


## Middle of the nearest flat start-biome chunk to the centre of the map.
func find_start() -> Vector3:
	return _start


## True if this chunk belongs to the trader and can't be bought.
func is_landmark(chunk: Vector2i) -> bool:
	return _post_chunks.has(chunk)


## True this close to a trading post, where nobody may dig and nothing grows.
func is_near_post(x: float, z: float) -> bool:
	var near: Vector2i = Vector2i(floori(x / chunk_size), floori(z / chunk_size))
	for side: Vector2i in [
		Vector2i.ZERO, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN,
		Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
	]:
		if _post_chunks.has(near + side):
			var post: Vector3 = _post_chunks[near + side]
			if Vector2(post.x - x, post.z - z).length() < landmarks["trading_post"]["protected_m"]:
				return true
	return false


# One post by the start, and one in each big square of the map where the land is
# flat and dry enough.
func _place_posts() -> void:
	var settings: Dictionary = landmarks["trading_post"]
	var home: Vector2i = chunk_at(_start)
	var best: Vector3 = Vector3.INF
	var least: float = INF
	for i: int in 16:
		var way: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, TAU * i / 16.0)
		var at: Vector3 = _start + way * float(settings["distance_from_start_m"])
		var change: float = _height_change(at)
		if change < least:
			least = change
			best = at
	_add_post(best, _start)

	var spread: int = settings["spread_chunks"]
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash([world_seed, "posts"])
	var last: int = floori(half_size / chunk_size)
	for x: int in range(-last, last, spread):
		for z: int in range(-last, last, spread):
			for attempt: int in 12:
				var chunk: Vector2i = Vector2i(
					x + rng.randi_range(0, spread - 1), z + rng.randi_range(0, spread - 1)
				)
				var offset: Vector2i = (chunk - home).abs()
				if maxi(offset.x, offset.y) <= int(settings["keep_away_from_start_chunks"]):
					continue
				var at: Vector3 = Vector3(chunk.x + 0.5, 0.0, chunk.y + 0.5) * chunk_size
				if not is_inside(at.x, at.z) or height_at(at.x, at.z) < sea_level + 2.0:
					continue
				if _height_change(at) > settings["largest_height_change_m"]:
					continue
				_add_post(at, at + Vector3.FORWARD.rotated(Vector3.UP, rng.randf() * TAU))
				break


func _add_post(at: Vector3, facing: Vector3) -> void:
	at.y = height_at(at.x, at.z)
	var way: Vector3 = Vector3(facing.x - at.x, 0.0, facing.z - at.z).normalized()
	posts.append(Transform3D(Basis.looking_at(way), at))
	_post_chunks[chunk_at(at)] = at


# How uneven the ground is where a post would stand. Caves count as very uneven.
func _height_change(at: Vector3) -> float:
	var low: float = INF
	var high: float = -INF
	for x: int in range(-1, 2):
		for z: int in range(-1, 2):
			var height: float = height_at(at.x + x * 5.0, at.z + z * 5.0)
			low = minf(low, height)
			high = maxf(high, height)
			if cave_distance(Vector3(at.x + x * 5.0, height - 2.0, at.z + z * 5.0), height) < 3.0:
				return 100.0
	return high - low


func _look_for_start() -> Vector3:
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


func _most_per_chunk(per_chunk: Dictionary) -> float:
	var most: float = 0.0
	for choices: Dictionary in per_chunk.values():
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
