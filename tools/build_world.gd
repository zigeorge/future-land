extends Node
## Builds src/world/world.tscn, the one connected map (farm, village,
## government campus, northern forest and beach), following the Future Land
## town map. Run it once from the project folder:
##
##   godot --headless --path . res://tools/build_world.tscn
##
## After that, world.tscn is edited by hand in Godot. Running this again
## overwrites those edits.
##
## The story characters and their settings are copied from the old farm,
## village and beach scenes while they still exist.

const OUT := "res://src/world/world.tscn"
const W := 150
const H := 100
const T := 16  # world units per cell

enum G { GRASS, FOREST, DIRT, PAVING, SAND, WATER, DEEP, ROCK, THICKET, BRIDGE, PIER }

const PROPS := "res://src/world/props/"
const WORLD_PROPS := "res://src/world/props/world/"
const CLIFF_TOP := 63      # first row of the cliff band above the beach
const RIVER_TOP := 12      # the river starts at the waterfall here
const PUB := Vector2(78 * T + 8, 76 * T)
const PIER_TOP := 82 * T   # top of the pier picture
## Where the pier picture's walkway and end platform are.
var PIER_CELLS: Array[Vector2i] = []
const TREES := ["tree_pine", "tree_oak", "tree_maple", "tree_oak_2", "tree_pine", "tree_cherry"]

var ground := {}  # Vector2i -> G
var root: Level
var entities: Node2D
var flat: Node2D  # pictures you walk over: cliff faces, bridge, pier, deck...
var rng := RandomNumberGenerator.new()
var _scenes := {}
var _names := {}
var _blocked := {}  # cells with something placed (no trees, no decor)


func _ready() -> void:
	rng.seed = 2070
	# The walkway, from the deck steps (only where it's water) to the
	# platform; the cells match the planks so nobody stands on the water.
	for y in range(78, 87):
		for x in range(77, 80):
			PIER_CELLS.append(Vector2i(x, y))
	for y in range(86, 88):
		for x in range(75, 81):
			PIER_CELLS.append(Vector2i(x, y))
	_paint()
	_build()
	var packed := PackedScene.new()
	var err := packed.pack(root)
	if err == OK:
		err = ResourceSaver.save(packed, OUT)
	if err == OK:
		_drop_copied_settings()
	print("build_world: %s (%s)" % [OUT, error_string(err)])
	get_tree().quit(0 if err == OK else 1)


# --- Ground ------------------------------------------------------------------

