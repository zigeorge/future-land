class_name FarmVisit
extends Node2D
## A story character visits the farm: they come along the road from off
## screen (on foot, or by car), walk up to the player, and their conversation
## starts. Afterwards they go back the way they came.
##
## It waits until the player is on the farm (anywhere on it). Then the game
## takes over: the player walks over to the farmhouse (or, from further off
## or out of sight, the screen fades and they're there) and waits in front of
## it while the visitor comes up, so nobody is chased across the map. `npc` decides when the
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
## Where the player meets visitors: in front of the farmhouse, by the road.
const MEETING := Vector2(372, 488)
## The farm: the field and this many tiles around it (the house, the road).
const FARM_MARGIN := 8

@export var npc: NPC
## Due from this hour on its first day (6 = in the morning).
@export var from_hour := 6
## Comes by car (Arthur's).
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
	# Its signals outlive it when the world is reloaded (Tom's QA report).
	if _running or npc == null or not is_inside_tree():
		return
	if npc.should_be_present():
		# Out of sight (and out of the way) until the visit starts.
		npc.visible = false
		npc.global_position = PARKED
	if not _due() or busy:
		return
	var player := get_tree().get_first_node_in_group("player") as Player
	if player == null or not player_on_farm(player):
		return
	if player.scripted or DialogueManager.is_active() or get_tree().paused:
		return
	start()


## Starts the visit now (also used by the visit before it).
func start() -> void:
	if _running:
		return
	var player := get_tree().get_first_node_in_group("player") as Player
	if player == null or not player_on_farm(player):
		return  # off the farm: _check starts it when the player is back
	_running = true
	busy = true
	player.scripted = true
	await _bring_player(player)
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
	player.scripted = false
	DialogueManager.start(npc.dialogue_id)
	await EventBus.dialogue_finished
	if next:
		next.start.call_deferred()
	await _leave(entry if not by_car else _car.global_position + Vector2(0, 6))
	_running = false
	busy = next != null and next._running


## The player is on the farm: its field and the ground around it, the
## farmhouse and the road past it included.
static func player_on_farm(player: Node2D) -> bool:
	var grid := player.get_tree().get_first_node_in_group(FarmGrid.GROUP) as FarmGrid
	return grid != null and grid.area.grow(FARM_MARGIN).has_point(grid.world_to_cell(player.global_position))


## To the meeting spot: a walk when it's close by and in view, else a fade.
func _bring_player(player: Player) -> void:
	while DialogueManager.is_active() or get_tree().paused:
		await get_tree().process_frame
	var distance := player.global_position.distance_to(MEETING)
	if distance > 6.0:
		if distance < 140.0 and _in_view(MEETING) and _in_view(player.global_position):
			player.walk_to_point(MEETING)
			await player.arrived
		else:
			var main := get_tree().current_scene
			if main and main.has_method("fade_player_to"):
				await main.fade_player_to(MEETING, Vector2.RIGHT)
			else:
				player.teleport(MEETING)
	player.face_towards(MEETING + Vector2.RIGHT)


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
	if not by_car:
		await _walk_out_of_sight()
	npc.visible = false
	npc.global_position = PARKED
	npc.walk_speed = NPC.WALK_SPEED
	if _car:
		(_car as Sprite2D).flip_h = true  # it turns round and drives off forwards
		var away := create_tween()
		away.tween_property(_car, "global_position:x", _car.global_position.x + OFF_SCREEN + 120, (OFF_SCREEN + 120) / CAR_SPEED)
		await away.finished
		_car.queue_free()
		_car = null


## On along the road towards the village while the player can see them
## (they vanished in plain sight in front of the livestock store if the
## player walked along); if the player follows all the way, up to their own
## place in the village, where their village self takes over.
func _walk_out_of_sight() -> void:
	var home := _village_self()
	for step in 60:
		if not _in_view(npc.global_position):
			return
		if home and absf(home.global_position.x - npc.global_position.x) < 70.0:
			await _stroll(home.global_position)
			return
		await _stroll(Vector2(npc.global_position.x + 48.0, ROAD_Y))


## The same character living in the village (Marcus at his shop...), if any.
func _village_self() -> Node2D:
	for other in npc.get_parent().get_children():
		if other != npc and other is NPC and (other as NPC).npc_name == npc.npc_name and (other as NPC).should_be_present():
			return other
	return null


func _in_view(point: Vector2) -> bool:
	var screen := get_viewport().get_canvas_transform() * point
	return get_viewport().get_visible_rect().grow(24.0).has_point(screen)


## Drives along the road to a stop a little way from the player; returns
## where the visitor gets out.
func _drive_in(entry: Vector2, player: Player) -> Vector2:
	_car = LuxuryCar.new()
	var entities := get_node_or_null("../Entities")
	(entities if entities else self).add_child(_car)
	_car.global_position = entry + Vector2(120, 0)
	var stop := Vector2(player.global_position.x + 140.0, ROAD_Y)
	var drive := create_tween()
	drive.tween_property(_car, "global_position", stop, _car.global_position.distance_to(stop) / CAR_SPEED).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	await drive.finished
	return stop + Vector2(-20, 6)


## Arthur's luxury car, seen from the side and facing left (the way it
## drives in), with its wheels on the node's position.
class LuxuryCar:
	extends Sprite2D

	const PICTURE := preload("res://assets/art/environment/world/arthur_car.png")
	const LENGTH := 100.0  # world units

	func _init() -> void:
		texture = PICTURE
		texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		scale = Vector2.ONE * LENGTH / PICTURE.get_width()
		offset = Vector2(0, -PICTURE.get_height() / 2.0 + 8.0 / scale.y)
