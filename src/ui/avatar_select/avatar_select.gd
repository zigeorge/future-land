extends Control
## The avatar creator shown at the start of a new game, in two steps: pick a
## look and its colours (skin, hair, outfit... see AvatarLook), then type a
## name. The game is paused underneath; finishing sets GameState.avatar_id,
## avatar_colors and player_name and frees this screen.
##
## Keys: W / S move between the looks row and the colour rows, A / D change
## the choice on the current row, E or Enter continues.

signal avatar_chosen(avatar_id: StringName)
## Esc / Q / the X on the looks step: back to the title screen.
signal cancelled

## Without a portrait the sprite is shown at exactly 5x so its pixels stay
## square. Portraits (assets/art/portraits/, named like the sheet) are shown at
## PORTRAIT_SIZE and the walking sprite is shown under them.
const SPRITE_SIZE := Vector2(16, 32) * 5
const PORTRAIT_SIZE := Vector2(88, 88)
const SMALL_SPRITE_SIZE := Vector2(16, 32) * 2
const WALK_FRAME_SECONDS := 0.15
const LOOK_HINT := "A / D: choose  -  W / S: look, colours, accessories  -  E or Enter: continue  -  Esc: back"
const NAME_HINT := "Enter to start  -  Esc to choose another look"

var _avatars: Array[AvatarData] = []
var _frames: Array[SpriteFrames] = []
var _cards: Array[PanelContainer] = []
var _selected := 0
var _walk_frame := 0
var _walk_timer := 0.0
## 0 = the looks row; 1.. = the colour rows (parts of the selected look).
var _row := 0
var _parts: Array[String] = []
## part -> choice index; kept when switching looks.
var _colors := {}
## slot -> accessory number (0 = none); the same for every look.
var _accessories := {}

@onready var cards_box: HBoxContainer = %Cards
@onready var name_label: Label = %NameLabel
@onready var colours_box: GridContainer = %Colours
@onready var name_row: HBoxContainer = %NameRow
@onready var name_edit: LineEdit = %NameEdit
@onready var start_button: Button = %StartButton
@onready var hint: Label = %Hint


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	for avatar_id in Registry.AVATAR_IDS:
		var avatar := Registry.get_avatar(avatar_id)
		if avatar:
			_avatars.append(avatar)
			_frames.append(avatar.build_sprite_frames())
			_cards.append(_make_card(_avatars.size() - 1))
	_select(0)
	hint.text = LOOK_HINT
	name_edit.text_submitted.connect(func(_text: String) -> void: _start())
	name_edit.text_changed.connect(func(_text: String) -> void: _update_start_button())
	start_button.pressed.connect(_start)
	_update_start_button()
	# The name box keeps the keys it's given, so Esc is caught there too.
	name_edit.gui_input.connect(func(event: InputEvent) -> void:
		if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
			_back()
			name_edit.accept_event())
	(func() -> void: PopupClose.add_button(self, _back)).call_deferred()


func _process(delta: float) -> void:
	# The highlighted avatar walks on the spot.
	_walk_timer += delta
	if _walk_timer >= WALK_FRAME_SECONDS:
		_walk_timer = 0.0
		_walk_frame = (_walk_frame + 1) % _frames[_selected].get_frame_count(&"walk_down")
		_show_frame(_selected, &"walk_down", _walk_frame)


func _unhandled_input(event: InputEvent) -> void:
	if name_row.visible:
		if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
			_back()
			get_viewport().set_input_as_handled()
		return
	if PopupClose.is_close(event):
		_back()
	elif event.is_action_pressed("move_right"):
		_step(1)
	elif event.is_action_pressed("move_left"):
		_step(-1)
	elif event.is_action_pressed("move_down"):
		_set_row(_row + 1)
	elif event.is_action_pressed("move_up"):
		_set_row(_row - 1)
	elif event.is_action_pressed("advance_dialogue") or event.is_action_pressed("ui_accept"):
		_confirm()
	else:
		return
	get_viewport().set_input_as_handled()


func _make_card(index: int) -> PanelContainer:
	var card := PanelContainer.new()
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(column)
	var portrait := _avatars[index].get_portrait()
	if portrait:
		var portrait_rect := _texture_rect("Portrait", portrait, PORTRAIT_SIZE, TextureRect.STRETCH_KEEP_ASPECT_CENTERED)
		portrait_rect.texture_filter = Art.filter_for(portrait, 64)
		column.add_child(portrait_rect)
	var sprite_size := SMALL_SPRITE_SIZE if portrait else SPRITE_SIZE
	column.add_child(_figure(index, sprite_size))
	card.gui_input.connect(_on_card_input.bind(index))
	cards_box.add_child(card)
	return card


## The walking figure: a real character sprite (not a picture), so it can
## wear the chosen colours and accessories.
func _figure(index: int, box: Vector2) -> Control:
	var holder := Control.new()
	holder.name = "Picture"
	holder.custom_minimum_size = box
	holder.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var figure := AnimatedSprite2D.new()
	figure.name = "Figure"
	figure.sprite_frames = _frames[index]
	var frame_size := _frames[index].get_frame_texture(&"idle_down", 0).get_size()
	Art.fit_sprite(figure, frame_size, box)
	figure.position = Vector2(box.x / 2.0, box.y)
	figure.play(&"idle_down")
	figure.pause()
	holder.add_child(figure)
	figure.set_meta("worn", Accessories.new(figure))
	return holder


