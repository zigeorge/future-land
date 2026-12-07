class_name PopupClose
extends RefCounted
## How every pop-up closes (#32): Q, Esc, or the X in its corner. Q is there
## because in a full-screen browser the first Esc only leaves full screen.
## Keys typed into a text box stay in the box (pop-ups read keys in
## _unhandled_input, after the box has taken them).

const SIZE := 18.0
const TOOLTIP := "Close (Q / Esc)"


## True for the keys that close a pop-up.
static func is_close(event: InputEvent) -> bool:
	return event.is_action_pressed("close_menu") or event.is_action_pressed("pause") or event.is_action_pressed("ui_cancel")


## Puts an X button in the top-right corner of the pop-up's panel (its first
## PanelContainer; the screen's corner if it has none) that calls `close`.
static func add_button(popup: Control, close: Callable) -> Button:
	var button := Button.new()
	button.name = "CloseX"
	button.text = "X"
	button.tooltip_text = TOOLTIP
	button.focus_mode = Control.FOCUS_NONE  # the arrow keys never land on it
	button.custom_minimum_size = Vector2(SIZE, SIZE)
	button.add_theme_font_size_override("font_size", 12)
	button.add_theme_color_override("font_color", Color(1, 1, 1))
	button.add_theme_color_override("font_hover_color", Color("ff7a7a"))
	button.process_mode = Node.PROCESS_MODE_ALWAYS
	button.pressed.connect(close)
	popup.add_child(button)
	var panels := popup.find_children("*", "PanelContainer", true, false)
	var frame: Control = panels[0] if not panels.is_empty() else popup
	var place := func() -> void:
		if is_instance_valid(button) and is_instance_valid(frame):
			var rect := frame.get_global_rect()
			button.size = Vector2(SIZE, SIZE)
			button.global_position = Vector2(rect.end.x - SIZE - 3.0, rect.position.y + 3.0)
	frame.item_rect_changed.connect(place)
	place.call_deferred()
	return button
