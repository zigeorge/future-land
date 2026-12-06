@tool
class_name Terrain
extends Node2D
## Draws a map's ground (grass, paths, paving, sand, water, cliffs...) from
## the ground map: a TileMapLayer painted with one coloured square per ground
## type (src/world/terrain/ground_types.tres). The shader turns the squares
## into textured ground with soft, slightly wavy edges, shorelines and cliff
## faces. Water, deep water, rock and thick forest are solid (the ground map's
## tiles carry the collision), so painting them also makes the walls.
##
## To change the ground: select GroundMap in the level and paint with the
## TileMap tools. Hide this node to see the squares while painting.

enum Ground { GRASS, FOREST, DIRT, PAVING, SAND, WATER, DEEP, ROCK, THICKET, BRIDGE, PIER }
const WATER_TYPES: Array[int] = [Ground.WATER, Ground.DEEP]
const SHADER := preload("res://src/world/terrain/terrain.gdshader")
const TEXTURES := {
	"grass_tex": preload("res://assets/art/terrain/grass.png"),
	"dirt_tex": preload("res://assets/art/terrain/dirt.png"),
	"paving_tex": preload("res://assets/art/terrain/paving.png"),
	"sand_tex": preload("res://assets/art/terrain/sand.png"),
	"rock_tex": preload("res://assets/art/terrain/rock.png"),
	"water_tex": preload("res://assets/art/terrain/water.png"),
}
## Per season (Spring, Summer, Autumn, Winter): the textures that change.
const SEASON_TEXTURES := {
	"grass_tex": [preload("res://assets/art/terrain/grass.png"), preload("res://assets/art/terrain/grass_summer.png"),
		preload("res://assets/art/terrain/grass_autumn.png"), preload("res://assets/art/terrain/grass_winter.png")],
	"dirt_tex": [preload("res://assets/art/terrain/dirt.png"), preload("res://assets/art/terrain/dirt.png"),
		preload("res://assets/art/terrain/dirt.png"), preload("res://assets/art/terrain/dirt_winter.png")],
	"paving_tex": [preload("res://assets/art/terrain/paving.png"), preload("res://assets/art/terrain/paving.png"),
		preload("res://assets/art/terrain/paving.png"), preload("res://assets/art/terrain/paving_winter.png")],
}
const CELL := 16
const MASKS := 2
## The masks are this many pixels per cell, smoothed, so edges curve.
const MASK_SCALE := 4
## Which mask texture and channel holds each ground type (grass is the rest).
## Bridges and piers are drawn by their own pictures, with water under them.
## Two masks only: the shader may use at most 8 textures (see terrain.gdshader).
const CHANNELS := {
	Ground.WATER: [0, 0], Ground.DEEP: [0, 1], Ground.SAND: [0, 2], Ground.FOREST: [0, 3],
	Ground.THICKET: [1, 0], Ground.DIRT: [1, 1], Ground.PAVING: [1, 2], Ground.ROCK: [1, 3],
	Ground.BRIDGE: [0, 0], Ground.PIER: [0, 0],
}

## The painted ground map (usually the sibling GroundMap).
@export var map: TileMapLayer:
	set(value):
		map = value
		if is_node_ready():
			_connect_map()
			rebuild()
## Map size in cells (16 units); cells outside the painted area are grass.
@export var size_cells := Vector2i(150, 100):
	set(value):
		size_cells = value
		if is_node_ready():
			rebuild()

var _material: ShaderMaterial
var _season := -1


func _ready() -> void:
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	for key: String in TEXTURES:
		_material.set_shader_parameter(key, TEXTURES[key])
	material = _material
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	if not Engine.is_editor_hint():
		set_process(true)
	_connect_map()
	rebuild()


## The ground's own textures change with the season (no tint on top).
func _process(_delta: float) -> void:
	if Engine.is_editor_hint() or TimeManager.season == _season:
		return
	_season = TimeManager.season
	for key: String in SEASON_TEXTURES:
		_material.set_shader_parameter(key, SEASON_TEXTURES[key][_season])


func _connect_map() -> void:
	if map and Engine.is_editor_hint() and not map.changed.is_connected(rebuild):
		map.changed.connect(rebuild)


## Reads the ground map into the shader. Call after changing it in code.
func rebuild() -> void:
	if _material == null:
		return
	var size := Vector2i(maxi(size_cells.x, 1), maxi(size_cells.y, 1))
	var masks: Array[Image] = []
	for i in MASKS:
		masks.append(Image.create(size.x, size.y, false, Image.FORMAT_RGBA8))
		masks[i].fill(Color(0, 0, 0, 0))
	if map:
		for cell in map.get_used_cells():
			if cell.x < 0 or cell.y < 0 or cell.x >= size.x or cell.y >= size.y:
				continue
			var slot: Array = CHANNELS.get(map.get_cell_atlas_coords(cell).x, [])
			if slot.is_empty():
				continue
			var mask := masks[slot[0]]
			var c := mask.get_pixel(cell.x, cell.y)
			c[slot[1]] = 1.0
			mask.set_pixel(cell.x, cell.y, c)
	for i in MASKS:
		masks[i].resize(size.x * MASK_SCALE, size.y * MASK_SCALE, Image.INTERPOLATE_CUBIC)
		_material.set_shader_parameter("mask_%d" % i, ImageTexture.create_from_image(masks[i]))
	_material.set_shader_parameter("map_size", Vector2(size * CELL))
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, Vector2(size_cells * CELL)), Color.WHITE)


## The ground type at a world position in `level` (-1 = no ground map).
static func ground_at(level: Node, world_position: Vector2) -> int:
	var ground_map := level.get_node_or_null("GroundMap") as TileMapLayer if level else null
	if ground_map == null:
		return -1
	var cell := ground_map.local_to_map(ground_map.to_local(world_position))
	var coords := ground_map.get_cell_atlas_coords(cell)
	return Ground.GRASS if coords == Vector2i(-1, -1) else coords.x
