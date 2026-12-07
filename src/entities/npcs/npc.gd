class_name NPC
extends CharacterBody2D
## Someone the player can talk to. Everything is set per instance in the
## level's Inspector; the conversations live in data/dialogue/.
##
## Conversation choice: dialogue_id plays until its done_flag is set (the flag
## is set by the dialogue file itself), then repeat_dialogue_id plays. With no
## conversation, the NPC just says one of `greetings` in a speech bubble.
## Presence: the NPC is only in the level from appear_from_day, while
## requires_flag is set and until hidden_by_flag is set. Changes wait until
## any running conversation has ended.
## Villagers (`wanders`) walk between random spots in `wander_area` and stop
## to greet the player.

## Size of an NPC in the world; the art may be any multiple of it (see Art).
const WORLD_FRAME_SIZE := Vector2(24, 48)
const AUTO_TALK_DELAY := 0.6
const WALK_SPEED := 35.0
const BUBBLE_SECONDS := 3.0
## Names show when the player is this close (world units, 16 per tile).
const WALK_GIVE_UP := 3.0  # a blocked cutscene walk stops after this long
## auto_talk waits until the player is this close (the world is one big map).
const AUTO_TALK_DISTANCE := 200.0

## Role, as in the dialogue sheet ("Village Chief"); the name shown above the
## NPC comes from data/npcs.json ("Arthur"), or is the role itself.
@export var npc_name := "Villager"

@export_group("Dialogue")
## First conversation: file name (without .json) in data/dialogue/.
@export var dialogue_id: StringName
## Story flag that marks the first conversation as done. Empty = it never is.
@export var done_flag: StringName
## Played after the first conversation is done. Empty = say nothing more.
@export var repeat_dialogue_id: StringName
## Start the first conversation by itself when the player arrives.
@export var auto_talk := false
## Said in a bubble when there's no conversation to play.
@export var greetings: PackedStringArray = []
## News told once, the first time the player talks to them from
## `news_from_day` on, before anything else (Arthur's livestock store
## announcement). The dialogue sets `news_flag` itself.
@export var news_dialogue_id: StringName
@export var news_flag: StringName
@export var news_from_day := 1

@export_group("Presence")
@export var appear_from_day := 1
@export var requires_flag: StringName
@export var hidden_by_flag: StringName

@export_group("Sprite")
## A player-style sheet (5 columns: idle, walk 1-4; rows down, up, left, right)...
@export var walk_sheet: Texture2D
## ...or a SpriteFrames (plays "idle_down", else the first animation)...
@export var sprite_frames: SpriteFrames
## ...or a horizontal strip of idle frames, each twice as tall as wide.
@export var sprite_texture: Texture2D
@export var idle_fps := 2.0
## The character's build next to the player: x = width (bulk), y = height.
## The art is drawn to fill its frame, so everyone comes out the player's
## size; this makes Jack big and broad, someone short shorter, and so on.
@export var build := Vector2.ONE

@export_group("Walking")
@export var wanders := false
## Where a villager may walk, in the level's coordinates.
@export var wander_area := Rect2()

var facing := Vector2.DOWN
var _present := true
var _target: Variant = null  # where a villager is walking (Vector2)
var _rest := 0.0             # seconds left standing still
var _stuck := 0.0
var _walk_blocked := 0.0
var _scheduled := false  # has a daily routine (data/npc_schedules.json)
var _block_key := ""     # the routine's current place ("" = not out)
## Walking speed (cutscenes may hurry someone along).
var walk_speed := WALK_SPEED
var _bubble: Label
var _sprite_scale := Vector2.ONE  # the sprite's scale facing down
var _auto_talk_waiting := false
var _walk_target: Variant = null  # Vector2 while a cutscene walks this NPC

## A cutscene walked this NPC to the point it asked for.
signal arrived

@onready var name_label: Label = $NameLabel
@onready var interactable: Interactable = $Interactable
@onready var sprite: AnimatedSprite2D = $Sprite
@onready var placeholder: CanvasItem = $Placeholder
@onready var collision: CollisionShape2D = $CollisionShape2D


