class_name Completion
## How much of the game a player has done, as a percentage of a weighted
## checklist (shown on the profile screen). Parts the game doesn't have yet
## have nothing to count and are left out, so the
## percentage stays meaningful while features are added.
##
## What's been done lives in GameState.progress: kind -> Array of ids
## ("crops", "fish", "tools", "livestock", "areas", "discoveries"); story steps are story
## flags.

## Story steps: meeting each story character and their first conversation.
const STORY_FLAGS: Array[StringName] = [
	&"village_introduction_complete",   # Arthur
	&"merchant_introduction_complete",  # Marcus
	&"main_quest_started",              # Alexander's notice
	&"inventor_deal_accepted",          # Ethan
	&"fisherman_introduction_complete", # Jack
	&"livestock_introduction_complete", # Oliver (from day 14)
]
## Livestock: owning each animal and collecting each product.
const LIVESTOCK: Array[String] = ["chicken", "sheep", "cow", "egg", "wool", "milk"]
const BUYBACK_FLAG := &"land_repurchase_paid"

## Map areas (world units) that count as visited when the player stands in them.
const AREAS := {
	"farm": Rect2(96, 272, 800, 736),
	"village": Rect2(896, 416, 672, 576),
	"campus": Rect2(1600, 416, 688, 576),
	"woods": Rect2(96, 64, 1504, 208),
	"beach": Rect2(96, 1056, 2144, 272),
	"pier": Rect2(1200, 1248, 96, 160),
}
## Things to find that aren't in the other lists ("saucer_flight" comes with
## the saucer).
const DISCOVERIES: Array[String] = ["tree_cut"]

## Milestones a good player passes, and roughly when.
const MILESTONES := [
	[20, "End of spring week 2: met everyone, Ethan's deal, a first fish, about 6 crops, the first drone"],
	[40, "Mid-summer: every spring and summer crop, half the fish, the first sprinklers and a drone kit"],
	[60, "Start of autumn: most tools, every area visited, rarer fish"],
	[80, "Early winter: every crop, almost every fish, all three drones, money close to the buyback"],
	[95, "Before day 365: the land is bought back"],
]

const ITEMS_DIR := "res://data/items/"
const CROPS_DIR := "res://data/crops/"

static var _lists := {}


## The checklist: [{key, name, weight, done, total}], in display order.
static func parts(progress: Dictionary, flags: Dictionary) -> Array:
	var story_done := STORY_FLAGS.filter(func(f: StringName) -> bool: return flags.has(f)).size()
	var result := [
		_part("story", "Story: meet everyone", 15, story_done, STORY_FLAGS.size()),
		_part("buyback", "Buy back the land", 10, 1 if flags.has(BUYBACK_FLAG) else 0, 1),
		_count("crops", "Crops harvested", 20, progress, all_of("crops")),
		_count("fish", "Fish caught", 15, progress, all_of("fish")),
		_count("tools", "Tools, drones and upgrades", 15, progress, all_of("tools")),
		_count("livestock", "Livestock: animals and products", 10, progress, LIVESTOCK),
		_count("quests", "Side quests for the village", 10, progress, Quests.all().map(func(q: Dictionary) -> String: return q["id"])),
		_count("areas", "Places visited", 5, progress, AREAS.keys()),
	]
	if not DISCOVERIES.is_empty():
		result.append(_count("discoveries", "Secrets found", 5, progress, DISCOVERIES))
	return result


## 0-100: each part counts by its weight; parts with nothing to do yet are left out.
static func percent(progress: Dictionary, flags: Dictionary) -> float:
	var weight := 0.0
	var done := 0.0
	for part: Dictionary in parts(progress, flags):
		if part["total"] > 0:
			weight += part["weight"]
			done += part["weight"] * float(part["done"]) / part["total"]
	return 0.0 if weight == 0.0 else 100.0 * done / weight


## Every id of a kind that counts: "crops", "fish" or "tools" (with Ethan's
## upgrades).
static func all_of(kind: String) -> Array:
	if _lists.has(kind):
		return _lists[kind]
	var ids := []
	if kind == "crops":
		for file in _files(CROPS_DIR):
			ids.append(file)
	else:
		var category := ItemData.Category.FISH if kind == "fish" else ItemData.Category.TOOL
		for file in _files(ITEMS_DIR):
			var item := Registry.get_item(StringName(file))
			if item and item.category == category:
				ids.append(file)
		if kind == "tools":
			for upgrades: Array in _upgrades().values():
				for upgrade: Dictionary in upgrades:
					ids.append(str(upgrade["id"]))
	ids.sort()
	_lists[kind] = ids
	return ids


## Area the point is in ("" if none); the pier before the beach around it.
static func area_at(point: Vector2) -> String:
	if AREAS["pier"].has_point(point):
		return "pier"
	for key: String in AREAS:
		if AREAS[key].has_point(point):
			return key
	return ""


static func _count(key: String, label: String, weight: int, progress: Dictionary, all: Array) -> Dictionary:
	var have: Array = progress.get(key, [])
	var done := all.filter(func(id: Variant) -> bool: return str(id) in have).size()
	return _part(key, label, weight, done, all.size())


static func _part(key: String, label: String, weight: int, done: int, total: int) -> Dictionary:
	return {"key": key, "name": label, "weight": weight, "done": done, "total": total}


static func _upgrades() -> Dictionary:
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(Shop.UPGRADES_PATH))
	return data if data is Dictionary else {}


## Resource names (without extension) in a folder, also in an exported game.
static func _files(dir: String) -> Array:
	var names := []
	for file in ResourceLoader.list_directory(dir):
		if file.ends_with(".tres"):
			names.append(file.get_basename())
	return names
