class_name FeedbackMenu
extends Control
## "Send Feedback", from the title screen and the pause menu: a text box and
## Send. The message goes to the team's Google Sheet (Leaderboard.send_feedback).
## Back or Esc closes it.

signal closed

var _text: TextEdit
var _status: Label
var _send: Button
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
	box.add_theme_constant_override("separation", 5)
	panel.add_child(box)

	var title := Label.new()
	title.text = "Send Feedback"
	title.add_theme_font_size_override("font_size", 16)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var about := Label.new()
	about.text = "Found a bug or have an idea? Tell us! (up to %d letters)" % Leaderboard.FEEDBACK_LIMIT
	about.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	about.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(about)

	_text = TextEdit.new()
	_text.custom_minimum_size = Vector2(300, 90)
	_text.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_text.placeholder_text = "Type your feedback here"
	_text.text_changed.connect(_on_text_changed)
	box.add_child(_text)

	_status = Label.new()
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(_status)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)
	_send = Button.new()
	_send.text = "Send"
	_send.disabled = true
	_send.pressed.connect(_on_send)
	buttons.add_child(_send)
	_back = Button.new()
	_back.text = "Back"
	_back.pressed.connect(_close)
	buttons.add_child(_back)
	_text.grab_focus()


func _unhandled_input(event: InputEvent) -> void:
	if PopupClose.is_close(event):
		get_viewport().set_input_as_handled()
		_close()


func _on_text_changed() -> void:
	if _text.text.length() > Leaderboard.FEEDBACK_LIMIT:
		_text.text = _text.text.left(Leaderboard.FEEDBACK_LIMIT)
		_text.set_caret_column(_text.get_line(_text.get_line_count() - 1).length())
	_send.disabled = _text.text.strip_edges() == ""


func _on_send() -> void:
	_send.disabled = true
	_status.text = "Sending..."
	var problem := await Leaderboard.send_feedback(_text.text)
	if problem == "":
		_status.text = "Thank you! Your feedback was sent."
		_text.text = ""
	else:
		_status.text = problem
		_send.disabled = _text.text.strip_edges() == ""
	_back.grab_focus()


func _close() -> void:
	closed.emit()
	queue_free()
