extends Node
## Builds the four demo saves for the presentation (the "Demo profiles" button
## on the title screen in test mode):
##
##   godot --headless --path . res://tools/make_demo_saves.tscn
##
## Each is where a player who plays well would be (the profile milestones):
## 25% late spring, 50% late summer, 80% late autumn, 95% in winter with the
## land bought back. Crops and fish are those of the seasons so far, quests
## those whose time has come, and the farm has a planted field and animals.
## Crops and fish are then added or left out until the profile shows the
## target exactly. Run it again after changing the completion checklist.

const WORLD := "res://src/world/world.tscn"
const OUT_DIR := "res://data/demo_saves/"
const PROFILES := [
	{"percent": 25, "day": 40, "minutes": 9 * 60, "money": 9200, "name": "Robin",
		"avatar": "avatar_4", "areas": ["farm", "village", "beach"], "secrets": [],
		"tools": ["hoe", "watering_can", "sickle", "axe", "fishing_rod"],
		"upgrades": [], "animals": ["chicken", "chicken"], "products": ["chicken"],
		"crop": "potato", "field": Vector2i(6, 4)},
	{"percent": 50, "day": 150, "minutes": 10 * 60, "money": 41800, "name": "Robin",
		"avatar": "avatar_4", "areas": ["farm", "village", "beach", "pier", "campus", "woods"],
		"tools": ["hoe", "watering_can", "sickle", "axe", "fishing_rod", "cultivator", "lawn_mower", "sprinkler"],
		"upgrades": ["drone_range_2"], "animals": ["chicken", "chicken", "chicken", "cow"],
		"products": ["chicken", "egg", "cow", "milk"], "crop": "tomato", "field": Vector2i(8, 5)},
	{"percent": 80, "day": 260, "minutes": 11 * 60, "money": 83500, "name": "Robin",
		"avatar": "avatar_4", "areas": ["farm", "village", "beach", "pier", "campus", "woods"],
		"tools": ["hoe", "watering_can", "sickle", "axe", "fishing_rod", "cultivator", "lawn_mower", "chainsaw", "sprinkler"],
		"upgrades": ["drone_range_2", "drone_range_3", "drone_link"],
		"animals": ["chicken", "chicken", "chicken", "chicken", "cow", "cow", "sheep", "sheep"],
		"products": ["chicken", "egg", "cow", "milk", "sheep", "wool"], "crop": "pumpkin", "field": Vector2i(10, 6)},
	{"percent": 95, "day": 350, "minutes": 12 * 60, "money": 12400, "name": "Robin",
		"avatar": "avatar_4", "areas": ["farm", "village", "beach", "pier", "campus", "woods"],
		"tools": ["hoe", "watering_can", "sickle", "axe", "fishing_rod", "cultivator", "lawn_mower", "chainsaw", "sprinkler"],
		"upgrades": ["drone_range_2", "drone_range_3", "drone_link"],
		"animals": ["chicken", "chicken", "chicken", "chicken", "cow", "cow", "sheep", "sheep"],
		"products": ["chicken", "egg", "cow", "milk", "sheep", "wool"], "crop": "", "field": Vector2i(10, 6),
		"bought_back": true},
]
const STORY_FLAGS: Array[StringName] = [
	&"main_quest_started", &"village_introduction_complete", &"merchant_introduction_complete",
	&"inventor_deal_accepted", &"fisherman_introduction_complete", &"livestock_introduction_complete",
]
## Where the player stands when the save loads: in front of the farmhouse.
const START := Vector2(360, 480)


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT_DIR))
	for profile: Dictionary in PROFILES:
		var data := await _build(profile)
		var path: String = OUT_DIR + "demo_%d.json" % profile["percent"]
		var file := FileAccess.open(path, FileAccess.WRITE)
		file.store_string(JSON.stringify(data, "\t"))
		file.close()
		print("%s: %.1f%% on day %d" % [path, Completion.percent(GameState.progress, GameState.story_flags), profile["day"]])
	get_tree().quit()


