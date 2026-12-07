class_name NpcSchedule
## When and where villagers are out, from data/npc_schedules.json (see its
## "about"). NPC nodes look up their own schedule by node name.

const PATH := "res://data/npc_schedules.json"
const WEATHER_NAMES := ["clear", "rain", "wind", "leaves", "snow"]

static var _data := {}


static func has_schedule(node_name: String) -> bool:
	return _schedules().has(node_name)


## The block that applies now for `node_name`, or {} when they aren't out.
## The result has "area" (a Rect2) and "mode" ("wander", "stand" or "fish").
static func block_for(node_name: String, hour: int, weekday: int, season: int, weather: int) -> Dictionary:
	for block: Dictionary in _schedules().get(node_name, []):
		if hour < int(block["from"]) or hour >= int(block["to"]):
			continue
		var days := str(block.get("days", "all"))
		if (days == "weekdays" and weekday >= 5) or (days == "weekends" and weekday < 5):
			continue
		if block.has("seasons") and season not in block["seasons"].map(func(x: Variant) -> int: return int(x)):
			continue
		if WEATHER_NAMES[weather] in block.get("not_weather", []):
			continue
		var r: Array = _load().get("areas", {}).get(str(block["area"]), [0, 0, 0, 0])
		return {"area": Rect2(r[0], r[1], r[2], r[3]), "area_name": str(block["area"]), "mode": str(block.get("mode", "wander"))}
	return {}


static func _schedules() -> Dictionary:
	return _load().get("schedules", {})


static func _load() -> Dictionary:
	if _data.is_empty() and FileAccess.file_exists(PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
		if parsed is Dictionary:
			_data = parsed
	return _data
