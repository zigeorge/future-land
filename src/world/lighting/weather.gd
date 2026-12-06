class_name Weather
extends CanvasLayer
## The day's weather: every 3 or 4 days each season has its event, all day:
## rain in spring, wind in summer, falling leaves in autumn, snow in winter.
## Which days is worked out from the date (the same days every time the
## year is played), so nothing is saved.
##
## Drawn over the map in screen space (the HUD is on a higher layer). Rain
## and snow also dim the light a little (Daylight multiplies by `tint`), and
## rain waters the farm in the morning.
##
## On rainy days the level also gets puddles on its paths (some rippling)
## and splashes around the player. Puddles form once it has rained for
## PUDDLE_AFTER game minutes and dry up PUDDLE_STAY minutes after it stops
## (the next morning, as rain lasts all day).
##
## Debug builds: F8 cycles through the weathers to look at them.

enum Kind { CLEAR, RAIN, WIND, LEAVES, SNOW }

## The event of each season (Spring, Summer, Autumn, Winter).
const SEASON_EVENT: Array[Kind] = [Kind.RAIN, Kind.WIND, Kind.LEAVES, Kind.SNOW]
const MORNING_NOTE := {
	Kind.RAIN: "It's raining today: your crops are watered.",
	Kind.WIND: "A warm wind is blowing today.",
	Kind.LEAVES: "Autumn leaves are falling today.",
	Kind.SNOW: "It's snowing today.",
}
const TINTS := {
	Kind.CLEAR: Color.WHITE,
	Kind.RAIN: Color(0.66, 0.71, 0.84),
	Kind.WIND: Color.WHITE,
	Kind.LEAVES: Color(1.0, 0.97, 0.92),
	Kind.SNOW: Color(0.9, 0.93, 1.0),
}
const SCREEN := Vector2(640, 360)
const RAIN_DROPS := 170
const SNOW_FLAKES := 140
const LEAVES := 60
const GUSTS := 14
const RAIN_ART := "res://assets/art/environment/rain/"
const PUDDLES := 70
const PUDDLE_WIDTH := Vector2(18, 38)
const PUDDLE_AFTER := 30.0
const PUDDLE_STAY := 30.0
## Game minutes puddles take to fill in or dry up.
const PUDDLE_FADE := 10.0
const SPLASHES_PER_SECOND := 26.0
const SPLASH_WIDTH := 9.0
const LEAF_COLORS: Array[Color] = [Color(0.86, 0.38, 0.12), Color(0.93, 0.62, 0.16), Color(0.7, 0.22, 0.12), Color(0.62, 0.42, 0.18)]

## Daylight multiplies the time-of-day colour by this.
static var tint := Color.WHITE

var kind := Kind.CLEAR
## [position, velocity, size, phase, colour] per particle.
var _particles: Array = []
var _gusts: Array = []
var _canvas := Node2D.new()
var _debug := false
## Puddles and splashes in the level (world space) on rainy days.
var _rain_ground: Node2D
var _splash_timer := 0.0
## When the rain started and stopped (game minutes since the game began; -1 = not).
var _rain_from := -1.0
var _rain_until := -1.0
var _retry := 0.0
## Today's weather, for anything that isn't the Weather node (music, sounds).
static var current := Kind.CLEAR
var _day_shown := -1  # the game day whose weather is showing
var _puddle_art: Array[Texture2D] = []
var _ripple_art: Array[Texture2D] = []
var _splash_art: Array[Texture2D] = []


## The weather on `day_of_year` of `year`: every 3 or 4 days from day 3,
## the season's event, else clear.
static func kind_for(day_of_year: int, year: int, season: int) -> Kind:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("weather:%d" % year)
	var day := 3
	while day < day_of_year:
		day += rng.randi_range(3, 4)
	return SEASON_EVENT[season] if day == day_of_year else Kind.CLEAR


