extends Node
## Saves and loads the game as JSON in user://.
##
## Each saved system exposes get_save_data() -> Dictionary and
## load_save_data(data). Autoloads are listed in _saved_systems(); scene
## nodes (like Main, which saves the current map) call register().

const SAVE_PATH := "user://savegame.json"
const SAVE_VERSION := 1


var _registered: Dictionary = {}
## Playing a demo profile (title screen, test mode): nothing is written, so
## the player's own save is left alone.
var demo := false


func register(key: String, system: Object) -> void:
	_registered[key] = system


func _saved_systems() -> Dictionary:
	var systems := {"time": TimeManager, "state": GameState}
	for key: String in _registered:
		if is_instance_valid(_registered[key]):
			systems[key] = _registered[key]
	return systems


func has_save() -> bool:
	return FileAccess.file_exists(SAVE_PATH)


## After a game over there is nothing left to continue.
func delete_save() -> void:
	if has_save():
		DirAccess.remove_absolute(SAVE_PATH)


func save_game() -> bool:
	if demo:
		EventBus.notification_requested.emit("Demo profile: not saved")
		return false
	var data := {"version": SAVE_VERSION}
	var systems := _saved_systems()
	for key: String in systems:
		data[key] = systems[key].get_save_data()
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("Could not save game: %s" % error_string(FileAccess.get_open_error()))
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()  # before game_saved: listeners (OnlineSaves) read the file
	EventBus.game_saved.emit()
	return true


func load_game() -> bool:
	if not has_save():
		return false
	demo = false
	return load_file(SAVE_PATH)


## Loads a save file from anywhere (the demo profiles are in res://).
func load_file(path: String) -> bool:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(data) != TYPE_DICTIONARY:
		push_error("Save file is corrupted: %s" % path)
		return false
	# TODO: migrate older saves when SAVE_VERSION changes.
	var systems := _saved_systems()
	for key: String in systems:
		systems[key].load_save_data(data.get(key, {}))
	EventBus.game_loaded.emit()
	return true
