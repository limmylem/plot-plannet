class_name Controls
extends RefCounted
## Sets up the game's actions from data/controls.json.

const DATA_PATH: String = "res://data/controls.json"


static func register() -> void:
	var data: Dictionary = DataFile.load_dict(DATA_PATH)
	for action: String in data["keys"]:
		var key: InputEventKey = InputEventKey.new()
		# Physical keys keep WASD in the same place on every keyboard layout.
		key.physical_keycode = OS.find_keycode_from_string(data["keys"][action])
		_add(action, key)
	for action: String in data["mouse"]:
		var button: InputEventMouseButton = InputEventMouseButton.new()
		button.button_index = data["mouse"][action]
		_add(action, button)


static func _add(action: String, event: InputEvent) -> void:
	if InputMap.has_action(action):
		InputMap.erase_action(action)
	InputMap.add_action(action)
	InputMap.action_add_event(action, event)