func _ready() -> void:
	layer = 5  # over the world and its lights; under the UI (layer 6): menus, dialogue, the hotbar
	_canvas.draw.connect(_draw_particles)
	add_child(_canvas)
	_debug = OS.is_debug_build()
	for i in range(1, 5):
		_puddle_art.append(load(RAIN_ART + "puddle_%d.png" % i))
		_ripple_art.append(load(RAIN_ART + "puddle_ripples_%d.png" % i))
		_splash_art.append(load(RAIN_ART + "rain_splash_%d.png" % i))
	EventBus.day_started.connect(func(_d: int, _s: int, _y: int) -> void: _start_day(true))
	EventBus.game_loaded.connect(func() -> void: _start_day(false))
	# A new game rewinds the date with only a clock tick (no day_started): follow it.
	EventBus.time_ticked.connect(func(_d: int, _h: int, _m: int) -> void:
		if _day_shown != TimeManager.get_day_number():
			_start_day(false))
	_start_day(false)


func _unhandled_input(event: InputEvent) -> void:
	if _debug and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F8:
		_set_kind((kind + 1) % Kind.size() as Kind)
		EventBus.notification_requested.emit("[debug] Weather: %s" % Kind.keys()[kind].capitalize())


func _start_day(morning: bool) -> void:
	_day_shown = TimeManager.get_day_number()
	_set_kind(kind_for(TimeManager.day_of_year, TimeManager.year, TimeManager.season))
	if kind != Kind.RAIN and _rain_until < 0.0 and _rained_yesterday():
		_rain_until = _now()  # e.g. loaded the morning after a rainy day
		_update_rain_ground()
	if morning and kind != Kind.CLEAR:
		if kind == Kind.RAIN:
			for cell: Vector2i in GameState.farm.tiles:
				GameState.farm.water(cell)
		EventBus.notification_requested.emit(MORNING_NOTE[kind])


func _set_kind(new_kind: Kind) -> void:
	if new_kind == Kind.RAIN and kind != Kind.RAIN:
		_rain_from = _now()
		_rain_until = -1.0
	elif new_kind != Kind.RAIN:
		# Rain stopping leaves its puddles for a while, if they had formed.
		_rain_until = _now() if kind == Kind.RAIN and _puddle_level() > 0.0 else -1.0
	kind = new_kind
	current = new_kind
	EventBus.weather_changed.emit(new_kind)
	tint = TINTS[kind]
	_particles.clear()
	_gusts.clear()
	var count: int = {Kind.RAIN: RAIN_DROPS, Kind.SNOW: SNOW_FLAKES, Kind.LEAVES: LEAVES, Kind.WIND: LEAVES / 3}.get(kind, 0)
	for i in count:
		_particles.append(_new_particle(true))
	if kind == Kind.WIND:
		for i in GUSTS:
			_gusts.append(_new_gust(true))
	_canvas.queue_redraw()
	_update_rain_ground()


