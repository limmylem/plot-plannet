class_name ExampleBuilds
extends RefCounted
## A kart, a lift and a secret door, as requests that a player could make. Creative
## mode places them, and the tests use them to check that they work.
##
## In each list, "on": -1 means "on the joint that's first in this list".

const NAMES: Dictionary[String, String] = {
	"kart": "Kart", "lift": "Lift", "secret_door": "Secret door",
}

## What opens the secret door.
const CODE: String = "1234"


static func parts_of(id: String) -> Array[Dictionary]:
	match id:
		"kart":
			return _kart()
		"lift":
			return _lift()
		"secret_door":
			return _secret_door()
	return []


## What has to be joined afterwards: [from, to, port], counted from the first part.
## Without a port, it's a power cable.
static func wires_of(id: String) -> Array[Array]:
	match id:
		"lift":
			return [[4, 1, "out"], [3, 1, ""]]
		"secret_door":
			# Someone nearby and the right code, both, open it.
			return [[9, 11, "a"], [10, 11, "b"], [11, 1, "out"], [8, 1, ""]]
	return []


## What has to be set up afterwards: [which, setting, value].
static func settings_of(id: String) -> Array[Array]:
	match id:
		"lift":
			return [[1, "distance", "3"]]
		"secret_door":
			return [[1, "distance", "1"], [10, "code", CODE], [10, "seconds", "8"]]
	return []


## The machine that has to be set free, counted from the first part.
static func root_of(id: String) -> int:
	return 0 if id == "kart" else 1


static func _block(mat: String, size: Vector3, at: Vector3, on: int = 0) -> Dictionary:
	return _part("block", mat, size, at, Quaternion.IDENTITY, on)


static func _machine(item: String, at: Vector3, up: Vector3 = Vector3.UP, on: int = 0) -> Dictionary:
	var turned: Quaternion = Parts.mounted(up, Quaternion.IDENTITY)
	return _part(Parts.DEVICE, item, DataFile.to_vector3(Device.info_of(item)["size"]), at, turned, on)


static func _part(
	shape: String, mat: String, size: Vector3, at: Vector3, turned: Quaternion, on: int
) -> Dictionary:
	var part: Dictionary = {
		"shape": shape, "mat": mat, "size": size, "pos": at, "rot": turned, "color": 0xFFFFFF,
		"finish": "matte",
	}
	if shape != Parts.DEVICE:
		part["color"] = Color.html(Items.materials()[mat]["color"]).to_rgba32() >> 8
	if on != 0:
		part["on"] = on
	return part


# Forward is where the seat faces: -z. The stand is 0.6 m high.
static func _kart() -> Array[Dictionary]:
	return [
		_machine("vehicle_stand", Vector3(0, 0.3, 0)),
		_block("wood", Vector3(1.2, 0.2, 2.4), Vector3(0, 0.7, 0), -1),
		_machine("wheel", Vector3(0.725, 0.7, -0.85), Vector3.RIGHT, -1),
		_machine("wheel", Vector3(-0.725, 0.7, -0.85), Vector3.LEFT, -1),
		_machine("wheel", Vector3(0.725, 0.7, 0.85), Vector3.RIGHT, -1),
		_machine("wheel", Vector3(-0.725, 0.7, 0.85), Vector3.LEFT, -1),
		_machine("seat", Vector3(-0.3, 1.25, 0.2), Vector3.UP, -1),
		_machine("seat", Vector3(0.3, 1.25, 0.2), Vector3.UP, -1),
		_machine("steering_wheel", Vector3(-0.3, 1.15, -0.4), Vector3.UP, -1),
		_machine("battery", Vector3(0, 1.2, 0.9), Vector3.UP, -1),
	]


static func _lift() -> Array[Dictionary]:
	return [
		_block("stone", Vector3(3, 1, 3), Vector3(0, 0, 0)),
		_machine("piston", Vector3(0, 0.75, 0)),
		_block("wood", Vector3(2, 0.2, 2), Vector3(0, 1.1, 0), -2),
		_machine("battery", Vector3(1.2, 0.9, 1.2)),
		_machine("lever", Vector3(1.3, 0.7, 0)),
	]


# A piece of wall that slides into the wall beside it. The piston, the cable and
# the logic part are all behind it.
static func _secret_door() -> Array[Dictionary]:
	return [
		_block("stone", Vector3(6, 1, 4), Vector3(0, 0, 0)),
		_machine("piston", Vector3(0.75, 0.75, 0.35), Vector3.LEFT),
		_block("stone", Vector3(0.3, 0.2, 0.2), Vector3(0.35, 0.75, 0.2), -2),
		_block("stone", Vector3(1, 2, 0.19), Vector3(0, 1.5, 0), -2),
		_block("stone", Vector3(2.5, 2, 0.2), Vector3(-1.75, 1.5, 0)),
		_block("stone", Vector3(2.5, 2, 0.2), Vector3(1.75, 1.5, 0)),
		_block("stone", Vector3(6, 0.4, 0.2), Vector3(0, 2.7, 0)),
		_block("stone", Vector3(0.2, 0.5, 0.5), Vector3(1.1, 0.75, 0.35)),
		_machine("battery", Vector3(2.2, 0.9, 0.5)),
		_machine("sensor", Vector3(0.9, 2.2, -0.2), Vector3.FORWARD),
		_machine("keypad", Vector3(0.9, 1.5, -0.16), Vector3.FORWARD),
		_machine("logic_part", Vector3(1.6, 1.8, 0.15), Vector3.BACK),
	]
