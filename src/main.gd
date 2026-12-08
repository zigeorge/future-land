extends Node
## Root scene. Owns the persistent UI, swaps levels inside $World, and runs
## the game flow: title screen -> new game (look + name) or continue, and
## the pause menu (Esc) with save / load.

const FADE_SECONDS := 0.3
const AVATAR_SELECT_SCENE := preload("res://src/ui/avatar_select/avatar_select.tscn")
const MENU_SCENE := preload("res://src/ui/menus/game_menu.tscn")
const BACKPACK_SCENE := preload("res://src/ui/inventory/backpack.tscn")
const SHOP_SCENE := preload("res://src/ui/shop/shop.tscn")
const DEMO_DIR := "res://data/demo_saves/"

@export_file("*.tscn") var start_level := "res://src/world/world.tscn"

var _level: Level
var _level_path := ""
var _transitioning := false
var _menu: GameMenu
## F6 / F7 test shortcuts: on in debug builds, and on the web page when the
## address ends in ?debug=1 (for testers; normal players never see them).
var _debug_keys := false

@onready var world: Node2D = $World
@onready var fade: ColorRect = $Transition/Fade


func _ready() -> void:
	_debug_keys = debug_keys_enabled()
	Leaderboard.set_test_mode(_debug_keys)
	EventBus.level_change_requested.connect(change_level)
	EventBus.shop_requested.connect(open_shop)
	EventBus.ending_requested.connect(_show_ending)
	EventBus.end_day_requested.connect(_end_day)
	EventBus.day_started.connect(func(_d: int, _s: int, _y: int) -> void: _check_deadline())
	EventBus.day_started.connect(func(_d: int, _s: int, _y: int) -> void: Trees.refresh(_level))
	EventBus.game_loaded.connect(func() -> void: Trees.refresh(_level))
	SaveManager.register("world", self)
	add_child(Daylight.new())
	add_child(Weather.new())
	_load_level(start_level, &"")
	_show_title()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and _can_open_pause_menu():
		_show_pause_menu()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("toggle_map") and _can_pause():
		open_map()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("toggle_journal") and _can_pause():
		open_journal()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("toggle_inventory") and _can_pause():
		open_backpack()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("quick_save") and _can_pause():
		# F5 or Ctrl+S, only while playing (not on the title screen or in a menu).
		_save()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("quick_load") and _can_pause():
		_load()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("debug_next_day") and _debug_keys:
		TimeManager.start_next_day()
		EventBus.notification_requested.emit("[debug] %s" % TimeManager.get_date_text())
	elif event.is_action_pressed("debug_end_year") and _debug_keys:
		# Jump to the last day of the story year (sleep once more to reach the deadline).
		# As after a played year: the story visits have happened.
		for flag in [&"main_quest_started", &"village_introduction_complete", &"merchant_introduction_complete", &"inventor_deal_accepted"]:
			GameState.set_story_flag(flag)
		TimeManager.day_of_year = GameState.DEADLINE_DAYS
		TimeManager.reset_clock()
		EventBus.notification_requested.emit("[debug] Last day of the year. Sleep to reach the deadline.")


static func debug_keys_enabled() -> bool:
	if OS.is_debug_build():
		return true
	if OS.has_feature("web"):
		var flag: Variant = JavaScriptBridge.eval("new URLSearchParams(window.location.search).get('debug')", true)
		return str(flag) == "1"
	return false


# --- Title screen and pause menu ---------------------------------------------

func _show_title() -> void:
	_close_menu()
	AudioManager.play_title()
	_menu = _open_menu("Future Land", true)
	_menu.add_option(&"continue", "Continue", SaveManager.has_save())
	_menu.add_option(&"new", "New Game")
	_menu.add_option(&"online_load", "Load Online")
	_menu.add_option(&"settings", "Settings")
	_menu.add_option(&"leaderboard", "Leaderboard")
	_menu.add_option(&"feedback", "Send Feedback")
	_menu.add_option(&"credits", "Credits")
	# Test mode only, and not while Godot records a video (the demo video).
	if _debug_keys and not OS.has_feature("movie") and not demo_profiles().is_empty():
		_menu.add_option(&"demo", "Demo Profiles")
	if can_exit():
		_menu.add_option(&"exit", "Exit Game")
	match await _choose():
		&"exit":
			get_tree().quit()
		&"demo":
			_choose_demo()
		&"continue":
			_close_menu()
			_load()
		&"new":
			_close_menu()
			_new_game()
		&"online_load":
			_load_online()


