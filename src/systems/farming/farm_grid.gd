class_name FarmGrid
extends Node2D
## The farm's soil. Draws GameState.farm and turns the player's tool / seed /
## harvest actions into FarmState calls.
##
## Any open ground inside `area` can be tilled: not paths or water (tiles on
## the sibling GroundTiles layer) and not under a building, tree, fence or NPC.
##
## Soil uses dry_soil_texture / wet_soil_texture and crops use their
## CropData stage art; anything without art falls back to placeholder
## shapes drawn in _draw().

const GROUP := &"farm_grid"
const CELL_SIZE := 16

## Physics layers that make a cell untillable: 1 "world" and 3 "npc".
const OBSTACLE_MASK := (1 << 0) | (1 << 2)
const SOIL_COLOR := Color("6b4a2b")
const WET_SOIL_COLOR := Color("3f2a19")
const CROP_COLOR := Color("7bd389")
const READY_COLOR := Color("ffb703")
## The sparkle over a ripe crop: a shape, not just a colour, so it reads for
## colour-blind players too. Pulses once per PULSE_SECONDS.
const SPARKLE_SIZE := 3.5
const SPARKLE_OUTLINE := Color(0.25, 0.12, 0.0, 0.8)
const PULSE_SECONDS := 1.2
const CURSOR_COLOR := Color(1, 1, 1, 0.6)
const CURSOR_IDLE_COLOR := Color(1, 1, 1, 0.22)

## Cells where farming is allowed, relative to this node's position.
@export var area := Rect2i(0, 0, 16, 10)
## Tilled-soil tiles, any resolution (assets/art/tilesets/environment/soil_dry.png, soil_wet.png).
@export var dry_soil_texture: Texture2D
@export var wet_soil_texture: Texture2D

const SPRINKLER_ICON := preload("res://assets/art/items/sprinkler.png")
const DEBRIS_ART := {
	"weed": preload("res://assets/art/environment/hd/weed.png"),
	"branch": preload("res://assets/art/environment/hd/branch.png"),
	"stone": preload("res://assets/art/environment/hd/stone.png"),
}
## Young trees, per season (Spring, Summer, Autumn, Winter); oaks and pines mixed.
const YOUNG_TREES := [
	[preload("res://assets/art/environment/seasons/four_season_oak_1.png"), preload("res://assets/art/environment/seasons/four_season_oak_2.png"),
		preload("res://assets/art/environment/seasons/four_season_oak_3.png"), preload("res://assets/art/environment/seasons/four_season_oak_4.png")],
	[preload("res://assets/art/environment/seasons/four_season_pine_1.png"), preload("res://assets/art/environment/seasons/four_season_pine_2.png"),
		preload("res://assets/art/environment/seasons/four_season_pine_3.png"), preload("res://assets/art/environment/seasons/four_season_pine_4.png")],
]
const SHADOW_COLOR := Color(0.05, 0.12, 0.02, 0.3)
## How much of a tile each kind fills: each stays on its own tile.
const DEBRIS_FILL := {"weed": 1.0, "stone": 0.95, "branch": 1.0}
## A young tree's height in world units. Its top reaches into the three rows
## above, a tile to each side, so nothing else is scattered there; it stands
## among the characters (in Entities) so someone walking behind it is hidden.
const YOUNG_TREE_HEIGHT := 48.0  # a bit taller than the player (about 43)
const TREE_REACH := 3
## What each kind is called in messages.
const DEBRIS_NAMES := {"weed": "bush", "stone": "stone", "branch": "branch", "tree": "young tree"}
## Soil textures repeat every this many cells (they're seamless).
const SOIL_CELLS := 3
## A new farm is overgrown: this share of the open field is covered, in this
## mix (Zheng: scattered randomly). Clearing it all is the first big job, and
## everything cleared can be shipped.
const DEBRIS_COVER := 0.8
const DEBRIS_MIX := {"weed": 0.5, "stone": 0.28, "branch": 0.22}
## Share of the open field under young trees, their tops included.
const TREE_SHARE := 0.3
## No debris this close (in tiles) to the farmhouse door, or to where the
## path from the door meets the field.
const CLEAR_AROUND_DOOR := 5
const STARTER_CLEARING := 3.2
## No tilling where buildings, fences and other objects are within this box
## round the tile (world units): the tile and most of its neighbours.
const KEEP_CLEAR := Vector2(52, 34)
## Debris the player can't walk through (bushes stay passable).
const SOLID_DEBRIS := ["stone", "branch", "tree"]
const SOLID_DEBRIS_SIZE := 12.0

