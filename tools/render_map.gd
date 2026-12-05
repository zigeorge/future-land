extends Node
## Renders the world map picture for the M-key map (without people):
##
##   godot --path . res://tools/render_map.tscn
##
## Run it again after changing the map. Needs a window (not --headless).

const WORLD := "res://src/world/world.tscn"
const OUT := "res://assets/art/map/world_map.png"
const WIDTH := 1200


func _ready() -> void:
	GameState.new_game()
	var vp := SubViewport.new()
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var level := (load(WORLD) as PackedScene).instantiate() as Level
	vp.size = level.bounds.size
	vp.add_child(level)
	level.place_player()
	for node in level.find_children("*", "CharacterBody2D", true, false):
		(node as CanvasItem).visible = false  # the player and the people
	var camera := Camera2D.new()
	camera.anchor_mode = Camera2D.ANCHOR_MODE_FIXED_TOP_LEFT
	level.add_child(camera)
	camera.make_current()
	for i in 30:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := vp.get_texture().get_image()
	image.resize(WIDTH, WIDTH * image.get_height() / image.get_width(), Image.INTERPOLATE_LANCZOS)
	image.save_png(ProjectSettings.globalize_path(OUT))
	print("render_map: ", OUT)
	get_tree().quit()
