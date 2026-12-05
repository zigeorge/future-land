class_name ToolAction
extends Node2D
## One use of a tool, played over the tile it works on (the character isn't
## animated holding tools; only fishing is): the hoe and axe chop down onto
## the tile, the sickle sweeps across it, the watering can tips and pours,
## seeds are shaken from the packet, machines roll over it. Bits fly up from
## the tile when the tool lands.
##
##   var action := ToolAction.new()
##   player.add_child(action)
##   action.play(item, facing, target)   # target: tile centre, player-local
##   await action.hit                     # the moment the tool lands
##   action.burst(color)                  # optional: bits from the tile
##   await action.finished
##
## Emits `hit` once and `finished` when the animation is over; it then frees itself.

signal hit
signal finished

enum Motion { CHOP, SWEEP, POUR, RUN, TOSS }

## Size of the tool over the tile (a tile is 16; the player 16 x 32).
const TOOL_SIZE := 17.0
const MACHINE_SIZE := 20.0
## Chop and sweep: where the handle end is held, from the tile centre
## (facing right; mirrored facing left), and the raised and landing angles.
const HANDLE := Vector2(-9, 1)
const CHOP_ANGLES := [-30.0, 42.0]
const SWEEP_ANGLES := [-70.0, 55.0]
const BIT_SIZE := 1.6
const WIND_SECONDS := 0.14
const STRIKE_SECONDS := 0.09
const HOLD_SECONDS := 0.14
const POUR_SECONDS := 0.45
const RUN_SECONDS := 0.45
const GRAVITY := 260.0

## Handle end of each icon (fraction of the image), found from its pixels.
static var _handles: Dictionary = {}

var _facing := Vector2.DOWN
var _target := Vector2.ZERO
var _sprite: Sprite2D
var _motion := Motion.CHOP
## Flying bits: [position, velocity, colour, life left].
var _bits: Array = []
var _drops := 0.0  # watering: seconds of drops still to spawn


static func motion_for(item: ItemData) -> Motion:
	# The chainsaw and the lawn mower are machines, though they clear like an axe and a sickle.
	if item.id in [&"chainsaw", &"lawn_mower"]:
		return Motion.RUN
	match item.tool_type:
		ItemData.ToolType.WATERING_CAN:
			return Motion.POUR
		ItemData.ToolType.CULTIVATOR:
			return Motion.RUN
		ItemData.ToolType.SCYTHE:
			return Motion.SWEEP
	if item.category == ItemData.Category.SEED:
		return Motion.TOSS
	return Motion.CHOP


## What flies up from a tile: what was cleared, else soil or water.
static func bit_color(item: ItemData, debris_kind: String) -> Color:
	match debris_kind:
		"weed":
			return Color(0.4, 0.65, 0.22)
		"stone":
			return Color(0.62, 0.62, 0.64)
		"branch":
			return Color(0.55, 0.38, 0.2)
	if item.tool_type == ItemData.ToolType.WATERING_CAN:
		return Color(0.65, 0.88, 1.0)
	return Color(0.8, 0.64, 0.44)  # dust, light enough to show on dark soil


func play(item: ItemData, facing: Vector2, target: Vector2) -> void:
	_facing = facing
	_target = target
	_motion = motion_for(item)
	z_index = 1
	_sprite = Sprite2D.new()
	_sprite.texture = item.icon
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_sprite.flip_h = facing == Vector2.LEFT
	var size := item.icon.get_size() if item.icon else Vector2(128, 128)
	_sprite.scale = Vector2.ONE * (MACHINE_SIZE if _motion == Motion.RUN else TOOL_SIZE) / maxf(size.x, size.y)
	add_child(_sprite)
	match _motion:
		Motion.CHOP:
			_swing(item, CHOP_ANGLES)
		Motion.SWEEP:
			_swing(item, SWEEP_ANGLES)
		Motion.POUR:
			_pour()
		Motion.RUN:
			_run()
		Motion.TOSS:
			_toss()


## Bits flying up from the tile: soil, splashes, grass, chips.
func burst(color: Color, count := 7) -> void:
	for i in count:
		var velocity := Vector2(randf_range(-30, 30), randf_range(-70, -35))
		_bits.append([_target + Vector2(randf_range(-4, 4), randf_range(-2, 3)), velocity, color, randf_range(0.3, 0.45)])


## The tool turns about its handle end, held beside the tile, so its head
## comes down on the tile.
func _swing(item: ItemData, angles: Array) -> void:
	var left := _facing == Vector2.LEFT
	var side := -1.0 if left else 1.0
	var size := item.icon.get_size()
	var handle := _handle_of(item.icon)
	_sprite.centered = false
	_sprite.offset = -Vector2((1.0 - handle.x) if left else handle.x, handle.y) * size
	_sprite.position = _target + Vector2(HANDLE.x * side, HANDLE.y)
	_sprite.rotation_degrees = side * angles[0] * 0.4
	_sprite.modulate.a = 0.0
	var tween := create_tween()
	tween.set_parallel()
	tween.tween_property(_sprite, "modulate:a", 1.0, 0.06)
	tween.tween_property(_sprite, "rotation_degrees", side * angles[0], WIND_SECONDS).set_ease(Tween.EASE_OUT)
	tween.chain().tween_property(_sprite, "rotation_degrees", side * angles[1], STRIKE_SECONDS).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tween.chain().tween_callback(hit.emit)
	tween.chain().tween_interval(HOLD_SECONDS)
	tween.chain().tween_property(_sprite, "modulate:a", 0.0, 0.1)
	tween.finished.connect(_end)


