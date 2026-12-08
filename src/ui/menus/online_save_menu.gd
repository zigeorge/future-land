class_name OnlineSaveMenu
extends Control
## "Save Online" (pause menu) and "Load Online" (title screen, `loading`):
## a farm name, a PIN and a button. See OnlineSaves. Back or Esc closes it;
## `loaded` is true when a farm was downloaded (Main then loads it).

signal closed

## Load Online instead of Save Online.
var loading := false
var loaded := false

var _name: LineEdit
var _pin: LineEdit
var _status: Label
var _go: Button
var _stop: Button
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

	box.add_child(_text("Load Online" if loading else "Save Online", 16))
	var about := "Play on another computer or browser: enter the farm name and PIN you saved with. This replaces the save on this computer." if loading \
		else "Keep your farm online, to play it on any computer or browser. Choose a farm name and a PIN of 4 to 8 digits, and remember them. Once saved, every save goes online too."
	box.add_child(_text(about, 8))

	_name = LineEdit.new()
	_name.placeholder_text = "Farm name"
	_name.max_length = Leaderboard.NAME_LIMIT
	_name.text = OnlineSaves.farm_name if OnlineSaves.is_linked() else ("" if loading else GameState.player_name)
	_name.text_changed.connect(func(_t: String) -> void: _refresh())
	box.add_child(_name)
	_pin = LineEdit.new()
	_pin.placeholder_text = "PIN (4 to 8 digits)"
	_pin.secret = true
	_pin.max_length = 8
	_pin.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	_pin.text_changed.connect(_on_pin_changed)
	_pin.text_submitted.connect(func(_t: String) -> void: if not _go.disabled: _on_go())
	box.add_child(_pin)

	_status = _text("", 8)
	box.add_child(_status)
	if not loading and OnlineSaves.is_linked():
		_status.text = "Saving online as \"%s\"%s." % [OnlineSaves.farm_name, " (the last save didn't go through)" if OnlineSaves.pending else ""]
	var reason := OnlineSaves.unavailable_reason()
	if reason != "":
		_status.text = reason

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)
	_go = _button("Load" if loading else "Save Online", _on_go, buttons)
	if not loading and OnlineSaves.is_linked():
		_stop = _button("Stop", _on_stop, buttons)
	_back = _button("Back", _close, buttons)
	_refresh()
	(_name if _name.text == "" else _pin).grab_focus()


func _text(text: String, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.custom_minimum_size = Vector2(300, 0)
	return label


func _button(text: String, action: Callable, parent: Control) -> Button:
	var button := Button.new()
	button.text = text
	button.pressed.connect(action)
	parent.add_child(button)
	return button


## Esc closes it even while the farm name or PIN box has the focus (the box
## would take the first Esc; Tom's QA report on #32). Q still types a "q".
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_close()


func _unhandled_input(event: InputEvent) -> void:
	if PopupClose.is_close(event):
		get_viewport().set_input_as_handled()
		_close()


## Digits only.
func _on_pin_changed(text: String) -> void:
	var digits := ""
	for c in text:
		if c >= "0" and c <= "9":
			digits += c
	if digits != text:
		_pin.text = digits
		_pin.caret_column = digits.length()
	_refresh()


func _refresh() -> void:
	_go.disabled = _name.text.strip_edges() == "" or not OnlineSaves.valid_pin(_pin.text) \
		or OnlineSaves.unavailable_reason() != ""


func _on_go() -> void:
	_go.disabled = true
	_status.text = "Loading..." if loading else "Saving..."
	var problem: String
	if loading:
		problem = await OnlineSaves.download(_name.text, _pin.text)
	else:
		problem = await OnlineSaves.link_and_upload(_name.text, _pin.text)
	if problem != "":
		_status.text = problem
		_refresh()
		_pin.grab_focus()
		return
	if loading:
		loaded = true
		_close()
		return
	_status.text = "Saved online as \"%s\". Every save goes online from now on." % OnlineSaves.farm_name
	_refresh()
	_back.grab_focus()


func _on_stop() -> void:
	OnlineSaves.unlink()
	_status.text = "Stopped. Your online save stays; Save Online again to go on."
	_stop.queue_free()
	_back.grab_focus()


func _close() -> void:
	closed.emit()
	queue_free()
