class_name Player
extends CharacterBody2D
## Top-down player: movement, facing, interacting and using the selected item.
##
## The look comes from the avatar chosen at the start (GameState.avatar_id,
## data/avatars/). $Placeholder shows until an avatar is applied.

const INTERACT_REACH := 12.0

@export var speed := 90.0
## World zoom: 2 shows about 20 x 11 tiles, like Stardew Valley. Keep it a
## whole number so pixel art stays sharp. The HUD isn't affected.
@export var camera_zoom := 2:
	set(value):
		camera_zoom = maxi(value, 1)
		if is_node_ready():
			camera.zoom = Vector2.ONE * camera_zoom

signal arrived

var facing := Vector2.DOWN
## A cutscene moves the player: the keys do nothing (see walk_to_point).
var scripted := false
var _walk_target: Variant = null  # Vector2 while a cutscene walks the player
## A blocked cutscene walk first steps sideways, then gives up (so the
## cutscene always goes on and the keys come back).
var _blocked := 0.0
var _sidestep := 0.0
var _sidestep_side := 1.0
var _stalled := 0.0
var _area_check := 0.0  # seconds until the next "which area am I in" check
var _step_wait := 0.0
## Footstep sound per ground type (Terrain.Ground order): grass, forest, dirt,
## paving, sand, -, -, -, -, bridge, pier.
const STEP_SOUNDS := [&"grass", &"grass", &"dirt", &"stone", &"sand", &"", &"", &"", &"", &"stone", &"wood"]
const STEP_SECONDS := 0.34
var _best_distance := INF
const SIDESTEP_AFTER := 0.35
const GIVE_UP_AFTER := 3.0

## On the farm the player lines up with the tiles, so the marked tile is the
## one straight ahead (GitHub #29): walking along a row pulls gently onto its
## middle, and letting go finishes the step in the middle of a tile. A quick
## tap the way the player already faces moves exactly one tile; a quick tap
## another way only turns (to face a weed without stepping onto it).
## Elsewhere walking is free.
const ALIGN_SPEED := 50.0
const TAP_SECONDS := 0.2
## Stop lining up after this long (something is in the way).
const SETTLE_GIVE_UP := 0.8
## How far outside the farm's tiles the lining up still applies.
const FARM_MARGIN := 1
var _held := 0.0
var _held_facing := Vector2.ZERO
var _facing_before := Vector2.ZERO
var _tap_from := Vector2i.MAX
var _settle: Variant = null  # Vector2: the middle of the tile to stop on
var _settle_time := 0.0

var _avatar: AvatarData
var _sprite_scale := Vector2.ONE  # the sprite's scale facing down
var _accessories: Accessories
## True while waiting for a bite; the player can't move.
var _fishing := false
## True while a tool is being swung; the player can't move or use another.
var _using_tool := false

@onready var sprite: AnimatedSprite2D = $Sprite
@onready var interact_area: Area2D = $InteractArea
@onready var camera: Camera2D = $Camera2D
@onready var placeholder: CanvasItem = $Placeholder


func _ready() -> void:
	add_to_group("player")
	camera.zoom = Vector2.ONE * camera_zoom
	interact_area.position = facing * INTERACT_REACH
	EventBus.avatar_changed.connect(_on_avatar_changed)
	_on_avatar_changed(GameState.avatar_id)


func _physics_process(delta: float) -> void:
	var direction := Vector2.ZERO
	var keys := Vector2.ZERO
	if scripted:
		direction = _scripted_direction()
	elif not DialogueManager.is_active() and not _fishing and not _using_tool:
		keys = Input.get_vector("move_left", "move_right", "move_up", "move_down")
		direction = keys
	velocity = direction * speed
	var settling := false
	if not scripted:
		settling = _line_up_on_farm(keys, delta)
	else:
		_held = 0.0
		_settle = null
	move_and_slide()
	if not scripted and not settling:
		_round_corner(keys, delta)
	if keys != Vector2.ZERO or (scripted and direction != Vector2.ZERO):
		facing = _to_cardinal(direction)
		interact_area.position = facing * INTERACT_REACH
	if settling:
		direction = velocity / speed
	# Walking into a wall or a person: stand facing it instead of walking on the spot.
	var moving := direction != Vector2.ZERO and get_real_velocity().length() > speed * 0.2
	if scripted and _walk_target != null:
		_track_blocked(moving, delta)
	_update_animation(moving)
	_footsteps(moving, delta)
	_area_check -= delta
	if _area_check <= 0.0:
		_area_check = 1.0
		var area := Completion.area_at(global_position)
		if area != "":
			GameState.note_progress("areas", area)


