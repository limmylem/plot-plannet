class_name MainMenu
extends Control
## The first screen: open a saved world, make a new one, join a friend, or quit.

@onready var worlds_list: VBoxContainer = %WorldsList
@onready var worlds_scroll: ScrollContainer = %WorldsScroll
@onready var play_button: Button = %PlayButton
@onready var seed_input: LineEdit = %SeedInput
@onready var name_input: LineEdit = %NameInput
@onready var friends_button: Button = %FriendsButton
@onready var creative_button: Button = %CreativeButton
@onready var address_input: LineEdit = %AddressInput
@onready var join_button: Button = %JoinButton
@onready var quit_button: Button = %QuitButton
@onready var message_label: Label = %MessageLabel
@onready var version_label: Label = %VersionLabel


func _ready() -> void:
	version_label.text = "Version %s" % ProjectSettings.get_setting("application/config/version")
	play_button.pressed.connect(make_world)
	seed_input.text_submitted.connect(func(_text: String) -> void: make_world())
	quit_button.pressed.connect(App.quit)
	name_input.text = Net.profile.name
	name_input.max_length = Net.data["name_length"]
	friends_button.toggled.connect(_show_friends_choice)
	friends_button.button_pressed = App.is_open_to_friends
	_show_friends_choice(App.is_open_to_friends)
	creative_button.toggled.connect(_show_creative_choice)
	_show_creative_choice(false)
	join_button.pressed.connect(join_friend)
	address_input.text_submitted.connect(func(_text: String) -> void: join_friend())
	Net.closed.connect(_on_join_failed)
	message_label.text = App.menu_notice
	App.menu_notice = ""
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


func _process(_delta: float) -> void:
	if Net.download > 0.0:
		message_label.text = "Getting the world: %d%%" % int(Net.download * 100.0)


func make_world() -> void:
	_remember_choices()
	App.open_world(chosen_seed(), Worlds.new_folder(), creative_button.button_pressed)


func open_saved(folder: String) -> void:
	_remember_choices()
	message_label.text = App.load_world(folder)


func join_friend() -> void:
	_remember_choices()
	join_button.disabled = true
	message_label.text = "Looking for the world…"
	Net.join(address_input.text)


func _show_friends_choice(is_open: bool) -> void:
	friends_button.text = "Friends can join my world: %s" % ("Yes" if is_open else "No")


func _show_creative_choice(is_on: bool) -> void:
	creative_button.text = "New world in creative mode: %s" % ("Yes" if is_on else "No")


func _on_join_failed(reason: String) -> void:
	join_button.disabled = false
	message_label.text = reason


func _remember_choices() -> void:
	App.is_open_to_friends = friends_button.button_pressed
	var typed: String = Profile.clean_text(name_input.text, Net.data["name_length"])
	Net.profile.name = "Player" if typed.is_empty() else typed
	Net.profile.save()


## A number is used as it is, words become a number, and nothing means random.
func chosen_seed() -> int:
	var text: String = seed_input.text.strip_edges()
	if text.is_empty():
		return randi() & 0x7fffffff
	if text.is_valid_int():
		return text.to_int()
	return hash(text)
