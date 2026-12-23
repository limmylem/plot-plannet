class_name MainMenu
extends Control
## The first screen: open the test world or quit.

@onready var test_world_button: Button = %TestWorldButton
@onready var quit_button: Button = %QuitButton
@onready var version_label: Label = %VersionLabel


func _ready() -> void:
	version_label.text = "Version %s" % ProjectSettings.get_setting("application/config/version")
	test_world_button.pressed.connect(App.open_test_world)
	quit_button.pressed.connect(App.quit)
	test_world_button.grab_focus()