func _paint() -> void:
	_rect(0, 0, W, H, G.GRASS)
	# Northern forest and the thick forest round the north and west edges.
	for x in range(0, 101):
		var forest_to := 17 + int(2.5 * sin(x * 0.17) + 1.5 * sin(x * 0.53))
		_rect(x, 0, 1, forest_to, G.FOREST)
		_rect(x, 0, 1, 5 + int(1.5 * sin(x * 0.31) + sin(x * 0.9)), G.THICKET)
	for y in range(0, 64):
		_rect(0, y, 6 + int(1.5 * sin(y * 0.37) + sin(y * 0.8)), 1, G.THICKET)
	# Mountains: north-east corner and down the east side.
	_rect(96, 0, W - 96, 5, G.ROCK)
	for x in range(96, W):
		var depth := 5 + int(6.0 * (0.5 + 0.5 * sin(x * 0.21)) + (x - 96) * 0.12)
		_rect(x, 0, 1, depth, G.ROCK)
	_rect(143, 0, 7, 66, G.ROCK)
	for y in range(10, 66):
		_rect(143 - int(2.5 + 2.0 * sin(y * 0.33)), y, 3, 1, G.ROCK)
	# Cliffs between the land and the beach (a straight band for the cliff
	# wall pictures), with gaps for three paths.
	_rect(0, CLIFF_TOP, 143, 66 - CLIFF_TOP, G.ROCK)
	_rect(8, CLIFF_TOP - 1, 7, 8, G.GRASS)    # farm -> beach
	_rect(76, CLIFF_TOP - 1, 5, 8, G.PAVING)  # village -> tavern
	_rect(127, CLIFF_TOP - 1, 3, 8, G.PAVING) # campus -> beach
	_rect(0, 62, 6, 26, G.ROCK)
	_rect(140, 62, 10, 26, G.ROCK)
	# Beach and sea.
	_rect(6, 66, 134, 20, G.SAND)
	for x in range(0, W):
		var shore := 83 + int(1.6 * sin(x * 0.23) + 0.8 * sin(x * 0.71))
		_rect(x, shore, 1, H - shore, G.WATER)
		_rect(x, shore + 4, 1, H - shore - 4, G.DEEP)
	for spot in [Vector2i(2, 70), Vector2i(4, 80), Vector2i(146, 72), Vector2i(144, 82)]:
		_ellipse(spot, Vector2(3, 3), G.ROCK)
	# River from the mountains to the sea, with a bridge on the village road.
	var river := [Vector2(116, 0), Vector2(115, 8), Vector2(111, 16), Vector2(106, 26), Vector2(104, 36),
		Vector2(105, 46), Vector2(108, 56), Vector2(113, 66), Vector2(119, 76), Vector2(124, 84), Vector2(126, 92)]
	_line(river, 5.0, G.WATER, 8.0)
	for cell: Vector2i in ground.keys():  # it starts at the waterfall
		if cell.y < RIVER_TOP and ground[cell] == G.WATER:
			ground[cell] = G.ROCK
	for y in range(37, 40):  # the same rows as the road and the drawn deck
		for x in range(96, 116):
			if ground.get(Vector2i(x, y)) == G.WATER:
				ground[Vector2i(x, y)] = G.BRIDGE

	# Farm: dirt yard, path east to the village and south-west to the beach.
	_line([Vector2(22, 28), Vector2(22, 31), Vector2(56, 31)], 3.0, G.DIRT)
	_line([Vector2(22, 31), Vector2(11, 31), Vector2(11, 58), Vector2(12, 68)], 3.0, G.DIRT)
	_line([Vector2(30, 31), Vector2(30, 17), Vector2(40, 10), Vector2(70, 8), Vector2(90, 12), Vector2(92, 17), Vector2(84, 20)], 2.4, G.DIRT)
	_ellipse(Vector2i(46, 45), Vector2(5.2, 4.2), G.WATER)

	# Village: a big round square with a fountain pool, buildings round it.
	_rect(56, 30, 14, 3, G.PAVING)       # west street (from the farm)
	_ellipse(Vector2i(78, 38), Vector2(9.5, 9.5), G.PAVING)
	_rect(63, 30, 9, 4, G.PAVING)        # in front of the workshop
	_rect(84, 30, 10, 4, G.PAVING)       # in front of the shop
	_rect(86, 37, 20, 3, G.PAVING, true)  # east street to the bridge
	_rect(90, 40, 7, 2, G.PAVING)        # in front of the bank
	_rect(76, 46, 5, 14, G.PAVING)       # south street to the tavern
	_rect(59, 54, 39, 3, G.PAVING)       # lane in front of the south houses
	_rect(58, 41, 12, 3, G.PAVING)       # lane in front of the west houses
	# Government campus across the bridge.
	_rect(100, 37, 23, 3, G.PAVING, true)
	_ellipse(Vector2i(127, 40), Vector2(6.5, 6.5), G.PAVING)
	_rect(119, 30, 17, 5, G.PAVING)
	_rect(126, 45, 3, 14, G.PAVING)
	_ellipse(Vector2i(137, 49), Vector2(3.4, 2.4), G.WATER)
	# Beach: path down to the tavern and its pier.
	_rect(76, 66, 5, 3, G.PAVING)
	for cell in PIER_CELLS:
		if ground.get(cell) in [G.WATER, G.DEEP]:
			ground[cell] = G.PIER


## `on_land`: leave water and bridges as they are.
func _rect(x: int, y: int, w: int, h: int, g: int, on_land := false) -> void:
	for cx in range(maxi(x, 0), mini(x + w, W)):
		for cy in range(maxi(y, 0), mini(y + h, H)):
			if on_land and ground.get(Vector2i(cx, cy)) in [G.WATER, G.DEEP, G.BRIDGE]:
				continue
			ground[Vector2i(cx, cy)] = g


func _ellipse(center: Vector2i, radius: Vector2, g: int) -> void:
	for cx in range(center.x - int(radius.x) - 1, center.x + int(radius.x) + 2):
		for cy in range(center.y - int(radius.y) - 1, center.y + int(radius.y) + 2):
			var d := Vector2(cx - center.x, cy - center.y) / radius
			if d.length() <= 1.0 and cx >= 0 and cy >= 0 and cx < W and cy < H:
				ground[Vector2i(cx, cy)] = g


func _wavy_band(x0: int, x1: int, y: int, amp: int, g: int) -> void:
	for x in range(x0, x1):
		_rect(x, y, 1, int(amp * (0.5 + 0.5 * sin(x * 0.3))), g)


## A thick line through `points` (cells); the width grows to `end_width`.
func _line(points: Array, width: float, g: int, end_width := -1.0) -> void:
	var total := 0.0
	for i in points.size() - 1:
		total += (points[i + 1] - points[i]).length()
	var run := 0.0
	for i in points.size() - 1:
		var a: Vector2 = points[i]
		var b: Vector2 = points[i + 1]
		var length := (b - a).length()
		var lo := Vector2(minf(a.x, b.x), minf(a.y, b.y)) - Vector2.ONE * 6
		var hi := Vector2(maxf(a.x, b.x), maxf(a.y, b.y)) + Vector2.ONE * 6
		for cx in range(int(lo.x), int(hi.x) + 1):
			for cy in range(int(lo.y), int(hi.y) + 1):
				if cx < 0 or cy < 0 or cx >= W or cy >= H:
					continue
				var c := Vector2(cx, cy)
				var t := clampf((c - a).dot(b - a) / maxf(length * length, 0.001), 0.0, 1.0)
				var along := (run + t * length) / maxf(total, 0.001)
				var half := lerpf(width, end_width if end_width > 0 else width, along) / 2.0
				if c.distance_to(a.lerp(b, t)) <= half:
					ground[Vector2i(cx, cy)] = g
		run += length


