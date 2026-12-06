extends "res://tests/test_case.gd"

var _saved: Dictionary
var _day := 0
var _minutes := 0


func _keep() -> void:
	_saved = GameState.get_save_data()
	_day = TimeManager.day_of_year
	_minutes = TimeManager.minutes
	GameState.quests = {}
	GameState.quest_expiry_seen = []


func _restore() -> void:
	GameState.load_save_data(_saved)
	TimeManager.day_of_year = _day
	TimeManager.minutes = _minutes


func _at(day: int, hour: int) -> void:
	TimeManager.day_of_year = day
	TimeManager.minutes = hour * 60


func test_sixteen_quests_with_items_and_lines() -> void:
	assert_eq(Quests.all().size(), 16)
	for quest: Dictionary in Quests.all():
		for item_id: String in quest["items"]:
			assert_true(Registry.get_item(StringName(item_id)) != null, "%s needs %s" % [quest["id"], item_id])
		var graph := DialogueGraph.load_file("res://data/dialogue/" + String(Quests._line(quest, "X")[0]) + ".json")
		for part in ["OFFER_001", "REMINDER", "COMPLETE", "EXPIRED"]:
			assert_true(graph.nodes.has("%s_%s" % [quest["id"], part]), "%s %s" % [quest["id"], part])
		assert_true(int(quest["day"]) < int(quest["deadline"]))


func test_posted_at_eight_and_closed_after_the_deadline() -> void:
	_keep()
	var first := Quests.find("SQ_SPR_01")  # day 5 to day 18
	_at(5, 7)
	assert_eq(Quests.status(first), "locked")
	_at(5, 8)
	assert_eq(Quests.status(first), "available")
	_at(18, 23)
	assert_eq(Quests.status(first), "available", "the deadline day counts")
	_at(19, 6)
	assert_eq(Quests.status(first), "expired")
	_restore()


func test_accept_then_hand_in_once() -> void:
	_keep()
	_at(6, 9)
	var money := GameState.money
	Quests.accept("SQ_SPR_01")
	assert_eq(Quests.status(Quests.find("SQ_SPR_01")), "active")
	assert_eq(Quests.chief_dialogue()[1], "SQ_SPR_01_REMINDER", "Arthur reminds without the radishes")
	assert_false(Quests.complete("SQ_SPR_01"))
	GameState.inventory.add_item(Registry.get_item(&"radish"), 7)
	assert_eq(Quests.chief_dialogue()[1], "SQ_SPR_01_COMPLETE", "handing in comes first")
	assert_true(Quests.complete("SQ_SPR_01"))
	assert_eq(GameState.money, money + 260)
	assert_eq(GameState.inventory.count_item(&"radish"), 1)
	assert_false(Quests.complete("SQ_SPR_01"), "paid only once")
	assert_true("SQ_SPR_01" in GameState.progress.get("quests", []))
	_restore()


func test_board_offers_new_quests_and_arthur_tells_of_missed_ones_once() -> void:
	_keep()
	_at(13, 9)  # quests 1 and 2 are up
	var offer := Quests.board_dialogue()
	assert_eq(offer[1], "SQ_SPR_02_OFFER_001", "the newest first")
	_at(30, 9)  # quest 2 closed on day 29
	assert_eq(Quests.chief_dialogue()[1], "SQ_SPR_02_EXPIRED")
	GameState.quest_expiry_seen.append("SQ_SPR_02")
	assert_true(Quests.chief_dialogue().is_empty() or Quests.chief_dialogue()[1] != "SQ_SPR_02_EXPIRED", "only once")
	_restore()


func test_deadline_dates() -> void:
	assert_eq(Quests.date_text(18), "Spring, Month 1, Day 18")
	assert_eq(Quests.date_text(45), "Spring, Month 2, Day 15")
	assert_eq(Quests.date_text(361), "Winter, Month 3, Day 26")
