extends GutTest

const PATH: String = "user://test_profile.json"


func before_each() -> void:
	DirAccess.remove_absolute(PATH)


func after_all() -> void:
	DirAccess.remove_absolute(PATH)


func test_stays_the_same_person() -> void:
	var first: Profile = Profile.new(PATH)
	first.name = "Anna"
	first.save()
	var again: Profile = Profile.new(PATH)
	assert_eq(again.name, "Anna")
	assert_eq(again.pass_for("world"), first.pass_for("world"))


func test_passes_differ_by_world_and_by_person() -> void:
	var one: Profile = Profile.new(PATH)
	assert_ne(one.pass_for("a"), one.pass_for("b"))
	DirAccess.remove_absolute(PATH)
	assert_ne(Profile.new(PATH).pass_for("a"), one.pass_for("a"))


func test_text_from_others_is_made_safe() -> void:
	assert_eq(Profile.clean_text("  hi\n\tthere\u202e ", 20), "hithere")
	assert_eq(Profile.clean_text("héllo 你好 🙂", 20), "héllo 你好 🙂")
	assert_eq(Profile.clean_text("a".repeat(100000), 20).length(), 20)
	assert_eq(Profile.clean_text("\n\r", 20), "")