# --- Scene -------------------------------------------------------------------

func _build() -> void:
	root = Level.new()
	root.name = "World"
	root.bounds = Rect2i(0, 0, W * T, H * T)

	var map := TileMapLayer.new()
	map.name = "GroundMap"
	map.tile_set = load("res://src/world/terrain/ground_types.tres")
	_add(root, map)
	for cell: Vector2i in ground:
		map.set_cell(cell, 0, Vector2i(ground[cell], 0))

	var terrain := Terrain.new()
	terrain.name = "Terrain"
	terrain.size_cells = Vector2i(W, H)
	_add(root, terrain)
	terrain.map = map

	var decor := TileMapLayer.new()
	decor.name = "Decor"
	decor.tile_set = load("res://assets/art/tilesets/world_tileset.tres")
	decor.scale = Vector2.ONE * 0.125
	decor.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_add(root, decor)

	flat = Node2D.new()
	flat.name = "GroundDetails"
	_add(root, flat)

	var old_farm := (load("res://tools/old_maps/farm.tscn") as PackedScene).instantiate()
	var old_village := (load("res://tools/old_maps/village.tscn") as PackedScene).instantiate()
	var old_beach := (load("res://tools/old_maps/beach.tscn") as PackedScene).instantiate()

	var grid := old_farm.get_node("FarmGrid").duplicate() as Node2D
	grid.set("area", Rect2i(16, 35, 24, 20))
	_add(root, grid)

	entities = Node2D.new()
	entities.name = "Entities"
	entities.y_sort_enabled = true
	_add(root, entities)
	var player := (load("res://src/entities/player/player.tscn") as PackedScene).instantiate()
	player.name = "Player"
	_add(entities, player)

	# Farm.
	var house := _prop("house_farm", Vector2(360, 448), "HouseFarm", 1.5)
	var door := old_farm.get_node("Entities/FarmhouseDoor").duplicate() as Node2D
	door.position = house.position + Vector2(0, -4)
	_add(entities, door)
	for child in door.get_children():
		child.owner = root
	_prop("shipping_bin", house.position + Vector2(-52, 30), "ShippingBin")
	_prop("solar_panel", house.position + Vector2(58, -2))
	_prop("solar_panel", house.position + Vector2(86, -2))
	_prop("scarecrow", Vector2(28 * T, 44 * T))
	_prop("sign", Vector2(13 * T + 8, 57 * T), "SignToBeach")
	for item in [["barrel", -96, 14], ["crate_stack", -112, 18], ["grain_sack", -80, 26], ["crate", 120, 6]]:
		_prop(item[0], house.position + Vector2(item[1], item[2]))
	_field_fence(Rect2i(15, 33, 26, 23), 21, 24)
	_npc(old_farm, "Entities/NPC", house.position + Vector2(44, 34), "Alexander")
	_npc(old_farm, "Entities/NPC2", house.position + Vector2(140, 60), "EthanVisiting")
	# Arthur and Marcus visit the farm on day 2 (see the FarmVisit nodes below).
	var chief_visit := _npc(old_village, "Entities/NPC", house.position + Vector2(160, 60), "ArthurVisiting")
	chief_visit.set("dialogue_id", &"village_introduction")  # Zheng's, reworded for the visit
	chief_visit.set("repeat_dialogue_id", &"")
	chief_visit.set("appear_from_day", 2)
	chief_visit.set("requires_flag", &"main_quest_started")
	chief_visit.set("hidden_by_flag", &"village_introduction_complete")
	var merchant_visit := _npc(old_village, "Entities/NPC2", house.position + Vector2(180, 60), "MarcusVisiting")
	merchant_visit.set("dialogue_id", &"merchant_introduction")
	merchant_visit.set("repeat_dialogue_id", &"")
	merchant_visit.set("appear_from_day", 2)
	merchant_visit.set("requires_flag", &"village_introduction_complete")
	merchant_visit.set("hidden_by_flag", &"merchant_introduction_complete")

	# Village.
	_prop("house_chief", Vector2(78 * T + 8, 28 * T), "HouseChief", 1.5)
	_prop("house_workshop", Vector2(67 * T + 8, 31 * T), "Workshop", 1.5)
	_prop("house_shop", Vector2(89 * T, 31 * T), "HouseShop", 1.5)
	_prop("house_bank", Vector2(93 * T + 8, 46 * T), "HouseBank", 1.5)
	_prop("house_villager_teal", Vector2(65 * T, 41 * T), "HouseTeal", 1.5)
	_prop("house_villager_tall", Vector2(59 * T + 8, 41 * T), "HouseTall", 1.5)
	_prop("house_villager_porch", Vector2(63 * T + 8, 54 * T), "HousePorch", 1.5)
	_prop("house_villager_green_modern", Vector2(70 * T + 8, 54 * T), "HouseGreen", 1.5)
	_prop("house_villager_rustic", Vector2(86 * T + 8, 54 * T), "HouseRustic", 1.5)
	_prop("house_villager_orange", Vector2(93 * T, 54 * T), "HouseOrange", 1.5)
	_prop("scarecrow", Vector2(72 * T, 31 * T + 8))
	var square := Vector2(78 * T + 8, 38 * T + 8)
	_prop("fountain", square + Vector2(0, 40), "Fountain")
	for angle in [45, 135, 225, 315]:
		var dir := Vector2.from_angle(deg_to_rad(angle))
		_prop("street_lamp", square + dir * 140)
		_prop("flower_bed_round", square + dir * 96 + Vector2(0, 20))
	for spot in [Vector2(-56, 92), Vector2(56, 92), Vector2(-56, -62), Vector2(56, -62)]:
		_prop("bench", square + spot)
	for spot in [Vector2(60, 34), Vector2(98, 34), Vector2(99, 50), Vector2(73, 48), Vector2(56, 50), Vector2(100, 56)]:
		_prop("tree_cherry", spot * T)
	for house_name in ["HouseTeal", "HouseTall", "HousePorch", "HouseGreen", "HouseRustic", "HouseOrange"]:
		var home := entities.get_node(house_name) as Node2D
		_prop("flower_pot", home.position + Vector2(-34, 6))
		_prop("flower_pot", home.position + Vector2(34, 6))
	_prop("flower_bed_long", Vector2(78 * T + 8, 28 * T + 26))
	_prop("notice_board", Vector2(86 * T + 8, 36 * T), "NoticeBoard")  # village news (Arthur mentions it)
	for item in [["barrel", Vector2(93 * T + 8, 31 * T + 4)], ["crate", Vector2(95 * T, 31 * T + 6)], ["crate_stack", Vector2(63 * T, 31 * T + 4)]]:
		_prop(item[0], item[1])
	# In the village only after they've visited the farm (day 2).
	var arthur := _npc(old_village, "Entities/NPC", Vector2(78 * T + 8, 31 * T + 14), "Arthur")
	arthur.set("requires_flag", &"village_introduction_complete")
	arthur.set("news_dialogue_id", &"livestock_store_announcement")  # day 14, once
	arthur.set("news_flag", &"livestock_announcement_complete")
	arthur.set("news_from_day", 14)
	_npc(old_village, "Entities/NPC2", Vector2(87 * T, 33 * T), "Marcus").set("requires_flag", &"merchant_introduction_complete")
	_npc(old_village, "Entities/NPC3", Vector2(69 * T + 8, 33 * T), "Ethan")
	_npc(old_village, "Entities/Banker", Vector2(90 * T, 41 * T + 8), "Banker")
	var wander := {
		"VillagerGranny": Rect2(71 * T, 32 * T, 14 * T, 3 * T),
		"VillagerBaker": Rect2(71 * T, 42 * T, 14 * T, 4 * T),
		"VillagerGirlPigtail": Rect2(60 * T, 55 * T, 36 * T, 2 * T),
		"VillagerTeacher": Rect2(58 * T, 42 * T, 10 * T, 2 * T),
		"VillagerGardener": Rect2(112 * T, 44 * T, 10 * T, 12 * T),
		"VillagerBotanist": Rect2(40 * T, 9 * T, 40 * T, 6 * T),
		"VillagerLittleBoy": Rect2(84 * T, 37 * T, 8 * T, 10 * T),
		"VillagerMechanic": Rect2(115 * T, 36 * T, 18 * T, 10 * T),
	}
	for villager: String in wander:
		var r: Rect2 = wander[villager]
		var npc := _npc(old_village, "Entities/" + villager, r.get_center(), villager)
		npc.set("wander_area", r)

	# Government campus.
	_prop("house_government", Vector2(127 * T + 8, 30 * T), "HouseGovernment", 1.8)
	var plaza := Vector2(127 * T + 8, 40 * T + 8)
	_prop("monument", plaza + Vector2(0, 30), "Monument")
	_prop("banner_pole", Vector2(120 * T, 32 * T))
	_prop("banner_pole", Vector2(135 * T, 32 * T))
	_prop("hover_pad", Vector2(138 * T, 43 * T), "HoverPad")
	# Alexander's saucer, parked on the pad; on weekdays he stands in front of
	# it (data/npc_schedules.json).
	var parked := Sprite2D.new()
	parked.name = "ParkedSaucer"
	parked.texture = SaucerArrival.SAUCER
	parked.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	parked.scale = Vector2.ONE * SaucerArrival.SAUCER_WIDTH / SaucerArrival.SAUCER.get_width()
	parked.offset = Vector2(0, -SaucerArrival.SAUCER.get_height() / 2.0)
	parked.position = Vector2(138 * T, 43 * T - 2)
	_add(entities, parked)
	var official := _npc(old_farm, "Entities/NPC", Vector2(2180, 705), "AlexanderCampus")
	official.set("dialogue_id", &"")
	official.set("done_flag", &"")
	official.set("repeat_dialogue_id", &"")
	official.set("auto_talk", false)
	official.set("appear_from_day", 2)
	official.set("requires_flag", &"main_quest_started")
	official.set("hidden_by_flag", &"")
	official.set("greetings", PackedStringArray(["The deadline hasn't moved, I'm afraid.", "Good day. How is the farm coming along?", "The expansion plans keep my office busy."]))
	official.scale = Vector2.ONE * SaucerArrival.BUILD
	var joyride := SaucerFlight.new()
	joyride.name = "SaucerFlight"
	_add(root, joyride)
	joyride.saucer = parked
	joyride.owner_npc = official
	for angle in [45, 135, 225, 315]:
		_prop("street_lamp", plaza + Vector2.from_angle(deg_to_rad(angle)) * 98)
	for spot in [Vector2(-40, 14), Vector2(40, 14)]:
		_prop("flower_bed_round", plaza + spot + Vector2(0, -78))

	# Beach.
	_flat("tavern_deck", PUB + Vector2(0, 58))
	_prop("house_pub", PUB, "HousePub", 1.6)
	_prop("sign", Vector2(82 * T, 69 * T), "SignBeach")
	_prop("cafe_set", PUB + Vector2(150, 40), "CafeSet")
	_prop("cafe_set", PUB + Vector2(-150, 40), "CafeSet")
	# Its top meets the tavern deck's steps (no sand gap between them).
	var pier := _flat("wooden_pier", Vector2(78 * T + 6, PIER_TOP + 126), "Pier")
	pier.scale = Vector2.ONE * 1.4
	_npc(old_beach, "Entities/NPC", Vector2(76 * T + 6, 87 * T + 4), "Jack")  # the platform's left side: the walkway stays clear
	_beach_details()
	var kid := _npc(old_beach, "Entities/VillagerBoyBackpack", Vector2(40 * T, 75 * T), "VillagerBoyBackpack")
	kid.set("wander_area", Rect2(20 * T, 70 * T, 50 * T, 10 * T))
	var finds := old_beach.get_node("Entities/Finds").duplicate() as Node2D
	finds.set("area", Rect2i(10, 70, 62, 11))
	_add(entities, finds)

	# Rainy-day things (after the trees, so the random placements stay the same).
	var rainy := [["umbrella_stand", Vector2(1470, 512)], ["umbrella_stand", Vector2(1330, 1226)], ["rain_barrel", Vector2(990, 660)], ["rain_barrel", Vector2(1334, 868)]]
	_cliffs()
	_bridge()
	_waterfall()
	_ponds()
	_mountains()
	_trees()
	_decorate(decor)
	for item in rainy:
		_prop(item[0], item[1])
	_livestock(old_village)
	var markers := QuestMarkers.new()
	markers.name = "QuestMarkers"
	_add(root, markers)

	var arrival := SaucerArrival.new()
	arrival.name = "SaucerArrival"
	_add(root, arrival)
	arrival.npc = entities.get_node("Alexander")

	# Story visits to the farm: Ethan on day 4; Arthur by car on the evening
	# of day 2, and Marcus walking in as she drives off.
	var visits := {}
	for item in [["EthanVisit", "EthanVisiting", 6, false], ["ArthurVisit", "ArthurVisiting", 17, true], ["MarcusVisit", "MarcusVisiting", 17, false]]:
		var visit := FarmVisit.new()
		visit.name = item[0]
		_add(root, visit)
		visit.npc = entities.get_node(item[1])
		visit.from_hour = item[2]
		visit.by_car = item[3]
		visits[item[0]] = visit
	visits["ArthurVisit"].next = visits["MarcusVisit"]

	var spawns := Node2D.new()
	spawns.name = "SpawnPoints"
	_add(root, spawns)
	var spawn := Marker2D.new()
	spawn.name = "Default"
	spawn.position = house.position + Vector2(0, 18)
	_add(spawns, spawn)

	var walls := StaticBody2D.new()
	walls.name = "Bounds"
	_add(root, walls)
	for side in [[Vector2.DOWN, 0.0], [Vector2.UP, -H * T], [Vector2.RIGHT, 0.0], [Vector2.LEFT, -W * T]]:
		var shape := CollisionShape2D.new()
		var boundary := WorldBoundaryShape2D.new()
		boundary.normal = side[0]
		boundary.distance = side[1]
		shape.shape = boundary
		_add(walls, shape)

	for old in [old_farm, old_village, old_beach]:
		old.free()


