class_name Pictures
extends RefCounted
## Paintings of 256 × 256 pixels, and how they look on a flat side of a part.
##
## A picture is one byte for each pixel: 0 for nothing, or else the number of a
## colour in the building palette, counted from 1. Its id comes from what's on it,
## so the same picture always has the same id. A part keeps only ids:
## "paints": [{"face": which way the side faces, "depth": how far it is from the
## part's middle, "up": which way is up, "pic": id}], all seen from the part.

const SIZE: int = 256
const PIXELS: int = SIZE * SIZE
## No picture can take more than this when it's packed.
const MOST_PACKED: int = PIXELS + 1024
const MODE: FileAccess.CompressionMode = FileAccess.COMPRESSION_DEFLATE
## In front of the part, or it would flicker.
const ABOVE_M: float = 0.003

static var _packed: Dictionary[String, PackedByteArray] = {}
static var _materials: Dictionary[String, StandardMaterial3D] = {}


static func has(id: String) -> bool:
	return _packed.has(id)


static func count() -> int:
	return _packed.size()


static func packed(id: String) -> PackedByteArray:
	return _packed.get(id, PackedByteArray())


static func pack(pixels: PackedByteArray) -> PackedByteArray:
	return pixels.compress(MODE)


## The pixels in something packed, or nothing if it isn't a picture.
static func unpack(bytes: PackedByteArray) -> PackedByteArray:
	if bytes.is_empty() or bytes.size() > MOST_PACKED:
		return PackedByteArray()
	var pixels: PackedByteArray = bytes.decompress(PIXELS, MODE)
	if pixels.size() != PIXELS:
		return PackedByteArray()
	var most: int = palette().size()
	for value: int in pixels:
		if value >= most:
			return PackedByteArray()
	return pixels


static func pixels_of(id: String) -> PackedByteArray:
	return unpack(packed(id))


## Remembers a picture and returns its id, or "" if it isn't one.
static func add(bytes: PackedByteArray) -> String:
	var pixels: PackedByteArray = unpack(bytes)
	if pixels.is_empty():
		return ""
	var id: String = id_of(pixels)
	if not _packed.has(id):
		_packed[id] = pack(pixels)
	return id


static func id_of(pixels: PackedByteArray) -> String:
	var sum: HashingContext = HashingContext.new()
	sum.start(HashingContext.HASH_SHA256)
	sum.update(pixels)
	return "p_" + sum.finish().hex_encode().left(24)


## Every colour a pixel can have. The first is see-through.
static func palette() -> PackedColorArray:
	var result: PackedColorArray = [Color.TRANSPARENT]
	for html: String in Parts.rules()["palette"]:
		result.append(Color.html(html))
	return result


static func image_of(pixels: PackedByteArray) -> Image:
	var colors: PackedByteArray = []
	var table: PackedByteArray = []
	for color: Color in palette():
		table.append_array([color.r8, color.g8, color.b8, color.a8])
	colors.resize(PIXELS * 4)
	for i: int in PIXELS:
		colors.encode_u32(i * 4, table.decode_u32(pixels[i] * 4))
	return Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, colors)


## A part's paints from another computer, or null if they aren't possible.
static func clean(raw: Variant, part: Dictionary) -> Variant:
	if not raw is Array or raw.size() > int(ItemDesign.rules()["pictures"]["most_per_part"]):
		return null
	var result: Array[Dictionary] = []
	for paint: Variant in raw:
		if not paint is Dictionary or not paint.get("face") is Vector3 or not paint.get("up") is Vector3:
			return null
		if not paint.get("depth") is float or not paint.get("pic") is String or not has(paint["pic"]):
			return null
		var face: Vector3 = paint["face"]
		var up: Vector3 = paint["up"]
		if not face.is_finite() or not up.is_finite() or not is_finite(paint["depth"]):
			return null
		if absf(face.length() - 1.0) > 0.01 or absf(up.length() - 1.0) > 0.01 or absf(face.dot(up)) > 0.01:
			return null
		if face_tris(part, face, paint["depth"]).is_empty():
			# That side was cut away.
			continue
		result.append({
			"face": face.normalized(), "up": up.normalized(), "depth": float(paint["depth"]),
			"pic": paint["pic"],
		})
	return result


## The triangles of one flat side, seen from the part.
static func face_tris(part: Dictionary, face: Vector3, depth: float) -> PackedVector3Array:
	var tris: PackedVector3Array = PartShape.of(part).tris
	var result: PackedVector3Array = []
	for i: int in range(0, tris.size(), 3):
		if absf(tris[i].dot(face) - depth) > 0.002:
			continue
		var out: Vector3 = (tris[i + 2] - tris[i]).cross(tris[i + 1] - tris[i]).normalized()
		if out.dot(face) > 0.999:
			result.append_array([tris[i], tris[i + 1], tris[i + 2]])
	return result


## How wide and high a flat side is, as {"low": Vector2, "size": Vector2}.
static func frame_of(tris: PackedVector3Array, face: Vector3, up: Vector3) -> Dictionary:
	var right: Vector3 = up.cross(face)
	var low: Vector2 = Vector2.INF
	var high: Vector2 = -Vector2.INF
	for corner: Vector3 in tris:
		var at: Vector2 = Vector2(corner.dot(right), corner.dot(up))
		low = low.min(at)
		high = high.max(at)
	return {"low": low, "size": high - low}


