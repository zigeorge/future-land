extends Node
## Music and sound-effect playback on the Music / SFX buses.
##
## Usage: AudioManager.play_music(preload("res://assets/audio/music/farm.ogg"))
##        AudioManager.play_sfx(preload("res://assets/audio/sfx/hoe.wav"))
##        AudioManager.play_ui(&"pickup"), AudioManager.play_tool(item)
##
## Every button in the game clicks when pressed and ticks when it gets focus
## or the mouse; nothing else is needed for new menus.

const MUSIC_BUS := &"Music"
const SFX_BUS := &"SFX"
## Footsteps: quieter than other sounds, with their click softened by a
## low-pass filter (default_bus_layout.tres). It feeds the SFX bus, so the
## sound-effects volume setting covers it.
const STEPS_BUS := &"Steps"
## Each step is a little louder or softer and higher or lower than the last,
## so walking doesn't sound like a hammer keeping time.
const STEP_VOLUME_SPREAD_DB := 2.5
const STEP_PITCH_SPREAD := 0.12
const SFX_VOICES := 8
const SILENT_DB := -40.0

var _music: AudioStreamPlayer
var _sfx_players: Array[AudioStreamPlayer] = []
var _next_sfx := 0
var _steps: AudioStreamPlayer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_music = AudioStreamPlayer.new()
	_music.bus = MUSIC_BUS
	add_child(_music)
	_music.finished.connect(_on_track_finished)
	EventBus.day_started.connect(func(_d: int, season: int, _y: int) -> void: play_season(season))
	EventBus.time_ticked.connect(func(_d: int, _h: int, _m: int) -> void:
		_update_music()
		_update_ambience())
	EventBus.weather_changed.connect(func(_kind: int) -> void:
		_update_music()
		_update_ambience())
	_ambience = AudioStreamPlayer.new()
	_ambience.bus = SFX_BUS
	add_child(_ambience)
	for i in SFX_VOICES:
		var player := AudioStreamPlayer.new()
		player.bus = SFX_BUS
		add_child(player)
		_sfx_players.append(player)
	_steps = AudioStreamPlayer.new()
	_steps.bus = STEPS_BUS
	add_child(_steps)
	get_tree().node_added.connect(_on_node_added)


const MUSIC_LIST_PATH := "res://data/music.json"
## Music volume (dB) on the Music bus; quiet enough to talk over.
const MUSIC_DB := -8.0
const SEASON_KEYS := ["spring", "summer", "autumn", "winter"]
## From this hour the music calms down for the evening.
const EVENING_HOUR := 18

var _tracks: Array[AudioStream] = []
var _track_index := 0
var _playlist_key := ""  # "title" or "<season>/<mood>": what is playing now
var _in_game := false    # false on the title screen: the clock and weather don't change the music


## Title screen music (data/music.json "title").
func play_title() -> void:
	_in_game = false
	_set_ambience(null)
	_play_list("title", _music_data().get("title", []))


## In-game music for a season: data/music.json lists, per season, tracks for
## the day, calm ones for the evening and rainy or snowy days, and storm
## music for summer rain. Called on new game, load and each morning; the
## clock and the weather switch between them during the day.
func play_season(_season: int = -1) -> void:
	_in_game = true
	_update_music()
	_update_ambience()


## "day", "calm" or "storm" for now.
static func mood_for(hour: int, weather: int, season: int, has_storm: bool) -> String:
	var wet := weather in [Weather.Kind.RAIN, Weather.Kind.SNOW]
	if weather == Weather.Kind.RAIN and season == 1 and has_storm:
		return "storm"
	if wet or hour >= EVENING_HOUR or hour < 6:
		return "calm"
	return "day"


func _update_music() -> void:
	if not _in_game:
		return
	var entry: Variant = _music_data().get("seasons", {}).get(SEASON_KEYS[TimeManager.season], {})
	# Old format: one list per season.
	var lists: Dictionary = {"day": entry} if entry is Array else entry
	var mood := mood_for(TimeManager.get_hour(), Weather.current, TimeManager.season, not lists.get("storm", []).is_empty())
	var paths: Array = lists.get(mood, [])
	if paths.is_empty():
		paths = lists.get("day", [])
	_play_list("%s/%s" % [SEASON_KEYS[TimeManager.season], mood], paths)


func _play_list(key: String, paths: Array) -> void:
	if key == _playlist_key and _music.playing:
		return
	_playlist_key = key
	_tracks.clear()
	_track_index = 0
	for path: String in paths:
		var stream := load(path) as AudioStream
		if stream:
			_tracks.append(stream)
	if _tracks.is_empty():
		stop_music()
	else:
		play_music(_tracks[0], 2.0)


var _music_list := {}


func _music_data() -> Dictionary:
	if _music_list.is_empty():
		var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(MUSIC_LIST_PATH))
		_music_list = data if data is Dictionary else {}
	return _music_list


func _on_track_finished() -> void:
	if _tracks.is_empty():
		return
	_track_index = (_track_index + 1) % _tracks.size()
	_music.stream = _tracks[_track_index]
	_music.play()


func play_music(stream: AudioStream, fade_time := 1.0) -> void:
	if stream == null or (_music.stream == stream and _music.playing):
		return
	if _music.playing:
		await _fade_music(SILENT_DB, fade_time * 0.5)
	_music.stream = stream
	_music.volume_db = SILENT_DB
	_music.play()
	await _fade_music(MUSIC_DB, fade_time * 0.5)


func stop_music(fade_time := 1.0) -> void:
	await _fade_music(SILENT_DB, fade_time)
	_music.stop()