func _add(parent: Node, node: Node) -> void:
	if _names.has(node.name):
		_names[node.name] += 1
		node.name = "%s%d" % [node.name, _names[node.name]]
	else:
		_names[node.name] = 1
	parent.add_child(node)
	node.owner = root


func _prop(scene: String, at: Vector2, node_name := "", size := 1.0) -> Node2D:
	var node := _make(scene, at, node_name, size)
	_add(entities, node)
	_block(at, 2 if not scene.begins_with("house") else int(4 * size))
	return node


## A picture on the ground layer, under everything that stands (no blocking).
func _flat(scene: String, at: Vector2, node_name := "") -> Node2D:
	var node := _make(scene, at, node_name, 1.0)
	_add(flat, node)
	return node


func _make(scene: String, at: Vector2, node_name: String, size: float) -> Node2D:
	if not _scenes.has(scene):
		var path := WORLD_PROPS + scene + ".tscn"
		_scenes[scene] = load(path if ResourceLoader.exists(path) else PROPS + scene + ".tscn")
	var node := (_scenes[scene] as PackedScene).instantiate() as Node2D
	node.position = at
	node.scale = Vector2.ONE * size
	node.name = node_name if node_name != "" else scene.to_pascal_case()
	return node


func _npc(old_level: Node, path: String, at: Vector2, node_name: String) -> Node2D:
	var npc := old_level.get_node(path).duplicate() as Node2D
	npc.position = at
	npc.name = node_name
	_add(entities, npc)
	_block(at, 1)
	return npc