## Colliders for solid debris, on the "world" layer.
var _debris_body := StaticBody2D.new()
var _debris_shapes: Dictionary = {}  # Vector2i -> CollisionShape2D

var _cursor_cell := Vector2i.MAX
var _cursor_useful := true
var _has_ripe_crop := false
var _target_cell := Vector2i.MAX
## With a drone selected: the area it would work, and the drone (see Drones).
var _drone_area := Rect2i()
var _drone_kind: StringName = &""
var _drone_jobs: Array[Vector2i] = []
## crop id -> CropData, loaded outside _draw(): a texture loaded for the first
## time inside _draw() renders as a white box.
var _crops: Dictionary = {}
## Young trees shaking after a chop: cell -> seconds left.
var _shake: Dictionary = {}
## The young trees' pictures, in ../Entities: cell -> Sprite2D.
var _tree_sprites: Dictionary = {}
var _tree_season := -1
const SHAKE_SECONDS := 0.25
## The soil textures cut into SOIL_CELLS x SOIL_CELLS pieces, row by row (Art.cut).
var _dry_soil: Array[Texture2D] = []
var _wet_soil: Array[Texture2D] = []


## Sibling tile layers whose tiles can't be farmed on (water, paths).
@onready var _blocking_layers: Array[TileMapLayer] = _find_layers(["../GroundTiles"])


func _ready() -> void:
	add_to_group(GROUP)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS  # HD crop, soil and sprinkler art
	_dry_soil = _soil_pieces(dry_soil_texture)
	_wet_soil = _soil_pieces(wet_soil_texture)
	_debris_body.collision_layer = 1
	_debris_body.collision_mask = 0
	add_child(_debris_body)
	EventBus.farm_changed.connect(func(_cell: Vector2i) -> void: _refresh())
	EventBus.game_loaded.connect(func() -> void:
		_clear_under_trees()
		_refresh())
	_refresh()
	if not GameState.farm.debris_generated:
		# Wait a physics frame so buildings and trees can be detected.
		await get_tree().physics_frame
		# The map may have been replaced meanwhile (New Game reloads it).
		if is_inside_tree() and not GameState.farm.debris_generated:
			_scatter_debris()


func _process(delta: float) -> void:
	if _has_ripe_crop:
		queue_redraw()  # animate the sparkles
	if not _shake.is_empty():
		for cell: Vector2i in _shake.keys():
			_shake[cell] -= delta
			var sprite := _tree_sprites.get(cell) as Sprite2D
			if sprite:
				sprite.position.x = _tree_bottom(cell).x + (sin(_shake[cell] * 60.0) * 1.5 if _shake[cell] > 0.0 else 0.0)
			if _shake[cell] <= 0.0:
				_shake.erase(cell)
	if TimeManager.season != _tree_season:
		_sync_tree_sprites()
	var player := get_tree().get_first_node_in_group("player") as Player
	var target := world_to_cell(player.get_target_position()) if player else Vector2i.MAX
	_update_drone_area(player, target)
	if target == _target_cell:
		return
	_target_cell = target
	# The faced tile is always marked on the field; faintly where the hoe (or
	# seeds, water) would do nothing.
	var farm := GameState.farm
	var cell := target if area.has_point(target) else Vector2i.MAX
	var useful := farm.is_tilled(target) or farm.has_sprinkler(target) or farm.debris.has(target) or can_till(target)
	if cell != _cursor_cell or useful != _cursor_useful:
		_cursor_cell = cell
		_cursor_useful = useful
		queue_redraw()


