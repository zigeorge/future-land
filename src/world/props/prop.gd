class_name Prop
extends StaticBody2D
## A placed object: tree, building, fence... The sprite's bottom edge sits on
## the node's position and the collision only covers the base, so the player
## can walk behind the top. Put props under a level's Entities node (y-sorted).

## Size in the world (16 units per tile). The texture may be drawn at any
## multiple of this (HD art: 8x) and is scaled to fit. Zero = the texture's
## own size (1x pixel art).
@export var world_size := Vector2.ZERO
## Optional: one texture per season (Spring, Summer, Autumn, Winter).
@export var seasonal_textures: Array[Texture2D] = []
## Optional: pictures shown one after another (moving water...).
@export var frames: Array[Texture2D] = []
@export var frames_per_second := 6.0

var _frame_time := 0.0

@onready var sprite: Sprite2D = $Sprite2D


func _ready() -> void:
	if seasonal_textures.size() == TimeManager.SEASON_NAMES.size():
		_apply_season(TimeManager.season)
		EventBus.day_started.connect(func(_d: int, season: int, _y: int) -> void: _apply_season(season))
	_fit()
	set_process(not frames.is_empty())


func _process(delta: float) -> void:
	_frame_time += delta
	var texture := frames[int(_frame_time * frames_per_second) % frames.size()]
	if sprite.texture != texture:
		sprite.texture = texture


## Shows another picture at the same height (the width follows its shape).
func set_texture(texture: Texture2D) -> void:
	if world_size != Vector2.ZERO:
		world_size.x = world_size.y * texture.get_width() / texture.get_height()
	sprite.texture = texture
	_fit()


func _apply_season(season: int) -> void:
	sprite.texture = seasonal_textures[season]
	_fit()


func _fit() -> void:
	if sprite.texture:
		var pixels := sprite.texture.get_size()
		Art.fit_sprite(sprite, pixels, world_size if world_size != Vector2.ZERO else pixels)