func _block(at: Vector2, radius: int) -> void:
	var c := Vector2i(at / T)
	for x in range(c.x - radius, c.x + radius + 1):
		for y in range(c.y - radius - 1, c.y + 1):
			_blocked[Vector2i(x, y)] = true


func _g(cell: Vector2i) -> int:
	return ground.get(cell, G.GRASS)


## Thick forest is filled with trees; the northern forest and a few spots in
## the open get some; mountain tops get pines.
func _trees() -> void:
	var clumps := FastNoiseLite.new()
	clumps.seed = 7
	clumps.frequency = 0.09
	var y := 4
	var row := 0
	while y < H * T:
		var x := (row % 2) * 13
		while x < W * T:
			var at := Vector2(x + rng.randf_range(-5, 5), y + rng.randf_range(-3, 3)).round()
			var cell := Vector2i((at - Vector2(0, 1)) / T)
			var g := _g(cell)
			var chance := 0.0
			var clump := clumps.get_noise_2dv(Vector2(cell)) > 0.3
			match g:
				G.THICKET: chance = 1.0
				G.FOREST: chance = 0.3 if clump else 0.1
				G.ROCK: chance = 0.05 if cell.y < 30 or cell.x > 140 else 0.0
				G.GRASS:
					if _open_ground(cell):
						chance = 0.35 if clump else 0.01
			if chance > 0.0 and rng.randf() < chance and not _blocked.has(cell) and _clear_around(cell):
				var kinds: Array = TREES if g != G.THICKET else TREES.slice(0, 5)  # no cherries in the thick forest
				var kind: String = "tree_pine" if g == G.ROCK else kinds[rng.randi() % kinds.size()]
				_prop(kind, at.round())
			elif not _blocked.has(cell) and _boulder_spot(cell, g) and rng.randf() < 0.05:
				var rock := _prop(["boulder_small", "boulder_medium", "boulder_large"][rng.randi() % 3], at.round())
				rock.get_node("Sprite2D").flip_h = rng.randf() < 0.5
			elif g == G.FOREST and not _blocked.has(cell) and _clear_around(cell) and rng.randf() < 0.03:
				_prop(["stump", "log", "stump_sprout"][rng.randi() % 3], at.round())
			x += 26
		y += 20
		row += 1