## A drone on the hotbar shows the area it would work instead of one tile.
func _update_drone_area(player: Player, target: Vector2i) -> void:
	var item := GameState.get_selected_item()
	var kind: StringName = item.id if player and Drones.is_drone(item) else &""
	var drone_area := Drones.area_ahead(target, player.facing, Drones.area_size()) if kind != &"" else Rect2i()
	if kind != _drone_kind and kind != &"":
		var team := "  -  G: all your drones" if GameState.has_upgrade(Drones.LINK) else ""
		EventBus.notification_requested.emit("C: send the %s to the marked area%s" % [item.display_name, team])
	if kind != _drone_kind or drone_area != _drone_area:
		_drone_kind = kind
		_drone_area = drone_area
		_find_drone_jobs()
		queue_redraw()


func _find_drone_jobs() -> void:
	var player := get_tree().get_first_node_in_group("player") as Player if is_inside_tree() else null
	_drone_jobs.clear()
	if player and _drone_kind != &"":
		_drone_jobs = Drones.jobs(_drone_kind, _drone_area, self, player.facing)


func world_to_cell(world_position: Vector2) -> Vector2i:
	return Vector2i((to_local(world_position) / CELL_SIZE).floor())


## The middle of a cell, in world units.
func cell_center(cell: Vector2i) -> Vector2:
	return to_global((Vector2(cell) + Vector2(0.5, 0.5)) * CELL_SIZE)


## `ignore_debris`: whether it could be tilled once its weed or branch is cleared.
func can_till(cell: Vector2i, ignore_debris := false) -> bool:
	var farm := GameState.farm
	if not area.has_point(cell) or farm.is_tilled(cell) or farm.has_sprinkler(cell) or (farm.debris.has(cell) and not ignore_debris):
		return false
	for layer in _blocking_layers:
		if layer.get_cell_source_id(cell) != -1:
			return false
	if _ground(cell) not in [-1, Terrain.Ground.GRASS, Terrain.Ground.FOREST]:
		return false
	return not _near_obstacle(cell)


## Open field where debris may lie: like can_till, but right next to a fence
## or building is fine (it can be cleared there, just not tilled).
func _can_hold_debris(cell: Vector2i) -> bool:
	var farm := GameState.farm
	if not area.has_point(cell) or farm.is_tilled(cell) or farm.has_sprinkler(cell) or farm.debris.has(cell):
		return false
	for layer in _blocking_layers:
		if layer.get_cell_source_id(cell) != -1:
			return false
	return _ground(cell) in [-1, Terrain.Ground.GRASS, Terrain.Ground.FOREST] and not _touches_obstacle(cell)


## Something built (a house, fence, tree...) on or right next to the tile.
## Debris doesn't count: it's cleared, not built around.
func _near_obstacle(cell: Vector2i) -> bool:
	if not is_inside_tree():
		return false
	var query := PhysicsShapeQueryParameters2D.new()
	var area := RectangleShape2D.new()
	area.size = KEEP_CLEAR
	query.shape = area
	query.transform = Transform2D(0.0, to_global((Vector2(cell) + Vector2(0.5, 0.5)) * CELL_SIZE))
	query.collision_mask = OBSTACLE_MASK
	query.exclude = [_debris_body.get_rid()]
	return not get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()


