class_name SaucerFlight
extends Node2D
## A hidden bonus: after EVENING_HOUR, when Alexander has gone home, the
## player can take his saucer from the campus pad. Press C or E in front of
## it to get in, fly with the movement keys (over everything), and C or E
## over the pad to land. Every game hour in the air adds DEBT_PER_HOUR to
## the buyback price. If the day ends mid-flight, it lands itself.

const EVENING_HOUR := 18
const DEBT_PER_HOUR := 1000
const BOARD_DISTANCE := 44.0  # from the saucer's foot
const LAND_DISTANCE := 40.0   # from the pad
const SPEED := 170.0
const HOVER := 26.0           # flying height above its shadow
## The pad without the saucer drawn on it, while the saucer is away.
const EMPTY_PAD := preload("res://assets/art/environment/world/hover_landing_pad_empty.png")

## The saucer that flies. While parked it's hidden: the pad's own picture
## shows the saucer standing on it.
@export var saucer: Sprite2D
## The campus pad (a prop whose picture has the saucer on it).
@export var pad: Node2D
## Alexander at the campus (no joyrides while he's there).
@export var owner_npc: NPC

var flying := false
var _pad := Vector2.ZERO
var _minutes := 0      # game minutes in the air this flight
var _charged := 0      # debt already added for this flight
var _shadow: Node2D
var _bob := 0.0
var _mask := 0         # the player's collision mask while on foot
var _parked_pad: Texture2D  # the pad's picture with the saucer on it


func _ready() -> void:
	if saucer:
		_pad = saucer.global_position
		saucer.scale = Vector2.ONE * SaucerArrival.SAUCER_WIDTH / saucer.texture.get_width()
		saucer.visible = false
	if pad:
		_parked_pad = _pad_sprite().texture
	EventBus.time_ticked.connect(func(_d: int, _h: int, _m: int) -> void:
		if flying:
			_minutes += TimeManager.MINUTES_PER_TICK
			_charge())
	EventBus.end_day_requested.connect(func() -> void:
		if flying:
			_land())
	EventBus.day_started.connect(func(_d: int, _s: int, _y: int) -> void:
		if flying:
			_land())


func _unhandled_input(event: InputEvent) -> void:
	if not (event.is_action_pressed("use_tool") or event.is_action_pressed("interact")):
		return
	var player := get_tree().get_first_node_in_group("player") as Player
	if player == null or DialogueManager.is_active() or get_tree().paused:
		return
	if flying:
		get_viewport().set_input_as_handled()
		if player.global_position.distance_to(_pad) <= LAND_DISTANCE:
			_land()
		else:
			EventBus.notification_requested.emit("Land the saucer back on the campus pad")
		return
	if saucer == null or player.global_position.distance_to(_pad) > BOARD_DISTANCE or player.scripted:
		return
	get_viewport().set_input_as_handled()
	if owner_npc and owner_npc.is_present():
		EventBus.notification_requested.emit("Not with Alexander standing right there...")
	elif TimeManager.get_hour() < EVENING_HOUR and TimeManager.get_hour() >= 6:
		EventBus.notification_requested.emit("Too many people about. Maybe after dark...")
	else:
		_take_off(player)


func _take_off(player: Player) -> void:
	flying = true
	_minutes = 0
	_charged = 0
	AudioManager.play_effect(&"lock")
	player.scripted = true
	player.visible = false
	_mask = player.collision_mask
	player.collision_mask = 0  # over walls, water, trees and people
	player.global_position = _pad  # it lifts off from the pad
	saucer.z_index = 20
	saucer.visible = true
	if pad:
		_pad_sprite().texture = EMPTY_PAD
	_shadow = Node2D.new()
	_shadow.draw.connect(func() -> void:
		_shadow.draw_set_transform(Vector2.ZERO, 0.0, Vector2(1.0, 0.32))
		_shadow.draw_circle(Vector2.ZERO, SaucerArrival.SAUCER_WIDTH * 0.42, Color(0, 0, 0, 0.3)))
	var ground := get_node_or_null("../GroundDetails")
	(ground if ground else self).add_child(_shadow)
	_shadow.global_position = _pad
	GameState.note_progress("discoveries", "saucer_flight")
	EventBus.notification_requested.emit("You're flying Alexander's saucer! Every hour in the air adds %s g to your buyback price." % GameState.format_money(DEBT_PER_HOUR))


func _physics_process(delta: float) -> void:
	if not flying:
		return
	var player := get_tree().get_first_node_in_group("player") as Player
	var input := Input.get_vector("move_left", "move_right", "move_up", "move_down") if not get_tree().paused else Vector2.ZERO
	var level := get_node_or_null("..") as Level
	var target: Vector2 = player.global_position + input * SPEED * delta
	if level:
		var bounds := Rect2(level.bounds).grow(-24.0)
		target = target.clamp(bounds.position, bounds.end)
	player.global_position = target
	_bob += delta
	saucer.global_position = target + Vector2(0, -HOVER + sin(_bob * 2.5) * 2.0)
	_shadow.global_position = target


func _pad_sprite() -> Sprite2D:
	return pad.get_node("Sprite2D") as Sprite2D


## Adds the debt for each started hour in the air.
func _charge() -> void:
	var owed := ceili(_minutes / 60.0) * DEBT_PER_HOUR
	if owed > _charged:
		GameState.saucer_debt += owed - _charged
		_charged = owed
		EventBus.money_changed.emit(GameState.money)
		EventBus.notification_requested.emit("Joyride: +%s g on your buyback price (now %s g)" % [GameState.format_money(DEBT_PER_HOUR), GameState.format_money(GameState.buyback_price())])


func _land() -> void:
	var player := get_tree().get_first_node_in_group("player") as Player
	_minutes = maxi(_minutes, 1)  # even a short hop costs an hour
	_charge()
	flying = false
	saucer.global_position = _pad
	saucer.z_index = 0
	saucer.visible = false
	if pad:
		_pad_sprite().texture = _parked_pad
	if _shadow:
		_shadow.queue_free()
		_shadow = null
	if player:
		player.teleport(_pad + Vector2(0, 22))
		player.visible = true
		player.collision_mask = _mask
		player.scripted = false
		player.face_towards(_pad)
	AudioManager.play_effect(&"lock")
