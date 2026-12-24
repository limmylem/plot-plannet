class_name ExampleItems
extends RefCounted
## A sword, a drill, a chair and a backpack, as parts that a player could build on a
## design bench. Creative mode gives them, and the tests check that they work.

const NAMES: Dictionary[String, String] = {
	"sword": "Sword", "drill": "Drill", "chair": "Chair", "backpack": "Backpack",
}


static func parts_of(id: String) -> Array[Dictionary]:
	match id:
		"sword":
			return [
				_part("grip", "wood", Vector3(0.05, 0.2, 0.05), Vector3(0, 0.1, 0), "#6E4B2E"),
				_part("block", "copper", Vector3(0.03, 0.05, 0.2), Vector3(0, 0.225, 0), "#E0BF48"),
				_part("blade", "steel", Vector3(0.08, 0.8, 0.02), Vector3(0, 0.65, 0), "#D1D1D1", "metal", _quarter()),
			]
		"drill":
			return [
				_device("small_motor", 0.5, Vector3(0, 0.3, 0), Vector3.FORWARD),
				_part(
					"drill_bit", "steel", Vector3(0.1, 0.3, 0.1), Vector3(0, 0.3, -0.25), "#B2B2B2", "metal",
					Parts.mounted(Vector3.FORWARD, Quaternion.IDENTITY)
				),
				_part("grip", "rubber", Vector3(0.05, 0.2, 0.05), Vector3(0, 0.1, 0), "#1F1F1F"),
				_device("energy_cell", 1.0, Vector3(0, 0.3, 0.2), Vector3.BACK),
			]
		"chair":
			return [
				_part("block", "wood", Vector3(0.05, 0.4, 0.05), Vector3(-0.225, 0.2, -0.225), "#A8794B"),
				_part("block", "wood", Vector3(0.05, 0.4, 0.05), Vector3(0.225, 0.2, -0.225), "#A8794B"),
				_part("block", "wood", Vector3(0.05, 0.4, 0.05), Vector3(-0.225, 0.2, 0.225), "#A8794B"),
				_part("block", "wood", Vector3(0.05, 0.4, 0.05), Vector3(0.225, 0.2, 0.225), "#A8794B"),
				_part("block", "wood", Vector3(0.5, 0.05, 0.5), Vector3(0, 0.425, 0), "#A8794B"),
				_part("cushion", "fibre", Vector3(0.45, 0.05, 0.45), Vector3(0, 0.475, 0), "#9E2323"),
				_part("block", "wood", Vector3(0.5, 0.5, 0.05), Vector3(0, 0.7, 0.225), "#A8794B"),
			]
		"backpack":
			return [
				_part("block", "fibre", Vector3(0.35, 0.45, 0.2), Vector3(0, 0.225, 0), "#23639E"),
				_part("block", "fibre", Vector3(0.25, 0.2, 0.1), Vector3(0, 0.15, 0.15), "#E09648"),
				_part("block", "fibre", Vector3(0.35, 0.05, 0.2), Vector3(0, 0.475, 0), "#1C415C"),
				_part("straps", "fibre", Vector3(0.3, 0.4, 0.05), Vector3(0, 0.225, -0.125), "#1F1F1F"),
			]
	return []


## A finished design, as if it came from a bench.
static func print_of(id: String) -> Dictionary:
	var parts: Array[Dictionary] = parts_of(id)
	var middle: Vector3 = ItemDesign.box_of(parts).get_center()
	for part: Dictionary in parts:
		part["cost"] = Parts.cost_of(part)
		part["pos"] -= middle
	return Library.seal({
		"kind": Library.ITEM, "name": NAMES[id], "about": "An example", "author": "",
		"author_name": "Plot Planet", "locked": false, "parts": parts, "wires": [], "settings": {},
	})


static func _quarter() -> Quaternion:
	return Quaternion(Vector3.UP, PI / 2.0)


static func _part(
	shape: String, mat: String, size: Vector3, at: Vector3, color: String, finish: String = "matte",
	turned: Quaternion = Quaternion.IDENTITY
) -> Dictionary:
	return {
		"shape": shape, "mat": mat, "size": size, "pos": at, "rot": turned,
		"color": Color.html(color).to_rgba32() >> 8, "finish": finish,
	}


static func _device(item: String, scale: float, at: Vector3, up: Vector3) -> Dictionary:
	var size: Vector3 = DataFile.to_vector3(Device.info_of(item)["size"]) * scale
	return _part(Parts.DEVICE, item, size, at, "#FFFFFF", "matte", Parts.mounted(up, Quaternion.IDENTITY))
