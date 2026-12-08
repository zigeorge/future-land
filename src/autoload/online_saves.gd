extends Node
## Online saves, in the same Google Sheet as the leaderboard
## (tools/leaderboard_sheet.gs, the "Saves" tab). A save belongs to a farm name
## and a PIN of 4-8 digits; the first upload under a name claims it.
##
## Save Online (pause menu) links this computer to a farm name and PIN and
## uploads the game; from then on every save (sleeping, Save Game) is uploaded
## too, in the background. Load Online (title screen) downloads a farm onto
## this computer, replacing the save here, and links it the same way.
##
## The save file is gzipped and sent as base64 in a POST (too big for a URL).
## Like the leaderboard, test builds only talk to a server given in the
## LEADERBOARD_URL environment variable.

signal upload_finished(problem: String)

const STATE_PATH := "user://online_save.cfg"
const REQUEST_TIMEOUT := 30.0
const PIN_PATTERN := "^[0-9]{4,8}$"
const ERRORS := {
	"wrong pin": "Wrong PIN for that farm name. (If the name isn't yours, choose another.)",
	"locked": "Too many wrong PINs. Try again in 15 minutes.",
	"no save": "There's no online save with that farm name.",
	"bad pin": "The PIN must be 4 to 8 digits.",
	"bad name": "Choose another farm name (letters and numbers).",
	"bad data": "This save couldn't be read.",
	"full": "The online save space is full. Please tell the team.",
}

## The farm name and PIN this computer saves to ("" = not linked).
var farm_name := ""
var pin := ""
## Saved locally but not online yet (no connection last time).
var pending := false
var _busy := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var state := ConfigFile.new()
	state.load(STATE_PATH)
	farm_name = str(state.get_value("online", "name", ""))
	pin = str(state.get_value("online", "pin", ""))
	pending = bool(state.get_value("online", "pending", false))
	EventBus.game_saved.connect(_on_game_saved)


func is_available() -> bool:
	return Leaderboard.is_set_up() and Leaderboard.can_post()


func is_linked() -> bool:
	return farm_name != "" and pin != ""


## Why online saving can't be used here, or "".
func unavailable_reason() -> String:
	if SaveManager.demo:
		return "Demo profile: not saved online."  # demos always start from the same state
	if not Leaderboard.is_set_up():
		return "Online saves aren't set up yet."
	if not Leaderboard.can_post():
		return "Test build: online saves are off."
	return ""


static func valid_pin(text: String) -> bool:
	return RegEx.create_from_string(PIN_PATTERN).search(text) != null


## Saves the game here, then uploads it under `name` and `new_pin` and keeps
## them for later saves. Returns "" when done, else a message for the player.
func link_and_upload(name: String, new_pin: String) -> String:
	name = Leaderboard.clean_name(name)
	if not valid_pin(new_pin):
		return ERRORS["bad pin"]
	_busy = true
	SaveManager.save_game()
	_busy = false
	var problem := await _upload(name, new_pin)
	if problem == "":
		_set_link(name, new_pin, false)
	return problem


## Stops uploading saves from this computer (the online save stays).
func unlink() -> void:
	_set_link("", "", false)


## Downloads the farm saved under `name` and `the_pin` over the save on this
## computer and links to it. Returns "" when done, else a message.
func download(name: String, the_pin: String) -> String:
	name = Leaderboard.clean_name(name)
	if not valid_pin(the_pin):
		return ERRORS["bad pin"]
	var reason := unavailable_reason()
	if reason != "":
		return reason
	var reply := await _post({"action": "load", "name": name, "pin": the_pin})
	if reply.get("ok", false) != true:
		return _message(reply)
	var text := decode(str(reply.get("data", "")))
	var data: Variant = JSON.parse_string(text)
	if not data is Dictionary or not (data as Dictionary).has("version"):
		return ERRORS["bad data"]
	var file := FileAccess.open(SaveManager.SAVE_PATH, FileAccess.WRITE)
	if file == null:
		return "Couldn't write the save on this computer."
	file.store_string(text)
	file.close()
	_set_link(str(reply.get("name", name)), the_pin, false)
	return ""