## Open grass where trees may grow: not the field, the farmyard or the
## middle of the village.
func _open_ground(cell: Vector2i) -> bool:
	for keep_clear in [Rect2i(14, 32, 28, 24), Rect2i(14, 22, 20, 12), Rect2i(57, 26, 40, 32), Rect2i(118, 26, 20, 22)]:
		if keep_clear.has_point(cell):
			return false
	return true


## Boulders: on the beach below the cliffs, in the forest and on rough grass.
func _boulder_spot(cell: Vector2i, g: int) -> bool:
	if g == G.SAND:
		return _g(cell + Vector2i(0, -3)) == G.ROCK or _g(cell + Vector2i(-2, 0)) == G.ROCK or _g(cell + Vector2i(2, 0)) == G.ROCK
	if g == G.FOREST:
		return _clear_around(cell)
	return g == G.GRASS and _open_ground(cell) and _clear_around(cell) and _g(cell + Vector2i(0, 2)) == G.ROCK


func _clear_around(cell: Vector2i) -> bool:
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			var g := _g(cell + Vector2i(dx, dy))
			if g in [G.DIRT, G.PAVING, G.WATER, G.DEEP, G.BRIDGE, G.PIER, G.SAND]:
				return false
	return true


## Grass tufts on open grass, flowering bushes along paved streets.
func _decorate(decor: TileMapLayer) -> void:
	for cell: Vector2i in ground:
		var g: int = ground[cell]
		if _blocked.has(cell) or Rect2i(16, 34, 24, 21).has_point(cell):
			continue
		if g == G.GRASS or g == G.FOREST:
			if rng.randf() < 0.035 and _clear_around(cell):
				decor.set_cell(cell, 2, Vector2i(rng.randi() % 4, rng.randi() % 4))
			elif rng.randf() < 0.14 and _next_to(cell, G.PAVING):
				decor.set_cell(cell, 3, Vector2i(rng.randi() % 4, rng.randi() % 3))


