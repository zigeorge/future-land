class_name ProfileMenu
extends Control
## The player's profile (pause menu): how much of the game is done, as a bar
## with the milestones a good player passes, and the checklist behind it.
## Back or Esc closes it.

signal closed

const GOLD := Color("ffd23f")
const DIM := Color(0.62, 0.68, 0.74)

var _back: Button


func _ready() -> void:
	(func() -> void: PopupClose.add_button(self, _close)).call_deferred()  # the X (#32)
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0.05, 0.08, 0.12, 0.85)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(300, 0)
	box.add_theme_constant_override("separation", 3)
	panel.add_child(box)

	var done := GameState.completion()
	var name_text := GameState.player_name if GameState.player_name != "" else "Farmer"
	box.add_child(_label("%s's profile" % name_text, 16, Color.WHITE, true))
	box.add_child(_label("%s, year %d  -  %s g" % [TimeManager.get_season_name(), TimeManager.year, GameState.format_money(GameState.money)], 8, DIM, true))
	box.add_child(_label("%d%% complete" % floori(done), 12, GOLD, true))
	var bar := Control.new()
	bar.custom_minimum_size = Vector2(0, 16)
	bar.draw.connect(_draw_bar.bind(bar, done))
	box.add_child(bar)

	var table := GridContainer.new()
	table.columns = 2
	table.add_theme_constant_override("h_separation", 12)
	table.add_theme_constant_override("v_separation", 0)
	box.add_child(table)
	for part: Dictionary in Completion.parts(GameState.progress, GameState.story_flags):
		var later: bool = part["total"] == 0
		var colour := DIM if later else (GOLD if part["done"] == part["total"] else Color.WHITE)
		var label := _label(part["name"], 8, colour)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		table.add_child(label)
		var count := _label("coming later" if later else "%d / %d" % [part["done"], part["total"]], 8, colour)
		count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		table.add_child(count)

	box.add_child(_label("Milestones", 9, Color.WHITE))
	for milestone: Array in Completion.MILESTONES:
		var reached: bool = done >= milestone[0]
		var line := _label("%s %d%%  %s" % ["*" if reached else "-", milestone[0], milestone[1]], 7, GOLD if reached else DIM)
		line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		line.custom_minimum_size = Vector2(300, 0)
		box.add_child(line)

	_back = Button.new()
	_back.text = "Back"
	_back.pressed.connect(_close)
	box.add_child(_back)
	_back.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if PopupClose.is_close(event):
		_close()
		get_viewport().set_input_as_handled()


func _close() -> void:
	closed.emit()
	queue_free()


func _draw_bar(bar: Control, done: float) -> void:
	var rect := Rect2(Vector2(0, 4), Vector2(bar.size.x, 8))
	bar.draw_rect(rect, Color(0.12, 0.16, 0.22))
	bar.draw_rect(Rect2(rect.position, Vector2(rect.size.x * clampf(done / 100.0, 0.0, 1.0), rect.size.y)), GOLD)
	bar.draw_rect(rect, Color(0.55, 0.85, 1.0, 0.8), false, 1.0)
	for milestone: Array in Completion.MILESTONES:
		var x: float = rect.size.x * milestone[0] / 100.0
		bar.draw_line(Vector2(x, 1), Vector2(x, 15), Color.WHITE if done >= milestone[0] else DIM, 1.0)


func _label(text: String, font_size: int, colour: Color, centred := false) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", colour)
	if centred:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label