## The save file text -> gzip -> base64, and back.
static func encode(text: String) -> String:
	return Marshalls.raw_to_base64(text.to_utf8_buffer().compress(FileAccess.COMPRESSION_GZIP))


static func decode(data: String) -> String:
	var packed := Marshalls.base64_to_raw(data)
	if packed.is_empty():
		return ""
	return packed.decompress_dynamic(-1, FileAccess.COMPRESSION_GZIP).get_string_from_utf8()


func _on_game_saved() -> void:
	if _busy or not is_linked() or not is_available():
		return
	var problem := await _upload(farm_name, pin)
	if problem == "":
		if pending:
			_set_link(farm_name, pin, false)
	else:
		_set_link(farm_name, pin, true)
		EventBus.notification_requested.emit("Couldn't save online (%s). Saved on this computer." % problem.trim_suffix("."))


func _upload(name: String, the_pin: String) -> String:
	var reason := unavailable_reason()
	if reason != "":
		return reason
	var text := FileAccess.get_file_as_string(SaveManager.SAVE_PATH)
	if text == "":
		return "There's no save to upload yet."
	if not JSON.parse_string(text) is Dictionary:
		return "The save here couldn't be read."
	var reply := await _post({"action": "save", "name": name, "pin": the_pin, "data": encode(text),
		"day": TimeManager.get_day_number(), "gold": GameState.money})
	var problem := "" if reply.get("ok", false) == true else _message(reply)
	upload_finished.emit(problem)
	return problem


static func _message(reply: Dictionary) -> String:
	if reply.is_empty():
		return "Couldn't reach the server. Check your internet connection."
	return str(ERRORS.get(str(reply.get("error", "")), "The server said: %s" % reply.get("error", "?")))


func _set_link(name: String, the_pin: String, is_pending: bool) -> void:
	farm_name = name
	pin = the_pin
	pending = is_pending
	var state := ConfigFile.new()
	state.set_value("online", "name", farm_name)
	state.set_value("online", "pin", pin)
	state.set_value("online", "pending", pending)
	state.save(STATE_PATH)


## POST of a JSON body as text/plain (no CORS preflight in browsers). Google
## answers with a redirect to the reply, which is fetched with a plain GET:
## following it with HTTPRequest's own redirects repeats the POST's headers,
## which Google refuses. (In a browser the redirect is followed for us.)
func _post(body: Dictionary) -> Dictionary:
	var response := await _fetch(Leaderboard.server_url(), HTTPClient.METHOD_POST, JSON.stringify(body))
	if response.size() == 4 and response[1] in [301, 302, 303, 307, 308]:
		var location := ""
		for header: String in response[2]:
			if header.to_lower().begins_with("location:"):
				location = header.substr(9).strip_edges()
		if location == "":
			return {}
		response = await _fetch(location, HTTPClient.METHOD_GET, "")
	if response.size() != 4 or response[0] != HTTPRequest.RESULT_SUCCESS or response[1] != 200:
		return {}
	var data: Variant = JSON.parse_string((response[3] as PackedByteArray).get_string_from_utf8())
	return data if data is Dictionary else {}


## One request without following redirects: [result, code, headers, body], or [].
func _fetch(url: String, method: HTTPClient.Method, body: String) -> Array:
	var http := HTTPRequest.new()
	http.timeout = REQUEST_TIMEOUT
	http.accept_gzip = false
	http.max_redirects = 0
	http.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(http)
	var headers: PackedStringArray = ["Content-Type: text/plain;charset=utf-8"] if method == HTTPClient.METHOD_POST else []
	if http.request(url, headers, method, body) != OK:
		http.queue_free()
		return []
	var response: Array = await http.request_completed
	http.queue_free()
	return response
