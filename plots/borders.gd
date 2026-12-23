class_name Borders
extends Node3D
## Draws glowing lines on the ground around plots near the player. There is no
## line between chunks of the same plot.

const STEP_M: float = 2.0
const HEIGHT_M: float = 0.7
const AROUND: int = 2
const MINE: Color = Color(0.35, 0.9, 0.45)
const THEIRS: Color = Color(0.98, 0.55, 0.25)
const FOR_SALE: Color = Color(0.3, 0.7, 1.0)
const LOOKING: Color = Color(1.0, 1.0, 1.0)

var _world: GameWorld
var _shown: MeshInstance3D = MeshInstance3D.new()
var _material: StandardMaterial3D = StandardMaterial3D.new()
var _last: Array = []
var _is_stale: bool = true


func setup(world: GameWorld) -> void:
	_world = world
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	_material.vertex_color_use_as_albedo = true
	_shown.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_shown)
	world.state.land.changed.connect(func(_chunk: Vector2i) -> void: _is_stale = true)


## "is_choosing" also outlines the wild chunk the player is standing in.
func update_around(at: Vector3, is_choosing: bool) -> void:
	var now: Array = [_world.gen.chunk_at(at), is_choosing]
	if now == _last and not _is_stale:
		return
	_last = now
	_is_stale = false
	var land: Land = _world.state.land
	var surface: SurfaceTool = SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var is_empty: bool = true
	for x: int in range(-AROUND, AROUND + 1):
		for z: int in range(-AROUND, AROUND + 1):
			var chunk: Vector2i = now[0] + Vector2i(x, z)
			var is_here: bool = is_choosing and chunk == now[0]
			if land.owner_of(chunk).is_empty() and not is_here:
				continue
			for side: Vector2i in Land.SIDES:
				if is_here or land.owner_of(chunk + side) != land.owner_of(chunk):
					_add_line(surface, chunk, side, _color_of(chunk))
					is_empty = false
	_shown.mesh = null
	if not is_empty:
		_shown.mesh = surface.commit()
		_shown.mesh.surface_set_material(0, _material)


func _color_of(chunk: Vector2i) -> Color:
	var land: Land = _world.state.land
	if land.owner_of(chunk).is_empty():
		return LOOKING
	if land.chunks[chunk]["asking"] >= 0:
		return FOR_SALE
	return MINE if land.owner_of(chunk) == _world.state.my_id else THEIRS


# Slightly inside the chunk, so the lines of two neighbours don't overlap.
func _add_line(surface: SurfaceTool, chunk: Vector2i, side: Vector2i, color: Color) -> void:
	var size: float = _world.gen.chunk_size
	var middle: Vector2 = (Vector2(chunk) + Vector2.ONE * 0.5) * size
	var edge: Vector2 = middle + Vector2(side) * (size / 2.0 - 0.15)
	var along: Vector2 = Vector2(side.y, side.x)
	var top: Color = Color(color, 0.0)
	var bottom: Color = Color(color, 0.75)
	var last: Vector3 = Vector3.INF
	for i: int in int(size / STEP_M) + 1:
		var at: Vector2 = edge + along * (i * STEP_M - size / 2.0)
		var ground: float = maxf(_world.gen.height_at(at.x, at.y), _world.gen.sea_level)
		var point: Vector3 = Vector3(at.x, ground - 0.1, at.y)
		if last != Vector3.INF:
			var up: Vector3 = Vector3.UP * HEIGHT_M
			for corner: Array in [
				[last, bottom], [point, bottom], [point + up, top],
				[last, bottom], [point + up, top], [last + up, top],
			]:
				surface.set_color(corner[1])
				surface.add_vertex(corner[0])
		last = point
