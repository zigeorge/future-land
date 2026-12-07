class_name QuestMarkers
extends Node2D
## A bobbing "!" over Arthur and the village notice board while there's a
## new side quest, or one ready to hand in (see Quests). Drawn above
## everything in the world.

const CHECK_SECONDS := 0.5
const COLOR := Color("ffd23f")
const OUTLINE := Color(0.15, 0.08, 0.0)
## Height above the board's feet; over a person it floats this far above
## the top of their head (it covered Arthur's face when it was a set height).
const ABOVE := {"board": 56.0}
const OVER_HEAD := 7.5

var _targets: Array = []  # [Node2D, height]
var _wait := 0.0
var _clock := 0.0
var _tops := {}  # texture -> first opaque row


func _ready() -> void:
	z_index = 40
	EventBus.quests_changed.connect(func() -> void: _wait = 0.0)


func _process(delta: float) -> void:
	_clock += delta
	_wait -= delta
	if _wait <= 0.0:
		_wait = CHECK_SECONDS
		_find_targets()
	if not _targets.is_empty() or get_meta("drawn", false):
		set_meta("drawn", not _targets.is_empty())
		queue_redraw()


func _find_targets() -> void:
	_targets.clear()
	if not GameState.has_story_flag(&"village_introduction_complete") or not Quests.news_for_chief():
		return
	var entities := get_parent().get_node_or_null("Entities")
	if entities == null:
		return
	var board := entities.get_node_or_null("NoticeBoard") as Node2D
	if board and not Quests.with_status("available").is_empty():
		_targets.append([board, ABOVE["board"]])
	for person in entities.get_children():
		if person is NPC and person.npc_name == "Village Chief" and person.is_visible_in_tree():
			_targets.append([person, -1.0])


func _draw() -> void:
	var font := ThemeDB.fallback_font
	for target: Array in _targets:
		var node := target[0] as Node2D
		if not is_instance_valid(node):
			continue
		var top := node.global_position.y - float(target[1]) if float(target[1]) >= 0.0 else _head_top(node) - OVER_HEAD
		var at := to_local(Vector2(node.global_position.x, top)) + Vector2(0, sin(_clock * 4.0) * 1.5)
		draw_circle(at, 6.0, OUTLINE)
		draw_circle(at, 5.0, COLOR)
		draw_string(font, at + Vector2(-2.5, 4.0), "!", HORIZONTAL_ALIGNMENT_CENTER, 5.0, 11, OUTLINE)


## The world y of the top of a person's head, from the picture shown now.
func _head_top(person: Node2D) -> float:
	var sprite := person.get_node_or_null("Sprite") as AnimatedSprite2D
	if sprite == null or sprite.sprite_frames == null:
		return person.global_position.y - 44.0
	var texture := sprite.sprite_frames.get_frame_texture(sprite.animation, sprite.frame)
	if texture == null:
		return person.global_position.y - 44.0
	if not _tops.has(texture):
		var image := texture.get_image()
		_tops[texture] = image.get_used_rect().position.y if image else 0
	var size := texture.get_size()
	var row := float(_tops[texture]) - (size.y / 2.0 if sprite.centered else 0.0) + sprite.offset.y
	return sprite.to_global(Vector2(0, row)).y
