class_name Drone
extends Node2D
## One drone at work (see Drones): it rolls out from the player, drives to
## each of its cells in turn, works it (shaking, with its engine louder and
## bits flying), then drives back to the player and is put away.
##
##   Drone.send(item, cells, farm, player)
##
## It drives over the ground without physics, like a cart on rails. The
## pictures (assets/art/drones/<id>_side/front/back.png) all face right in
## the side view; it is mirrored driving left.

signal finished(worked: int)

const ART_DIR := "res://assets/art/drones/%s_%s.png"
const ENGINE_DIR := "res://assets/audio/sfx/drones/%s.ogg"
const SPEED := 48.0
const WORK_SECONDS := 0.45
## The cultivator waits this long for a teammate to clear a tile.
const WAIT_LIMIT := 12.0
## On-screen width: the side view is longer than the front.
const SIDE_WIDTH := 22.0
const END_WIDTH := 15.0
const ENGINE_DB := -9.0
const GRAVITY := 260.0
const BIT_SIZE := 1.6

var kind: StringName
var _item: ItemData
var _cells: Array[Vector2i] = []
var _farm: FarmGrid
var _player: Node2D
var _sprite := Sprite2D.new()
var _engine := AudioStreamPlayer2D.new()
var _views: Dictionary = {}
## Flying bits (world positions): [position, velocity, colour, life left].
var _bits: Array = []
var _worked := 0
## Size of the picture for its view, and how far it has popped out (0-1).
var _full := 1.0
var _grow := 0.0


## Sends the drone for `item` to work `cells`; returns it (already on its way).
static func send(item: ItemData, cells: Array[Vector2i], farm: FarmGrid, player: Node2D) -> Drone:
	var drone := Drone.new()
	drone.kind = item.id
	drone._item = item
	drone._cells = cells
	drone._farm = farm
	drone._player = player
	player.get_parent().add_child(drone)  # y-sorted with the player
	drone.global_position = player.global_position
	Drones.working[item.id] = drone
	drone._run()
	return drone


func _ready() -> void:
	for view in ["side", "front", "back"]:
		_views[view] = load(ART_DIR % [kind, view])
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_sprite)
	_face(Vector2.DOWN)
	var sound := load(ENGINE_DIR % kind) as AudioStreamOggVorbis
	if sound:
		sound.loop = true
		_engine.stream = sound
	_engine.bus = AudioManager.SFX_BUS
	_engine.volume_db = ENGINE_DB
	_engine.max_distance = 420.0
	add_child(_engine)


func _exit_tree() -> void:
	if Drones.working.get(kind) == self:
		Drones.working.erase(kind)


func _run() -> void:
	if not is_node_ready():
		await ready
	var pop := create_tween()
	pop.tween_property(self, "_grow", 1.0, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_engine.play()
	for cell in _cells:
		await _drive(_spot(cell))
		if kind == &"cultivator":
			await _wait_until_clear(cell)
		await _work(cell)
	# Home: the player may have walked on, so follow them a few times.
	for attempt in 4:
		var home := _player.global_position + Vector2(0, 2) if is_instance_valid(_player) else global_position
		if global_position.distance_to(home) < 10.0:
			break
		await _drive(home)
	_engine.stop()
	var away := create_tween()
	away.tween_property(self, "_grow", 0.2, 0.15)
	away.parallel().tween_property(_sprite, "modulate:a", 0.0, 0.15)
	await away.finished
	AudioManager.play_ui(&"pickup")
	finished.emit(_worked)
	queue_free()


## Where the drone stands to work a cell: its wheels on the tile.
func _spot(cell: Vector2i) -> Vector2:
	return _farm.to_global((Vector2(cell) + Vector2(0.5, 0.75)) * FarmGrid.CELL_SIZE)


func _drive(point: Vector2) -> void:
	var distance := global_position.distance_to(point)
	if distance < 0.5:
		return
	_face(point - global_position)
	_engine.pitch_scale = 1.0
	var drive := create_tween()
	drive.tween_property(self, "global_position", point, distance / SPEED)
	await drive.finished


## The cultivator on a tile a teammate still has to clear.
func _wait_until_clear(cell: Vector2i) -> void:
	var waited := 0.0
	while GameState.farm.debris.has(cell) and waited < WAIT_LIMIT and _team_busy():
		await get_tree().create_timer(0.25, false).timeout
		waited += 0.25


func _team_busy() -> bool:
	for other: Drone in Drones.working.values():
		if other != self and is_instance_valid(other) and other.kind != &"cultivator":
			return true
	return false


func _work(cell: Vector2i) -> void:
	var debris: String = GameState.farm.debris.get(cell, "")
	_engine.pitch_scale = 1.2
	var base := _sprite.position
	var shake := create_tween()
	var steps := int(WORK_SECONDS / 0.045)
	for i in steps:
		shake.tween_property(_sprite, "position", base + Vector2(randf_range(-0.6, 0.6), randf_range(-0.7, 0.4)), 0.045)
		if i == steps / 2:
			shake.tween_callback(func() -> void:
				if Drones.work(kind, cell, _farm):
					_worked += 1
					_burst(ToolAction.bit_color(_item, debris), _spot(cell) - Vector2(0, 3)))
	shake.tween_property(_sprite, "position", base, 0.04)
	await shake.finished


## Picks the picture for the way it's driving: side (mirrored going left),
## front coming down the screen, back going up.
func _face(direction: Vector2) -> void:
	var view := "side"
	if absf(direction.y) > absf(direction.x):
		view = "front" if direction.y > 0 else "back"
	var texture: Texture2D = _views.get(view)
	if texture == null:
		return
	_sprite.texture = texture
	_sprite.flip_h = view == "side" and direction.x < 0
	_full = (SIDE_WIDTH if view == "side" else END_WIDTH) / texture.get_width()
	_sprite.position = Vector2(0, -texture.get_height() * _full / 2.0)  # stands on its wheels


func _burst(color: Color, at: Vector2, count := 8) -> void:
	for i in count:
		var velocity := Vector2(randf_range(-30, 30), randf_range(-70, -35))
		_bits.append([at + Vector2(randf_range(-4, 4), randf_range(-2, 3)), velocity, color, randf_range(0.3, 0.45)])


func _process(delta: float) -> void:
	_sprite.scale = Vector2.ONE * _full * _grow
	if _bits.is_empty():
		return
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
		draw_rect(Rect2(to_local(bit[0]) - Vector2.ONE * BIT_SIZE / 2.0, Vector2.ONE * BIT_SIZE), color)