## Plays a one-shot sound. pitch_variation adds slight randomness (e.g. 0.1).
func play_sfx(stream: AudioStream, pitch_variation := 0.0) -> void:
	if stream == null:
		return
	var player := _sfx_players[_next_sfx]
	_next_sfx = (_next_sfx + 1) % SFX_VOICES
	player.stream = stream
	player.pitch_scale = 1.0 + randf_range(-pitch_variation, pitch_variation)
	player.play()


const UI_SOUND_DIR := "res://assets/audio/sfx/ui/%s.wav"
## Tool sounds are found by item id, like item icons: sfx/tools/<id>.wav.
const TOOL_SOUND_DIR := "res://assets/audio/sfx/tools/%s.wav"
## Ignore focus ticks this soon after another UI sound (menus focus their first button when they open).
const UI_GAP_MSEC := 120

var _sounds: Dictionary = {}  # path -> AudioStream (null if the file doesn't exist)
var _last_ui_msec := -UI_GAP_MSEC


## Interface sounds: click, hover, select, confirm, cancel, error, pickup.
func play_ui(sound_name: StringName) -> void:
	_last_ui_msec = Time.get_ticks_msec()
	play_sfx(_sound(UI_SOUND_DIR % sound_name))


## The sound of using a tool (silent for items without one). A tool can have
## several recordings (axe.wav, axe_2.wav ...): one is picked at random.
## `sound` plays sfx/tools/<sound>.wav instead (e.g. &"stone" for the axe on a stone).
func play_tool(item: ItemData, sound: StringName = &"") -> void:
	if item == null:
		return
	if sound != &"":
		play_sfx(_sound(TOOL_SOUND_DIR % sound), 0.06)
		return
	var takes: Array[AudioStream] = []
	for take in ["%s" % item.id, "%s_2" % item.id, "%s_3" % item.id]:
		var stream := _sound(TOOL_SOUND_DIR % take)
		if stream:
			takes.append(stream)
	if not takes.is_empty():
		play_sfx(takes.pick_random(), 0.06)


const EFFECT_DIR := "res://assets/audio/sfx/effects/%s.wav"

## Game sounds that aren't tools or menus: coin, coins, splash, reel, door,
## knock, lock, step_<ground>.
func play_effect(sound_name: StringName, pitch_variation := 0.05) -> void:
	play_sfx(_sound(EFFECT_DIR % sound_name), pitch_variation)


## A footstep: sfx/effects/step_<ground>.wav on the Steps bus.
func play_step(ground: StringName) -> void:
	var stream := _sound(EFFECT_DIR % ("step_%s" % ground))
	if stream == null:
		return
	_steps.stream = stream
	_steps.volume_db = randf_range(-STEP_VOLUME_SPREAD_DB, 0.0)
	_steps.pitch_scale = 1.0 + randf_range(-STEP_PITCH_SPREAD, STEP_PITCH_SPREAD * 0.5)
	_steps.play()


# --- Background sounds ---------------------------------------------------------

const AMBIENCE_DIR := "res://assets/audio/sfx/ambience/%s.ogg"
const AMBIENCE_DB := -6.0

var _ambience: AudioStreamPlayer
var _frog_wait := 5.0


## Wind on windy, snowy and leafy days; crickets on clear summer days; frogs
## croak now and then on spring and summer nights.
func _update_ambience() -> void:
	if not _in_game:
		return
	var hour := TimeManager.get_hour()
	var sound := ""
	if Weather.current in [Weather.Kind.WIND, Weather.Kind.SNOW, Weather.Kind.LEAVES]:
		sound = "wind"
	elif TimeManager.season == 1 and Weather.current == Weather.Kind.CLEAR and hour >= 9 and hour < 19:
		sound = "crickets"
	_set_ambience(_loop(sound) if sound != "" else null)


func _set_ambience(stream: AudioStream) -> void:
	if stream == _ambience.stream and (_ambience.playing or stream == null):
		return
	_ambience.stop()
	_ambience.stream = stream
	if stream:
		_ambience.volume_db = AMBIENCE_DB
		_ambience.play()


func _loop(sound: String) -> AudioStream:
	var stream := _sound(AMBIENCE_DIR % sound) as AudioStreamOggVorbis
	if stream:
		stream.loop = true
	return stream


func _process(delta: float) -> void:
	if not _in_game or get_tree().paused:
		return
	var hour := TimeManager.get_hour()
	var night := hour >= 20 or hour < 5
	if night and TimeManager.season <= 1 and Weather.current != Weather.Kind.SNOW:
		_frog_wait -= delta
		if _frog_wait <= 0.0:
			_frog_wait = randf_range(4.0, 10.0)
			play_sfx(_sound(AMBIENCE_DIR % "frogs"), 0.12)


func _sound(path: String) -> AudioStream:
	if not _sounds.has(path):
		_sounds[path] = load(path) if ResourceLoader.exists(path) else null
	return _sounds[path]


func _on_node_added(node: Node) -> void:
	var button := node as BaseButton
	if button == null:
		return
	button.pressed.connect(func() -> void: play_ui(&"click"))
	button.mouse_entered.connect(_hover.bind(button))
	button.focus_entered.connect(_hover.bind(button))


func _hover(button: BaseButton) -> void:
	if not button.disabled and Time.get_ticks_msec() - _last_ui_msec > UI_GAP_MSEC:
		play_ui(&"hover")


## volume is linear, 0.0 - 1.0 (for settings sliders).
func set_bus_volume(bus: StringName, volume: float) -> void:
	var index := AudioServer.get_bus_index(bus)
	if index >= 0:
		AudioServer.set_bus_volume_db(index, linear_to_db(clampf(volume, 0.0, 1.0)))


func _fade_music(target_db: float, duration: float) -> void:
	if duration <= 0.0:
		_music.volume_db = target_db
		return
	var tween := create_tween()
	tween.tween_property(_music, "volume_db", target_db, duration)
	await tween.finished
