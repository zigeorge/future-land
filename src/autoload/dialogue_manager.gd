extends Node
## Plays conversations from res://data/dialogue/ (format: data/README.md).
##
## The UI listens to EventBus.dialogue_* signals and calls advance() or
## choose(); it never reads the files itself.

const DIALOGUE_DIR := "res://data/dialogue/"
## Written in dialogue files where the player's name should appear.
const PLAYER_TOKEN := "{player}"

## Who says the current line: the role from the dialogue sheet (used for
## portraits), and whether it is the player.
var current_speaker_role := ""
var current_speaker_is_player := false

## Shop to open when the current conversation ends ("open_shop" in a line).
var _shop_after: StringName = &""
var _end_day_after := false
## Ending to show when the current conversation ends ("ending" in a line).
var _ending_after := ""
var _graph: DialogueGraph
var _node_id := ""
var _current_id: StringName = &""
## Choices already taken in this conversation: node id -> [their "next"].
## A question menu that comes back after an answer leaves out what was
## already asked, so it ends (Alexander's notice looped forever).
var _picked: Dictionary = {}


func is_active() -> bool:
	return _current_id != &""


func is_choosing() -> bool:
	return is_active() and not _graph.get_choices(_node_id).is_empty()


## `at`: the line to begin with (default: the file's start), e.g. a side
## quest's reminder.
func start(dialogue_id: StringName, at := "") -> void:
	if is_active():
		return
	var graph := DialogueGraph.load_file(DIALOGUE_DIR + String(dialogue_id) + ".json")
	if graph.error != "":
		push_error("Dialogue '%s': %s" % [dialogue_id, graph.error])
		return
	_graph = graph
	_current_id = dialogue_id
	_picked.clear()
	EventBus.dialogue_started.emit(dialogue_id)
	_show(at if at != "" else graph.start)


## Moves past the current line. Does nothing while a choice is waiting.
func advance() -> void:
	if is_active() and not is_choosing():
		_show(str(_graph.get_node_data(_node_id).get("next", DialogueGraph.END)))


func choose(index: int) -> void:
	if not is_choosing():
		return
	var choices := _open_choices(_node_id)
	if index >= 0 and index < choices.size():
		var next := str(choices[index].get("next", DialogueGraph.END))
		if not _picked.has(_node_id):
			_picked[_node_id] = []
		(_picked[_node_id] as Array).append(next)
		_show(next)


## The node's choices, less those already taken in this conversation (all of
## them again if every one was).
func _open_choices(node_id: String) -> Array:
	var all := _graph.get_choices(node_id)
	var taken: Array = _picked.get(node_id, [])
	var open := all.filter(func(choice: Dictionary) -> bool: return str(choice.get("next", DialogueGraph.END)) not in taken)
	return open if not open.is_empty() else all


func _show(node_id: String) -> void:
	if node_id == DialogueGraph.END or node_id == "":
		_finish()
		return
	if not _graph.nodes.has(node_id):
		push_error("Dialogue '%s': missing node %s" % [_current_id, node_id])
		_finish()
		return
	_node_id = node_id
	var node := _graph.get_node_data(node_id)
	_apply_effects(node)
	var speaker := str(node.get("speaker", ""))
	current_speaker_is_player = speaker == PLAYER_TOKEN
	current_speaker_role = "" if current_speaker_is_player else speaker
	var shown_name := _player_name() if current_speaker_is_player else Registry.get_npc_name(speaker)
	EventBus.dialogue_line_shown.emit(shown_name, _fill(str(node.get("text", ""))))
	var choices := _open_choices(node_id)
	if not choices.is_empty():
		var texts: Array[String] = []
		for choice: Dictionary in choices:
			texts.append(_fill(str(choice.get("text", ""))))
		EventBus.dialogue_choices_shown.emit(texts)


func _apply_effects(node: Dictionary) -> void:
	# Pay before setting flags: the same line usually sets land_repurchase_paid.
	if node.get("pay_buyback", false):
		GameState.pay_buyback()
	if node.has("set_flag"):
		GameState.set_story_flag(StringName(node["set_flag"]))
	for flag: String in node.get("set_flags", []):
		GameState.set_story_flag(StringName(flag))
	if node.has("open_shop"):
		_shop_after = StringName(node["open_shop"])
	if node.has("ending"):
		_ending_after = str(node["ending"])
	if node.get("end_day", false):
		_end_day_after = true
	var relationship: Dictionary = node.get("relationship", {})
	for npc_name: String in relationship:
		GameState.change_relationship(npc_name, int(relationship[npc_name]))
	if node.has("notify"):
		EventBus.notification_requested.emit(str(node["notify"]))
	if node.has("quest_accept"):
		Quests.accept(str(node["quest_accept"]))
	if node.has("quest_complete") and Quests.complete(str(node["quest_complete"])):
		AudioManager.play_effect(&"coins")
	if node.has("quest_expired_seen") and str(node["quest_expired_seen"]) not in GameState.quest_expiry_seen:
		GameState.quest_expiry_seen.append(str(node["quest_expired_seen"]))


## Replaces {player}, {buyback_price} and {days_remaining} in a line.
func _fill(text: String) -> String:
	return text.replace(PLAYER_TOKEN, _player_name()) \
		.replace("{buyback_price}", GameState.format_money(GameState.buyback_price())) \
		.replace("{days_remaining}", str(GameState.get_days_remaining()))


func _player_name() -> String:
	return GameState.player_name if GameState.player_name != "" else "You"


func _finish() -> void:
	var finished_id := _current_id
	_current_id = &""
	_graph = null
	_node_id = ""
	_picked.clear()
	EventBus.dialogue_finished.emit(finished_id)
	if _shop_after != &"":
		var shop := _shop_after
		_shop_after = &""
		EventBus.shop_requested.emit(shop)
	if _end_day_after:
		_end_day_after = false
		EventBus.end_day_requested.emit()
	if _ending_after != "":
		var ending := _ending_after
		_ending_after = ""
		EventBus.ending_requested.emit(ending)
