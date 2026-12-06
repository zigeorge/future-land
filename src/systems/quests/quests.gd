class_name Quests
## The Village Chief's 16 seasonal side quests (data/quests.json and
## data/dialogue/quests/, from the story team's spreadsheet via
## tools/quests_from_xlsx.py; rules from its "Quest Rules" sheet).
##
## Each is posted on the notice board at 08:00 on its day and can be turned
## in to Arthur until the end of its deadline day. What the player did is in
## GameState.quests: id -> "offered" (heard about it), "active" (accepted)
## or "completed"; the rest follows from the date:
##   locked     not posted yet
##   available  posted, not accepted
##   active     accepted, before the deadline
##   completed  turned in (reward paid once)
##   expired    the deadline passed first

const PATH := "res://data/quests.json"
const DIALOGUE := "quests/%s"
const POST_HOUR := 8

static var _list: Array = []


static func all() -> Array:
	if _list.is_empty():
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		_list = data.get("quests", []) if data is Dictionary else []
	return _list


static func find(id: String) -> Dictionary:
	for quest: Dictionary in all():
		if quest["id"] == id:
			return quest
	return {}


static func status(quest: Dictionary) -> String:
	var saved: String = GameState.quests.get(quest["id"], "")
	if saved == "completed":
		return saved
	var day := TimeManager.day_of_year
	if TimeManager.year > 1 or day > int(quest["deadline"]):
		return "expired"
	if saved == "active":
		return saved
	if day < int(quest["day"]) or (day == int(quest["day"]) and TimeManager.get_hour() < POST_HOUR):
		return "locked"
	return "available"


static func with_status(wanted: String) -> Array:
	return all().filter(func(quest: Dictionary) -> bool: return status(quest) == wanted)


## Whether the backpack holds everything the quest asks for.
static func has_items(quest: Dictionary) -> bool:
	for item_id: String in quest["items"]:
		if GameState.inventory.count_item(StringName(item_id)) < int(quest["items"][item_id]):
			return false
	return true


## "6 Radish (2 / 6)" for each item.
static func needs_text(quest: Dictionary, with_counts := true) -> String:
	var parts: Array[String] = []
	for item_id: String in quest["items"]:
		var item := Registry.get_item(StringName(item_id))
		var need := int(quest["items"][item_id])
		var text := "%d %s" % [need, item.display_name if item else item_id]
		if with_counts:
			text += " (%d / %d)" % [mini(GameState.inventory.count_item(StringName(item_id)), need), need]
		parts.append(text)
	return ", ".join(parts)


static func accept(id: String) -> void:
	if status(find(id)) == "available":
		GameState.quests[id] = "active"
		EventBus.quests_changed.emit()


## Takes the items and pays the reward, all or nothing, once.
static func complete(id: String) -> bool:
	var quest := find(id)
	if quest.is_empty() or status(quest) != "active" or not has_items(quest):
		return false
	for item_id: String in quest["items"]:
		GameState.inventory.remove_item(StringName(item_id), int(quest["items"][item_id]))
	GameState.money += int(quest["reward"])
	GameState.quests[id] = "completed"
	GameState.note_progress("quests", id)
	EventBus.quests_changed.emit()
	return true


static func mark_offered(id: String) -> void:
	if not GameState.quests.has(id):
		GameState.quests[id] = "offered"


## What Arthur says first, as [dialogue id, first line] (or [] for his usual
## lines). In the order the rules give: a quest to hand in, a closed request
## the player had heard of (once), a reminder, then a new quest.
static func chief_dialogue() -> Array:
	for quest: Dictionary in with_status("active"):
		if has_items(quest):
			return _line(quest, "COMPLETE")
	for quest: Dictionary in with_status("expired"):
		if GameState.quests.get(quest["id"], "") in ["offered", "active"] and quest["id"] not in GameState.quest_expiry_seen:
			return _line(quest, "EXPIRED")
	var active := with_status("active")
	if not active.is_empty():
		return _line(active[0], "REMINDER")
	return board_dialogue()


## The notice board offers the newest quest not taken yet.
static func board_dialogue() -> Array:
	var available := with_status("available")
	if available.is_empty():
		return []
	var quest: Dictionary = available[-1]
	mark_offered(quest["id"])
	return _line(quest, "OFFER_001")


## Something new for the player at Arthur or the board (for the "!" marks).
static func news_for_chief() -> bool:
	return not with_status("available").is_empty() or with_status("active").any(has_items)


static func _line(quest: Dictionary, part: String) -> Array:
	return [StringName(DIALOGUE % String(quest["id"]).to_lower()), "%s_%s" % [quest["id"], part]]


## The deadline as the calendar shows it: "Spring, Month 1, Day 18".
static func date_text(day_of_year: int) -> String:
	var day := day_of_year
	var month := 0
	while month < TimeManager.MONTH_DAYS.size() - 1 and day > TimeManager.MONTH_DAYS[month]:
		day -= TimeManager.MONTH_DAYS[month]
		month += 1
	var season := TimeManager.SEASON_NAMES[month / TimeManager.MONTHS_PER_SEASON]
	return "%s, Month %d, Day %d" % [season, month % TimeManager.MONTHS_PER_SEASON + 1, day]
