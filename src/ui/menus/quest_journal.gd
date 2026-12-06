class_name QuestJournal
extends Control
## The side quest journal (J, or Quests in the pause menu): the quests taken
## on, with what they need and how much is in the backpack, the deadline and
## the reward; then the ones posted on the notice board and not taken yet;
## then how many are done. Back, Esc or J closes it.

signal closed

const GOLD := Color("ffd23f")
const GREEN := Color(0.55, 0.95, 0.55)
const DIM := Color(0.62, 0.68, 0.74)
const WIDTH := 320.0

var _back: Button


func _ready() -> void:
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
	box.custom_minimum_size = Vector2(WIDTH, 0)
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)

	box.add_child(_label("Village requests", 16, Color.WHITE, true))
	box.add_child(_label("Today: %s (day %d)" % [TimeManager.get_date_text(), TimeManager.day_of_year], 8, DIM, true))

	var active := Quests.with_status("active")
	box.add_child(_label("Taken on", 10, GOLD))
	if active.is_empty():
		box.add_child(_label("None. Read the notice board in the village square, or talk to Arthur.", 7, DIM))
	for quest: Dictionary in active:
		var ready := Quests.has_items(quest)
		box.add_child(_label("%s%s" % [quest["title"], "  - ready: give them to Arthur" if ready else ""], 9, GREEN if ready else Color.WHITE))
		box.add_child(_label("Bring %s" % Quests.needs_text(quest), 7, Color.WHITE))
		var days_left := int(quest["deadline"]) - TimeManager.day_of_year
		box.add_child(_label("By %s (%s)  -  reward %s g" % [Quests.date_text(int(quest["deadline"])),
			"today" if days_left == 0 else "%d days left" % days_left, GameState.format_money(int(quest["reward"]))], 7, DIM))
		box.add_child(_label(str(quest["guidance"]), 7, DIM))

	var available := Quests.with_status("available")
	if not available.is_empty():
		box.add_child(_label("On the notice board", 10, GOLD))
		for quest: Dictionary in available:
			box.add_child(_label("%s: %s, by %s, %s g" % [quest["title"], Quests.needs_text(quest, false),
				Quests.date_text(int(quest["deadline"])), GameState.format_money(int(quest["reward"]))], 7, Color.WHITE))

	var done := Quests.with_status("completed").size()
	var missed := Quests.all().filter(func(q: Dictionary) -> bool: return Quests.status(q) == "expired").size()
	box.add_child(_label("Done: %d of %d  -  missed: %d" % [done, Quests.all().size(), missed], 8, DIM, true))

	_back = Button.new()
	_back.text = "Back"
	_back.pressed.connect(_close)
	box.add_child(_back)
	_back.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("toggle_journal"):
		_close()
		get_viewport().set_input_as_handled()


func _close() -> void:
	closed.emit()
	queue_free()


func _label(text: String, font_size: int, colour: Color, centred := false) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", colour)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size = Vector2(WIDTH, 0)
	if centred:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label
