class_name TradingPost
extends StaticBody3D
## The trader's building. Look at it and press E to trade.


func _init(settings: Dictionary) -> void:
	var model: MeshInstance3D = MeshInstance3D.new()
	model.mesh = ShapeMeshes.build(settings["model"] + settings["trader"])
	add_child(model)
	for part: Dictionary in settings["model"]:
		var collider: CollisionShape3D = CollisionShape3D.new()
		var shape: BoxShape3D = BoxShape3D.new()
		shape.size = DataFile.to_vector3(part["size"])
		collider.shape = shape
		collider.position = DataFile.to_vector3(part["at"])
		collider.rotation = DataFile.to_vector3(part.get("tilt", [0, 0, 0])) * (PI / 180.0)
		add_child(collider)
	var sign_text: Label3D = Label3D.new()
	sign_text.text = "Trading post"
	sign_text.font_size = 96
	sign_text.pixel_size = 0.0055
	sign_text.modulate = Color("#F2C94C")
	sign_text.position = DataFile.to_vector3(settings["sign_at"])
	sign_text.rotation.y = PI
	add_child(sign_text)
