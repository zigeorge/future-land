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
const LEAF_COLORS: Array[Color] = [Color(0.86, 0.38, 0.12), Color(0.93, 0.62, 0.16), Color(0.7, 0.22, 0.12), Color(0.62, 0.42, 0.18)]

## Daylight multiplies the time-of-day colour by this.
static var tint := Color.WHITE

var kind := Kind.CLEAR
## [position, velocity, size, phase, colour] per particle.
var _particles: Array = []
var _gusts: Array = []
var _canvas := Node2D.new()
var _debug := false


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
	layer = 5
	_canvas.draw.connect(_draw_particles)
	add_child(_canvas)
	_debug = OS.is_debug_build()
	EventBus.day_started.connect(func(_d: int, _s: int, _y: int) -> void: _start_day(true))
	EventBus.game_loaded.connect(func() -> void: _start_day(false))
	_start_day(false)


func _unhandled_input(event: InputEvent) -> void:
	if _debug and event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_F8:
		_set_kind((kind + 1) % Kind.size() as Kind)
		EventBus.notification_requested.emit("[debug] Weather: %s" % Kind.keys()[kind].capitalize())


func _start_day(morning: bool) -> void:
	_set_kind(kind_for(TimeManager.day_of_year, TimeManager.year, TimeManager.season))
	if morning and kind != Kind.CLEAR:
		if kind == Kind.RAIN:
			for cell: Vector2i in GameState.farm.tiles:
				GameState.farm.water(cell)
		EventBus.notification_requested.emit(MORNING_NOTE[kind])


func _set_kind(new_kind: Kind) -> void:
	kind = new_kind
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


func _process(delta: float) -> void:
	if kind == Kind.CLEAR:
		return
	var speed := 0.0 if get_tree().paused else delta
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