func _next_to(cell: Vector2i, g: int) -> bool:
	for d in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
		if _g(cell + d) == g:
			return true
	return false


# --- Pictures for cliffs, water and the beach ----------------------------------

## Cliff wall pictures along the band above the beach: an end piece where a
## wall stops at a path or the river, straight sections between.
func _cliffs() -> void:
	var row := CLIFF_TOP + 1
	var base := 66 * T + 4
	var x := 0
	while x < 143:
		if _g(Vector2i(x, row)) != G.ROCK:
			x += 1
			continue
		var x0 := x
		while x < 143 and _g(Vector2i(x, row)) == G.ROCK:
			x += 1
		var left := float(x0 * T)
		var right := float(x * T)
		if x0 > 0:
			_flat("cliff_end_left", Vector2(left + 26, base))
			left += 48
		var stop := right - (44.0 if x < 143 else 0.0)
		var count := int(ceil((stop - left) / 110.0))
		for i in count:
			var piece := _flat("cliff_wall", Vector2(left + (stop - left) * (i + 0.5) / count, base))
			piece.get_node("Sprite2D").flip_h = i % 2 == 1
		if x < 143:
			_flat("cliff_end_right", Vector2(right - 24, base))
	# The rocky ends of the bay, beside the beach.
	for bottom in [66 * T + 132, 66 * T + 256]:
		_flat("cliff_side_left", Vector2(6 * T - 18, bottom))
		_flat("cliff_side_right", Vector2(140 * T + 20, bottom))


## The stone bridge over the river on the village road.
func _bridge() -> void:
	var xs: Array[int] = []
	for cell: Vector2i in ground:
		if ground[cell] == G.BRIDGE:
			xs.append(cell.x)
	if xs.is_empty():
		return
	var middle: float = (xs.min() + xs.max() + 1) * T / 2.0
	_flat("stone_bridge", Vector2(middle, 40 * T + 18), "Bridge")


## The waterfall where the river leaves the mountains.
func _waterfall() -> void:
	var xs: Array[int] = []
	for cell: Vector2i in ground:
		if cell.y == RIVER_TOP and ground[cell] == G.WATER:
			xs.append(cell.x)
	var middle: float = (xs.min() + xs.max() + 1) * T / 2.0
	var fall := (load(WORLD_PROPS + "waterfall.tscn") as PackedScene).instantiate() as Node2D
	fall.position = Vector2(middle, RIVER_TOP * T + 30)
	fall.name = "Waterfall"
	_add(entities, fall)
	_block(fall.position, 4)


## Lily pads on the ponds, reeds round their edges.
func _ponds() -> void:
	for pond in [[Vector2i(46, 45), 5], [Vector2i(137, 49), 2]]:
		var center: Vector2i = pond[0]
		for i in pond[1]:
			var spot := Vector2(center) * T + Vector2(rng.randf_range(-48, 48), rng.randf_range(-28, 34))
			if _g(Vector2i(spot / T)) == G.WATER:
				_flat("lily_pad_flower" if i % 2 == 0 else "lily_pad", spot)
		var edge: Array[Vector2i] = []
		for cell: Vector2i in ground:
			if ground[cell] == G.GRASS and (cell - center).length() < 8 and _next_to(cell, G.WATER):
				edge.append(cell)
		for i in mini(4, edge.size()):
			var cell: Vector2i = edge.pop_at(rng.randi() % edge.size())
			_prop("reeds_tall" if i % 2 == 0 else "reeds_short", Vector2(cell) * T + Vector2(8, 14))


## Mountain rocks fill the mountains and the rocky ends of the bay.
func _mountains() -> void:
	var y := 8
	var row := 0
	while y < H * T:
		var x := (row % 2) * 30
		while x < W * T:
			var at := Vector2(x + rng.randf_range(-10, 10), y + rng.randf_range(-6, 6)).round()
			var cell := Vector2i(at / T)
			var in_band := cell.y >= CLIFF_TOP - 2 and cell.x >= 6 and cell.x < 140
			if not in_band and not _blocked.has(cell) and _g(cell) == G.ROCK and _g(cell + Vector2i(0, -2)) == G.ROCK:
				var roll := rng.randf()
				var kind := "mountain_peak" if roll < 0.35 else ("mountain_ridge" if roll < 0.7 else "mountain_pile")
				var rock := _prop(kind, at)
				rock.get_node("Sprite2D").flip_h = rng.randf() < 0.5
			x += 60
		y += 38
		row += 1


