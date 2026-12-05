extends TestCase
## The leaderboard's web addresses and replies, and the year-end game over.


func test_submit_url_encodes_the_name() -> void:
	var url: String = Leaderboard.submit_url("https://x/exec", "abc", "Sam & Co", 1500)
	assert_eq(url, "https://x/exec?action=submit&id=abc&name=Sam%20%26%20Co&gold=1500")


func test_names_are_trimmed_and_never_empty() -> void:
	assert_eq(Leaderboard.clean_name("  Sam  "), "Sam")
	assert_eq(Leaderboard.clean_name("   "), Leaderboard.FALLBACK_NAME)
	assert_eq(Leaderboard.clean_name("abcdefghijklmnopqrstuvwxyz").length(), Leaderboard.NAME_LIMIT)


func test_parse_board_reads_rows_and_own_rank() -> void:
	var reply := {"ok": true, "rows": [{"rank": 1.0, "name": "A", "gold": 900.0, "me": false}, {"rank": 2.0, "name": "B", "gold": 800.0, "me": true}], "me": {"rank": 2.0, "gold": 800.0}}
	var board: Dictionary = Leaderboard.parse_board(reply, Leaderboard.BoardStatus.LIVE)
	assert_eq(board["rows"].size(), 2)
	assert_eq(board["rows"][1]["gold"], 800)
	assert_true(board["rows"][1]["me"])
	assert_eq(board["me"]["rank"], 2)


func test_parse_board_survives_an_empty_reply() -> void:
	var board: Dictionary = Leaderboard.parse_board({}, Leaderboard.BoardStatus.OFFLINE)
	assert_eq(board["rows"].size(), 0)
	assert_false(board.has("me"))


func test_deadline_comes_even_if_the_quest_never_started() -> void:
	var day := TimeManager.day_of_year
	var flags := GameState.story_flags.duplicate()
	GameState.story_flags.clear()
	TimeManager.day_of_year = GameState.DEADLINE_DAYS + 1
	assert_true(GameState.is_deadline_reached(), "avoiding the official must not dodge the deadline")
	GameState.story_flags[&"ending_complete"] = true
	assert_false(GameState.is_deadline_reached(), "after an ending, play goes on with no deadline")
	TimeManager.day_of_year = day
	GameState.story_flags = flags


func test_delete_save_removes_the_save() -> void:
	var path: String = SaveManager.SAVE_PATH
	var before := FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else PackedByteArray()
	FileAccess.open(path, FileAccess.WRITE).store_string("{}")
	assert_true(SaveManager.has_save())
	SaveManager.delete_save()
	assert_false(SaveManager.has_save(), "a game over leaves nothing to continue")
	if not before.is_empty():
		FileAccess.open(path, FileAccess.WRITE).store_buffer(before)


func test_feedback_needs_text_and_a_board() -> void:
	assert_eq(await Leaderboard.send_feedback("   "), "Write something first.")
	if not Leaderboard.is_set_up():
		assert_eq(await Leaderboard.send_feedback("The fence is lovely"), "Feedback isn't set up yet.")
