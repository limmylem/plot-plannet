class_name OreMap
extends RefCounted
## Finds ore near a place, and tells the ground shader where to paint it.

const VEINS_SHOWN: int = 48
const REFRESH_DISTANCE_M: float = 6.0

## One column per vein: position and radius on top, colour below.
var texture: ImageTexture
var count: int = 0

var _gen: WorldGen
var _chunks: Dictionary[Vector2i, Array] = {}
var _image: Image = Image.create_empty(VEINS_SHOWN, 2, false, Image.FORMAT_RGBAF)
var _shown_from: Vector3 = Vector3.INF


func _init(gen: WorldGen) -> void:
	_gen = gen
	texture = ImageTexture.create_from_image(_image)


## The id of the ore at this point, or "" for plain ground.
func ore_at(position: Vector3) -> String:
	for vein: WorldGen.Vein in veins_touching(position, 0.0):
		if _gen.is_in_vein(position, vein):
			return vein.material
	return ""


## The veins that reach within this distance of a place.
func veins_touching(position: Vector3, distance: float) -> Array[WorldGen.Vein]:
	var wobble: float = 1.0 + float(_gen.ores["shape_wobble"])
	var result: Array[WorldGen.Vein] = []
	for vein: WorldGen.Vein in _near(position):
		if vein.center.distance_to(position) < vein.radius * wobble + distance:
			result.append(vein)
	return result


## Paints the veins nearest to this place. Call every frame. Returns true if
## the picture changed.
func show_around(position: Vector3) -> bool:
	if position.distance_to(_shown_from) < REFRESH_DISTANCE_M:
		return false
	_shown_from = position
	var veins: Array[WorldGen.Vein] = _near(position)
	veins.sort_custom(
		func(a: WorldGen.Vein, b: WorldGen.Vein) -> bool:
			return a.center.distance_squared_to(position) < b.center.distance_squared_to(position)
	)
	_image.fill(Color(0, 0, 0, 0))
	for i: int in mini(veins.size(), VEINS_SHOWN):
		var center: Vector3 = veins[i].center
		_image.set_pixel(i, 0, Color(center.x, center.y, center.z, veins[i].radius))
		var color: Color = Color.html(Items.materials()[veins[i].material]["color"])
		_image.set_pixel(i, 1, color.srgb_to_linear())
	count = mini(veins.size(), VEINS_SHOWN)
	texture.update(_image)
	return true


func _near(position: Vector3) -> Array[WorldGen.Vein]:
	var center: Vector2i = _gen.chunk_at(position)
	var result: Array[WorldGen.Vein] = []
	for dx: int in range(-1, 2):
		for dz: int in range(-1, 2):
			var chunk: Vector2i = center + Vector2i(dx, dz)
			if not _chunks.has(chunk):
				if _chunks.size() > 200:
					_chunks.clear()
				_chunks[chunk] = _gen.veins_in_chunk(chunk)
			result.append_array(_chunks[chunk])
	return result
