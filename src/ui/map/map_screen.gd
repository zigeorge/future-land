class_name MapScreen
extends Control
## The world map (M): the whole world with the area names and a blinking
## marker where the player is. M or Esc closes it. The picture comes from
## tools/render_map.tscn; the names are placed in world units below.

signal closed

const PICTURE := preload("res://assets/art/map/world_map.png")
## Area names at world positions (16 units per tile, the world is 2400 x 1600).
const PLACES := {
	"Northern Forest": Vector2(900, 150),
	"Greenhaven Farm": Vector2(400, 540),
	"Your House": Vector2(360, 330),
	"Village Centre": Vector2(1256, 760),
	"Chief's House": Vector2(1250, 290),
	"Shop": Vector2(1440, 525),
	"Workshop": Vector2(1070, 525),
	"Bank": Vector2(1500, 765),
	"Government Campus": Vector2(2040, 300),
	"Beach": Vector2(500, 1250),
	"Jack's Tavern": Vector2(1256, 1290),
}
const SCREEN := Vector2(640, 360)
const MAP_SIZE := Vector2(540, 360) * 0.88
const BLINK_SECONDS := 0.5

## Where the player is, as a fraction of the world (0..1).
var player_at := Vector2(-1, -1)
var _picture: TextureRect
var _marker := Control.new()
var _time := 0.0


func _ready() -> void:
	(func() -> void: PopupClose.add_button(self, _close)).call_deferred()  # the X (#32)
	process_mode = Node.PROCESS_MODE_ALWAYS
	position = Vector2.ZERO
	size = SCREEN
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.04, 0.06, 0.1, 0.85)
	backdrop.size = SCREEN
	add_child(backdrop)
	var title := Label.new()
	title.text = "Future Land"
	title.add_theme_font_size_override("font_size", 14)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.size = Vector2(SCREEN.x, 16)
	title.position = Vector2(0, 2)
	add_child(title)
	_picture = TextureRect.new()
	_picture.texture = PICTURE
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.stretch_mode = TextureRect.STRETCH_SCALE
	_picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_picture.size = MAP_SIZE
	_picture.position = (SCREEN - MAP_SIZE) / 2.0 + Vector2(0, 4)
	add_child(_picture)
	for place: String in PLACES:
		var label := Label.new()
		label.text = place
		label.add_theme_font_size_override("font_size", 8)
		label.add_theme_constant_override("outline_size", 4)
		label.add_theme_color_override("font_outline_color", Color(0.1, 0.08, 0.05))
		label.add_theme_color_override("font_color", Color(1.0, 0.95, 0.8))
		label.size = Vector2(120, 10)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.position = _to_map(PLACES[place] / Vector2(2400, 1600)) - label.size / 2.0
		add_child(label)
	_marker.size = SCREEN
	_marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_marker.draw.connect(_draw_marker)
	add_child(_marker)  # over the picture and the names
	var hint := Label.new()
	hint.text = "M, Q or Esc to close"
	hint.add_theme_font_size_override("font_size", 8)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.size = Vector2(SCREEN.x, 10)
	hint.position = Vector2(0, SCREEN.y - 12)
	add_child(hint)


func _to_map(fraction: Vector2) -> Vector2:
	return _picture.position + fraction * MAP_SIZE


func _process(delta: float) -> void:
	_time += delta
	_marker.queue_redraw()


## The player's marker blinks between bright and dim.
func _draw_marker() -> void:
	if player_at.x < 0:
		return
	var at := _to_map(player_at)
	var bright := fmod(_time, BLINK_SECONDS * 2.0) < BLINK_SECONDS
	_marker.draw_circle(at, 6.0 if bright else 5.0, Color.WHITE)
	_marker.draw_circle(at, 4.5 if bright else 3.5, Color(0.9, 0.15, 0.15))
	var font := get_theme_default_font()
	_marker.draw_string_outline(font, at + Vector2(-10, -9), "You", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, 4, Color(0.1, 0.05, 0.0))
	_marker.draw_string(font, at + Vector2(-10, -9), "You", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color.WHITE)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_map") or PopupClose.is_close(event):
		get_viewport().set_input_as_handled()
		_close()


func _close() -> void:
	closed.emit()
	queue_free()