func _ready() -> void:
	motion_mode = CharacterBody2D.MOTION_MODE_FLOATING
	name_label.text = Registry.get_npc_name(npc_name)
	_setup_sprite()
	_rest = randf_range(0.0, 3.0)
	interactable.interacted.connect(_on_interacted)
	EventBus.day_started.connect(func(_d: int, _s: int, _y: int) -> void: _refresh_presence())
	EventBus.story_flag_changed.connect(func(_f: StringName, _v: Variant) -> void: _refresh_presence())
	EventBus.dialogue_finished.connect(func(_id: StringName) -> void: _refresh_presence())
	EventBus.avatar_changed.connect(func(_id: StringName) -> void: _try_auto_talk())
	EventBus.game_loaded.connect(_refresh_presence)
	_scheduled = NpcSchedule.has_schedule(name)
	if _scheduled:
		# Villagers with a daily routine (data/npc_schedules.json).
		EventBus.time_ticked.connect(func(_d: int, _h: int, _m: int) -> void: _follow_schedule())
		EventBus.day_started.connect(func(_d: int, _s: int, _y: int) -> void: _follow_schedule(true))
		EventBus.weather_changed.connect(func(_k: int) -> void: _follow_schedule())
		EventBus.game_loaded.connect(_follow_schedule.bind(true))
		_follow_schedule.call_deferred(true)
	_refresh_presence()
	_try_auto_talk()


func is_present() -> bool:
	return _present


func should_be_present() -> bool:
	if TimeManager.get_day_number() < appear_from_day:
		return false
	if requires_flag != &"" and not GameState.has_story_flag(requires_flag):
		return false
	if _scheduled and _block_key == "":
		return false  # not their time to be out
	return hidden_by_flag == &"" or not GameState.has_story_flag(hidden_by_flag)


## Goes where the schedule says for this hour, weekday, season and weather.
## Arriving, leaving and moving only happen out of the player's sight
## (`anywhere`: a new day or a loaded game, when nobody is watching).
func _follow_schedule(anywhere := false) -> void:
	var block := NpcSchedule.block_for(name, TimeManager.get_hour(), TimeManager.get_weekday(), TimeManager.season, Weather.current)
	var key: String = block.get("area_name", "")
	if key == _block_key:
		return
	if not anywhere and _present and _on_screen(global_position):
		return  # they leave once the player looks away
	if key != "":
		var area: Rect2 = block["area"]
		var spot: Variant = area.get_center() if block["mode"] in ["stand", "fish"] else _spot_in(area, anywhere)
		if spot == null or (not anywhere and _on_screen(spot)):
			return  # try again when the place is out of sight
		global_position = spot
		wander_area = area
		wanders = block["mode"] == "wander"
		_target = null
		_rest = randf_range(0.5, 3.0)
		if block["mode"] == "fish":
			facing = Vector2.DOWN
			_animate(false)
	_set_fishing(key != "" and block["mode"] == "fish")
	_block_key = key
	_refresh_presence()


## Fishing (a schedule block with mode "fish"): a rod and a line out over
## the water (NpcFishing).
func _set_fishing(on: bool) -> void:
	var rod := get_node_or_null("Fishing")
	if on and rod == null:
		rod = NpcFishing.new()
		rod.name = "Fishing"
		add_child(rod)
	elif not on and rod:
		rod.queue_free()


## A random free point in `area` (not inside a fountain, tree or wall) that
## the player can't see (any point if `anywhere`).
func _spot_in(area: Rect2, anywhere: bool) -> Variant:
	var shape := RectangleShape2D.new()
	shape.size = Vector2(14, 8)
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = shape
	query.collision_mask = 1
	var space := get_world_2d().direct_space_state
	for i in 20:
		var point := Vector2(randf_range(area.position.x, area.end.x), randf_range(area.position.y, area.end.y))
		query.transform = Transform2D(0.0, point)
		if (anywhere or not _on_screen(point)) and space.intersect_shape(query, 1).is_empty():
			return point
	return null


