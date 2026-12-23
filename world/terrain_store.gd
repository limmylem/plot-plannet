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


func _put(key: Vector4i, buffer: VoxelBuffer) -> void:
	var bytes: PackedByteArray = VoxelBlockSerializer.serialize_to_byte_array(
		buffer, VoxelBlockSerializer.COMPRESSION_LZ4
	)
	_lock.lock()
	_blocks[key] = bytes
	_lock.unlock()