## Why `cell` can't be tilled, as a message for the player ("" = it can).
func till_problem(cell: Vector2i) -> String:
	var farm := GameState.farm
	if not area.has_point(cell):
		return "You can't farm here"
	if farm.is_tilled(cell):
		return "This soil is already tilled"
	if farm.has_sprinkler(cell):
		return "A sprinkler is here (press E to pick it up)"
	if farm.debris.has(cell):
		var kind: String = farm.debris[cell]
		return "Clear the %s first (use the %s)" % [kind, "sickle" if kind == "weed" else "axe"]
	for layer in _blocking_layers:
		var source := layer.get_cell_source_id(cell)
		if source == 0:
			return "You can't dig up the path"
		if source != -1:
			return "You can't till water"
	match _ground(cell):
		Terrain.Ground.DIRT, Terrain.Ground.PAVING, Terrain.Ground.BRIDGE, Terrain.Ground.PIER:
			return "You can't dig up the path"
		Terrain.Ground.WATER, Terrain.Ground.DEEP:
			return "You can't till water"
		Terrain.Ground.SAND:
			return "Nothing grows in sand"
	if not can_till(cell):
		return "Too close to something built" if _near_obstacle(cell) else "Something is in the way"
	return ""


## Applies the given item to a cell. Returns true if something happened.
func use_item(item: ItemData, cell: Vector2i) -> bool:
	if not area.has_point(cell):
		EventBus.notification_requested.emit("You can't farm here")
		return false
	match item.category:
		ItemData.Category.TOOL:
			return _use_tool(item, cell)
		ItemData.Category.SEED:
			return _plant_seed(item, cell)
	EventBus.notification_requested.emit("You can't use %s here. Ship it or sell it." % item.display_name)
	return false


func try_harvest(cell: Vector2i) -> bool:
	if area.has_point(cell) and GameState.farm.has_sprinkler(cell):
		return _pick_up_sprinkler(cell)
	if not area.has_point(cell) or not GameState.farm.can_harvest(cell):
		return false
	# A full backpack leaves the crop in the ground, to pick when there's room.
	var ripe := Registry.get_crop(GameState.farm.get_tile(cell).crop_id)
	if GameState.inventory.room_for(ripe.harvest_item) < ripe.harvest_amount:
		EventBus.notification_requested.emit("Backpack full! Make room to harvest.")
		AudioManager.play_ui(&"error")
		return true
	var crop := GameState.farm.harvest(cell)
	GameState.inventory.add_item(crop.harvest_item, crop.harvest_amount)
	EventBus.crop_harvested.emit(cell, crop.id)
	return true


func _use_tool(item: ItemData, cell: Vector2i) -> bool:
	if GameState.energy < item.energy_cost:
		EventBus.notification_requested.emit("Too tired...")
		return false
	var success := false
	match item.tool_type:
		ItemData.ToolType.HOE:
			var problem := till_problem(cell)
			if problem != "":
				EventBus.notification_requested.emit(problem)
				return false
			success = GameState.farm.till(cell)
		ItemData.ToolType.WATERING_CAN:
			var tile := GameState.farm.get_tile(cell)
			if tile == null:
				EventBus.notification_requested.emit("Water tilled soil: use the hoe first")
				return false
			if tile.watered:
				EventBus.notification_requested.emit("Already watered today")
				return false
			success = GameState.farm.water(cell)
		ItemData.ToolType.SCYTHE, ItemData.ToolType.AXE, ItemData.ToolType.PICKAXE:
			success = _clear(item, cell)
		ItemData.ToolType.SPRINKLER:
			return _place_sprinkler(item, cell)
	if success:
		GameState.spend_energy(item.energy_cost)
	return success


## Clears debris with the sickle or the axe.
func _clear(item: ItemData, cell: Vector2i) -> bool:
	var kind: String = GameState.farm.debris.get(cell, "")
	var result := GameState.farm.hit_debris(cell, item.tool_type)
	if result == "hit":
		_shake[cell] = SHAKE_SECONDS
		var left: int = FarmState.HITS[kind] - GameState.farm.chops.get(cell, 0)
		EventBus.notification_requested.emit("Chop! %d more" % left)
		return true
	if result != "":
		var got := give_drops(result)
		EventBus.notification_requested.emit("You got %s" % got if got != "" else "Your backpack is full")
		return true
	if kind != "":
		var tool_name := "sickle" if kind == "weed" else "axe"
		EventBus.notification_requested.emit("Use the %s on this %s" % [tool_name, DEBRIS_NAMES.get(kind, kind)])
	else:
		EventBus.notification_requested.emit("Nothing to clear here")
	return false


