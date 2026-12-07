class_name CreditsScreen
extends Control
## The credits (data/credits.json), scrolling slowly over the farm picture
## with the title music. They roll after the year-end ending (`ending` =
## "saved" or "demolished" picks the last line) and from the title screen.
## Esc, E or a click skips them.

signal closed

const SPEED := 26.0  # pixels per second
## The splash picture without its logo, and the logo on its own at the top
## of the roll.
const BACKDROP := preload("res://assets/branding/splash_no_logo.png")
const LOGO := preload("res://assets/branding/logo.png")
const LOGO_WIDTH := 200.0
const GOLD := Color("ffd23f")

## "saved", "demolished", or "" (from the title screen: no closing line).
var ending := ""

var _roll: VBoxContainer
var _done := false


func _ready() -> void:
	(func() -> void: PopupClose.add_button(self, _finish)).call_deferred()  # the X (#32)
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var picture := TextureRect.new()
	picture.texture = BACKDROP
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	picture.modulate = Color(0.45, 0.45, 0.5) if ending != "demolished" else Color(0.45, 0.25, 0.25)
	add_child(picture)
	var shade := ColorRect.new()
	shade.color = Color(0.02, 0.04, 0.08, 0.55)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(shade)

	_roll = VBoxContainer.new()
	_roll.add_theme_constant_override("separation", 3)
	add_child(_roll)
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/credits.json"))
	var logo := TextureRect.new()
	logo.texture = LOGO
	logo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size = Vector2(LOGO_WIDTH, LOGO_WIDTH * LOGO.get_height() / LOGO.get_width())
	logo.tooltip_text = str(data.get("title", "Future Land"))
	_roll.add_child(logo)
	_gap(18)
	for section: Dictionary in data.get("sections", []):
		_add(str(section["heading"]), 12, GOLD)
		for line: String in section["lines"]:
			_add(line, 9, Color.WHITE)
		_gap(14)
	if ending != "":
		_gap(20)
		_add(str(data.get(ending, "")), 12, GOLD)
	var view := get_viewport_rect().size  # this screen isn't laid out yet
	_roll.reset_size()
	_roll.size.x = view.x
	_roll.position = Vector2(0, view.y)
	var hint := Label.new()
	hint.text = "Q / Esc to skip"
	hint.add_theme_font_size_override("font_size", 7)
	hint.modulate = Color(1, 1, 1, 0.6)
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	hint.position -= Vector2(64, 14)
	add_child(hint)
	AudioManager.play_title()


func _process(delta: float) -> void:
	if _done:
		return
	_roll.size.x = size.x
	_roll.position.y -= SPEED * delta
	if _roll.position.y + _roll.size.y < size.y * 0.45:
		_finish()  # the last line has reached the middle


func _unhandled_input(event: InputEvent) -> void:
	if PopupClose.is_close(event) or event.is_action_pressed("interact") \
			or (event is InputEventMouseButton and event.pressed):
		get_viewport().set_input_as_handled()
		_finish()


func _finish() -> void:
	if _done:
		return
	_done = true
	closed.emit()
	queue_free()


func _add(text: String, font_size: int, colour: Color) -> void:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", colour)
	label.add_theme_constant_override("outline_size", 3)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_roll.add_child(label)


func _gap(height: float) -> void:
	var space := Control.new()
	space.custom_minimum_size = Vector2(0, height)
	_roll.add_child(space)