## Walking straight at the edge of a post or a corner: slip round it if
## the way is clear a few units to the side (else the player sticks on a
## fence post's corner they are only just touching).
const CORNER_SLIP := 6
func _round_corner(keys: Vector2, delta: float) -> void:
	if keys == Vector2.ZERO or not (is_zero_approx(keys.x) or is_zero_approx(keys.y)):
		return
	if get_slide_collision_count() == 0 or get_real_velocity().length() > speed * 0.2:
		return
	var ahead := keys.normalized() * 2.0
	var side := Vector2(-ahead.y, ahead.x).normalized()
	for amount in range(1, CORNER_SLIP + 1):
		for way in [side, -side]:
			if not test_move(global_transform.translated(way * amount), ahead):
				move_and_collide(way * minf(amount, speed * delta))
				return


## Lines the player up with the farm's tiles (see ALIGN_SPEED). Adjusts
## `velocity`; returns whether the player is finishing a step on its own.
func _line_up_on_farm(keys: Vector2, delta: float) -> bool:
	var farm := _get_farm_grid()
	var cell := farm.world_to_cell(global_position) if farm else Vector2i.ZERO
	var on_farm := farm != null and farm.area.grow(FARM_MARGIN).has_point(cell)
	if keys != Vector2.ZERO:
		_settle = null
		if _held == 0.0:
			_tap_from = cell if on_farm else Vector2i.MAX
			_facing_before = facing
		_held += delta
		_held_facing = _to_cardinal(keys)
		if on_farm and (is_zero_approx(keys.x) or is_zero_approx(keys.y)):
			# Walking along a row or column: drift onto its middle.
			var off := farm.cell_center(cell) - global_position
			if is_zero_approx(keys.y):
				velocity.y = clampf(off.y * 10.0, -ALIGN_SPEED, ALIGN_SPEED)
			else:
				velocity.x = clampf(off.x * 10.0, -ALIGN_SPEED, ALIGN_SPEED)
		return false
	if _held > 0.0:
		if on_farm and _tap_from != Vector2i.MAX and not DialogueManager.is_active() and not _fishing and not _using_tool:
			if _held < TAP_SECONDS:
				# A tap: one tile on, or just a turn (back to where it started).
				cell = _tap_from + (Vector2i(_held_facing) if _held_facing == _facing_before else Vector2i.ZERO)
			_settle = farm.cell_center(cell)
			_settle_time = 0.0
		_held = 0.0
	if _settle == null:
		return false
	var to: Vector2 = _settle - global_position
	_settle_time += delta
	if to.length() < 0.6 or _settle_time > SETTLE_GIVE_UP or DialogueManager.is_active() or _fishing or _using_tool:
		if to.length() < 0.6:
			global_position = _settle
		_settle = null
		velocity = Vector2.ZERO
		return false
	velocity = to.normalized() * minf(speed, to.length() / delta)
	return true


func _unhandled_input(event: InputEvent) -> void:
	if scripted or DialogueManager.is_active() or _fishing or _using_tool:
		return
	if event.is_action_pressed("interact"):
		# A ripe crop straight ahead comes first: the shipping bin stands next to the field.
		if _try_harvest():
			AudioManager.play_ui(&"pickup")
			get_viewport().set_input_as_handled()
		elif _interact_with_nearest():
			get_viewport().set_input_as_handled()
	elif event.is_action_pressed("use_tool"):
		_use_selected_item()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("drone_team"):
		var item := GameState.get_selected_item()
		if Drones.is_drone(item):
			_send_drones(item, true)
		else:
			EventBus.notification_requested.emit("Select a drone on the hotbar first")
			AudioManager.play_ui(&"error")
		get_viewport().set_input_as_handled()


## Cutscenes: walk to `point` (straight), then emit `arrived`. Set `scripted`
## first so the keys don't interfere.
func walk_to_point(point: Vector2) -> void:
	_walk_target = point
	_blocked = 0.0
	_sidestep = 0.0
	_stalled = 0.0
	_best_distance = INF


