class_name LandPrices
extends RefCounted
## Works out what chunks cost, from the formula in section 3 of the plan:
## 400 × biome × richness × 1.12 ^ (chunks you own).

## Points looked at along each side of a chunk to find its main biome.
const SAMPLES: int = 5

var rules: Dictionary

var _gen: WorldGen
var _biomes: Dictionary[Vector2i, String] = {}
var _richness: Dictionary[Vector2i, float] = {}


func _init(gen: WorldGen) -> void:
	_gen = gen
	rules = DataFile.load_dict(Market.DATA_PATH)["land"]


## The formula by itself, in cents, rounded to a whole dollar.
func formula(biome: float, richness: float, owned: int) -> int:
	var growth: float = pow(rules["growth_per_chunk"], owned)
	return roundi(float(rules["base_price"]) * biome * richness * growth) * 100


## What the bank asks for a wild chunk, from someone who already bought "owned".
func price(chunk: Vector2i, owned: int) -> int:
	return formula(rules["biome"][biome_of(chunk)], richness_of(chunk), owned)


## What the bank gives back for an owned chunk. It never returns more than its
## share of what it was paid itself. Otherwise two players could sell each other
## a chunk for a fortune and have the bank pay for it.
func refund(entry: Dictionary) -> int:
	return floori(mini(entry["paid"], entry["bank_paid"]) * float(rules["refund"]) + 0.0001)


func highest_price() -> int:
	return Money.cents(rules["highest_price"])


## The most common biome in a chunk.
func biome_of(chunk: Vector2i) -> String:
	if not _biomes.has(chunk):
		var counts: Dictionary[int, int] = {}
		for x: int in SAMPLES:
			for z: int in SAMPLES:
				var at: Vector2 = (Vector2(chunk) + Vector2(x + 0.5, z + 0.5) / SAMPLES) * _gen.chunk_size
				var biome: int = _gen.column_at(at.x, at.y).biome
				counts[biome] = counts.get(biome, 0) + 1
		var best: int = counts.keys()[0]
		for biome: int in counts:
			if counts[biome] > counts[best]:
				best = biome
		_biomes[chunk] = _gen.biome_id(best)
	return _biomes[chunk]


## From 0.8 with no ore to 2.0, and about 1 for a normal meadow.
func richness_of(chunk: Vector2i) -> float:
	if not _richness.has(chunk):
		var value: float = 0.0
		var density: float = DataFile.load_dict(WorldState.GATHERING_PATH)["ore_units_per_m3"]
		for vein: WorldGen.Vein in _gen.veins_in_chunk(chunk):
			var volume: float = 4.0 / 3.0 * PI * pow(vein.radius, 3.0)
			value += volume * density * Items.price_of(vein.material) / 100.0
		var low: float = rules["richness_min"]
		var share: float = value / float(rules["average_ore_value"])
		_richness[chunk] = clampf(low + (1.0 - low) * share, low, rules["richness_max"])
	return _richness[chunk]


## Why this chunk can't be someone's free first plot, or "" if it can.
func why_not_free(chunk: Vector2i) -> String:
	var offset: Vector2i = (chunk - _gen.chunk_at(_gen.find_start())).abs()
	if maxi(offset.x, offset.y) > int(rules["free_within_chunks"]):
		return "Your free plot has to be closer to where you started"
	if biome_of(chunk) != rules["free_biome"]:
		return "Your free plot has to be in a meadow"
	return ""
