class_name LeaderboardMenu
extends Control
## The leaderboard screen, opened from the title screen and the pause menu:
## the top players by gold, and the player's own rank. Back or Esc closes it.

signal closed

## Same gold as the selected hotbar slot.
const HIGHLIGHT := Color("ffd23f")

var _status: Label
var _table: GridContainer
var _own_rank: Label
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
	box.custom_minimum_size = Vector2(260, 0)
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)

	var title := Label.new()
	title.text = "Leaderboard"
	title.add_theme_font_size_override("font_size", 16)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	_status = Label.new()
	_status.text = "Loading..."
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)

	_table = GridContainer.new()
	_table.columns = 3
	_table.add_theme_constant_override("h_separation", 12)
	_table.add_theme_constant_override("v_separation", 1)
	box.add_child(_table)

	_own_rank = Label.new()
	_own_rank.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_own_rank.add_theme_color_override("font_color", HIGHLIGHT)
	_own_rank.hide()
	box.add_child(_own_rank)

	_back = Button.new()
	_back.text = "Back"
	_back.pressed.connect(_close)
	box.add_child(_back)
	_back.grab_focus()

	Leaderboard.board_ready.connect(_show_board)
	Leaderboard.request_board()


func _show_board(board: Dictionary) -> void:
	var rows: Array = board.get("rows", [])
	match board.get("status"):
		Leaderboard.BoardStatus.NOT_SET_UP:
			_status.text = "The online leaderboard isn't set up yet."
		Leaderboard.BoardStatus.OFFLINE:
			_status.text = "Can't reach the leaderboard. Showing the last scores seen." if not rows.is_empty() \
				else "Can't reach the leaderboard. Try again later."
		_:
			_status.text = "Most gold" if not rows.is_empty() else "No scores yet. Be the first!"
	# A board requested by an earlier, closed copy of this screen can arrive
	# too: always show only the latest one.
	for cell in _table.get_children():
		_table.remove_child(cell)
		cell.queue_free()
	_own_rank.hide()
	for row: Dictionary in rows:
		_add_row(row)
	var own: Variant = board.get("me")
	if own is Dictionary:
		_own_rank.text = "You are #%d with %s g" % [own["rank"], GameState.format_money(own["gold"])]
		_own_rank.show()


func _add_row(row: Dictionary) -> void:
	var name_label := _add_cell("%d." % row["rank"], row["me"])
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_add_cell(row["name"], row["me"]).size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_add_cell("%s g" % GameState.format_money(row["gold"]), row["me"]).horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func _add_cell(text: String, highlighted: bool) -> Label:
	var label := Label.new()
	label.text = text
	if highlighted:
		label.add_theme_color_override("font_color", HIGHLIGHT)
	_table.add_child(label)
	return label


func _close() -> void:
	closed.emit()
	queue_free()


func _unhandled_input(event: InputEvent) -> void:
	if PopupClose.is_close(event) or event.is_action_pressed("advance_dialogue"):
		_close()
		get_viewport().set_input_as_handled()
