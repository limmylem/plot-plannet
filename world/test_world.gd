class_name TestWorld
extends Node3D
## An empty world with ground, sky and one marker block. Milestone 1 replaces it.

const DATA_PATH: String = "res://data/test_world.json"

@onready var sun: DirectionalLight3D = $Sun
@onready var camera: Camera3D = $Camera
@onready var ground: MeshInstance3D = $Ground
@onready var marker: MeshInstance3D = $Marker


func _ready() -> void:
	var data: Dictionary = DataFile.load_dict(DATA_PATH)
	if data.is_empty():
		return
	sun.rotation_degrees = DataFile.to_vector3(data["sun_rotation_deg"])
	sun.light_energy = data["sun_energy"]
	camera.fov = data["camera_fov"]
	camera.look_at_from_position(
		DataFile.to_vector3(data["camera_position"]), DataFile.to_vector3(data["camera_target"])
	)

	var plane: PlaneMesh = PlaneMesh.new()
	plane.size = Vector2.ONE * float(data["ground_size_m"])
	plane.material = _flat_material(data["ground_color"])
	ground.mesh = plane

	var marker_size: float = data["marker_size_m"]
	var box: BoxMesh = BoxMesh.new()
	box.size = Vector3.ONE * marker_size
	box.material = _flat_material(data["marker_color"])
	marker.mesh = box
	marker.position.y = marker_size / 2.0


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		App.open_main_menu()


func _flat_material(html_color: String) -> StandardMaterial3D:
	var material: StandardMaterial3D = StandardMaterial3D.new()
	material.albedo_color = Color.html(html_color)
	return material
