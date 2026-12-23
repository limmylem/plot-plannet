class_name MainMenu
extends Control
## The first screen: open a saved world, make a new one, or quit.

@onready var worlds_list: VBoxContainer = %WorldsList
@onready var worlds_scroll: ScrollContainer = %WorldsScroll
@onready var play_button: Button = %PlayButton
@onready var seed_input: LineEdit = %SeedInput
@onready var quit_button: Button = %QuitButton
@onready var message_label: Label = %MessageLabel
@onready var version_label: Label = %VersionLabel


func _ready() -> void:
	version_label.text = "Version %s" % ProjectSettings.get_setting("application/config/version")
	play_button.pressed.connect(make_world)
	seed_input.text_submitted.connect(func(_text: String) -> void: make_world())
	quit_button.pressed.connect(App.quit)
	play_button.grab_focus()
	var worlds: Array[Dictionary] = Worlds.list()
	worlds_scroll.visible = not worlds.is_empty()
	for world: Dictionary in worlds:
		var button: Button = Button.new()
		var played: String = "damaged"
		if world["saved_at"] > 0:
			played = "played %s" % Worlds.describe_time(world["saved_at"])
		button.text = "%s  ·  %s" % [world["name"], played]
		button.tooltip_text = "Seed %s" % world["seed"]
		button.custom_minimum_size = Vector2(0, 60)
		button.add_theme_font_size_override("font_size", 24)
		button.pressed.connect(open_saved.bind(world["folder"]))
		worlds_list.add_child(button)
	if not worlds.is_empty():
		worlds_list.get_child(0).grab_focus()


func make_world() -> void:
	App.open_world(chosen_seed(), Worlds.new_folder())


func open_saved(folder: String) -> void:
	message_label.text = App.load_world(folder)


## A number is used as it is, words become a number, and nothing means random.
func chosen_seed() -> int:
	var text: String = seed_input.text.strip_edges()
	if text.is_empty():
		return randi() & 0x7fffffff
	if text.is_valid_int():
		return text.to_int()
	return hash(text)