func _show_pause_menu() -> void:
	_menu = _open_menu("Paused", false)
	_menu.cancel_id = &"resume"  # Esc closes it again
	_menu.add_option(&"resume", "Resume")
	_menu.add_option(&"save", "Save Game")
	_menu.add_option(&"online_save", "Save Online")
	_menu.add_option(&"load", "Load Game", SaveManager.has_save())
	_menu.add_option(&"profile", "Profile")
	_menu.add_option(&"quests", "Quests")
	_menu.add_option(&"settings", "Settings")
	_menu.add_option(&"leaderboard", "Leaderboard")
	_menu.add_option(&"feedback", "Send Feedback")
	_menu.add_option(&"title", "Quit to Title")
	if can_exit():
		_menu.add_option(&"exit", "Exit Game")
	match await _choose():
		&"resume":
			_close_menu()
		&"save":
			_close_menu()
			_save()
		&"load":
			_close_menu()
			_load()
		&"title":
			Leaderboard.send_pending()
			_show_title()
		&"exit":
			_confirm_exit()


## Load Online from the title screen: download a farm, then play it.
func _load_online() -> void:
	var screen := OnlineSaveMenu.new()
	screen.loading = true
	_menu.hide()
	$UI.add_child(screen)
	await screen.closed
	if screen.loaded:
		_close_menu()
		_load()
	else:
		_show_title()


## The demo saves (tools/make_demo_saves.gd), by completion: 25, 50, 80, 95.
static func demo_profiles() -> Array[String]:
	var found: Array[String] = []
	for percent in [25, 50, 80, 95]:
		var path := DEMO_DIR + "demo_%d.json" % percent
		if FileAccess.file_exists(path):
			found.append(path)
	return found


## Title screen, test mode: play one of the demo profiles (never saved).
func _choose_demo() -> void:
	_close_menu()
	_menu = _open_menu("Demo Profiles", false, "Saved games at 25, 50, 80 and 95%. Playing one never saves.")
	_menu.cancel_id = &"back"
	var labels := {"25": "25%  Spring", "50": "50%  Summer", "80": "80%  Autumn", "95": "95%  Winter"}
	for path in demo_profiles():
		var percent := path.get_file().get_basename().trim_prefix("demo_")
		_menu.add_option(StringName(path), labels.get(percent, percent + "%"))
	_menu.add_option(&"back", "Back")
	var choice := await _choose()
	if choice == &"back" or choice == &"":
		_show_title()
		return
	_close_menu()
	SaveManager.demo = true
	var loaded := SaveManager.load_file(String(choice))
	AudioManager.play_season(TimeManager.season)
	EventBus.notification_requested.emit("Demo profile loaded (not saved)" if loaded else "Couldn't load the demo profile")


## Exit from a game in progress: offer to save first.
func _confirm_exit() -> void:
	_close_menu()
	_menu = _open_menu("Exit the game?", false, "Anything since your last save will be lost unless you save now.")
	_menu.add_option(&"save_exit", "Save and Exit")
	_menu.add_option(&"exit", "Exit without saving")
	_menu.add_option(&"cancel", "Cancel")
	_menu.cancel_id = &"cancel"
	match await _choose():
		&"save_exit":
			SaveManager.save_game()
			get_tree().quit()
		&"exit":
			get_tree().quit()
		_:
			_close_menu()
			_show_pause_menu()


## A browser tab can't be closed by the game, so the web version has no Exit.
static func can_exit() -> bool:
	return not OS.has_feature("web")


## Waits for a choice in the open menu; Settings, the leaderboard, the
## feedback screen and the profile open over it and return to it.
func _choose() -> StringName:
	while true:
		_menu.focus_first()
		var id: StringName = await _menu.chosen
		var screens := {&"settings": SettingsMenu, &"leaderboard": LeaderboardMenu, &"feedback": FeedbackMenu,
			&"profile": ProfileMenu, &"quests": QuestJournal, &"credits": CreditsScreen, &"online_save": OnlineSaveMenu}
		if id not in screens:
			return id
		var screen: Control = screens[id].new()
		_menu.hide()
		$UI.add_child(screen)
		await Signal(screen, &"closed")
		if id == &"credits":
			AudioManager.play_title()
		_menu.show()
	return &""


## Opens a shop (after its owner's greeting) and pauses the game until it is closed.
func open_shop(shop_id: StringName) -> void:
	var shop: Shop = SHOP_SCENE.instantiate()
	shop.shop_id = shop_id
	$UI.add_child(shop)
	get_tree().paused = true
	shop.closed.connect(func() -> void: get_tree().paused = false)


