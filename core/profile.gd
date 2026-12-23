class_name Profile
extends RefCounted
## Who is playing on this computer: their name, and a secret key that proves they
## are the same person when they come back to a friend's world.

const FORMAT: int = 1
## Lets a second copy on the same computer be someone else: --profile=anna
const PROFILE_ARG: String = "--profile="

var name: String = "Player"

var _path: String
var _key: String


func _init(path: String) -> void:
	_path = path
	var saved: Dictionary = DataFile.load_dict(path) if FileAccess.file_exists(path) else {}
	if saved.get("name") is String and saved.get("key") is String:
		name = saved["name"]
		_key = saved["key"]
	else:
		_key = Crypto.new().generate_random_bytes(32).hex_encode()
		save()


static func default_path() -> String:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with(PROFILE_ARG):
			return "user://profile_%s.json" % argument.trim_prefix(PROFILE_ARG).validate_filename()
	return "user://profile.json"


func save() -> void:
	var file: FileAccess = FileAccess.open(_path, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify({"format": FORMAT, "name": name, "key": _key}))


## Proof of who this is, different for every world. So the host of one world
## can't use it to pretend to be this player in another.
func pass_for(world_id: String) -> String:
	return (_key + world_id).sha256_text()


## Makes text from another player safe to show: one line, no control or
## direction-changing characters, and not too long.
static func clean_text(text: String, length: int) -> String:
	var result: String = ""
	for i: int in mini(text.length(), length * 2):
		var code: int = text.unicode_at(i)
		var is_hidden: bool = (
			code < 32 or (code >= 127 and code < 160) or (code >= 0x200B and code <= 0x200F)
			or (code >= 0x2028 and code <= 0x202E) or (code >= 0x2060 and code <= 0x206F)
		)
		if not is_hidden:
			result += text[i]
	return result.strip_edges().left(length)
