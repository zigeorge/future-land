extends Node
## The online leaderboard: posts the gold of each save, and fetches the top players.
## The server is a Google Sheet (tools/leaderboard_sheet.gs); its address is in
## data/leaderboard.json. The game never waits for it: a score that can't be sent
## stays in user://leaderboard.cfg and goes out at the next chance.
##
## Debug builds and ?debug=1 pages can read the board but don't post to it, so test
## runs stay off it. The environment variable LEADERBOARD_URL points the game at
## another server, with posting on (for testing against a fake one).

signal board_ready(board: Dictionary)

enum BoardStatus { LIVE, OFFLINE, NOT_SET_UP }

const CONFIG_PATH := "res://data/leaderboard.json"
const STATE_PATH := "user://leaderboard.cfg"
const REQUEST_TIMEOUT := 20.0  # a Google script can take several seconds to wake up
const NAME_LIMIT := 16
const FEEDBACK_LIMIT := 500
const FALLBACK_NAME := "Farmer"

var player_id := ""
var _url := ""
var _url_from_environment := false
var _can_post := false
var _pending: Dictionary = {}
var _sending := false
## The last board seen, shown when offline.
var _cached_board: Dictionary = {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS  # menus pause the game
	_url = OS.get_environment("LEADERBOARD_URL")
	_url_from_environment = _url != ""
	if _url == "":
		var config: Variant = JSON.parse_string(FileAccess.get_file_as_string(CONFIG_PATH))
		_url = str(config.get("url", "")) if config is Dictionary else ""
	_load_state()
	EventBus.game_saved.connect(_on_game_saved)


## Main calls this at startup. In test mode the game doesn't post scores.
func set_test_mode(on: bool) -> void:
	_can_post = _url_from_environment or not on
	send_pending()


func is_set_up() -> bool:
	return _url != ""


## The Google script's address (also used by OnlineSaves).
func server_url() -> String:
	return _url


## False in test builds, so test runs don't write to the real sheet.
func can_post() -> bool:
	return _can_post


## Sends the waiting score, if any. Called after each save, on quitting to the
## title screen, and at startup; a failed send just waits for the next call.
func send_pending() -> void:
	if _pending.is_empty() or _sending or not _can_post or not is_set_up():
		return
	_sending = true
	var sent := _pending.duplicate()
	var reply := await _request(submit_url(_url, player_id, str(sent["name"]), int(sent["gold"])))
	_sending = false
	if reply.get("ok", false) == true and _pending == sent:
		_pending = {}
		_save_state()
	elif reply.get("ok", false) == true:
		send_pending()  # a newer save came in meanwhile


## Fetches the board; the result arrives through board_ready.
func request_board() -> void:
	if not is_set_up():
		board_ready.emit({"status": BoardStatus.NOT_SET_UP, "rows": []})
		return
	await send_pending()
	var reply := await _request(board_url(_url, player_id))
	if reply.get("ok", false) == true:
		_cached_board = reply
		_save_state()
		board_ready.emit(parse_board(reply, BoardStatus.LIVE))
	else:
		board_ready.emit(parse_board(_cached_board, BoardStatus.OFFLINE))


static func clean_name(player_name: String) -> String:
	var cleaned := player_name.strip_edges().left(NAME_LIMIT)
	return cleaned if cleaned != "" else FALLBACK_NAME


static func submit_url(base: String, id: String, player_name: String, gold: int) -> String:
	return "%s?action=submit&id=%s&name=%s&gold=%d" % [base, id.uri_encode(), clean_name(player_name).uri_encode(), gold]


static func board_url(base: String, id: String) -> String:
	return "%s?action=top&id=%s" % [base, id.uri_encode()]


## The server's reply as {status, rows: [{rank, name, gold, me}], me: {rank, gold} or absent}.
static func parse_board(reply: Dictionary, status: BoardStatus) -> Dictionary:
	var rows: Array[Dictionary] = []
	var raw_rows: Variant = reply.get("rows", [])
	if raw_rows is Array:
		for row: Variant in raw_rows:
			if row is Dictionary:
				rows.append({"rank": int(row.get("rank", 0)), "name": str(row.get("name", "")),
					"gold": int(row.get("gold", 0)), "me": row.get("me", false) == true})
	var board := {"status": status, "rows": rows}
	var me: Variant = reply.get("me")
	if me is Dictionary:
		board["me"] = {"rank": int(me.get("rank", 0)), "gold": int(me.get("gold", 0))}
	return board


## Player feedback from the "Send Feedback" screen, to the same Google Sheet
## (its "Feedback" tab). Returns "" when sent, else why not, for the player.
func send_feedback(text: String) -> String:
	text = text.strip_edges().left(FEEDBACK_LIMIT)
	if text == "":
		return "Write something first."
	if not is_set_up():
		return "Feedback isn't set up yet."
	if not _can_post:
		return "Test build: feedback isn't sent."
	var url := "%s?action=feedback&id=%s&name=%s&day=%d&text=%s" % [_url, player_id, clean_name(GameState.player_name).uri_encode(), TimeManager.get_day_number(), text.uri_encode()]
	var reply := await _request(url)
	if reply.get("ok", false):
		return ""
	if reply.get("error", "") == "too many today":
		return "Thanks, that's enough feedback for today."
	return "Couldn't send it. Check your internet connection and try again."


func _on_game_saved() -> void:
	if not _can_post or not is_set_up():
		return
	_pending = {"name": clean_name(GameState.player_name), "gold": GameState.money}
	_save_state()
	send_pending()


## GET, returning the parsed JSON reply ({} if anything went wrong).
func _request(url: String) -> Dictionary:
	var http := HTTPRequest.new()
	http.timeout = REQUEST_TIMEOUT
	http.accept_gzip = false
	http.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(http)
	if http.request(url) != OK:
		http.queue_free()
		return {}
	var response: Array = await http.request_completed
	http.queue_free()
	if response[0] != HTTPRequest.RESULT_SUCCESS or response[1] != 200:
		return {}
	var data: Variant = JSON.parse_string((response[3] as PackedByteArray).get_string_from_utf8())
	return data if data is Dictionary else {}


func _load_state() -> void:
	var state := ConfigFile.new()
	state.load(STATE_PATH)
	player_id = str(state.get_value("player", "id", ""))
	_pending = state.get_value("score", "pending", {})
	_cached_board = state.get_value("board", "cached", {})
	if player_id == "":
		player_id = Crypto.new().generate_random_bytes(16).hex_encode()
		_save_state()


func _save_state() -> void:
	var state := ConfigFile.new()
	state.set_value("player", "id", player_id)
	state.set_value("score", "pending", _pending)
	state.set_value("board", "cached", _cached_board)
	state.save(STATE_PATH)
