extends GutTest

var menu: MainMenu


func before_each() -> void:
	Worlds.root = "user://test_menu"
	SaveStore.remove_folder(Worlds.root)
	menu = load(App.MAIN_MENU).instantiate()
	add_child_autofree(menu)


func after_all() -> void:
	SaveStore.remove_folder(Worlds.root)


func test_lists_saved_worlds_and_explains_damaged_ones() -> void:
	assert_false(menu.worlds_scroll.visible, "nothing saved yet")
	var folder: String = Worlds.new_folder()
	Worlds.store_for(folder).write(
		WorldState.encode(WorldState.new(7).snapshot(32)), {"seed": "7"}
	)
	assert_ne(Worlds.new_folder(), folder, "a new world never reuses a folder")
	var second: MainMenu = load(App.MAIN_MENU).instantiate()
	add_child_autofree(second)
	assert_eq(second.worlds_list.get_child_count(), 1)
	assert_string_contains(second.worlds_list.get_child(0).text, "World 1")
	DirAccess.remove_absolute(Worlds.root.path_join(folder).path_join("save_000001/world"))
	second.open_saved(folder)
	assert_string_contains(second.message_label.text, "damaged")
	DirAccess.remove_absolute(Worlds.root.path_join(folder).path_join("save_000001/manifest.json"))
	assert_eq(Worlds.list()[0]["saved_at"], 0, "a ruined world is still listed")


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


func test_worlds_are_closed_to_friends_unless_chosen() -> void:
	assert_false(App.is_open_to_friends)
	assert_string_contains(menu.friends_button.text, "No")
	menu.friends_button.button_pressed = true
	assert_string_contains(menu.friends_button.text, "Yes")


func test_a_wrong_address_is_explained() -> void:
	menu.address_input.text = "   "
	menu.join_friend()
	assert_true(menu.join_button.disabled)
	await wait_process_frames(3)
	assert_string_contains(menu.message_label.text, "address")
	assert_false(menu.join_button.disabled, "can try again")