## Puts what clearing `kind` gives in the backpack. Returns "2 wood and 1 stone"
## (what fitted), or "" if nothing did.
static func give_drops(kind: String) -> String:
	var got: Array[String] = []
	var drops := FarmState.drops_for(kind)
	for item_id: StringName in drops:
		var item := Registry.get_item(item_id)
		if item and GameState.inventory.add_item(item, drops[item_id]) == 0:
			got.append("%d %s" % [drops[item_id], item.display_name.to_lower()])
	return " and ".join(got)


## The painted ground type under `cell` (-1 = the map has no ground map).
func _ground(cell: Vector2i) -> int:
	return Terrain.ground_at(get_parent(), to_global((Vector2(cell) + Vector2(0.5, 0.5)) * CELL_SIZE))


func _scatter_debris() -> void:
	var farm := GameState.farm
	var rng := RandomNumberGenerator.new()
	rng.randomize()
	var door := get_node_or_null("../Entities/FarmhouseDoor") as Node2D
	var door_cell := world_to_cell(door.global_position) if door else Vector2i(-99, -99)
	# A small clearing where the path from the door meets the field, to plant the first crop.
	var gate := door_cell.clamp(area.position, area.end - Vector2i.ONE) if door else Vector2i(-99, -99)
	var free_cells: Array[Vector2i] = []
	for x in range(area.position.x, area.end.x):
		for y in range(area.position.y, area.end.y):
			var cell := Vector2i(x, y)
			if (cell - door_cell).length() > CLEAR_AROUND_DOOR and (cell - gate).length() > STARTER_CLEARING \
					and _can_hold_debris(cell):
				free_cells.append(cell)
	# Young trees first: the tiles their tops reach into stay clear.
	var under_trees := roundi(free_cells.size() * TREE_SHARE)
	var used := 0
	var no_tree := {}  # a tree here would cover one already standing
	var tries := 0
	while used < under_trees and not free_cells.is_empty() and tries < 4000:
		tries += 1
		var cell: Vector2i = free_cells[rng.randi() % free_cells.size()]
		if no_tree.has(cell):
			continue
		free_cells.erase(cell)
		farm.debris[cell] = "tree"
		used += 1
		for up in range(1, TREE_REACH + 1):
			for side in [-1, 0, 1]:
				if free_cells.has(cell + Vector2i(side, -up)):
					free_cells.erase(cell + Vector2i(side, -up))
					used += 1
				no_tree[cell + Vector2i(side, up)] = true
	var total := roundi(free_cells.size() * DEBRIS_COVER)
	for kind: String in DEBRIS_MIX:
		for i in roundi(total * DEBRIS_MIX[kind]):
			if free_cells.is_empty():
				break
			farm.debris[free_cells.pop_at(rng.randi() % free_cells.size())] = kind
	farm.debris_generated = true
	_sync_debris_shapes()
	queue_redraw()


## One thing per tile: nothing lies under a young tree's top (saves from
## before the trees grew taller may have something there).
func _clear_under_trees() -> void:
	var debris := GameState.farm.debris
	for cell: Vector2i in debris.keys():
		if debris.get(cell) != "tree":
			continue
		for up in range(1, TREE_REACH + 1):
			for side in [-1, 0, 1]:
				var under: Vector2i = cell + Vector2i(side, -up)
				if debris.has(under) and debris[under] != "tree":
					debris.erase(under)


## Adds or removes colliders so they match the solid debris on the farm.
func _sync_debris_shapes() -> void:
	_sync_tree_sprites()
	var debris := GameState.farm.debris
	for cell: Vector2i in _debris_shapes.keys():
		if debris.get(cell, "") not in SOLID_DEBRIS:
			_debris_shapes[cell].queue_free()
			_debris_shapes.erase(cell)
	for cell: Vector2i in debris:
		if debris[cell] in SOLID_DEBRIS and not _debris_shapes.has(cell):
			var rect := RectangleShape2D.new()
			rect.size = Vector2.ONE * SOLID_DEBRIS_SIZE
			var shape := CollisionShape2D.new()
			shape.shape = rect
			shape.position = (Vector2(cell) + Vector2(0.5, 0.5)) * CELL_SIZE
			_debris_body.add_child(shape)
			_debris_shapes[cell] = shape