## Opens the backpack and pauses the game until it is closed.
## The whole world with the player's position (M); the game waits underneath.
## The side quest journal (J); the game waits underneath.
func open_journal() -> QuestJournal:
	var journal := QuestJournal.new()
	$UI.add_child(journal)
	get_tree().paused = true
	journal.closed.connect(func() -> void: get_tree().paused = false)
	return journal


func open_map() -> MapScreen:
	var map := MapScreen.new()
	var player := get_tree().get_first_node_in_group("player") as Node2D
	if player and _level:
		map.player_at = player.global_position / Vector2(_level.bounds.size)
	$UI.add_child(map)
	get_tree().paused = true
	map.closed.connect(func() -> void: get_tree().paused = false)
	return map


func open_backpack(shop_open := false, bin_open := false) -> Backpack:
	var backpack: Backpack = BACKPACK_SCENE.instantiate()
	backpack.shop_open = shop_open
	backpack.bin_open = bin_open
	$UI.add_child(backpack)
	get_tree().paused = true
	backpack.closed.connect(func() -> void: get_tree().paused = false)
	return backpack


func _open_menu(title: String, backdrop: bool, message := "") -> GameMenu:
	var menu: GameMenu = MENU_SCENE.instantiate()
	menu.title = title
	menu.message = message
	menu.show_backdrop_image = backdrop
	$UI.add_child(menu)
	get_tree().paused = true
	return menu


func _close_menu() -> void:
	if is_instance_valid(_menu):
		_menu.queue_free()
	_menu = null
	get_tree().paused = false


## Esc works during conversations and cutscenes too (they wait while paused).
func _can_open_pause_menu() -> bool:
	return _menu == null and not get_tree().paused and not _transitioning


func _can_pause() -> bool:
	var player := get_tree().get_first_node_in_group("player")
	var scripted: bool = player != null and player.get("scripted")
	return _menu == null and not get_tree().paused and not DialogueManager.is_active() and not _transitioning and not scripted


# --- Ending a day -------------------------------------------------------------

## Sleep: fade out, next morning, autosave, fade in.
func _end_day() -> void:
	if _transitioning:
		return
	_transitioning = true
	TimeManager.paused = true
	AudioManager.play_effect(&"door")
	await _fade_to(1.0)
	if not GameState.has_story_flag(&"first_sleep"):
		GameState.set_story_flag(&"first_sleep")
	TimeManager.start_next_day()
	SaveManager.save_game()
	await get_tree().create_timer(0.4).timeout
	await _fade_to(0.0)
	TimeManager.paused = false
	_transitioning = false
	var morning := "Good morning! %s" % TimeManager.get_date_text()
	if GameState.last_shipping_income > 0:
		AudioManager.play_effect(&"coins")
		morning += "  The shipping bin earned %s g." % GameState.format_money(GameState.last_shipping_income)
	if GameState.last_withered_message != "":
		morning += "  " + GameState.last_withered_message
	EventBus.notification_requested.emit(morning)


# --- Year end -----------------------------------------------------------------

## The morning after the last day: the official comes for the decision. Also
## checked on loading, so quitting and continuing can't dodge it.
func _check_deadline() -> void:
	if not GameState.is_deadline_reached():
		return
	await get_tree().create_timer(1.0).timeout
	# Wait for any conversation already running (e.g. an NPC greeting).
	while DialogueManager.is_active():
		await EventBus.dialogue_finished
		await get_tree().process_frame
	if not GameState.is_deadline_reached():
		return
	var can_pay := GameState.money >= GameState.buyback_price() or GameState.has_story_flag(&"land_repurchase_paid")
	DialogueManager.start(&"year_end_resolution_farm_saved" if can_pay else &"year_end_resolution_demolition")


