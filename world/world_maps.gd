class_name WorldMaps
extends RefCounted
## Overview pictures of the whole planet, used by the ground and water shaders:
## one of ground height and one of biome colour.

var pixels: int
var height_texture: ImageTexture
var color_texture: ImageTexture

var _gen: WorldGen
var _colors: PackedColorArray = PackedColorArray()
var _height_rows: Array[PackedFloat32Array] = []
var _color_rows: Array[PackedByteArray] = []
var _lock: Mutex = Mutex.new()
var _task: int = -1


func _init(gen: WorldGen, p_pixels: int) -> void:
	_gen = gen
	pixels = p_pixels
	for biome: Dictionary in gen.biomes:
		_colors.append(Color.html(biome["color"]))
	_height_rows.resize(pixels)
	_color_rows.resize(pixels)


## Starts drawing on background threads.
func start() -> void:
	_task = WorkerThreadPool.add_group_task(_draw_row, pixels)


func progress() -> float:
	return float(WorkerThreadPool.get_group_processed_element_count(_task)) / pixels


func is_done() -> bool:
	return WorkerThreadPool.is_group_task_completed(_task)


## Waits for the threads and builds the textures. Call once.
func finish() -> void:
	WorkerThreadPool.wait_for_group_task_completion(_task)
	var heights: PackedByteArray = PackedByteArray()
	var colors: PackedByteArray = PackedByteArray()
	for i: int in pixels:
		heights.append_array(_height_rows[i].to_byte_array())
		colors.append_array(_color_rows[i])
	height_texture = ImageTexture.create_from_image(
		Image.create_from_data(pixels, pixels, false, Image.FORMAT_RF, heights)
	)
	color_texture = ImageTexture.create_from_image(
		Image.create_from_data(pixels, pixels, false, Image.FORMAT_RGB8, colors)
	)
	_height_rows.clear()
	_color_rows.clear()


func _draw_row(row: int) -> void:
	var step: float = float(_gen.size) / pixels
	var z: float = (row + 0.5) * step - _gen.half_size
	var heights: PackedFloat32Array = PackedFloat32Array()
	var colors: PackedByteArray = PackedByteArray()
	heights.resize(pixels)
	colors.resize(pixels * 3)
	for i: int in pixels:
		var column: WorldGen.Column = _gen.column_at((i + 0.5) * step - _gen.half_size, z)
		var color: Color = _colors[column.biome]
		heights[i] = column.height
		colors[i * 3] = color.r8
		colors[i * 3 + 1] = color.g8
		colors[i * 3 + 2] = color.b8
	_lock.lock()
	_height_rows[row] = heights
	_color_rows[row] = colors
	_lock.unlock()
