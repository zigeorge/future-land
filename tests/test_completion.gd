extends "res://tests/test_case.gd"


func test_new_player_has_only_starting_tools() -> void:
	var progress := {"tools": ["hoe", "watering_can", "sickle", "axe"]}
	var pct := Completion.percent(progress, {})
	assert_true(pct > 0.0 and pct < 10.0, "starting tools count a little (%.1f%%)" % pct)


func test_everything_done_is_100() -> void:
	var progress := {}
	for kind in ["crops", "fish", "tools"]:
		progress[kind] = Completion.all_of(kind)
	progress["livestock"] = Completion.LIVESTOCK.duplicate()
	progress["quests"] = Quests.all().map(func(q: Dictionary) -> String: return q["id"])
	progress["areas"] = Completion.AREAS.keys()
	progress["discoveries"] = Completion.DISCOVERIES.duplicate()
	var flags := {Completion.BUYBACK_FLAG: true}
	for flag in Completion.STORY_FLAGS:
		flags[flag] = true
	assert_eq(roundi(Completion.percent(progress, flags)), 100)


func test_every_part_has_something_to_count() -> void:
	for part: Dictionary in Completion.parts({}, {}):
		assert_true(part["total"] > 0, "%s has things to do" % part["name"])
	assert_eq(Completion.parts({}, {}).filter(func(p: Dictionary) -> bool: return p["key"] == "quests")[0]["total"], 16)


func test_lists_find_the_game_content() -> void:
	assert_eq(Completion.all_of("crops").size(), 32)
	assert_eq(Completion.all_of("fish").size(), 15)
	assert_true("hoe" in Completion.all_of("tools"))


func test_area_lookup() -> void:
	assert_eq(Completion.area_at(Vector2(1250, 1350)), "pier")
	assert_eq(Completion.area_at(Vector2(1248, 620)), "village")
	assert_eq(Completion.area_at(Vector2(400, 500)), "farm")
