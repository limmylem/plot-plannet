extends GutTest

var menu: MainMenu


func before_each() -> void:
	menu = load(App.MAIN_MENU).instantiate()
	add_child_autofree(menu)


func test_buttons_do_the_right_thing() -> void:
	assert_true(menu.play_button.pressed.has_connections())
	assert_connected(menu.quit_button, App, "pressed", "quit")


func test_shows_the_project_version() -> void:
	var version: String = ProjectSettings.get_setting("application/config/version")
	assert_string_contains(menu.version_label.text, version)


func test_can_be_used_from_the_keyboard() -> void:
	assert_true(menu.play_button.has_focus())


func test_seed_box() -> void:
	menu.seed_input.text = " 42 "
	assert_eq(menu.chosen_seed(), 42)
	menu.seed_input.text = "my world"
	assert_eq(menu.chosen_seed(), menu.chosen_seed())
	assert_ne(menu.chosen_seed(), 0)
	menu.seed_input.text = ""
	assert_ne(menu.chosen_seed(), menu.chosen_seed())