## Puddles on dirt paths and paving (the same spots all day), some rippling.
func _update_rain_ground() -> void:
	if _rain_ground and is_instance_valid(_rain_ground):
		_rain_ground.queue_free()
	_rain_ground = null
	var level := get_parent().get("_level") as Node if get_parent() else null
	var ground := level.get_node_or_null("GroundDetails") as Node2D if level else null
	var map := level.get_node_or_null("GroundMap") as TileMapLayer if level else null
	if (kind != Kind.RAIN and _rain_until < 0.0) or ground == null or map == null:
		return
	_rain_ground = Node2D.new()
	_rain_ground.name = "RainPuddles"
	_rain_ground.modulate.a = _puddle_level()
	_rain_ground.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	ground.add_child(_rain_ground)
	var spots: Array[Vector2i] = []
	for cell in map.get_used_cells():
		if map.get_cell_atlas_coords(cell).x in [Terrain.Ground.DIRT, Terrain.Ground.PAVING]:
			spots.append(cell)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("puddles:%d" % TimeManager.get_day_number())
	for i in mini(PUDDLES, spots.size()):
		var cell: Vector2i = spots.pop_at(rng.randi() % spots.size())
		var puddle := Sprite2D.new()
		puddle.texture = _puddle_art[rng.randi() % _puddle_art.size()]
		puddle.scale = Vector2.ONE * rng.randf_range(PUDDLE_WIDTH.x, PUDDLE_WIDTH.y) / puddle.texture.get_width()
		puddle.position = Vector2(cell) * 16.0 + Vector2(8, 8)
		puddle.flip_h = rng.randf() < 0.5
		puddle.modulate.a = 0.85
		_rain_ground.add_child(puddle)
		if i % 3 == 0 and kind == Kind.RAIN:
			var ripple := AnimatedSprite2D.new()
			var frames := SpriteFrames.new()
			for art in _ripple_art:
				frames.add_frame(&"default", art)
			frames.set_animation_speed(&"default", 5.0)
			ripple.sprite_frames = frames
			ripple.scale = Vector2.ONE * puddle.texture.get_width() * puddle.scale.x * 0.7 / _ripple_art[3].get_width()
			ripple.position = puddle.position
			ripple.frame = rng.randi() % 4
			ripple.modulate.a = 0.8
			ripple.play()
			_rain_ground.add_child(ripple)


## A splash where a drop lands, somewhere on screen around the player.
func _splash() -> void:
	var player := get_tree().get_first_node_in_group("player") as Node2D
	if player == null or _rain_ground == null:
		return
	var at := player.global_position + Vector2(randf_range(-170, 170), randf_range(-100, 100))
	var splash := AnimatedSprite2D.new()
	var frames := SpriteFrames.new()
	for art in _splash_art:
		frames.add_frame(&"default", art)
	frames.set_animation_speed(&"default", 14.0)
	frames.set_animation_loop(&"default", false)
	splash.sprite_frames = frames
	splash.scale = Vector2.ONE * SPLASH_WIDTH / _splash_art[0].get_width()
	splash.global_position = at
	splash.modulate.a = 0.75
	_rain_ground.add_child(splash)
	splash.play()
	splash.animation_finished.connect(splash.queue_free)


func _new_particle(anywhere: bool) -> Array:
	var at := Vector2(randf_range(-40, SCREEN.x + 40), randf_range(-20, SCREEN.y) if anywhere else randf_range(-30, -5))
	match kind:
		Kind.RAIN:
			return [at, Vector2(-45, randf_range(340, 430)), randf_range(9, 15), 0.0, Color(0.8, 0.88, 1.0, randf_range(0.55, 0.85))]
		Kind.SNOW:
			return [at, Vector2(randf_range(-8, 8), randf_range(14, 30)), randf_range(1.0, 2.3), randf() * TAU, Color(1, 1, 1, randf_range(0.8, 1.0))]
		Kind.WIND:
			if not anywhere:
				at = Vector2(randf_range(-60, -10), randf_range(0, SCREEN.y))
			return [at, Vector2(randf_range(150, 210), randf_range(-10, 20)), randf_range(3.0, 4.2), randf() * TAU, Color(0.45, 0.72, 0.3)]
		_:
			return [at, Vector2(randf_range(10, 30), randf_range(18, 34)), randf_range(5.0, 7.0), randf() * TAU, LEAF_COLORS[randi() % LEAF_COLORS.size()]]


func _new_gust(anywhere: bool) -> Array:
	var x := randf_range(-120, SCREEN.x) if anywhere else randf_range(-220, -80)
	return [Vector2(x, randf_range(10, SCREEN.y - 10)), randf_range(200, 280), randf_range(50, 110), randf_range(0.35, 0.6)]


## Game minutes since the game began (to time the puddles).
static func _now() -> float:
	return TimeManager.get_day_number() * 24 * 60.0 + TimeManager.get_exact_minutes()