## True if a building, fence or tree overlaps any part of the cell (can_till
## only checks its centre, and a fence crosses the bottom of a cell).
func _touches_obstacle(cell: Vector2i) -> bool:
	var rect := RectangleShape2D.new()
	rect.size = Vector2.ONE * (CELL_SIZE - 2)
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = rect
	query.transform = Transform2D(0, to_global((Vector2(cell) + Vector2(0.5, 0.5)) * CELL_SIZE))
	query.collision_mask = OBSTACLE_MASK
	return not get_world_2d().direct_space_state.intersect_shape(query, 1).is_empty()


func _place_sprinkler(item: ItemData, cell: Vector2i) -> bool:
	if not can_till(cell):
		EventBus.notification_requested.emit("Place sprinklers on open grass next to your crops")
		return false
	if not GameState.farm.place_sprinkler(cell, item.effective_range):
		return false
	GameState.inventory.remove_item(item.id, 1)
	EventBus.notification_requested.emit("Sprinkler placed: waters the 8 tiles around it every morning (E: pick up)")
	return true


func _pick_up_sprinkler(cell: Vector2i) -> bool:
	var sprinkler := Registry.get_item(&"sprinkler")
	if GameState.inventory.add_item(sprinkler, 1) > 0:
		EventBus.notification_requested.emit("Backpack is full")
		return false
	GameState.farm.remove_sprinkler(cell)
	return true


func _plant_seed(item: ItemData, cell: Vector2i) -> bool:
	var crop := Registry.get_crop(item.crop_id)
	if crop == null:
		return false
	if not crop.grows_in(TimeManager.season):
		EventBus.notification_requested.emit("%s can't grow in %s." % [crop.display_name, TimeManager.get_season_name()])
		return false
	var tile := GameState.farm.get_tile(cell)
	if tile == null:
		EventBus.notification_requested.emit("Plant seeds in tilled soil: use the hoe first")
		return false
	if tile.has_crop():
		EventBus.notification_requested.emit("Something is already planted here")
		return false
	if not GameState.farm.plant(cell, crop.id):
		return false
	GameState.inventory.remove_item(item.id, 1)
	var next_season := (TimeManager.season + 1) % TimeManager.SEASON_NAMES.size()
	var days_left := TimeManager.get_days_left_in_season()
	if not crop.grows_in(next_season) and crop.get_total_days() > days_left:
		var season_end := "tonight" if days_left == 0 else "in %d day%s" % [days_left, "" if days_left == 1 else "s"]
		EventBus.notification_requested.emit("%s needs %d days to grow, but %s ends %s: it will wither" % [
			crop.display_name, crop.get_total_days(), TimeManager.get_season_name(), season_end])
	if not GameState.has_story_flag(&"first_crop_planted"):
		GameState.set_story_flag(&"first_crop_planted")
	return true


func _draw() -> void:
	_has_ripe_crop = false
	for cell: Vector2i in GameState.farm.tiles:
		var tile: FarmState.FarmTile = GameState.farm.tiles[cell]
		var rect := Rect2(cell * CELL_SIZE, Vector2.ONE * CELL_SIZE)
		var soil: Array = _wet_soil if tile.watered else _dry_soil
		if not soil.is_empty():
			draw_texture_rect(soil[posmod(cell.y, SOIL_CELLS) * SOIL_CELLS + posmod(cell.x, SOIL_CELLS)], rect, false)
		else:
			draw_rect(rect, WET_SOIL_COLOR if tile.watered else SOIL_COLOR)
		if tile.has_crop():
			_draw_crop(tile, rect)
	for cell: Vector2i in GameState.farm.debris:
		var kind: String = GameState.farm.debris[cell]
		if kind == "tree":
			_draw_shadow(_tree_bottom(cell) - position + Vector2(0, -1.5), YOUNG_TREE_HEIGHT * 0.3)
			continue
		var texture: Texture2D = DEBRIS_ART.get(kind)
		if texture:
			_draw_debris(texture, cell, kind)
	for cell: Vector2i in GameState.farm.sprinklers:
		draw_texture_rect(SPRINKLER_ICON, Rect2(cell * CELL_SIZE, Vector2.ONE * CELL_SIZE), false)
	if _drone_kind != &"":
		_draw_drone_area()
	elif _cursor_cell != Vector2i.MAX:
		draw_rect(Rect2(_cursor_cell * CELL_SIZE, Vector2.ONE * CELL_SIZE), CURSOR_COLOR if _cursor_useful else CURSOR_IDLE_COLOR, false, 1.0)