## The can hangs over the tile and tips its spout (on the right of the
## picture) down; water falls on the tile.
func _pour() -> void:
	var side := -1.0 if _facing == Vector2.LEFT else 1.0
	_sprite.position = _target + Vector2(-5.0 * side, -11.0)
	_sprite.modulate.a = 0.0
	var tween := create_tween()
	tween.tween_property(_sprite, "modulate:a", 1.0, 0.06)
	tween.tween_property(_sprite, "rotation_degrees", 32.0 * side, 0.14).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func() -> void: _drops = POUR_SECONDS - 0.2)
	tween.tween_interval(0.12)
	tween.tween_callback(hit.emit)
	tween.tween_interval(POUR_SECONDS - 0.12)
	tween.tween_property(_sprite, "rotation_degrees", 0.0, 0.1)
	tween.tween_property(_sprite, "modulate:a", 0.0, 0.08)
	tween.finished.connect(_end)


## Machines roll across the tile, shaking while they work.
func _run() -> void:
	var side := -1.0 if _facing == Vector2.LEFT else 1.0
	var start := _target + Vector2(-9.0 * side, -4.0)
	var stop := _target + Vector2(5.0 * side, -4.0)
	_sprite.position = start
	var tween := create_tween()
	var steps := int(RUN_SECONDS / 0.045)
	for i in steps:
		var at := start.lerp(stop, float(i + 1) / steps)
		tween.tween_property(_sprite, "position", at + Vector2(randf_range(-0.5, 0.5), randf_range(-0.6, 0.6)), 0.045)
		if i == steps / 2:
			tween.tween_callback(hit.emit)
	tween.tween_property(_sprite, "modulate:a", 0.0, 0.1)
	tween.finished.connect(_end)


## The packet shakes over the tile and seeds fall onto it.
func _toss() -> void:
	_sprite.scale *= 0.75
	_sprite.position = _target + Vector2(0, -13.0)
	for i in 5:
		var start := _sprite.position + Vector2(randf_range(-2, 2), 4)
		_bits.append([start, Vector2(randf_range(-10, 10), randf_range(-20, 0)), Color(0.95, 0.85, 0.55), 0.3])
	var tween := create_tween()
	for i in 3:
		tween.tween_property(_sprite, "rotation_degrees", 14.0 if i % 2 == 0 else -14.0, 0.06)
	tween.tween_property(_sprite, "rotation_degrees", 0.0, 0.05)
	tween.tween_callback(hit.emit)
	tween.tween_interval(0.1)
	tween.tween_property(_sprite, "modulate:a", 0.0, 0.1)
	tween.finished.connect(_end)


## Where the handle end is in a tool picture (fraction): the lowest-left
## corner of its drawn pixels, since the pictures lie diagonally with the
## handle at the bottom left.
static func _handle_of(texture: Texture2D) -> Vector2:
	if texture == null:
		return Vector2(0.15, 0.85)
	if not _handles.has(texture.resource_path):
		var image := texture.get_image()
		var used := image.get_used_rect() if image else Rect2i()
		var size := Vector2(texture.get_size())
		_handles[texture.resource_path] = Vector2(used.position.x + used.size.x * 0.08, used.end.y - used.size.y * 0.08) / size if used.has_area() else Vector2(0.15, 0.85)
	return _handles[texture.resource_path]


func _end() -> void:
	_sprite.visible = false
	# Let the last bits land before going away.
	while not _bits.is_empty():
		await get_tree().process_frame
	finished.emit()
	queue_free()


func _process(delta: float) -> void:
	if _drops > 0.0:
		_drops -= delta
		var spout := _sprite.position + Vector2(-6.0 if _sprite.flip_h else 6.0, 2.0)
		var velocity := (_target - spout) / 0.25 - Vector2(0, GRAVITY * 0.25 / 2.0)
		_bits.append([spout, velocity + Vector2(randf_range(-6, 6), 0), Color(0.55, 0.8, 1.0, 0.9), 0.25])
	for bit: Array in _bits:
		bit[1].y += GRAVITY * delta
		bit[0] += bit[1] * delta
		bit[3] -= delta
	_bits = _bits.filter(func(bit: Array) -> bool: return bit[3] > 0.0)
	queue_redraw()


func _draw() -> void:
	for bit: Array in _bits:
		var color: Color = bit[2]
		color.a *= clampf(bit[3] / 0.15, 0.0, 1.0)
		draw_rect(Rect2(bit[0] - Vector2.ONE * BIT_SIZE / 2.0, Vector2.ONE * BIT_SIZE), color)
