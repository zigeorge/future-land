class_name FarmVisit
extends Node2D
## A story character visits the farm: they come along the road from off
## screen (on foot, or by car), walk up to the player, and their conversation
## starts. Afterwards they go back the way they came. The player keeps
## control the whole time (only Alexander's saucer arrival takes it).
##
## It waits until the player is near the farmhouse. `npc` decides when the
## visit is due (its appear_from_day, requires_flag and done_flag); `from_hour`
## holds it back until that hour on its first day, the next morning if the
## player slept through it. `next` starts as this visitor leaves (Marcus walks
## in while Arthur drives off).

## A visit in progress somewhere: one at a time.
static var busy := false

const NEAR := 300.0          # the player is this close to the farmhouse door
const OFF_SCREEN := 360.0    # visitors appear this far to the side of the player
const ROAD_Y := 504.0        # the dirt road past the farmhouse
const STOP_DISTANCE := 30.0  # how close they come to talk
const SPEED := 55.0          # a bit quicker than strolling villagers
const CAR_SPEED := 120.0
const PARKED := Vector2(-200, -200)  # off the map, while waiting to visit

@export var npc: NPC
## Due from this hour on its first day (6 = in the morning).
@export var from_hour := 6
## Comes by car (a stand-in picture until the car art arrives).
@export var by_car := false
## Starts when this one leaves.
@export var next: FarmVisit

var _running := false
var _car: Node2D


func _ready() -> void:
	if npc == null:
		return
	npc.auto_talk = false
	for signal_name in [&"day_started", &"time_ticked", &"dialogue_finished", &"story_flag_changed", &"game_loaded"]:
		EventBus.connect(signal_name, func(_a: Variant = null, _b: Variant = null, _c: Variant = null) -> void: _check.call_deferred())
	_check.call_deferred()


func _due() -> bool:
	if not npc.should_be_present() or GameState.avatar_id == &"":
		return false
	if GameState.is_deadline_reached():
		return false  # the year-end decision comes first
	if npc.done_flag != &"" and GameState.has_story_flag(npc.done_flag):
		return false
	# Not before `from_hour` on the first day it may come.
	return TimeManager.get_day_number() > npc.appear_from_day or TimeManager.get_hour() >= from_hour


func _check() -> void:
	if _running or npc == null:
		return
	if npc.should_be_present():
		# Out of sight (and out of the way) until the visit starts.
		npc.visible = false
		npc.global_position = PARKED
	if not _due() or busy:
		return
	var player := get_tree().get_first_node_in_group("player") as Player
	var home := get_node_or_null("../Entities/FarmhouseDoor") as Node2D
	if player == null or home == null or player.global_position.distance_to(home.global_position) > NEAR:
		return
	if player.scripted or DialogueManager.is_active() or get_tree().paused:
		return
	start()


## Starts the visit now (also used by the visit before it).
func start() -> void:
	if _running:
		return
	_running = true
	busy = true
	var player := get_tree().get_first_node_in_group("player") as Player
	var side := 1.0  # they come from the village side, east
	var entry := Vector2(player.global_position.x + side * OFF_SCREEN, ROAD_Y)
	var arrive_from := entry
	if by_car:
		arrive_from = await _drive_in(entry, player)
	npc.walk_speed = SPEED
	npc.global_position = arrive_from
	npc.visible = true
	npc.modulate.a = 1.0
	# Along the road, then up to the player (who may have moved meanwhile).
	await _walk(Vector2(player.global_position.x + side * 60.0, ROAD_Y))
	for attempt in 3:
		var spot := player.global_position + Vector2(side * STOP_DISTANCE, 0)
		if npc.global_position.distance_to(spot) < 12.0:
			break
		await _walk(spot)
	while DialogueManager.is_active():
		await get_tree().process_frame
	npc.face_player(player)
	player.face_towards(npc.global_position)
	DialogueManager.start(npc.dialogue_id)
	await EventBus.dialogue_finished
	if next:
		next.start.call_deferred()
	await _leave(entry if not by_car else _car.global_position + Vector2(0, 6))
	_running = false
	busy = next != null and next._running


func _walk(point: Vector2) -> void:
	npc.walk_to_point(point)
	await npc.arrived


func _stroll(point: Vector2) -> void:
	var distance := npc.global_position.distance_to(point)
	if distance < 1.0:
		return
	npc.play_walk(point - npc.global_position)
	var walk := create_tween()
	walk.tween_property(npc, "global_position", point, distance / SPEED)
	await walk.finished


func _leave(exit: Vector2) -> void:
	# The finished conversation takes the visitor out of the world (no
	# physics), so they are moved along by hand, like Alexander back to his saucer.
	npc.visible = true
	await _stroll(Vector2(npc.global_position.x, ROAD_Y))
	await _stroll(exit)
	npc.visible = false
	npc.global_position = PARKED
	npc.walk_speed = NPC.WALK_SPEED
	if _car:
		var away := create_tween()
		away.tween_property(_car, "global_position:x", _car.global_position.x + OFF_SCREEN + 120, (OFF_SCREEN + 120) / CAR_SPEED)
		await away.finished
		_car.queue_free()
		_car = null


## Drives along the road to a stop a little way from the player; returns
## where the visitor gets out.
func _drive_in(entry: Vector2, player: Player) -> Vector2:
	_car = StandInCar.new()
	var entities := get_node_or_null("../Entities")
	(entities if entities else self).add_child(_car)
	_car.global_position = entry + Vector2(120, 0)
	var stop := Vector2(player.global_position.x + 140.0, ROAD_Y)
	var drive := create_tween()
	drive.tween_property(_car, "global_position", stop, _car.global_position.distance_to(stop) / CAR_SPEED).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	await drive.finished
	return stop + Vector2(-20, 6)


## The chief's luxury car, drawn until its picture arrives: pearl white with
## gold trim, a dark canopy and glowing wheels, facing left.
class StandInCar:
	extends Node2D

	func _draw() -> void:
		var outline := Color(0.1, 0.1, 0.14)
		draw_rect(Rect2(-44, -8, 88, 14), outline)  # under-shadow
		var body := PackedVector2Array([Vector2(-46, -4), Vector2(-40, -16), Vector2(36, -16), Vector2(46, -6), Vector2(46, 4), Vector2(-46, 4)])
		draw_colored_polygon(body, Color(0.95, 0.94, 0.9))
		draw_polyline(body + PackedVector2Array([body[0]]), outline, 2.0)
		var canopy := PackedVector2Array([Vector2(-26, -16), Vector2(-16, -28), Vector2(18, -28), Vector2(28, -16)])
		draw_colored_polygon(canopy, Color(0.16, 0.2, 0.3))
		draw_polyline(canopy, outline, 2.0)
		draw_line(Vector2(-44, -6), Vector2(44, -6), Color(0.9, 0.72, 0.28), 2.0)  # gold trim
		draw_line(Vector2(-40, -2), Vector2(40, -2), Color(0.55, 0.9, 1.0, 0.8), 1.0)  # light strip
		for x in [-28.0, 28.0]:
			draw_circle(Vector2(x, 4), 7.0, outline)
			draw_circle(Vector2(x, 4), 3.0, Color(0.55, 0.9, 1.0))
