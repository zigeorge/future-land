class_name SaucerArrival
extends Node2D
## Alexander's first visit: his flying saucer lands on the road beside the
## farmhouse, he steps out and walks over, the player comes down to meet him
## and they face each other; then the conversation starts. The keys do
## nothing until it does. Afterwards he walks back and the saucer flies away.
##
## Put this node in the level and point `npc` at Alexander. It runs on the
## first day he is present and his first conversation isn't done; his own
## auto_talk is switched off (this scene starts the conversation instead).

const SAUCER := preload("res://assets/art/environment/world/flying_saucer.png")
## Alexander's saucer, as wide as the one parked on the campus pad (the
## pad's picture: hover_vehicle_on_its_landing_pad.png), wherever it is seen.
const SAUCER_WIDTH := 66.0
const FLY_IN := Vector2(260, -300)   # where the saucer comes from, from the landing spot
const FLY_SECONDS := 2.4
const BUILD := 1.15                  # Alexander is a bit bigger than other people
const NEAR := 300.0                  # it starts when the player is this close to the landing spot

## Alexander.
@export var npc: NPC
## Where the saucer lands (world units): on the road beside the house.
@export var landing := Vector2(498, 508)
## Where the player stops to meet him; he stops just to the right of it.
@export var meeting := Vector2(426, 530)

var _saucer: Sprite2D
var _shadow: Node2D
var _running := false


func _ready() -> void:
	if npc == null:
		return
	npc.auto_talk = false
	npc.scale = Vector2.ONE * BUILD
	EventBus.day_started.connect(func(_d: int, _s: int, _y: int) -> void: _check.call_deferred())
	EventBus.dialogue_finished.connect(func(_id: StringName) -> void: _check.call_deferred())
	EventBus.avatar_changed.connect(func(_id: StringName) -> void: _check.call_deferred())
	_check.call_deferred()


func _due() -> bool:
	return not _running and _due_ignoring_running()


func _due_ignoring_running() -> bool:
	return npc.is_present() and GameState.avatar_id != &"" \
		and (npc.done_flag == &"" or not GameState.has_story_flag(npc.done_flag))


func _check() -> void:
	if not _due():
		return
	_running = true
	# Only on the farm: if the player is elsewhere, it waits until they come back.
	var player := get_tree().get_first_node_in_group("player") as Node2D
	while player and not FarmVisit.player_on_farm(player):
		await get_tree().create_timer(1.0).timeout
		if not _due_ignoring_running():
			_running = false
			return
	npc.visible = false
	# Wait for the morning fade and any other conversation to finish.
	await get_tree().create_timer(1.2).timeout
	while DialogueManager.is_active() or get_tree().paused:
		await get_tree().process_frame
	await _arrive()


func _arrive() -> void:
	var player := get_tree().get_first_node_in_group("player") as Player
	if player == null:
		_running = false
		return
	player.scripted = true
	# From far off on the farm, or out of sight of the road: a fade brings the
	# player to the meeting spot to watch it land.
	var view := get_viewport().get_visible_rect().grow(-16.0)
	var canvas := get_viewport().get_canvas_transform()
	if player.global_position.distance_to(meeting) > NEAR * 0.6 or not view.has_point(canvas * landing):
		var main := get_tree().current_scene
		if main and main.has_method("fade_player_to"):
			await main.fade_player_to(meeting + Vector2(0, -24), Vector2.DOWN)
	player.face_towards(player.global_position + Vector2.DOWN)
	_make_saucer()
	# The saucer flies in and settles on the road.
	_saucer.global_position = landing + FLY_IN
	_shadow.global_position = landing
	_shadow.scale = Vector2.ONE * 0.2
	var tween := create_tween().set_parallel()
	tween.tween_property(_saucer, "global_position", landing + Vector2(0, -26), FLY_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(_shadow, "scale", Vector2.ONE, FLY_SECONDS)
	tween.chain().tween_property(_saucer, "global_position", landing, 0.6).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	await tween.finished
	_saucer.z_index = 0  # landed: people in front of it are drawn over it
	# Alexander steps out, and both walk to the meeting spot.
	npc.global_position = landing + Vector2(0, 6)
	npc.visible = true
	npc.modulate.a = 0.0
	create_tween().tween_property(npc, "modulate:a", 1.0, 0.3)
	await get_tree().create_timer(0.3).timeout
	npc.walk_to_point(meeting + Vector2(32, 0))
	player.walk_to_point(Vector2(player.global_position.x, meeting.y))
	await player.arrived
	player.walk_to_point(meeting)
	await player.arrived
	if npc.get("_walk_target") != null:
		await npc.arrived
	player.face_towards(npc.global_position)
	npc.face_player(player)
	await get_tree().create_timer(0.3).timeout
	player.scripted = false
	DialogueManager.start(npc.dialogue_id)
	await EventBus.dialogue_finished
	await _leave()
	_running = false


## He walks back to the saucer, climbs in, and it flies off.
func _leave() -> void:
	npc.visible = true  # the finished conversation hides him; he walks back first
	npc.play_walk(landing - npc.global_position)
	var walk := create_tween()
	walk.tween_property(npc, "global_position", landing + Vector2(0, 6), npc.global_position.distance_to(landing) / NPC.WALK_SPEED)
	await walk.finished
	var fade := create_tween()
	fade.tween_property(npc, "modulate:a", 0.0, 0.25)
	await fade.finished
	npc.visible = false
	npc.modulate.a = 1.0
	_saucer.z_index = 5
	var tween := create_tween().set_parallel()
	tween.tween_property(_saucer, "global_position", landing + Vector2(-FLY_IN.x, FLY_IN.y), FLY_SECONDS).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	tween.tween_property(_shadow, "scale", Vector2.ONE * 0.2, FLY_SECONDS * 0.6)
	await tween.finished
	_saucer.queue_free()
	_shadow.queue_free()


func _make_saucer() -> void:
	_shadow = Node2D.new()
	_shadow.draw.connect(func() -> void:
		_shadow.draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.32))
		_shadow.draw_circle(Vector2.ZERO, SAUCER_WIDTH * 0.42, Color(0, 0, 0, 0.3)))
	# The shadow lies on the ground; the saucer stands among the people and
	# trees (sorted by height on screen), on top of them only while it flies.
	var ground := get_node_or_null("../GroundDetails")
	(ground if ground else self).add_child(_shadow)
	_saucer = Sprite2D.new()
	_saucer.texture = SAUCER
	_saucer.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_saucer.scale = Vector2.ONE * SAUCER_WIDTH / SAUCER.get_width()
	_saucer.offset = Vector2(0, -SAUCER.get_height() / 2.0)
	_saucer.z_index = 5  # over trees and roofs while it flies
	var entities := get_node_or_null("../Entities")
	(entities if entities else self).add_child(_saucer)
