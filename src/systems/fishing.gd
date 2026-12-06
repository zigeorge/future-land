class_name Fishing
## Fishing: cast into water with a fishing tool; what bites depends on the
## season, the tool's level (a level-2 tool catches level 1-2 fish) and each
## fish's catch chance (data from the item list).

## Tile sources in a level's GroundTiles layer that are water (all tiles).
const WATER_SOURCES: Array[int] = [1, 7]
## Beach atlas: tile x = 0 is sand, x = 1 shore, x >= 2 sea.
const BEACH_SOURCE := 8
const SHORE_TILE := 1
## The shore tile is sand above this fraction of its height and surf below.
const SHORE_WATER_FROM := 0.8
## Chance that something bites at all on a cast.
const BITE_CHANCE := 0.8
const ITEMS_DIR := "res://data/items/"

static var _fish: Array[ItemData] = []
## Pictures of piers and decks, to tell their posts and boards from the water.
static var _cover_images: Dictionary = {}
## Where a cast can land: from this far out (world units) to MAX.
const CAST_MIN := 20.0
const CAST_MAX := 56.0
## How far past the edge of the water the bobber lands.
const CAST_PAST_EDGE := 6.0


static func is_water(level: Node, world_position: Vector2) -> bool:
	var kind := Terrain.ground_at(level, world_position)
	if kind != -1:
		return kind in Terrain.WATER_TYPES
	var ground := level.get_node_or_null("GroundTiles") as TileMapLayer if level else null
	if ground == null:
		return false
	var cell := ground.local_to_map(ground.to_local(world_position))
	var source := ground.get_cell_source_id(cell)
	if source == BEACH_SOURCE:
		var x := ground.get_cell_atlas_coords(cell).x
		if x != SHORE_TILE:
			return x > SHORE_TILE
		var local := ground.to_local(world_position)
		var top := ground.map_to_local(cell).y - ground.tile_set.tile_size.y / 2.0
		return (local.y - top) / ground.tile_set.tile_size.y >= SHORE_WATER_FROM
	return source in WATER_SOURCES


## Water that nothing is built over: not under or behind the pier's or the
## deck's boards, posts or ropes (they stand on water tiles).
static func is_open_water(level: Node, world_position: Vector2) -> bool:
	return is_water(level, world_position) and not _covered(level, world_position)


## Where a line cast from `from` towards `facing` lands: just past where the
## open water starts, or null if there's none within reach.
static func cast_target(level: Node, from: Vector2, facing: Vector2) -> Variant:
	var distance := CAST_MIN
	while distance <= CAST_MAX:
		var point := from + facing * distance
		if is_open_water(level, point):
			var further := point + facing * CAST_PAST_EDGE
			return further if is_open_water(level, further) else point
		distance += 2.0
	return null


## Whether a pier or deck (a Prop under the level's GroundDetails) is drawn
## at `world_position`.
static func _covered(level: Node, world_position: Vector2) -> bool:
	var details := level.get_node_or_null("GroundDetails") if level else null
	if details == null:
		return false
	for prop in details.get_children():
		var sprite := prop.get_node_or_null("Sprite2D") as Sprite2D
		if sprite == null or sprite.texture == null or not sprite.is_visible_in_tree():
			continue
		var at := sprite.to_local(world_position) - sprite.offset
		var size := sprite.texture.get_size()
		if sprite.centered:
			at += size / 2.0
		if at.x < 0 or at.y < 0 or at.x >= size.x or at.y >= size.y:
			continue
		# Covered if the pier is drawn there or above it on screen: the water
		# between the legs under its end is under the pier too.
		var image := _cover_image(sprite.texture)
		if image:
			for y in range(int(at.y), -1, -4):
				if image.get_pixel(int(at.x), y).a > 0.5:
					return true
	return false


static func _cover_image(texture: Texture2D) -> Image:
	var key := texture.resource_path
	if not _cover_images.has(key):
		var image := texture.get_image()
		if image and image.is_compressed():
			image.decompress()
		_cover_images[key] = image
	return _cover_images[key]


## Fish that can bite now with a tool of `tool_level`.
static func candidates(tool_level: int, season: int) -> Array[ItemData]:
	if _fish.is_empty():
		for file in DirAccess.get_files_at(ITEMS_DIR):
			if file.ends_with(".tres"):
				var item := Registry.get_item(StringName(file.get_basename()))
				if item and item.category == ItemData.Category.FISH:
					_fish.append(item)
	return _fish.filter(func(f: ItemData) -> bool:
		return f.level <= tool_level and f.seasons & (1 << season) != 0)


## The fish caught on one cast, or null. `roll` and `pick` are 0..1 random numbers.
static func catch(tool_level: int, season: int, roll: float, pick: float) -> ItemData:
	var fish := candidates(tool_level, season)
	if fish.is_empty() or roll >= BITE_CHANCE:
		return null
	var total := 0.0
	for f in fish:
		total += f.catch_chance
	var target := pick * total
	for f in fish:
		target -= f.catch_chance
		if target <= 0.0:
			return f
	return fish[-1]