## The drone's area: a frame in its colour, and a dot on each tile it has work on.
func _draw_drone_area() -> void:
	var color: Color = Drones.COLORS.get(_drone_kind, Color.WHITE)
	var rect := Rect2(_drone_area.position * CELL_SIZE, _drone_area.size * CELL_SIZE)
	draw_rect(rect, Color(color, 0.12))
	draw_rect(rect, Color(color, 0.85), false, 1.0)
	for cell in _drone_jobs:
		draw_circle((Vector2(cell) + Vector2(0.5, 0.5)) * CELL_SIZE, 1.5, Color(color, 0.9))


func _refresh() -> void:
	_target_cell = Vector2i.MAX  # Re-check the cursor cell.
	_find_drone_jobs()
	_sync_debris_shapes()
	for tile: FarmState.FarmTile in GameState.farm.tiles.values():
		if tile.has_crop() and not _crops.has(tile.crop_id):
			var crop := Registry.get_crop(tile.crop_id)
			_crops[tile.crop_id] = crop
			if crop and crop.get_stage_count() > 0:
				for stage in crop.get_stage_count():
					crop.get_stage_texture(stage)  # cut the pieces now, not in _draw()
				texture_filter = Art.filter_for(crop.get_stage_texture(0), CELL_SIZE)
	queue_redraw()


func _soil_pieces(texture: Texture2D) -> Array[Texture2D]:
	var pieces: Array[Texture2D] = []
	if texture == null:
		return pieces
	var part := Vector2i(texture.get_size()) / SOIL_CELLS
	for y in SOIL_CELLS:
		for x in SOIL_CELLS:
			pieces.append(Art.cut(texture, Rect2i(Vector2i(x, y) * part, part)))
	return pieces


## Where a young tree stands: the bottom middle of its cell, in the
## coordinates of this node's parent (the level, like Entities).
func _tree_bottom(cell: Vector2i) -> Vector2:
	return position + Vector2(cell * CELL_SIZE) + Vector2(CELL_SIZE / 2.0, CELL_SIZE - 1.0)


## One Sprite2D per young tree, in the season's look, in ../Entities so it is
## drawn in depth order with the characters; oaks and pines mixed.
func _sync_tree_sprites() -> void:
	var entities := get_node_or_null("../Entities")
	if entities == null:
		return
	var season_changed := TimeManager.season != _tree_season
	_tree_season = TimeManager.season
	var debris := GameState.farm.debris
	for cell: Vector2i in _tree_sprites.keys():
		if debris.get(cell, "") != "tree":
			(_tree_sprites[cell] as Node).queue_free()
			_tree_sprites.erase(cell)
	for cell: Vector2i in debris:
		if debris[cell] != "tree":
			continue
		var sprite := _tree_sprites.get(cell) as Sprite2D
		if sprite and not season_changed:
			continue
		if sprite == null:
			sprite = Sprite2D.new()
			sprite.name = "YoungTree_%d_%d" % [cell.x, cell.y]
			sprite.centered = false
			sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			entities.add_child(sprite)
			_tree_sprites[cell] = sprite
		var kinds: Array = YOUNG_TREES[posmod(cell.x * 5 + cell.y * 3, YOUNG_TREES.size())]
		var texture: Texture2D = kinds[clampi(TimeManager.season, 0, kinds.size() - 1)]
		sprite.texture = texture
		sprite.scale = Vector2.ONE * YOUNG_TREE_HEIGHT / texture.get_height()
		sprite.offset = Vector2(-texture.get_width() / 2.0, -texture.get_height())
		sprite.position = _tree_bottom(cell)


