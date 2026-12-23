extends GutTest

var menu: MainMenu


func before_each() -> void:
	menu = load(App.MAIN_MENU).instantiate()
	add_child_autofree(menu)


func test_buttons_do_the_right_thing() -> void:
	assert_connected(menu.test_world_button, App, "pressed", "open_test_world")
	assert_connected(menu.quit_button, App, "pressed", "quit")


func test_shows_the_project_version() -> void:
	var version: String = ProjectSettings.get_setting("application/config/version")
	assert_string_contains(menu.version_label.text, version)


func test_can_be_used_from_the_keyboard() -> void:
	assert_true(menu.test_world_button.has_focus())