func _track_blocked(moving: bool, delta: float) -> void:
	# Give up when the walk stops getting closer (stepping aside back and
	# forth doesn't count as progress).
	var distance := global_position.distance_to(_walk_target)
	if distance < _best_distance - 1.0:
		_best_distance = distance
		_stalled = 0.0
	else:
		_stalled += delta
	if _stalled >= GIVE_UP_AFTER:
		# Can't get there: stop here, so whoever waits for `arrived` carries on.
		_walk_target = null
		_blocked = 0.0
		_sidestep = 0.0
		arrived.emit()
		return
	_blocked = 0.0 if moving else _blocked + delta
	if _sidestep <= 0.0 and _blocked >= SIDESTEP_AFTER:
		_sidestep = 0.6
		_sidestep_side = -_sidestep_side
		_blocked = 0.0


func _scripted_direction() -> Vector2:
	if _walk_target == null:
		return Vector2.ZERO
	var to: Vector2 = _walk_target - global_position
	if to.length() < 1.5:
		_walk_target = null
		arrived.emit()
		return Vector2.ZERO
	var step := to.normalized() * minf(1.0, to.length() / 4.0 + 0.3)
	if _sidestep > 0.0:
		_sidestep -= get_physics_process_delta_time()
		# Mostly sideways, a little forward: slides around a fountain or a tree.
		return (step.orthogonal() * _sidestep_side + step * 0.35).normalized()
	return step


## Places the player without camera smoothing lag (used on level load).
func teleport(world_position: Vector2) -> void:
	global_position = world_position
	camera.reset_smoothing()


func set_camera_limits(bounds: Rect2i) -> void:
	camera.limit_left = bounds.position.x
	camera.limit_top = bounds.position.y
	camera.limit_right = bounds.end.x
	camera.limit_bottom = bounds.end.y


## World position of the tile in front of the player (what tools act on). On
## and around the farm it's the middle of the tile next to the one the
## player's feet are on, so it's always the very next tile, even while the
## player is still lining up (GitHub #33).
func get_target_position() -> Vector2:
	var farm := _get_farm_grid()
	if farm:
		var cell := farm.world_to_cell(global_position)
		if farm.area.grow(FARM_MARGIN).has_point(cell):
			return farm.cell_center(cell + Vector2i(facing))
	return global_position + facing * FarmGrid.CELL_SIZE


func apply_avatar(avatar: AvatarData) -> void:
	_avatar = avatar
	sprite.sprite_frames = avatar.build_sprite_frames() if avatar else null
	placeholder.visible = sprite.sprite_frames == null
	if avatar:
		Art.fit_sprite(sprite, Vector2(avatar.get_frame_size()), AvatarData.WORLD_FRAME_SIZE)
		_sprite_scale = sprite.scale
	sprite.material = AvatarLook.material(avatar.id, GameState.avatar_colors) if avatar else null
	if _accessories == null:
		_accessories = Accessories.new(sprite)
	_accessories.wear(GameState.avatar_accessories if avatar else {})
	_update_animation(false)


func _on_avatar_changed(avatar_id: StringName) -> void:
	apply_avatar(Registry.get_avatar(avatar_id) if avatar_id != &"" else null)


func _interact_with_nearest() -> bool:
	# Nearest to the spot in front of the player, so the thing faced wins (the
	# trough, not a calf standing beside it).
	var nearest: Interactable = null
	var nearest_distance := INF
	for area in interact_area.get_overlapping_areas():
		if area is Interactable:
			var distance := interact_area.global_position.distance_squared_to(area.global_position)
			if distance < nearest_distance:
				nearest = area
				nearest_distance = distance
	if nearest == null:
		return false
	nearest.interact(self)
	return true


func _try_harvest() -> bool:
	var farm := _get_farm_grid()
	return farm != null and farm.try_harvest(farm.world_to_cell(get_target_position()))


