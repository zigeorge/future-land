class_name GameMenu
extends Control
## A full-screen menu of buttons: the title screen and the pause menu.
## Emits `chosen` with the id of the pressed button. Runs while the game is
## paused; keyboard (arrows / W S, Enter / E) and mouse both work.

signal chosen(id: StringName)

@export var title := ""
@export var show_backdrop_image := false
## Optional text under the title (ending screens).
@export_multiline var message := ""
## The title screen: the splash without its logo, and the logo animated on top.
const SPLASH := preload("res://assets/branding/splash_no_logo.png")
const LOGO := preload("res://assets/branding/logo.png")
const LOGO_WIDTH := 250.0
const LOGO_CENTRE := Vector2(330, 72)  # where the splash painting had it
const LOGO_DROP := 0.9  # seconds to fall in and bounce

## Chosen when Esc is pressed ("" = Esc does nothing here, e.g. the title).
var cancel_id: StringName = &""

@onready var title_label: Label = %TitleLabel
@onready var buttons_box: VBoxContainer = %Buttons
@onready var backdrop: TextureRect = %Backdrop
@onready var panel: PanelContainer = $Panel


func _ready() -> void:
	# The X, where Esc does something (the pause menu, not the title; #32).
	_add_close.call_deferred()
	process_mode = Node.PROCESS_MODE_ALWAYS
	title_label.text = title
	backdrop.visible = show_backdrop_image
	if message != "":
		var label := Label.new()
		label.text = message
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.custom_minimum_size = Vector2(300, 0)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title_label.add_sibling(label)
		panel.offset_left = -170.0
		panel.offset_right = 170.0
		panel.offset_top = -62.0
		panel.offset_bottom = 62.0
	if show_backdrop_image:
		# The logo replaces the title; the buttons go in a column over the
		# field on the right, clear of the logo and the characters.
		backdrop.texture = SPLASH
		_add_logo()
		title_label.hide()
		panel.offset_left = 172.0
		panel.offset_right = 302.0
		panel.offset_top = -40.0
		panel.offset_bottom = -40.0
		panel.grow_vertical = Control.GROW_DIRECTION_END


## The "Future Land" logo drops in from above with a bounce and a little
## wobble, then floats gently, as if hovering over the land.
func _add_logo() -> void:
	var logo := TextureRect.new()
	logo.name = "Logo"
	logo.texture = LOGO
	logo.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.mouse_filter = Control.MOUSE_FILTER_IGNORE
	logo.size = Vector2(LOGO_WIDTH, LOGO_WIDTH * LOGO.get_height() / LOGO.get_width())
	logo.pivot_offset = logo.size / 2.0
	var rest := LOGO_CENTRE - logo.size / 2.0
	logo.position = rest - Vector2(0, rest.y + logo.size.y + 10.0)
	logo.scale = Vector2(0.7, 0.7)
	logo.rotation = -0.12
	backdrop.add_sibling(logo)
	var drop := logo.create_tween().set_parallel()
	drop.tween_property(logo, "position:y", rest.y, LOGO_DROP).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	drop.tween_property(logo, "scale", Vector2.ONE, LOGO_DROP * 0.8).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	drop.tween_property(logo, "rotation", 0.0, LOGO_DROP * 1.2).set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)
	drop.chain().tween_callback(_float_logo.bind(logo, rest.y))


func _float_logo(logo: TextureRect, rest_y: float) -> void:
	var bob := logo.create_tween().set_loops()
	bob.tween_property(logo, "position:y", rest_y - 4.0, 1.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	bob.tween_property(logo, "position:y", rest_y, 1.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var sway := logo.create_tween().set_loops()
	sway.tween_property(logo, "rotation", 0.015, 2.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	sway.tween_property(logo, "rotation", -0.015, 2.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _add_close() -> void:
	if cancel_id != &"":
		PopupClose.add_button(self, func() -> void: chosen.emit(cancel_id))


## Adds a button; disabled buttons are shown greyed out.
func add_option(id: StringName, label: String, enabled := true) -> void:
	var button := Button.new()
	button.text = label
	button.disabled = not enabled
	button.custom_minimum_size = Vector2(140, 0)
	button.pressed.connect(func() -> void: chosen.emit(id))
	buttons_box.add_child(button)


func focus_first() -> void:
	for button: Button in buttons_box.get_children():
		if not button.disabled:
			button.grab_focus()
			return


func _unhandled_input(event: InputEvent) -> void:
	if cancel_id != &"" and is_visible_in_tree() and PopupClose.is_close(event):
		get_viewport().set_input_as_handled()
		chosen.emit(cancel_id)
		return
	var focused := get_viewport().gui_get_focus_owner() as Button
	if focused == null or not is_visible_in_tree() or not buttons_box.is_ancestor_of(focused):
		return
	if event.is_action_pressed("move_down"):
		_move_focus(focused, 1)
	elif event.is_action_pressed("move_up"):
		_move_focus(focused, -1)
	elif event.is_action_pressed("advance_dialogue"):
		focused.pressed.emit()
	else:
		return
	get_viewport().set_input_as_handled()


func _move_focus(from: Button, step: int) -> void:
	var buttons := buttons_box.get_children().filter(func(b: Button) -> bool: return not b.disabled)
	var index := buttons.find(from)
	(buttons[posmod(index + step, buttons.size())] as Button).grab_focus()