func _build(profile: Dictionary) -> Dictionary:
	GameState.new_game()
	TimeManager.day_of_year = profile["day"]
	TimeManager.year = 1
	TimeManager.minutes = profile["minutes"]
	var day: int = profile["day"]
	var season := TimeManager.season
	GameState.player_name = profile["name"]
	GameState.avatar_id = StringName(profile["avatar"])
	for flag in STORY_FLAGS + [&"first_crop_planted", &"first_sleep", &"first_shipment"]:
		GameState.story_flags[flag] = true
	GameState.progress = {}
	for area: String in profile["areas"]:
		GameState.note_progress("areas", area)
	for id: String in profile.get("secrets", ["tree_cut"]):
		GameState.note_progress("discoveries", id)
	for id: String in profile["tools"]:
		GameState.note_progress("tools", id)
		if GameState.inventory.count_item(StringName(id)) == 0:
			GameState.inventory.add_item(Registry.get_item(StringName(id)), 1)
	for id: String in profile["upgrades"]:
		GameState.upgrades.append(id)
		GameState.note_progress("tools", id)
	for id: String in profile["products"]:
		GameState.note_progress("livestock", id)
	for kind: String in profile["animals"]:
		var animal := Livestock.make(kind)
		animal["age"] = int(Livestock.info(kind)["adult_from"]) + 2
		animal["ready"] = true
		GameState.animals.append(animal)
	for kind: String in ["chicken_feed", "cow_hay", "sheep_grass"]:
		GameState.trough[kind] = 6
	# Quests: done when their time has come and gone; the current one taken.
	for quest: Dictionary in Quests.all():
		if int(quest["deadline"]) < day and day > 60:
			GameState.quests[quest["id"]] = "completed"
			GameState.note_progress("quests", quest["id"])
		elif int(quest["day"]) <= day:
			GameState.quests[quest["id"]] = "active"
	if profile.get("bought_back", false):
		GameState.story_flags[&"land_repurchase_paid"] = true
	GameState.money = profile["money"]
	# Crops and fish of the seasons so far, in that order, then fine-tuned.
	var crops := _in_season("crops", season)
	var fish := _in_season("fish", season)
	fish.sort_custom(func(a: String, b: String) -> bool: return _price(a) < _price(b))
	var later_crops := _in_season("crops", 3).filter(func(id: String) -> bool: return id not in crops)
	# The rarest fish is left for the last few percent (with the saucer flight).
	var rarest: String = _in_season("fish", 3).reduce(func(a: String, b: String) -> String: return a if _price(a) >= _price(b) else b)
	fish.erase(rarest)
	var later_fish := _in_season("fish", 3).filter(func(id: String) -> bool: return id not in fish and id != rarest)
	# A little over the target: the profile shows the percentage rounded down.
	await _tune(float(profile["percent"]) + 0.4, crops, fish, later_crops + later_fish)
	_stock_backpack(profile, season)
	await _plant_field(profile)
	return {
		"version": SaveManager.SAVE_VERSION,
		"time": TimeManager.get_save_data(),
		"state": GameState.get_save_data(),
		"world": {"level": WORLD, "x": START.x, "y": START.y},
		"demo": true,
	}


## Ids of crops or fish that come in this season or an earlier one.
func _in_season(kind: String, season: int) -> Array:
	var ids := []
	for id: String in Completion.all_of(kind):
		var seasons := 0
		if kind == "crops":
			var crop := Registry.get_crop(StringName(id))
			seasons = crop.seasons if crop else 0
		else:
			seasons = int(Registry.get_item(StringName(id)).get("seasons"))
		for s in season + 1:
			if seasons & (1 << s):
				ids.append(id)
				break
	return ids


func _price(id: String) -> int:
	return Registry.get_item(StringName(id)).sell_price


