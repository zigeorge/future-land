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
const TREES := ["tree_pine", "tree_oak", "tree_maple", "tree_oak_2"]

var ground := {}  # Vector2i -> G
var root: Level
var entities: Node2D
var rng := RandomNumberGenerator.new()
var _scenes := {}
var _names := {}
var _blocked := {}  # cells with something placed (no trees, no decor)


func _ready() -> void:
	rng.seed = 2070
	_paint()
	_build()
	var packed := PackedScene.new()
	var err := packed.pack(root)
	if err == OK:
		err = ResourceSaver.save(packed, OUT)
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
	# Cliffs between the land and the beach, with gaps for three paths.
	for x in range(0, 143):
		var top := 60 + int(1.5 * sin(x * 0.4))
		_rect(x, top, 1, 66 - top, G.ROCK)
	_rect(8, 57, 7, 10, G.GRASS)    # farm -> beach
	_rect(76, 58, 5, 9, G.PAVING)   # village -> tavern
	_rect(127, 58, 3, 9, G.PAVING)  # campus -> beach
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
	for y in range(36, 39):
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
	_ellipse(Vector2i(78, 38), Vector2(2.4, 2.4), G.WATER)  # fountain basin (until there's fountain art)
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
	_rect(77, 80, 3, 15, G.PIER)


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
	for x in range(16, 40):
		if x < 21 or x > 23:
			_prop("fence", Vector2(x * T + 8, 33 * T + 10))
	_npc(old_farm, "Entities/NPC", house.position + Vector2(44, 34), "Alexander")
	_npc(old_farm, "Entities/NPC2", house.position + Vector2(140, 60), "EthanVisiting")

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
	_npc(old_village, "Entities/NPC", Vector2(78 * T + 8, 30 * T + 8), "Arthur")
	_npc(old_village, "Entities/NPC2", Vector2(87 * T, 33 * T), "Marcus")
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

	# Beach.
	_prop("house_pub", Vector2(78 * T + 8, 76 * T), "HousePub", 1.6)
	_prop("sign", Vector2(82 * T, 69 * T), "SignBeach")
	_npc(old_beach, "Entities/NPC", Vector2(77 * T + 2, 93 * T), "Jack")
	var kid := _npc(old_beach, "Entities/VillagerBoyBackpack", Vector2(40 * T, 75 * T), "VillagerBoyBackpack")
	kid.set("wander_area", Rect2(20 * T, 70 * T, 50 * T, 10 * T))
	var finds := old_beach.get_node("Entities/Finds").duplicate() as Node2D
	finds.set("area", Rect2i(10, 70, 62, 11))
	_add(entities, finds)

	_trees()
	_decorate(decor)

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
	if not _scenes.has(scene):
		_scenes[scene] = load(PROPS + scene + ".tscn")
	var node := (_scenes[scene] as PackedScene).instantiate() as Node2D
	node.position = at
	node.scale = Vector2.ONE * size
	var base := node_name if node_name != "" else scene.to_pascal_case()
	node.name = base
	_add(entities, node)
	_block(at, 2 if not scene.begins_with("house") else int(4 * size))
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
				var kind: String = "tree_pine" if g == G.ROCK else TREES[rng.randi() % TREES.size()]
				_prop(kind, at.round())
			elif not _blocked.has(cell) and _boulder_spot(cell, g) and rng.randf() < 0.05:
				var rock := _prop("boulder", at.round())
				rock.scale = Vector2.ONE * rng.randf_range(0.8, 1.6)
				rock.get_node("Sprite2D").flip_h = rng.randf() < 0.5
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
