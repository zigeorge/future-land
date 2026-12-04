class_name Level
extends Node2D
## Base script for every map (farm, village, ...).
##
## Expected children:
##   Entities/Player     - the player instance (Entities should be y-sorted)
##   SpawnPoints/<Name>  - Marker2D nodes where the player can arrive

@export var music: AudioStream
@export var default_spawn: StringName = &"Default"
## Playable area in pixels; used for camera limits.
@export var bounds := Rect2i(0, 0, 640, 360)

## The farmhouse (Entities/HouseFarm) looks like the chosen character's home.
const HOUSES := {
	&"avatar_1": "res://assets/art/environment/hd/buildings/house_farmer.png",
	&"avatar_3": "res://assets/art/environment/hd/buildings/house_nova.png",
	&"avatar_4": "res://assets/art/environment/hd/buildings/house_pilot.png",
}


func _ready() -> void:
	SeasonLook.apply_to(self)
	if music:
		AudioManager.play_music(music)
	EventBus.avatar_changed.connect(_show_home)
	_show_home(GameState.avatar_id)


func place_player(spawn_point: StringName = &"") -> void:
	var player := get_node_or_null("Entities/Player") as Player
	if player == null:
		push_error("Level %s has no Entities/Player node" % name)
		return
	player.set_camera_limits(bounds)
	var marker_name := spawn_point if spawn_point != &"" else default_spawn
	var marker := get_node_or_null(NodePath("SpawnPoints/" + marker_name)) as Marker2D
	if marker:
		player.teleport(marker.global_position)
	else:
		push_warning("Level %s has no spawn point '%s'" % [name, marker_name])


func _show_home(avatar_id: StringName) -> void:
	var house := get_node_or_null("Entities/HouseFarm") as Prop
	if house and HOUSES.has(avatar_id):
		house.set_texture(load(HOUSES[avatar_id]))
