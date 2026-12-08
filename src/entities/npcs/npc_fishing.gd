class_name NpcFishing
extends Node2D
## Someone fishing (Jack at the end of the pier): a rod in hand, the line out
## to a bobber floating on the water. Now and then a fish bites (the bobber
## is pulled under with a splash), the rod jerks up and the line is reeled in,
## then cast out again. Only for show: it reads no input. Shown while the
## person faces down (they turn to face the player when talked to).

const ROD := &"fishing_rod"
const ROD_LENGTH := 24.0
## On the fishing rod icon: where the handle and the tip are (fractions).
const ICON_HANDLE := Vector2(0.04, 0.8)
const HAND := Vector2(5, -19)
## Where the bobber floats, from the person's feet, if the game can't work it
## out (it's placed where a player's cast would land: in open water).
const BOBBER := Vector2(7, 46)
const LINE_COLOR := Color(0.95, 0.95, 0.95, 0.8)
const WAIT_RANGE := Vector2(5.0, 12.0)

enum Phase { WAITING, BITE, REELING, RESTING, CASTING }

var _phase := Phase.WAITING
var _time := 0.0
var _next := 0.0
var _spot := BOBBER    # where the bobber floats
var _bobber := BOBBER
var _splash := 0.0
var _rod: Sprite2D


func _ready() -> void:
	var item := Registry.get_item(ROD)
	_rod = Sprite2D.new()
	if item and item.icon:
		var size := item.icon.get_size()
		_rod.texture = item.icon
		_rod.centered = false
		_rod.offset = -ICON_HANDLE * size
		_rod.scale = Vector2.ONE * ROD_LENGTH / size.length() * 1.4
		_rod.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_rod.position = HAND
	add_child(_rod)
	_next = randf_range(WAIT_RANGE.x, WAIT_RANGE.y)
	_find_water.call_deferred()
	# After a chat they turn back to the water.
	EventBus.dialogue_finished.connect(func(_id: StringName) -> void: _face_the_water.call_deferred())


## The bobber lands where a player's cast from here would: past the pier's
## boards and posts, in open water (Fishing.cast_target).
func _find_water() -> void:
	var person := get_parent() as Node2D
	var level := person.get_parent()
	while level and not level is Level:
		level = level.get_parent()
	if level == null:
		return
	var target: Variant = Fishing.cast_target(level, person.global_position, Vector2.DOWN)
	if target is Vector2:
		_spot = (target as Vector2) - person.global_position
		_bobber = _spot


func _face_the_water() -> void:
	var person := get_parent() as NPC
	if is_inside_tree() and person and not DialogueManager.is_active():
		person.facing = Vector2.DOWN
		person.call("_animate", false)


func _process(delta: float) -> void:
	var person := get_parent() as NPC
	visible = person != null and person.facing == Vector2.DOWN
	if not visible:
		return
	_time += delta
	_next -= delta
	_splash = maxf(_splash - delta * 1.5, 0.0)
	# The rod points out over the water; it jerks up on a bite.
	var lift := 0.0
	match _phase:
		Phase.WAITING:
			_bobber = _spot + Vector2(0, sin(_time * 2.4) * 0.8)
			if _next <= 0.0:
				_phase = Phase.BITE
				_next = 0.7
				_splash = 1.0
		Phase.BITE:
			_bobber = _spot + Vector2(sin(_time * 30.0) * 0.6, 2.5)
			if _next <= 0.0:
				_phase = Phase.REELING
				_next = 0.6
		Phase.REELING:
			lift = 0.5
			_bobber = _bobber.lerp(_tip(), minf(delta * 6.0, 1.0))
			if _next <= 0.0:
				_phase = Phase.RESTING
				_next = randf_range(1.5, 3.0)
		Phase.RESTING:
			lift = 0.35
			_bobber = _tip()
			if _next <= 0.0:
				_phase = Phase.CASTING
				_next = 0.45
		Phase.CASTING:
			var t := 1.0 - _next / 0.45
			_bobber = _tip().lerp(_spot, t) + Vector2(0, -sin(t * PI) * 10.0)
			if _next <= 0.0:
				_phase = Phase.WAITING
				_next = randf_range(WAIT_RANGE.x, WAIT_RANGE.y)
				_splash = 0.6
	# Held out and down towards the water, raised when reeling in.
	_rod.rotation = deg_to_rad(88.0) - lift
	queue_redraw()


## The rod's tip, from the person's feet.
func _tip() -> Vector2:
	if _rod.texture == null:
		return HAND + Vector2(10, 18)
	var size := _rod.texture.get_size()
	var tip_on_icon := Vector2(0.97, 0.18) * size + _rod.offset
	return _rod.position + (tip_on_icon * _rod.scale).rotated(_rod.rotation)


func _draw() -> void:
	var tip := _tip()
	var sag := (tip + _bobber) / 2.0 + Vector2(0, 3.0 if _phase == Phase.WAITING else 0.5)
	draw_polyline(PackedVector2Array([tip, sag, _bobber]), LINE_COLOR, 0.6, true)
	if _phase != Phase.RESTING and _phase != Phase.REELING:
		draw_circle(_bobber, 1.6, Color(0.95, 0.2, 0.15))
		draw_circle(_bobber + Vector2(0, -0.8), 0.9, Color.WHITE)
	if _splash > 0.0:
		var ring := (1.0 - _splash) * 6.0 + 1.5
		draw_arc(_spot, ring, 0.0, TAU, 20, Color(1, 1, 1, _splash * 0.8), 0.6, true)