func _use_selected_item() -> void:
	var item := GameState.get_selected_item()
	if item and item.tool_type == ItemData.ToolType.FISHING:
		_cast(item)
		return
	var farm := _get_farm_grid()
	if item == null:
		return
	if Drones.is_drone(item):
		_send_drones(item, false)
		return
	if item.id == &"axe":
		var tree := Trees.tree_at(get_tree().current_scene.get("_level") as Node, get_target_position())
		if tree:
			_chop(item, tree)
			return
	if farm == null:
		var farm_item := item.category == ItemData.Category.SEED or item.tool_type != ItemData.ToolType.NONE
		EventBus.notification_requested.emit("Use this on your farm" if farm_item else "You can't use %s here" % item.display_name)
		AudioManager.play_ui(&"error")
		return
	var cell := farm.world_to_cell(get_target_position())
	if item.category != ItemData.Category.TOOL or item.tool_type == ItemData.ToolType.SPRINKLER:
		# Seeds and sprinklers: no swing; seeds are tossed onto the tile.
		if farm.use_item(item, cell):
			AudioManager.play_tool(item)
			if item.category == ItemData.Category.SEED:
				_show_tool_action(item, farm, cell)
		else:
			AudioManager.play_ui(&"error")
		return
	# Tools: the swing plays even if nothing is there; the tile changes when it lands.
	_using_tool = true
	_update_animation(false)
	_lean()
	var debris_kind: String = GameState.farm.debris.get(cell, "")
	var action := _show_tool_action(item, farm, cell)
	await action.hit
	if farm.use_item(item, cell):
		# The axe on a stone cracks it instead of chopping.
		AudioManager.play_tool(item, &"stone" if item.id == &"axe" and debris_kind == "stone" else &"")
		action.burst(ToolAction.bit_color(item, debris_kind))
	else:
		AudioManager.play_ui(&"error")
	await action.finished
	_using_tool = false


## Sends the selected drone (with `team`, every drone the player has: needs
## Ethan's Drone Link) to work the area in front of the player. The player
## can walk on while they work.
func _send_drones(item: ItemData, team: bool) -> void:
	var farm := _get_farm_grid()
	if farm == null:
		EventBus.notification_requested.emit("Drones work on your farm")
		AudioManager.play_ui(&"error")
		return
	if team and not GameState.has_upgrade(Drones.LINK):
		EventBus.notification_requested.emit("Ethan's Drone Link lets your drones work together")
		AudioManager.play_ui(&"error")
		return
	var sending: Array[ItemData] = [item]
	if team:
		sending = Drones.owned()
	var kinds := sending.filter(func(drone: ItemData) -> bool: return not Drones.working.has(drone.id)).map(func(drone: ItemData) -> StringName: return drone.id)
	var area := Drones.area_ahead(farm.world_to_cell(get_target_position()), facing, Drones.area_size())
	var plans := []
	var cost := 0
	for drone in sending:
		if drone.id not in kinds:
			continue
		var cells := Drones.jobs(drone.id, area, farm, facing, kinds if team else [])
		if not cells.is_empty():
			plans.append([drone, cells])
			cost += drone.energy_cost
	if plans.is_empty():
		var message := "Nothing for the drones to do here" if team else "Nothing for the %s to do here" % item.display_name
		if kinds.is_empty():
			message = "Your drones are still working" if team else "The %s is still working" % item.display_name
		EventBus.notification_requested.emit(message)
		AudioManager.play_ui(&"error")
		return
	if not GameState.spend_energy(cost):
		EventBus.notification_requested.emit("Too tired...")
		AudioManager.play_ui(&"error")
		return
	for plan: Array in plans:
		Drone.send(plan[0], plan[1], farm, self)
	AudioManager.play_ui(&"confirm")


## A small lean towards the tile while a tool works (the character has no
## tool frames).
func _lean() -> void:
	var base := sprite.position
	var tween := create_tween()
	tween.tween_property(sprite, "position", base + facing * 1.5, 0.1).set_ease(Tween.EASE_OUT)
	tween.tween_interval(0.12)
	tween.tween_property(sprite, "position", base, 0.15).set_ease(Tween.EASE_IN_OUT)


## The axe on a tree (see Trees): a few chops and it falls.
func _chop(axe: ItemData, tree: Node2D) -> void:
	if not Trees.can_cut(tree):
		EventBus.notification_requested.emit("The village looks after this tree")
		AudioManager.play_ui(&"error")
		return
	if not GameState.spend_energy(axe.energy_cost):
		EventBus.notification_requested.emit("Too tired...")
		AudioManager.play_ui(&"error")
		return
	_using_tool = true
	_update_animation(false)
	_lean()
	var action := ToolAction.new()
	add_child(action)
	action.play(axe, facing, tree.global_position + Vector2(0, -8) - global_position)
	await action.hit
	AudioManager.play_tool(axe)
	action.burst(ToolAction.bit_color(axe, "branch"))
	if Trees.chop(tree):
		AudioManager.play_effect(&"knock")
	await action.finished
	_using_tool = false