func _exit_tree() -> void:
	for sprite: Node in _tree_sprites.values():
		if is_instance_valid(sprite):
			sprite.queue_free()
	_tree_sprites.clear()


## A soft oval shadow on the ground, so debris stands out from the grass.
func _draw_shadow(center: Vector2, half_width: float) -> void:
	draw_set_transform(center, 0.0, Vector2(1.0, 0.4))
	draw_circle(Vector2.ZERO, half_width, SHADOW_COLOR)
	draw_set_transform(Vector2.ZERO)


## One piece of debris, sitting on the bottom of its cell; every other cell
## is mirrored so a field of weeds doesn't look stamped.
func _draw_debris(texture: Texture2D, cell: Vector2i, kind: String) -> void:
	var fill: float = DEBRIS_FILL.get(kind, 0.95)
	var size := texture.get_size() * (CELL_SIZE * fill / maxf(texture.get_width(), texture.get_height()))
	var bottom := Vector2(cell * CELL_SIZE) + Vector2(CELL_SIZE / 2.0, CELL_SIZE - 1.0)
	_draw_shadow(bottom + Vector2(0, -1.0), size.x * 0.42)
	# Mirrored about the cell's middle. (A rect with a negative width is
	# drawn flipped but a whole width further right, on the next tile.)
	var mirror := posmod(cell.x * 7 + cell.y * 3, 2) == 1
	if mirror:
		draw_set_transform(Vector2(bottom.x * 2.0, 0.0), 0.0, Vector2(-1.0, 1.0))
	draw_texture_rect(texture, Rect2(bottom - Vector2(size.x / 2.0, size.y), size), false)
	if mirror:
		draw_set_transform(Vector2.ZERO)


func _draw_crop(tile: FarmState.FarmTile, rect: Rect2) -> void:
	var crop: CropData = _crops.get(tile.crop_id)
	if crop == null:
		return
	var stage := crop.get_stage(tile.days_grown)
	var texture := crop.get_stage_texture(stage)
	if crop.is_ready(tile.days_grown):
		_has_ripe_crop = true
	if texture:
		draw_texture_rect(texture, rect, false)
		if crop.is_ready(tile.days_grown):
			_draw_sparkle(rect.position + Vector2(rect.size.x - 3.0, 2.0))
		return
	var final_stage := crop.days_per_stage.size()
	var radius := lerpf(2.0, CELL_SIZE * 0.4, float(stage) / final_stage)
	draw_circle(rect.get_center(), radius, READY_COLOR if stage == final_stage else CROP_COLOR)


## A four-point star that grows and shrinks a little.
func _draw_sparkle(center: Vector2) -> void:
	var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 1000.0 * TAU / PULSE_SECONDS)
	var r := SPARKLE_SIZE * lerpf(0.75, 1.0, pulse)
	var points := PackedVector2Array()
	for i in 8:
		var angle := i * PI / 4.0 - PI / 2.0
		points.append(center + Vector2.from_angle(angle) * (r if i % 2 == 0 else r * 0.3))
	var outline := PackedVector2Array(points)
	outline.append(points[0])
	draw_polyline(outline, SPARKLE_OUTLINE, 1.2, true)
	draw_colored_polygon(points, READY_COLOR.lerp(Color.WHITE, 0.4 * pulse))


func _find_layers(paths: Array) -> Array[TileMapLayer]:
	var layers: Array[TileMapLayer] = []
	for path: String in paths:
		var layer := get_node_or_null(path) as TileMapLayer
		if layer:
			layers.append(layer)
	return layers
