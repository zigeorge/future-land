extends Control
## Always-visible game UI: date, clock, money, story deadline and buy-back
## goal (once the story has revealed them), energy, hotbar, messages.
## Restyle freely in hud.tscn; the script only needs the %UniqueName nodes.

const MESSAGE_SECONDS := 2.0
## The theme's pixel font draws 5 like an S (500 reads as 800), so the
## numbers that matter use a font with a clear 5.
const NUMBER_FONT := preload("res://assets/fonts/Silkscreen-Regular.ttf")

var _slots: Array[ItemSlot] = []
var _message_tween: Tween
var _message_msec := -100000
const STACK_MSEC := 400
## The mouse wheel picks the hotbar item (GitHub #34). A mouse notch is one
## event (factor 1, or about 3 in a browser) and moves one slot. A trackpad,
## or a smooth-scrolling wheel, sends many small events (factor well under 1):
## they add up, and every WHEEL_SWIPE of scrolling moves one slot, so a swipe
## doesn't race across the bar.
const WHEEL_SWIPE := 2.0
## Least time between moves: notches (a fast spin still counts each one) and
## trackpad swipes.
const WHEEL_NOTCH_GAP_MSEC := 60
const WHEEL_SWIPE_GAP_MSEC := 150
## Scrolling left over from a slow swipe is forgotten after this long.
const WHEEL_FORGET_MSEC := 300
var _wheel_amount := 0.0
var _wheel_msec := -100000
var _wheel_moved_msec := -100000

@onready var date_label: Label = %DateLabel
@onready var clock_label: Label = %ClockLabel
@onready var money_label: Label = %MoneyLabel
@onready var deadline_label: Label = %DeadlineLabel
@onready var goal_label: Label = %GoalLabel
@onready var objective_panel: PanelContainer = %GoalPanel
@onready var objective_label: Label = %GoalLabel2
@onready var energy_bar: EnergyBar = %EnergyBar
@onready var hotbar: HBoxContainer = %Hotbar
@onready var message_label: Label = %MessageLabel


func _ready() -> void:
	for label: Label in [clock_label, money_label, deadline_label, goal_label]:
		label.add_theme_font_override(&"font", NUMBER_FONT)
	_build_hotbar()
	message_label.modulate.a = 0.0
	EventBus.time_ticked.connect(func(_d: int, _h: int, _m: int) -> void: _update_time())
	EventBus.day_started.connect(func(_d: int, _s: int, _y: int) -> void: _update_time())
	EventBus.money_changed.connect(_update_money)
	EventBus.energy_changed.connect(_update_energy)
	EventBus.inventory_changed.connect(_update_hotbar)
	EventBus.hotbar_selection_changed.connect(func(_i: int) -> void: _update_hotbar())
	EventBus.notification_requested.connect(show_message)
	EventBus.story_flag_changed.connect(func(_f: StringName, _v: Variant) -> void: _update_story())
	EventBus.avatar_changed.connect(func(_id: StringName) -> void: _update_story())
	EventBus.game_loaded.connect(_refresh_all)
	_refresh_all()


func _unhandled_input(event: InputEvent) -> void:
	var slot := GameState.selected_hotbar_slot
	_change_hotbar_slot(event)
	if GameState.selected_hotbar_slot != slot:
		AudioManager.play_ui(&"select")


func _change_hotbar_slot(event: InputEvent) -> void:
	if event.is_action_pressed("hotbar_next") or event.is_action_pressed("hotbar_prev"):
		var step := 1 if event.is_action_pressed("hotbar_next") else -1
		if event is InputEventMouseButton:
			step = _wheel_step(step, (event as InputEventMouseButton).factor)
		GameState.selected_hotbar_slot += step
	elif event is InputEventKey and event.pressed and not event.echo:
		var key: Key = event.physical_keycode
		if key >= KEY_1 and key < KEY_1 + GameState.HOTBAR_SIZE:
			GameState.selected_hotbar_slot = key - KEY_1


## How many slots one wheel event moves: -1, 0 or 1.
func _wheel_step(direction: int, factor: float) -> int:
	var now := Time.get_ticks_msec()
	var notch := factor <= 0.0 or factor >= 0.999
	if now - _wheel_msec > WHEEL_FORGET_MSEC or signf(_wheel_amount) != float(direction):
		_wheel_amount = 0.0
	_wheel_msec = now
	_wheel_amount += direction * (WHEEL_SWIPE if notch else factor)
	var gap := WHEEL_NOTCH_GAP_MSEC if notch else WHEEL_SWIPE_GAP_MSEC
	if absf(_wheel_amount) < WHEEL_SWIPE - 0.001 or now - _wheel_moved_msec < gap:
		return 0
	_wheel_amount = 0.0
	_wheel_moved_msec = now
	return direction


## Messages that come together (the morning's rain, withered crops, hungry
## animals...) are shown together, one per line.
func show_message(text: String) -> void:
	var now := Time.get_ticks_msec()
	var lines := message_label.text.split("\n")
	var together := now - _message_msec < STACK_MSEC and message_label.text != ""
	if not together:
		message_label.text = text
	elif text not in lines and lines.size() < 3:
		message_label.text += "\n" + text
	_message_msec = now
	if _message_tween:
		_message_tween.kill()
	_message_tween = create_tween()
	_message_tween.tween_property(message_label, "modulate:a", 1.0, 0.15)
	_message_tween.tween_interval(MESSAGE_SECONDS)
	_message_tween.tween_property(message_label, "modulate:a", 0.0, 0.4)


func _refresh_all() -> void:
	_update_time()
	_update_story()
	_update_money(GameState.money)
	_update_energy(GameState.energy, GameState.MAX_ENERGY)
	_update_hotbar()


func _update_time() -> void:
	date_label.text = TimeManager.get_date_text()
	clock_label.text = TimeManager.get_clock_text()
	deadline_label.text = "%d days left" % GameState.get_days_remaining()


func _update_story() -> void:
	var ended := GameState.has_story_flag(&"ending_complete")
	deadline_label.visible = GameState.has_story_flag(&"main_quest_started") and not ended
	deadline_label.text = "%d days left" % GameState.get_days_remaining()
	goal_label.visible = GameState.has_story_flag(&"buyback_goal_unlocked") and not ended
	goal_label.text = "Buy back: %s g" % GameState.format_money(GameState.buyback_price())
	var objective := Objectives.current_text()
	objective_panel.visible = objective != ""
	objective_label.text = "Goal: " + objective
	if Objectives.current().get("done_flag", "") == "land_repurchase_paid":
		objective_label.text += " (you have %s g)" % GameState.format_money(GameState.money)


func _update_money(amount: int) -> void:
	# The buyback price can change too (saucer joyrides).
	_update_story()
	money_label.text = "%s g" % GameState.format_money(amount)


func _update_energy(current: int, maximum: int) -> void:
	energy_bar.ratio = float(current) / maximum


func _build_hotbar() -> void:
	for i in GameState.HOTBAR_SIZE:
		var slot := ItemSlot.new()
		# Clicking a slot selects that tool (and doesn't use the old one).
		slot.interactive = true
		slot.pressed.connect(_select_slot.bind(i))
		hotbar.add_child(slot)
		_slots.append(slot)


func _select_slot(index: int) -> void:
	if GameState.selected_hotbar_slot != index:
		GameState.selected_hotbar_slot = index
		AudioManager.play_ui(&"select")


func _update_hotbar() -> void:
	for i in _slots.size():
		_slots[i].show_item(GameState.inventory.get_item_at(i), GameState.inventory.slots[i].count)
		_slots[i].set_selected(i == GameState.selected_hotbar_slot)
