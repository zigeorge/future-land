class_name Drones
## The cultivator, mower and chainsaw are wheeled drones: select one and
## press C (use_tool), and it drives out to the area in front of the player
## and works it by itself while the player carries on. The area is 2 x 2
## tiles, 3 x 3 and 4 x 4 with Ethan's range kits (data/upgrades.json); with
## his Drone Link, G sends every drone the player owns to the area together.
##
##   mower:      cuts the weeds
##   chainsaw:   clears the branches and stones
##   cultivator: tills the clear tiles (with the team, also the ones the
##               others clear: it waits for them)
##
## A dispatch costs the drone's energy once, however many tiles it works.

const KINDS: Array[StringName] = [&"lawn_mower", &"chainsaw", &"cultivator"]
## Upgrade ids (data/upgrades.json).
const RANGE_UPGRADES: Array[StringName] = [&"drone_range_2", &"drone_range_3"]
const LINK := &"drone_link"
## Frame colour in the area preview, per drone.
const COLORS := {
	&"cultivator": Color(1.0, 0.72, 0.3),
	&"lawn_mower": Color(0.4, 0.95, 0.85),
	&"chainsaw": Color(1.0, 0.55, 0.3),
}
const TEAM_COLOR := Color(0.55, 0.9, 1.0)

## Drones out working: item id -> Drone.
static var working: Dictionary = {}


static func is_drone(item: ItemData) -> bool:
	return item != null and item.id in KINDS


## Side of the square area a drone works: 2, 3 or 4.
static func area_size() -> int:
	var size := 2
	for upgrade in RANGE_UPGRADES:
		if GameState.has_upgrade(upgrade):
			size += 1
	return size


## The square of cells in front of the player: it starts at the tile the
## player faces and reaches away from them, centred across.
static func area_ahead(target: Vector2i, facing: Vector2, size: int) -> Rect2i:
	var ahead := Vector2i(facing)
	var across := (size - 1) / 2
	var origin := target
	if ahead.x != 0:
		origin.y -= across
		if ahead.x < 0:
			origin.x -= size - 1
	else:
		origin.x -= across
		if ahead.y < 0:
			origin.y -= size - 1
	return Rect2i(origin, Vector2i(size, size))


## The cells a drone has work on, in the order it drives them: rows from the
## player's side outwards, snaking back and forth. `team` = the other drones
## sent with it: the cultivator also takes the tiles they will clear (last).
static func jobs(kind: StringName, area: Rect2i, farm: FarmGrid, facing: Vector2, team: Array = []) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var later: Array[Vector2i] = []
	for cell in _snake(area, facing):
		var debris: String = GameState.farm.debris.get(cell, "")
		match kind:
			&"lawn_mower":
				if debris == "weed":
					result.append(cell)
			&"chainsaw":
				if debris in ["branch", "stone", "tree"]:
					result.append(cell)
			&"cultivator":
				if farm.can_till(cell):
					result.append(cell)
				elif _cleared_by(debris) in team and farm.can_till(cell, true):
					later.append(cell)
	result.append_array(later)
	return result


static func _cleared_by(debris: String) -> StringName:
	match debris:
		"weed":
			return &"lawn_mower"
		"branch", "stone", "tree":
			return &"chainsaw"
	return &""


## Rows (across the facing direction) from the nearest to the farthest,
## each in the opposite direction from the one before.
static func _snake(area: Rect2i, facing: Vector2) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	var ahead := Vector2i(facing)
	var vertical := ahead.x == 0
	var depth := area.size.y if vertical else area.size.x
	var width := area.size.x if vertical else area.size.y
	for row in depth:
		var d := row if (ahead.y > 0 or ahead.x > 0) else depth - 1 - row
		for i in width:
			var w := i if row % 2 == 0 else width - 1 - i
			cells.append(area.position + (Vector2i(w, d) if vertical else Vector2i(d, w)))
	return cells


## What the drone does to a cell when it gets there; true if it changed it.
## What it clears goes in the backpack, as with a hand tool.
static func work(kind: StringName, cell: Vector2i, farm: FarmGrid) -> bool:
	match kind:
		&"lawn_mower", &"chainsaw":
			var tool := ItemData.ToolType.SCYTHE if kind == &"lawn_mower" else ItemData.ToolType.AXE
			var cleared := GameState.farm.clear_debris(cell, tool)
			if cleared != "":
				FarmGrid.give_drops(cleared)
			return cleared != ""
		&"cultivator":
			return farm.can_till(cell) and GameState.farm.till(cell)
	return false


## Drone items the player has (in the backpack or the hotbar).
static func owned() -> Array[ItemData]:
	var result: Array[ItemData] = []
	for kind in KINDS:
		if GameState.inventory.count_item(kind) > 0:
			result.append(Registry.get_item(kind))
	return result