## The parts with a picture on them in this one: itself, or the pieces of a
## designed item.
static func painted_in(part: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if part.has("paints"):
		result.append(part)
	elif Parts.is_device(part) and Items.is_design(part["mat"]):
		for piece: Dictionary in Items.items()[part["mat"]]["parts"]:
			if piece.has("paints"):
				result.append(Parts.moved(piece, Parts.place_of(part)))
	return result


## Adds the pictures on these parts to a mesh, moved by "place".
static func add_to(mesh: ArrayMesh, parts: Array, place: Transform3D) -> void:
	for whole: Dictionary in parts:
		for part: Dictionary in painted_in(whole):
			for paint: Dictionary in part["paints"]:
				_add_paint(mesh, part, paint, place * Parts.place_of(part))


static func _add_paint(mesh: ArrayMesh, part: Dictionary, paint: Dictionary, place: Transform3D) -> void:
	var face: Vector3 = paint["face"]
	var up: Vector3 = paint["up"]
	var tris: PackedVector3Array = face_tris(part, face, paint["depth"])
	if tris.is_empty() or not has(paint["pic"]):
		return
	var frame: Dictionary = frame_of(tris, face, up)
	var right: Vector3 = up.cross(face)
	var points: PackedVector3Array = []
	var normals: PackedVector3Array = []
	var spots: PackedVector2Array = []
	for corner: Vector3 in tris:
		points.append(place * (corner + face * ABOVE_M))
		normals.append((place.basis * face).normalized())
		var at: Vector2 = (Vector2(corner.dot(right), corner.dot(up)) - frame["low"]) / frame["size"]
		spots.append(Vector2(at.x, 1.0 - at.y))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = spots
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(mesh.get_surface_count() - 1, _material_for(paint["pic"]))


static func _material_for(id: String) -> StandardMaterial3D:
	if not _materials.has(id):
		var image: Image = image_of(pixels_of(id))
		image.generate_mipmaps()
		var material: StandardMaterial3D = StandardMaterial3D.new()
		material.albedo_texture = ImageTexture.create_from_image(image)
		material.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
		material.alpha_scissor_threshold = 0.5
		material.texture_repeat = false
		material.roughness = 0.9
		_materials[id] = material
	return _materials[id]


# --- Drawing ---


## A round dot of this many pixels across.
static func draw_dot(pixels: PackedByteArray, at: Vector2i, width: int, color: int) -> void:
	var reach: int = width / 2
	var edge: float = (width / 2.0) * (width / 2.0) + 0.1
	for y: int in range(-reach, reach + 1):
		for x: int in range(-reach, reach + 1):
			var spot: Vector2i = at + Vector2i(x, y)
			if spot.x < 0 or spot.y < 0 or spot.x >= SIZE or spot.y >= SIZE:
				continue
			if x * x + y * y <= edge:
				pixels[spot.y * SIZE + spot.x] = color


static func draw_line(pixels: PackedByteArray, from: Vector2i, to: Vector2i, width: int, color: int) -> void:
	var steps: int = maxi(maxi(absi(to.x - from.x), absi(to.y - from.y)), 1)
	for i: int in steps + 1:
		draw_dot(pixels, Vector2i((Vector2(from).lerp(Vector2(to), float(i) / steps)).round()), width, color)


## Fills everything that hangs together and has the same colour as this pixel.
static func fill(pixels: PackedByteArray, at: Vector2i, color: int) -> void:
	if at.x < 0 or at.y < 0 or at.x >= SIZE or at.y >= SIZE:
		return
	var first: int = at.y * SIZE + at.x
	var old: int = pixels[first]
	if old == color:
		return
	pixels[first] = color
	var next: PackedInt32Array = [first]
	while not next.is_empty():
		var spot: int = next[-1]
		next.resize(next.size() - 1)
		var x: int = spot % SIZE
		for beside: int in [
			spot - 1 if x > 0 else -1, spot + 1 if x < SIZE - 1 else -1, spot - SIZE, spot + SIZE,
		]:
			if beside >= 0 and beside < PIXELS and pixels[beside] == old:
				pixels[beside] = color
				next.append(beside)


## Writes one line of text with its top left corner here. "height" is in pixels.
static func write(pixels: PackedByteArray, at: Vector2i, text: String, height: int, color: int) -> void:
	var font: Font = ThemeDB.fallback_font
	var line: TextLine = TextLine.new()
	line.add_string(text, font, height)
	var server: TextServer = TextServerManager.get_primary_interface()
	var pen: Vector2 = Vector2(at) + Vector2(0.0, line.get_line_ascent())
	for glyph: Dictionary in server.shaped_text_get_glyphs(line.get_rid()):
		if (glyph["font_rid"] as RID).is_valid():
			var size: Vector2i = Vector2i(glyph["font_size"], 0)
			server.font_render_glyph(glyph["font_rid"], size, glyph["index"])
			var page: int = server.font_get_glyph_texture_idx(glyph["font_rid"], size, glyph["index"])
			var area: Rect2 = server.font_get_glyph_uv_rect(glyph["font_rid"], size, glyph["index"])
			if page >= 0 and area.has_area():
				var sheet: Image = server.font_get_texture_image(glyph["font_rid"], size, page)
				var start: Vector2 = pen + Vector2(glyph["offset"]) + server.font_get_glyph_offset(
					glyph["font_rid"], size, glyph["index"]
				)
				for y: int in int(area.size.y):
					for x: int in int(area.size.x):
						var spot: Vector2i = Vector2i(start.round()) + Vector2i(x, y)
						if spot.x < 0 or spot.y < 0 or spot.x >= SIZE or spot.y >= SIZE:
							continue
						if sheet.get_pixel(int(area.position.x) + x, int(area.position.y) + y).a > 0.5:
							pixels[spot.y * SIZE + spot.x] = color
		pen.x += float(glyph["advance"]) * int(glyph["repeat"])