## Adds crops and fish (the cheap fish first) until the profile reaches
## `target`, keeping the two in step.
func _tune(target: float, crops: Array, fish: Array, later: Array) -> void:
	var c := 0
	var f := 0
	while _percent() < target - 0.25 and (c < crops.size() or f < fish.size()):
		var crop_share := float(c) / maxf(crops.size(), 1)
		var fish_share := float(f) / maxf(fish.size(), 1)
		if c < crops.size() and (crop_share <= fish_share or f >= fish.size()):
			GameState.note_progress("crops", crops[c])
			c += 1
		else:
			GameState.note_progress("fish", fish[f])
			f += 1
	# Still short (everything of the seasons so far is in): side quests ahead.
	for quest: Dictionary in Quests.all():
		if _percent() >= target - 0.25:
			break
		if GameState.quests.get(quest["id"], "") != "completed":
			GameState.quests[quest["id"]] = "completed"
			GameState.note_progress("quests", quest["id"])
	# Still short: a head start on next season's crops and fish.
	for id: String in later:
		if _percent() >= target - 0.25:
			break
		GameState.note_progress("crops" if Registry.get_crop(StringName(id)) else "fish", id)
	# Over: take the last crop or fish back while that gets closer.
	while _percent() > target + 0.25:
		var before := _percent()
		var list: Array = GameState.progress.get("crops", []) if c >= f else GameState.progress.get("fish", [])
		if list.is_empty():
			break
		var removed: String = list.pop_back()
		if absf(_percent() - target) > absf(before - target):
			list.append(removed)
			break


func _percent() -> float:
	return Completion.percent(GameState.progress, GameState.story_flags)


func _stock_backpack(profile: Dictionary, season: int) -> void:
	var seeds := {0: "parsnip_seeds", 1: "corn_seeds", 2: "pumpkin_seeds", 3: "snow_pea_seeds"}
	GameState.inventory.add_item(Registry.get_item(StringName(seeds[season])), 20)
	for id: String in GameState.progress.get("fish", []).slice(0, 3):
		GameState.inventory.add_item(Registry.get_item(StringName(id)), 2)
	for id: String in ["wood", "stone"]:
		GameState.inventory.add_item(Registry.get_item(StringName(id)), 24)


## A tilled, planted, watered field (with sprinklers when owned) in front of
## the house, on ground the farm can till, the rest of the farm cleared.
func _plant_field(profile: Dictionary) -> void:
	GameState.farm.debris_generated = true
	GameState.farm.debris.clear()
	var level := (load(WORLD) as PackedScene).instantiate()
	add_child(level)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var grid := get_tree().get_first_node_in_group(FarmGrid.GROUP) as FarmGrid
	var size: Vector2i = profile["field"]
	var top := _find_field(grid, size)
	var crop_id := StringName(profile["crop"])
	var crop := Registry.get_crop(crop_id) if crop_id != &"" else null
	for y in size.y:
		for x in size.x:
			var cell := top + Vector2i(x, y)
			GameState.farm.till(cell)
			if crop and (x + y) % 7 != 6:
				GameState.farm.plant(cell, crop_id)
				var tile := GameState.farm.get_tile(cell)
				tile.days_grown = clampi(crop.get_total_days() - 1 - (x % 3), 0, crop.get_total_days())
				GameState.farm.water(cell)
	if "sprinkler" in profile["tools"]:
		for x in range(1, size.x, 4):
			var cell := top + Vector2i(x, size.y / 2)
			if GameState.farm.get_tile(cell) and not GameState.farm.get_tile(cell).has_crop():
				GameState.farm.place_sprinkler(cell, 1)
	level.queue_free()
	await get_tree().process_frame


func _find_field(grid: FarmGrid, size: Vector2i) -> Vector2i:
	var best := grid.area.position
	var best_distance := INF
	var door := grid.world_to_cell(START)
	for y in range(grid.area.position.y, grid.area.end.y - size.y + 1):
		for x in range(grid.area.position.x, grid.area.end.x - size.x + 1):
			var top := Vector2i(x, y)
			var ok := true
			for dy in size.y:
				for dx in size.x:
					if not grid.can_till(top + Vector2i(dx, dy), true):
						ok = false
						break
				if not ok:
					break
			var distance := (top - door).length()
			if ok and distance < best_distance:
				best = top
				best_distance = distance
	return best