func _show_ending(kind: String) -> void:
	var saved := kind == "saved"
	if not saved:
		# Game over: the save goes first, so closing the game now can't dodge it.
		SaveManager.delete_save()
		# Demolition: the screen fades to red as the robots move in.
		fade.color = Color(0.35, 0.02, 0.02)
		EventBus.notification_requested.emit("The demolition robots move in...")
		await _fade_to(1.0)
		await get_tree().create_timer(1.5).timeout
	_close_menu()
	fade.modulate.a = 0.0
	fade.color = Color.BLACK
	# The credits roll first (Esc skips them).
	var credits := CreditsScreen.new()
	credits.ending = "saved" if saved else "demolished"
	$UI.add_child(credits)
	await credits.closed
	_menu = _open_menu("The Farm Endures" if saved else "The Farm Is Demolished", false,
		"You raised the money and bought back your land. A year ago this was just a place to live; now it's home." if saved
		else "You couldn't raise %s g in time. The city cleared the land, and your family's farm is gone. You'll have to start over from the first day." % GameState.format_money(GameState.buyback_price()))
	if saved:
		_menu.add_option(&"continue", "Keep farming")
	else:
		_menu.add_option(&"start_over", "Start Over")
	_menu.add_option(&"title", "Title screen")
	_menu.focus_first()
	if not saved:
		(_menu.get_node("Dim") as ColorRect).color = Color(0.3, 0.02, 0.02, 0.92)
	var choice: StringName = await _menu.chosen
	if saved:
		SaveManager.save_game()
	if choice == &"continue":
		_close_menu()
		AudioManager.play_season()
	elif choice == &"start_over":
		_close_menu()
		_new_game()
	else:
		_show_title()


# --- New game, save, load ----------------------------------------------------

func _new_game() -> void:
	SaveManager.demo = false
	GameState.new_game()
	TimeManager.reset()
	AudioManager.play_season(TimeManager.season)
	_load_level(start_level, &"")
	var screen := AVATAR_SELECT_SCENE.instantiate()
	$UI.add_child(screen)
	get_tree().paused = true
	var chosen := [false, false]  # [chosen a look, went back]
	screen.avatar_chosen.connect(func(_id: StringName) -> void: chosen[0] = true)
	screen.cancelled.connect(func() -> void: chosen[1] = true)
	while not chosen[0] and not chosen[1]:
		await get_tree().process_frame
	if chosen[1]:
		_show_title()  # back out of the creator: the title again (paused, as it was)
		return
	get_tree().paused = false
	if _debug_keys and OS.has_feature("web"):
		EventBus.notification_requested.emit("Test mode: F6 = next day, F7 = last day of the year")
	await get_tree().create_timer(0.4).timeout
	DialogueManager.start(&"opening")


func _save() -> void:
	if SaveManager.save_game():
		EventBus.notification_requested.emit("Game saved")


func _load() -> void:
	var loaded := SaveManager.load_game()
	AudioManager.play_season(TimeManager.season)
	EventBus.notification_requested.emit("Game loaded" if loaded else "No save file")
	if loaded:
		_check_deadline()


## Saved with the game: the current map and where the player stands.
func get_save_data() -> Dictionary:
	var player := get_tree().get_first_node_in_group("player") as Node2D
	var position := player.global_position if player else Vector2.ZERO
	return {"level": _level_path, "x": position.x, "y": position.y}


func load_save_data(data: Dictionary) -> void:
	var path := str(data.get("level", start_level))
	var same_map := ResourceLoader.exists(path)
	if not same_map:
		path = start_level  # a save from before the maps were joined: start at home
	_load_level(path, &"")
	var player := get_tree().get_first_node_in_group("player") as Player
	if player and data.has("x") and same_map:
		player.teleport(Vector2(float(data["x"]), float(data["y"])))


# --- Levels ----------------------------------------------------------------

func change_level(level_path: String, spawn_point: StringName = &"") -> void:
	if _transitioning:
		return
	_transitioning = true
	TimeManager.paused = true
	await _fade_to(1.0)
	_load_level(level_path, spawn_point)
	await _fade_to(0.0)
	TimeManager.paused = false
	_transitioning = false


func _load_level(level_path: String, spawn_point: StringName) -> void:
	if _level:
		world.remove_child(_level)
		_level.queue_free()
	var scene := load(level_path) as PackedScene
	if scene == null:
		push_error("Could not load level: %s" % level_path)
		return
	_level = scene.instantiate() as Level
	_level_path = level_path
	world.add_child(_level)
	_level.place_player(spawn_point)
	Trees.refresh(_level)


## Cutscenes: a quick fade out and back in with the player moved to `point`,
## facing `facing` (a story visitor calls the player to the farmhouse).
func fade_player_to(point: Vector2, facing: Vector2) -> void:
	var player := get_tree().get_first_node_in_group("player") as Player
	if player == null:
		return
	_transitioning = true
	TimeManager.paused = true
	await _fade_to(1.0)
	player.teleport(point)
	player.face_towards(point + facing)
	await get_tree().create_timer(0.25).timeout
	await _fade_to(0.0)
	TimeManager.paused = false
	_transitioning = false


func _fade_to(alpha: float) -> void:
	var tween := create_tween()
	tween.tween_property(fade, "modulate:a", alpha, FADE_SECONDS)
	await tween.finished
