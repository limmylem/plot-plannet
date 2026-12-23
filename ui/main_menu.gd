class_name MainMenu
extends Control
## The first screen: start a world or quit.

@onready var play_button: Button = %PlayButton
@onready var seed_input: LineEdit = %SeedInput
@onready var quit_button: Button = %QuitButton
@onready var version_label: Label = %VersionLabel


func _ready() -> void:
	version_label.text = "Version %s" % ProjectSettings.get_setting("application/config/version")
	play_button.pressed.connect(func() -> void: App.open_world(chosen_seed()))
	seed_input.text_submitted.connect(func(_text: String) -> void: App.open_world(chosen_seed()))
	quit_button.pressed.connect(App.quit)
	play_button.grab_focus()


## A number is used as it is, words become a number, and nothing means random.
func chosen_seed() -> int:
	var text: String = seed_input.text.strip_edges()
	if text.is_empty():
		return randi() & 0x7fffffff
	if text.is_valid_int():
		return text.to_int()
	return hash(text)