func _on_screen(point: Vector2) -> bool:
	var view := get_viewport()
	if view == null:
		return false
	var to_world := view.get_canvas_transform().affine_inverse()
	var rect := Rect2(to_world * Vector2.ZERO, Vector2.ZERO).expand(to_world * view.get_visible_rect().size)
	return rect.grow(48.0).has_point(point)


func get_current_dialogue() -> StringName:
	if done_flag == &"" or not GameState.has_story_flag(done_flag):
		return dialogue_id
	return repeat_dialogue_id


func _physics_process(delta: float) -> void:
	if not _present:
		return
	var player := get_tree().get_first_node_in_group("player") as Node2D
	if player:
		var distance := global_position.distance_to(player.global_position)
		name_label.visible = false  # no floating names: they say it when you talk to them
		if _auto_talk_waiting and distance < AUTO_TALK_DISTANCE:
			_auto_talk_waiting = false
			_try_auto_talk()
	var move := Vector2.ZERO
	if _walk_target != null:
		var to: Vector2 = _walk_target - global_position
		if to.length() < 1.5 or _walk_blocked > WALK_GIVE_UP:
			# There, or blocked for good: stop so a waiting cutscene carries on.
			_walk_target = null
			_walk_blocked = 0.0
			arrived.emit()
		else:
			move = to.normalized()
	elif wanders and not DialogueManager.is_active():
		move = _wander(delta)
	if move == Vector2.ZERO:
		# Standing still: no move_and_slide, whose overlap recovery would let
		# the player shove a standing person along.
		velocity = Vector2.ZERO
		_animate(false)
		return
	velocity = move * walk_speed
	move_and_slide()
	facing = Player._to_cardinal(move)
	var moving := get_real_velocity().length() >= walk_speed * 0.3
	if not moving:
		_stuck += delta
		if _walk_target != null:
			_walk_blocked += delta
	_animate(moving)


## Which way to walk now (zero = standing).
func _wander(delta: float) -> Vector2:
	if _rest > 0.0:
		_rest -= delta
		return Vector2.ZERO
	if not wander_area.has_area():
		return Vector2.ZERO
	if _target == null:
		_target = Vector2(randf_range(wander_area.position.x, wander_area.end.x), randf_range(wander_area.position.y, wander_area.end.y))
		_stuck = 0.0
	var to: Vector2 = _target - global_position
	if to.length() < 2.0 or _stuck > 1.5:
		_target = null
		_rest = randf_range(2.0, 6.0)
		return Vector2.ZERO
	return to.normalized()


## Cutscenes: turn to face the player.
func face_player(player: Node2D) -> void:
	facing = Player._to_cardinal(player.global_position - global_position)
	_animate(false)


## Cutscenes: show the walk towards `direction` (the cutscene moves the NPC).
func play_walk(direction: Vector2) -> void:
	facing = Player._to_cardinal(direction)
	_animate(true)


## Cutscenes: walk to `point`, then emit `arrived`.
func walk_to_point(point: Vector2) -> void:
	_walk_target = point
	_walk_blocked = 0.0


func _on_interacted(player: Node) -> void:
	if news_dialogue_id != &"" and not GameState.has_story_flag(news_flag) \
			and TimeManager.get_day_number() >= news_from_day:
		_turn_to(player as Node2D)
		DialogueManager.start(news_dialogue_id)
		return
	# The Village Chief gives and takes the side quests (see Quests).
	if npc_name == "Village Chief" and GameState.has_story_flag(&"village_introduction_complete"):
		var quest := Quests.chief_dialogue()
		if not quest.is_empty():
			_turn_to(player as Node2D)
			DialogueManager.start(quest[0], quest[1])
			return
	var dialogue := get_current_dialogue()
	if dialogue != &"":
		_turn_to(player as Node2D)
		DialogueManager.start(dialogue)
	elif not greetings.is_empty():
		_greet(player as Node2D)


