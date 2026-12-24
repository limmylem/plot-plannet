class_name DesignLook
extends RefCounted
## Meshes for designs: in someone's hand, on their back, as an icon or as a ghost.

## A bag in someone's hand is a bit smaller, or they couldn't see past it.
const BAG_IN_HAND: float = 0.5

static var _held: Dictionary[String, ArrayMesh] = {}
static var _worn: Dictionary[String, ArrayMesh] = {}


## One mesh for these parts, moved and sized by "place", with their pictures.
static func mesh_of(parts: Array, place: Transform3D) -> ArrayMesh:
	var joined: Array[Array] = PartMeshes.join(parts, Vector3.ZERO)
	var turn: Basis = place.basis.orthonormalized()
	for arrays: Array in joined:
		if not arrays.is_empty():
			arrays[Mesh.ARRAY_VERTEX] = place * (arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array)
			arrays[Mesh.ARRAY_NORMAL] = Transform3D(turn, Vector3.ZERO) * (arrays[Mesh.ARRAY_NORMAL] as PackedVector3Array)
	var mesh: ArrayMesh = PartMeshes.to_mesh(joined)
	Pictures.add_to(mesh, parts, place)
	return mesh


## How a bag looks on someone's back.
static func worn_mesh(id: String) -> ArrayMesh:
	if not _worn.has(id):
		_worn[id] = mesh_of(Items.items()[id]["parts"], Items.items()[id]["hold"])
	return _worn[id]


## How a designed item looks when it's held. Things to place are carried
## as small models of themselves.
static func held_mesh(id: String) -> ArrayMesh:
	if not _held.has(id):
		var info: Dictionary = Items.items()[id]
		var place: Transform3D = info["hold"]
		if info.has("device"):
			var size: Vector3 = DataFile.to_vector3(info["device"]["size"])
			var shrink: float = minf(Drops.MACHINE_M / size[size.max_axis_index()], 1.0)
			place = Transform3D(Basis.from_scale(Vector3.ONE * shrink), Vector3.ZERO)
		elif info["does"] == "bag":
			place = Transform3D(Basis.from_scale(Vector3.ONE * BAG_IN_HAND), Vector3.ZERO)
		_held[id] = mesh_of(info["parts"], place)
	return _held[id]