func _show_tool_action(item: ItemData, farm: FarmGrid, cell: Vector2i) -> ToolAction:
	var action := ToolAction.new()
	add_child(action)
	var tile_center := farm.to_global((Vector2(cell) + Vector2(0.5, 0.5)) * FarmGrid.CELL_SIZE)
	action.play(item, facing, tile_center - global_position)
	return action


func _cast(rod: ItemData) -> void:
	var level := get_tree().current_scene.get("_level") as Node
	# Cast two tiles out if that's water, else one. The bobber floats 2 px
	# above the target, so that's the point that has to be water.
	var bobber := Vector2(0, -2)
	var target := global_position + facing * FarmGrid.CELL_SIZE * 2.0
	if not Fishing.is_water(level, target + bobber):
		target = get_target_position()
	if not Fishing.is_water(level, target + bobber):
		EventBus.notification_requested.emit("Face the water to fish")
		AudioManager.play_ui(&"error")
		return
	if not GameState.spend_energy(rod.energy_cost):
		EventBus.notification_requested.emit("Too tired...")
		return
	_fishing = true
	_update_animation(false)
	AudioManager.play_tool(rod)
	var cast := FishingCast.new()
	add_child(cast)
	cast.setup(rod, facing, target + bobber, Fishing.catch(rod.level, TimeManager.season, randf(), randf()))
	var fish: ItemData = await cast.finished
	_fishing = false
	if fish == null:
		return
	if GameState.inventory.add_item(fish, 1) > 0:
		EventBus.notification_requested.emit("Your backpack is full, the %s got away" % fish.display_name)
	else:
		AudioManager.play_ui(&"pickup")
		GameState.note_progress("fish", fish.id)
		EventBus.notification_requested.emit("You caught a %s! (sells for %d g)" % [fish.display_name, fish.sell_price])


## Turns to look at `point` (e.g. someone who's talking to the player).
func face_towards(point: Vector2) -> void:
	if point.distance_to(global_position) < 0.5:
		return
	facing = _to_cardinal(point - global_position)
	interact_area.position = facing * INTERACT_REACH
	_update_animation(false)


func _get_farm_grid() -> FarmGrid:
	return get_tree().get_first_node_in_group(FarmGrid.GROUP) as FarmGrid


func _update_animation(moving: bool) -> void:
	var direction := _direction_name(facing)
	var animation := ("walk_" if moving else "idle_") + direction
	if sprite.sprite_frames and sprite.sprite_frames.has_animation(animation):
		sprite.play(animation)
		sprite.flip_h = _avatar != null and _avatar.is_mirrored(direction)
		if _avatar:
			sprite.scale = _sprite_scale * _avatar.get_height_scale(direction)


static func _to_cardinal(direction: Vector2) -> Vector2:
	if absf(direction.x) > absf(direction.y):
		return Vector2.RIGHT if direction.x > 0 else Vector2.LEFT
	return Vector2.DOWN if direction.y > 0 else Vector2.UP


static func _direction_name(direction: Vector2) -> String:
	match direction:
		Vector2.UP:
			return "up"
		Vector2.LEFT:
			return "left"
		Vector2.RIGHT:
			return "right"
	return "down"


## A footstep every STEP_SECONDS while walking, sounding like the ground.
func _footsteps(moving: bool, delta: float) -> void:
	if not moving:
		_step_wait = 0.05
		return
	_step_wait -= delta
	if _step_wait > 0.0:
		return
	_step_wait = STEP_SECONDS
	var level := get_tree().current_scene.get("_level") as Node
	var map := level.get_node_or_null("GroundMap") as TileMapLayer if level else null
	if map == null:
		return
	var ground := map.get_cell_atlas_coords(map.local_to_map(map.to_local(global_position))).x
	if ground >= 0 and ground < STEP_SOUNDS.size() and STEP_SOUNDS[ground] != &"":
		AudioManager.play_step(STEP_SOUNDS[ground])