## Stops, turns to the player and says hello in a bubble.
func _greet(player: Node2D) -> void:
	_rest = maxf(_rest, BUBBLE_SECONDS)
	_turn_to(player)
	if _bubble:
		_bubble.queue_free()
	_bubble = Label.new()
	_bubble.text = "%s: %s" % [name_label.text, greetings[randi() % greetings.size()]]
	_bubble.add_theme_font_size_override("font_size", 8)
	_bubble.add_theme_constant_override("outline_size", 3)
	_bubble.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	_bubble.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_bubble.size = Vector2(200, 11)
	_bubble.position = Vector2(-100, -62)
	_bubble.z_index = 10
	add_child(_bubble)
	name_label.visible = false
	var bubble := _bubble
	await get_tree().create_timer(BUBBLE_SECONDS).timeout
	if is_instance_valid(bubble):
		bubble.queue_free()


## Faces the player (and the player faces back) for a chat.
func _turn_to(player: Node2D) -> void:
	if player == null:
		return
	facing = Player._to_cardinal(player.global_position - global_position)
	_animate(false)
	if player is Player:
		(player as Player).face_towards(global_position)


func _refresh_presence() -> void:
	if DialogueManager.is_active():
		return  # Called again from dialogue_finished.
	var present := should_be_present()
	if present == _present:
		return
	_present = present
	visible = present
	collision.set_deferred("disabled", not present)
	interactable.set_deferred("monitorable", present)
	if present:
		_try_auto_talk()


func _try_auto_talk() -> void:
	if not auto_talk or not _present or GameState.avatar_id == &"":
		return
	if done_flag != &"" and GameState.has_story_flag(done_flag):
		return
	var player := get_tree().get_first_node_in_group("player") as Node2D
	if player == null or global_position.distance_to(player.global_position) >= AUTO_TALK_DISTANCE:
		_auto_talk_waiting = true  # talk when the player comes near
		return
	await get_tree().create_timer(AUTO_TALK_DELAY).timeout
	if is_inside_tree() and _present and not DialogueManager.is_active():
		DialogueManager.start(dialogue_id)


func _animate(moving: bool) -> void:
	if sprite.sprite_frames == null or walk_sheet == null:
		return
	var direction := Player._direction_name(facing)
	var animation := StringName(("walk_" if moving else "idle_") + direction)
	if sprite.sprite_frames.has_animation(animation) and sprite.animation != animation:
		sprite.play(animation)
		# Side views drawn shorter on the sheet: as tall as facing down.
		sprite.scale = _sprite_scale * AvatarData.height_scale(walk_sheet, AvatarData.DIRECTIONS.find(direction))


func _setup_sprite() -> void:
	var frames := _build_frames()
	placeholder.visible = frames == null
	if frames == null:
		return
	sprite.sprite_frames = frames
	var first := frames.get_frame_texture(frames.get_animation_names()[0], 0)
	if first:
		Art.fit_sprite(sprite, first.get_size(), WORLD_FRAME_SIZE)
	sprite.scale *= build
	_sprite_scale = sprite.scale
	# The name stays just above the head.
	var lift := (build.y - 1.0) * WORLD_FRAME_SIZE.y
	name_label.offset_top -= lift
	name_label.offset_bottom -= lift
	var names := frames.get_animation_names()
	if not names.is_empty():
		sprite.play(&"idle_down" if frames.has_animation(&"idle_down") else StringName(names[0]))


func _build_frames() -> SpriteFrames:
	if walk_sheet:
		var avatar := AvatarData.new()
		avatar.sheet = walk_sheet
		avatar.auto_walk_cycle = false
		avatar.side_walk_with_passing = false
		return avatar.build_sprite_frames()
	if sprite_frames:
		return sprite_frames
	if sprite_texture == null:
		return null
	var frame_size := Vector2(sprite_texture.get_height() / 2.0, sprite_texture.get_height())
	var frames := SpriteFrames.new()
	frames.rename_animation(&"default", &"idle_down")
	frames.set_animation_speed(&"idle_down", idle_fps)
	for i in int(sprite_texture.get_width() / frame_size.x):
		var atlas := AtlasTexture.new()
		atlas.atlas = sprite_texture
		atlas.region = Rect2(Vector2(i * frame_size.x, 0), frame_size)
		frames.add_frame(&"idle_down", atlas)
	return frames
