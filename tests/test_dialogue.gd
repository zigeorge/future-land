extends TestCase

const DIALOGUE_DIR := "res://data/dialogue/"


func test_every_dialogue_file_is_valid() -> void:
	var files := DirAccess.get_files_at(DIALOGUE_DIR)
	assert_true(files.size() > 0, "no dialogue files found")
	for file in files:
		if file.ends_with(".json"):
			var problems := DialogueGraph.load_file(DIALOGUE_DIR + file).validate()
			assert_true(problems.is_empty(), "%s: %s" % [file, problems])


func test_npc_dialogue_ids_exist() -> void:
	# Ids used by the NPCs in the farm and village scenes.
	for id in ["land_requisition_notice", "inventor_visit", "village_introduction", "chief_repeat",
			"merchant_introduction", "repeatable_shop_greeting_merchant",
			"repeatable_shop_greeting_technological_inventor", "farming_tips"]:
		assert_true(FileAccess.file_exists(DIALOGUE_DIR + id + ".json"), "missing %s.json" % id)


func test_lines_format_becomes_a_chain() -> void:
	var graph := DialogueGraph.from_data({"lines": [{"text": "a"}, {"text": "b"}]})
	assert_eq(graph.start, "0")
	assert_eq(graph.get_node_data("0")["next"], "1")
	assert_eq(graph.get_node_data("1")["next"], DialogueGraph.END)


func test_validate_reports_missing_targets_and_loops() -> void:
	var dangling := DialogueGraph.from_data({"start": "A", "nodes": {"A": {"text": "x", "next": "B"}}})
	assert_false(dangling.validate().is_empty(), "missing node B")
	var loop := DialogueGraph.from_data({"start": "A", "nodes": {
		"A": {"text": "x", "next": "B"}, "B": {"text": "y", "next": "A"}}})
	assert_false(loop.validate().is_empty(), "A -> B -> A never ends")


func test_story_intro_sets_main_quest_flags() -> void:
	var graph := DialogueGraph.load_file(DIALOGUE_DIR + "land_requisition_notice.json")
	var flags := []
	for node: Dictionary in graph.nodes.values():
		if node.has("set_flag"):
			flags.append(node["set_flag"])
		flags.append_array(node.get("set_flags", []))
	for flag in ["land_notice_received", "buyback_goal_unlocked", "main_quest_started"]:
		assert_true(flag in flags, "intro should set %s" % flag)


func test_official_offers_six_questions() -> void:
	var graph := DialogueGraph.load_file(DIALOGUE_DIR + "land_requisition_notice.json")
	assert_eq(graph.get_choices("GOV_006").size(), 6)


## Picking the last question every time still ends the talk (item 16): an
## answered question is left out when the menu comes back.
func test_official_questions_end_when_always_picking_the_last() -> void:
	var flags: Dictionary = GameState.story_flags.duplicate()
	var counts: Array[int] = []
	var on_choices := func(texts: Array[String]) -> void: counts.append(texts.size())
	EventBus.dialogue_choices_shown.connect(on_choices)
	DialogueManager.start(&"land_requisition_notice")
	var steps := 0
	while DialogueManager.is_active() and steps < 200:
		steps += 1
		if DialogueManager.is_choosing():
			DialogueManager.choose(counts[-1] - 1)
		else:
			DialogueManager.advance()
	EventBus.dialogue_choices_shown.disconnect(on_choices)
	var ended := not DialogueManager.is_active()
	if not ended:
		DialogueManager._finish()
	GameState.story_flags = flags
	assert_true(ended, "the conversation ends (%d steps)" % steps)
	assert_eq(counts, [6, 5, 4, 3, 2, 1], "each answered question leaves the menu")


func test_merchant_greeting_opens_the_shop() -> void:
	var graph := DialogueGraph.load_file(DIALOGUE_DIR + "repeatable_shop_greeting_merchant.json")
	var opens := graph.nodes.values().any(func(node: Dictionary) -> bool: return node.get("open_shop", "") == "merchant")
	assert_true(opens)


func test_sleep_prompt_asks_yes_or_no() -> void:
	var graph := DialogueGraph.load_file(DIALOGUE_DIR + "sleep_prompt.json")
	var choices := graph.get_choices(graph.start)
	assert_eq(choices.size(), 2)
	assert_true(graph.get_node_data(choices[0]["next"]).get("end_day", false), "Yes ends the day")
	assert_eq(choices[1]["next"], DialogueGraph.END, "No just closes")


func test_story_edits_of_the_dialogue_sheet_are_in_the_game() -> void:
	# docs/ is outside the game; run tools/dialogue_from_xlsx.py after editing.
	var edits_path := ProjectSettings.globalize_path("res://").path_join("../docs/dialogue_story_edits.json")
	var edits: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(edits_path))["edits"]
	assert_true(edits.size() > 0, "the edits file was read")
	var lines := {}
	for file in DirAccess.get_files_at("res://data/dialogue"):
		if file.ends_with(".json"):
			var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/dialogue/" + file))
			for id: String in data.get("nodes", {}):
				lines[id] = str(data["nodes"][id]["text"])
	for id: String in edits:
		assert_eq(lines.get(id), edits[id]["text"], "%s is reworded in the game" % id)


func test_speakers_named_in_the_sheet_have_portraits() -> void:
	# Zheng's sheet writes "Oliver" as the speaker; his portrait file is by role.
	assert_true(Registry.get_portrait("Oliver") != null, "Oliver by name")
	assert_true(Registry.get_portrait("Village Chief") != null, "a role still works")
	assert_eq(Registry.get_portrait("Nobody"), null)
