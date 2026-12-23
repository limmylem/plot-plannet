class_name TerrainStore
extends VoxelStreamScript
## Remembers every piece of ground that was dug. The host copies the ground here
## in the same step as it hands out the materials, so a save never has one
## without the other. The terrain add-on reads from here on its own threads.

const BLOCK_SIZE: int = 16

# Keys are the block's position, with its level of detail as w. Level 0 is the
# real ground. The others are the add-on's rough versions for far away.
var _blocks: Dictionary[Vector4i, PackedByteArray] = {}
var _lock: Mutex = Mutex.new()


## Copies the ground inside this box out of the terrain.
func record(tool: VoxelTool, box: AABB) -> void:
	var first: Vector3i = Vector3i((box.position / BLOCK_SIZE).floor())
	var last: Vector3i = Vector3i((box.end / BLOCK_SIZE).floor())
	for x: int in range(first.x, last.x + 1):
		for y: int in range(first.y, last.y + 1):
			for z: int in range(first.z, last.z + 1):
				var buffer: VoxelBuffer = VoxelBuffer.new()
				buffer.create(BLOCK_SIZE, BLOCK_SIZE, BLOCK_SIZE)
				tool.copy(Vector3i(x, y, z) * BLOCK_SIZE, buffer, 1 << VoxelBuffer.CHANNEL_SDF)
				_put(Vector4i(x, y, z, 0), buffer)


## Digs a scoop straight out of the stored ground, for places that aren't loaded.
## Gives exactly what digging in the terrain would.
func dig(generator: VoxelGenerator, center: Vector3, radius: float) -> void:
	var margin: Vector3 = Vector3.ONE * (radius + 3.0)
	var first: Vector3i = Vector3i(((center - margin) / BLOCK_SIZE).floor())
	var last: Vector3i = Vector3i(((center + margin) / BLOCK_SIZE).floor())
	var blocks: Vector3i = last - first + Vector3i.ONE
	var ground: VoxelBuffer = VoxelBuffer.new()
	ground.create(blocks.x * BLOCK_SIZE, blocks.y * BLOCK_SIZE, blocks.z * BLOCK_SIZE)
	var channel: int = VoxelBuffer.CHANNEL_SDF
	var parts: Array[Vector3i] = []
	for x: int in blocks.x:
		for y: int in blocks.y:
			for z: int in blocks.z:
				parts.append(Vector3i(x, y, z))
	for part: Vector3i in parts:
		var block: VoxelBuffer = _empty_block()
		var at: Vector3i = first + part
		if _load_voxel_block(block, at, 0) != VoxelStream.RESULT_BLOCK_FOUND:
			generator.generate_block(block, at * BLOCK_SIZE, 0)
		ground.copy_channel_from_area(
			block, Vector3i.ZERO, Vector3i.ONE * BLOCK_SIZE, part * BLOCK_SIZE, channel
		)
	var tool: VoxelTool = ground.get_voxel_tool()
	tool.channel = channel
	tool.mode = VoxelTool.MODE_REMOVE
	tool.do_sphere(center - Vector3(first * BLOCK_SIZE), radius)
	for part: Vector3i in parts:
		var block: VoxelBuffer = _empty_block()
		var from: Vector3i = part * BLOCK_SIZE
		block.copy_channel_from_area(
			ground, from, from + Vector3i.ONE * BLOCK_SIZE, Vector3i.ZERO, channel
		)
		var at: Vector3i = first + part
		_put(Vector4i(at.x, at.y, at.z, 0), block)


## The stored ground of one block at full detail, or nothing if it was never dug.
func block_bytes(block: Vector3i) -> PackedByteArray:
	_lock.lock()
	var bytes: PackedByteArray = _blocks.get(
		Vector4i(block.x, block.y, block.z, 0), PackedByteArray()
	)
	_lock.unlock()
	return bytes


## Every stored block, sorted into regions this many metres wide.
func blocks_by_region(region_m: int) -> Dictionary[Vector2i, Dictionary]:
	var result: Dictionary[Vector2i, Dictionary] = {}
	_lock.lock()
	for key: Vector4i in _blocks:
		var width: float = float(BLOCK_SIZE << key.w) / region_m
		var region: Vector2i = Vector2i(floori(key.x * width), floori(key.z * width))
		if not result.has(region):
			result[region] = {}
		result[region][key] = _blocks[key]
	_lock.unlock()
	return result


func load_blocks(blocks: Dictionary) -> void:
	_lock.lock()
	for key: Vector4i in blocks:
		_blocks[key] = blocks[key]
	_lock.unlock()


func _get_used_channels_mask() -> int:
	return 1 << VoxelBuffer.CHANNEL_SDF


func _load_voxel_block(buffer: VoxelBuffer, block: Vector3i, lod: int) -> int:
	_lock.lock()
	var bytes: PackedByteArray = _blocks.get(
		Vector4i(block.x, block.y, block.z, lod), PackedByteArray()
	)
	_lock.unlock()
	if bytes.is_empty():
		return VoxelStream.RESULT_BLOCK_NOT_FOUND
	VoxelBlockSerializer.deserialize_from_byte_array(bytes, buffer, true)
	return VoxelStream.RESULT_BLOCK_FOUND


func _save_voxel_block(buffer: VoxelBuffer, block: Vector3i, lod: int) -> void:
	# Level 0 was already recorded when it was dug.
	if lod > 0:
		_put(Vector4i(block.x, block.y, block.z, lod), buffer)


func _empty_block() -> VoxelBuffer:
	var block: VoxelBuffer = VoxelBuffer.new()
	block.create(BLOCK_SIZE, BLOCK_SIZE, BLOCK_SIZE)
	return block


func _put(key: Vector4i, buffer: VoxelBuffer) -> void:
	var bytes: PackedByteArray = VoxelBlockSerializer.serialize_to_byte_array(
		buffer, VoxelBlockSerializer.COMPRESSION_LZ4
	)
	_lock.lock()
	_blocks[key] = bytes
	_lock.unlock()