func _texture_rect(node_name: String, texture: Texture2D, size: Vector2, stretch: TextureRect.StretchMode) -> TextureRect:
	var rect := TextureRect.new()
	rect.name = node_name
	rect.texture = texture
	rect.texture_filter = Art.filter_for(texture, size.x / 5.0) if node_name == "Picture" else Art.filter_for(texture, 64)
	rect.custom_minimum_size = size
	rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = stretch
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


func _on_card_input(event: InputEvent, index: int) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		if index == _selected:
			_confirm()
		else:
			_select(index)


func _select(index: int) -> void:
	_show_frame(_selected, &"idle_down", 0)
	_selected = posmod(index, _avatars.size())
	_walk_frame = 0
	for i in _cards.size():
		_cards[i].self_modulate = Color(2.0, 1.7, 0.6) if i == _selected else Color(0.7, 0.7, 0.7)
	name_label.text = _avatars[_selected].display_name
	_parts = AvatarLook.parts(_avatars[_selected].id)
	_parts.append_array(Accessories.SLOTS)
	_build_colour_rows()
	_set_row(mini(_row, _parts.size()))
	_apply_colours()


## A / D: another look on the looks row, another colour on a colour row.
func _step(direction: int) -> void:
	if _row == 0:
		_select(_selected + direction)
		return
	var part := _parts[_row - 1]
	if part in Accessories.SLOTS:
		_accessories[part] = posmod(int(_accessories.get(part, 0)) + direction, Accessories.names(part).size())
	else:
		_colors[part] = posmod(int(_colors.get(part, 0)) + direction, AvatarLook.options(part).size())
	_build_colour_rows()
	_apply_colours()


func _set_row(row: int) -> void:
	_row = clampi(row, 0, _parts.size())
	for i in colours_box.get_child_count():
		(colours_box.get_child(i) as CanvasItem).modulate = Color(1.6, 1.4, 0.5) if i + 1 == _row else Color(0.85, 0.85, 0.85)
	cards_box.modulate = Color.WHITE if _row == 0 else Color(0.8, 0.8, 0.8)


## One row per part the look can recolour: "Hair   <  Black  >".
func _build_colour_rows() -> void:
	for child in colours_box.get_children():
		colours_box.remove_child(child)
		child.queue_free()
	for i in _parts.size():
		var part := _parts[i]
		var row := HBoxContainer.new()
		row.alignment = BoxContainer.ALIGNMENT_CENTER
		row.add_theme_constant_override("separation", 4)
		var label := Label.new()
		var accessory := part in Accessories.SLOTS
		label.text = Accessories.slot_label(part) if accessory else AvatarLook.label(part)
		label.custom_minimum_size = Vector2(56, 0)
		row.add_child(label)
		for direction in [-1, 1]:
			var arrow := Button.new()
			arrow.text = "<" if direction < 0 else ">"
			arrow.flat = true
			arrow.focus_mode = Control.FOCUS_NONE
			arrow.pressed.connect(func() -> void:
				_set_row(i + 1)
				_step(direction))
			row.add_child(arrow)
			if direction < 0:
				var value := Label.new()
				value.text = Accessories.names(part)[int(_accessories.get(part, 0))] if accessory else AvatarLook.option_name(part, int(_colors.get(part, 0)))
				value.custom_minimum_size = Vector2(64, 0)
				value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
				row.add_child(value)
		colours_box.add_child(row)
	_set_row(_row)


## The selected look shows the chosen colours; the others as drawn.
func _apply_colours() -> void:
	for i in _cards.size():
		var selected := i == _selected
		var id := _avatars[i].id
		var picture := _cards[i].find_child("Figure", true, false) as AnimatedSprite2D
		var portrait := _cards[i].find_child("Portrait", true, false) as CanvasItem
		if picture:
			picture.material = AvatarLook.material(id, _colors) if selected else null
			(picture.get_meta("worn") as Accessories).wear(_accessories if selected else {})
		if portrait:
			portrait.material = AvatarLook.material(id, _colors, true) if selected else null


func _show_frame(index: int, animation: StringName, frame: int) -> void:
	if index < _cards.size():
		var figure := _cards[index].find_child("Figure", true, false) as AnimatedSprite2D
		figure.animation = animation
		figure.frame = frame


## Look chosen: ask for the name.
func _confirm() -> void:
	name_row.show()
	hint.text = NAME_HINT
	name_edit.grab_focus()


## One step back: from the name to the looks, from the looks to the title.
func _back() -> void:
	if name_row.visible:
		_ask_for_look()
	else:
		cancelled.emit()
		queue_free()


func _ask_for_look() -> void:
	name_row.hide()
	hint.text = LOOK_HINT
	name_edit.release_focus()


func _update_start_button() -> void:
	start_button.disabled = name_edit.text.strip_edges() == ""


func _start() -> void:
	var player_name := name_edit.text.strip_edges()
	if player_name == "":
		name_edit.grab_focus()
		return
	GameState.player_name = player_name
	var colors := {}
	for part in _parts:  # only parts this look has
		if part not in Accessories.SLOTS:
			colors[part] = int(_colors.get(part, 0))
	GameState.avatar_colors = colors
	GameState.avatar_accessories = _accessories.duplicate()
	GameState.avatar_id = _avatars[_selected].id
	avatar_chosen.emit(_avatars[_selected].id)
	queue_free()