## Palms, a few rocks in the shallows and shells on the sand.
func _beach_details() -> void:
	var palms := 0
	var tries := 0
	while palms < 16 and tries < 400:
		tries += 1
		var cell := Vector2i(rng.randi_range(8, 138), rng.randi_range(67, 74))
		if _g(cell) != G.SAND or _blocked.has(cell) or absi(cell.x - 78) < 9 or not _clear_around_sand(cell):
			continue
		_prop("tree_palm", Vector2(cell) * T + Vector2(8, 12))
		palms += 1
	var rocks := 0
	tries = 0
	while rocks < 12 and tries < 400:
		tries += 1
		var cell := Vector2i(rng.randi_range(8, 138), rng.randi_range(82, 90))
		if _g(cell) != G.WATER or _g(cell + Vector2i(0, -3)) != G.SAND and _g(cell + Vector2i(0, -2)) != G.SAND or absi(cell.x - 78) < 5:
			continue
		_prop(["sea_rock_tall", "sea_rock_flat", "sea_rocks"][rng.randi() % 3], Vector2(cell) * T + Vector2(8, 12))
		rocks += 1
	for i in 30:
		var cell := Vector2i(rng.randi_range(8, 138), rng.randi_range(70, 84))
		if _g(cell) == G.SAND and not _blocked.has(cell):
			_flat(["starfish_orange", "starfish_purple", "shell_spiral", "seaweed"][rng.randi() % 4], Vector2(cell) * T + Vector2(rng.randf_range(2, 14), rng.randf_range(6, 14)))


func _clear_around_sand(cell: Vector2i) -> bool:
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			if _g(cell + Vector2i(dx, dy)) != G.SAND:
				return false
	return true


## The new fence round the field: sections along the top and bottom, side
## pieces down the sides, posts at the corners and a gap in the top for the
## path from the house (cells gap_from..gap_to).
func _field_fence(r: Rect2i, gap_from: int, gap_to: int) -> void:
	var top := r.position.y * T + 12
	var bottom := r.end.y * T + 4
	var left := r.position.x * T + 8
	var right := r.end.x * T - 8
	var x := left + 22.0
	while x < right - 18:
		var cell_x := int(x / T)
		if cell_x < gap_from or cell_x > gap_to:
			_prop("fence_section", Vector2(x, top))
		_prop("fence_section", Vector2(x, bottom))
		x += 40
	var y := top + 46.0
	while y <= bottom:
		_prop("fence_side", Vector2(left, y))
		_prop("fence_side", Vector2(right, y))
		y += 44
	for corner in [Vector2(left, top + 2), Vector2(right, top + 2), Vector2(left, bottom + 2), Vector2(right, bottom + 2)]:
		_prop("fence_post", corner)


## Oliver's livestock store north of the road between the farm and the
## village, and on the farm a barn with a fenced pen and a feeding trough
## (see Livestock). Placed after the trees so the rest of the map stays the
## same; the trees where the store stands are taken away.
func _livestock(old_village: Node) -> void:
	var store_at := Vector2(780, 472)
	var footprint := Rect2(store_at - Vector2(76, 116), Vector2(152, 124))
	for child in entities.get_children():
		if String(child.name).begins_with("Tree") and footprint.has_point((child as Node2D).position):
			entities.remove_child(child)
			child.free()
	_prop("livestock_store", store_at, "LivestockStore", 1.5)
	var oliver := _npc(old_village, "Entities/NPC2", store_at + Vector2(34, 16), "Oliver")
	oliver.set("npc_name", "Livestock Keeper")
	oliver.set("dialogue_id", &"livestock_store_opening")
	oliver.set("done_flag", &"livestock_introduction_complete")
	oliver.set("repeat_dialogue_id", &"repeatable_shop_greeting_oliver")
	oliver.set("walk_sheet", load("res://assets/art/characters/livestock_keeper.png"))
	oliver.set("appear_from_day", 14)  # back from the city with the animals

	_prop("animal_barn", Vector2(706, 604), "AnimalBarn")
	var pen := Rect2i(47, 34, 9, 6)
	_field_fence(pen, 48, 48)  # the gate (top left) faces the road
	_prop("feeding_trough", Vector2(858, 574), "FeedingTrough")
	var animals := LivestockPen.new()
	animals.name = "LivestockPen"
	animals.area = Rect2(pen.position.x * T + 22, pen.position.y * T + 30, pen.size.x * T - 44, pen.size.y * T - 38)
	_add(entities, animals)


## Packing copies each placed object's script and size into the map, which
## would override later changes to the object scenes; keep only what was
## set here (position, scale, name...).
func _drop_copied_settings() -> void:
	var path := ProjectSettings.globalize_path(OUT)
	var kept := PackedStringArray()
	var in_instance := false
	for line in FileAccess.get_file_as_string(path).split("\n"):
		if line.begins_with("["):
			in_instance = line.begins_with("[node") and line.contains("instance=")
		elif in_instance and (line.begins_with("world_size = ") or line.begins_with("script = ExtResource") or line == "collision_mask = 0"):
			continue
		kept.append(line)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string("\n".join(kept))