## How full the puddles are, 0 (none) to 1.
func _puddle_level() -> float:
	if kind == Kind.RAIN and _rain_from >= 0.0:
		return clampf((_now() - _rain_from - PUDDLE_AFTER) / PUDDLE_FADE, 0.0, 1.0)
	if _rain_until >= 0.0:
		return clampf(1.0 - (_now() - _rain_until - PUDDLE_STAY) / PUDDLE_FADE, 0.0, 1.0)
	return 0.0


func _rained_yesterday() -> bool:
	var day := TimeManager.day_of_year - 1
	var year := TimeManager.year
	if day < 1:
		day = TimeManager.DAYS_PER_YEAR
		year -= 1
	if year < 1:
		return false
	return kind_for(day, year, _season_of(day)) == Kind.RAIN


static func _season_of(day_of_year: int) -> int:
	var month := 0
	var left := day_of_year
	while month < TimeManager.MONTH_DAYS.size() - 1 and left > TimeManager.MONTH_DAYS[month]:
		left -= TimeManager.MONTH_DAYS[month]
		month += 1
	return month / TimeManager.MONTHS_PER_SEASON


func _process(delta: float) -> void:
	if _rain_ground and is_instance_valid(_rain_ground):
		_rain_ground.modulate.a = _puddle_level()
		if kind != Kind.RAIN and _rain_ground.modulate.a <= 0.0 and _now() > _rain_until + PUDDLE_STAY:
			_rain_until = -1.0
			_rain_ground.queue_free()
			_rain_ground = null
	if kind == Kind.CLEAR:
		return
	var speed := 0.0 if get_tree().paused else delta
	if kind == Kind.RAIN and speed > 0.0:
		_retry -= speed
		if (_rain_ground == null or not is_instance_valid(_rain_ground)) and _retry <= 0.0:
			_retry = 1.0  # e.g. a new level was loaded
			_update_rain_ground()
		_splash_timer += speed * SPLASHES_PER_SECOND
		while _splash_timer >= 1.0:
			_splash_timer -= 1.0
			_splash()
	_canvas.modulate = Daylight.current.lerp(Color.WHITE, 0.35)  # dimmer at night
	for p: Array in _particles:
		p[3] += speed * 2.0
		var sway := Vector2(sin(p[3]) * (14.0 if kind in [Kind.SNOW, Kind.LEAVES] else 0.0), 0.0)
		p[0] += (p[1] + sway) * speed
		if p[0].y > SCREEN.y + 10 or p[0].x > SCREEN.x + 60 or p[0].x < -60:
			var fresh := _new_particle(false)
			for i in p.size():
				p[i] = fresh[i]
	for g: Array in _gusts:
		g[0].x += g[1] * speed
		if g[0].x > SCREEN.x + 40:
			var fresh := _new_gust(false)
			for i in g.size():
				g[i] = fresh[i]
	_canvas.queue_redraw()


func _draw_particles() -> void:
	for g: Array in _gusts:
		# A thin curved streak of wind.
		var points := PackedVector2Array()
		for i in 9:
			var t := i / 8.0
			points.append(g[0] + Vector2(-g[2] * t, sin(t * PI * 1.5 + g[0].x * 0.02) * 4.0))
		_canvas.draw_polyline(points, Color(1, 1, 1, g[3]), 1.5, true)
	for p: Array in _particles:
		var at: Vector2 = p[0]
		var color: Color = p[4]
		match kind:
			Kind.RAIN:
				var dir: Vector2 = (p[1] as Vector2).normalized()
				_canvas.draw_line(at, at + dir * p[2], color, 1.3, true)
			Kind.SNOW:
				_canvas.draw_circle(at, p[2], color)
			_:
				# A leaf: a small rotating oval with a darker middle line.
				var angle: float = p[3]
				var along: Vector2 = Vector2(cos(angle), sin(angle) * 0.6) * float(p[2])
				var across := Vector2(-along.y, along.x) * 0.45
				var shape := PackedVector2Array([at - along, at + across, at + along, at - across])
				_canvas.draw_colored_polygon(shape, color)
				_canvas.draw_line(at - along, at + along, color.darkened(0.35), 0.6, true)
