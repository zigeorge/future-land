class_name AvatarData
extends Resource
## A player look the player can pick before starting. One .tres per avatar in
## data/avatars/; the order on the selection screen is Registry.AVATAR_IDS.
##
## The sheet has 5 columns (idle, walk 1-4) x 4 rows of frames, feet on each
## frame's bottom row. Any resolution works: 80x128 (16x32 frames) for pixel
## art, 640x1024 (128x256 frames) for HD art; see Art.
## If a sheet only has one side-facing row, point both left and right at it
## and mirror one of them.

const COLUMNS := 5
const ROWS := 4
## Size of a character in the world, whatever the sheet's resolution.
const WORLD_FRAME_SIZE := Vector2(24, 48)
const DIRECTIONS: Array[String] = ["down", "up", "left", "right"]

## Must match the file name (data/avatars/<id>.tres).
@export var id: StringName
@export var display_name := ""
@export var sheet: Texture2D
@export_range(0, 3) var row_down := 0
@export_range(0, 3) var row_up := 1
@export_range(0, 3) var row_left := 2
@export_range(0, 3) var row_right := 3
@export var mirror_left := false
@export var mirror_right := false
@export var walk_fps := 8.0
## The current sheets' walk frames don't alternate feet, so the walk is
## rebuilt from them: front/back views alternate the step frame with its
## mirror image (the other foot), side views alternate the widest stride with
## the idle pose. Turn off for sheets with a real 4-frame walk cycle.
@export var auto_walk_cycle := true
## For sheets whose side-view walk frames all show the same stride (one foot
## always forward): walk sideways as stride, standing, stride, standing, so
## the legs visibly open and close instead of sliding.
@export var side_walk_with_passing := false


func get_row(direction: String) -> int:
	match direction:
		"up":
			return row_up
		"left":
			return row_left
		"right":
			return row_right
	return row_down


func is_mirrored(direction: String) -> bool:
	return (direction == "left" and mirror_left) or (direction == "right" and mirror_right)


## Portrait with the same file name as the sheet (assets/art/portraits/), or null.
func get_portrait() -> Texture2D:
	return Registry.get_portrait(sheet.resource_path.get_file().get_basename()) if sheet else null


## Drawn height of the standing frame of each row, per sheet (cached).
static var _row_heights: Dictionary = {}


## How much to enlarge the frames facing `direction` so the character is as
## tall as facing down: some sheets draw the side views shorter (Jack's by a
## tenth), so turning made them shrink.
static func height_scale(sheet: Texture2D, row: int, front_row := 0) -> float:
	if sheet == null:
		return 1.0
	var heights := _heights_of(sheet)
	if row >= heights.size() or heights[row] <= 0 or heights[front_row] <= 0:
		return 1.0
	return clampf(float(heights[front_row]) / heights[row], 1.0, 1.2)


static func _heights_of(sheet: Texture2D) -> Array:
	var key := sheet.resource_path if sheet.resource_path != "" else str(sheet.get_instance_id())
	if not _row_heights.has(key):
		var heights := []
		var image := sheet.get_image()
		if image and image.is_compressed():
			image.decompress()
		var size := Vector2i(sheet.get_size()) / Vector2i(COLUMNS, ROWS)
		for row in ROWS:
			var used := image.get_region(Rect2i(Vector2i(0, row * size.y), size)).get_used_rect() if image else Rect2i()
			heights.append(used.size.y)
		_row_heights[key] = heights
	return _row_heights[key]


func get_height_scale(direction: String) -> float:
	return height_scale(sheet, get_row(direction), row_down)


## Pixel size of one frame on the sheet.
func get_frame_size() -> Vector2i:
	if sheet == null:
		return Vector2i(WORLD_FRAME_SIZE)
	return Vector2i(sheet.get_size()) / Vector2i(COLUMNS, ROWS)


## One frame of the sheet, e.g. for previews.
func get_frame(direction: String, column: int) -> AtlasTexture:
	var size := get_frame_size()
	var atlas := AtlasTexture.new()
	atlas.atlas = sheet
	atlas.region = Rect2(Vector2(column * size.x, get_row(direction) * size.y), size)
	return atlas


## idle_<direction> (column 0) and walk_<direction> (columns 1-4, or the
## rebuilt cycle when auto_walk_cycle is on) animations.
func build_sprite_frames() -> SpriteFrames:
	var frames := SpriteFrames.new()
	frames.remove_animation(&"default")
	var image := _sheet_image() if auto_walk_cycle else null
	for direction in DIRECTIONS:
		_add_animation(frames, "idle_" + direction, [get_frame(direction, 0)], 1.0)
		var walk: Array[Texture2D] = []
		if side_walk_with_passing and (direction == "left" or direction == "right"):
			var idle := get_frame(direction, 0)
			walk = [get_frame(direction, 1), idle, get_frame(direction, 3), idle]
		elif image:
			walk = _rebuilt_walk(image, direction)
		else:
			for column in range(1, 5):
				walk.append(get_frame(direction, column))
		_add_animation(frames, "walk_" + direction, walk, walk_fps)
	return frames


func _add_animation(frames: SpriteFrames, animation: StringName, textures: Array[Texture2D], fps: float) -> void:
	frames.add_animation(animation)
	frames.set_animation_speed(animation, fps)
	frames.set_animation_loop(animation, true)
	for texture in textures:
		frames.add_frame(animation, texture)


func _sheet_image() -> Image:
	var image := sheet.get_image() if sheet else null
	if image and image.is_compressed():
		image.decompress()
	return image


func _rebuilt_walk(image: Image, direction: String) -> Array[Texture2D]:
	var row := get_row(direction)
	var size := get_frame_size()
	var idle := get_frame(direction, 0)
	if direction == "down" or direction == "up":
		# Pick the frame whose feet differ most between left and right half...
		var step := 1
		var best := -1
		for column in range(1, 5):
			var score := _foot_asymmetry(image, Vector2i(column, row) * size, size)
			if score > best:
				best = score
				step = column
		# ...and mirror it to get the same step with the other foot.
		var region := image.get_region(Rect2i(Vector2i(step, row) * size, size))
		region.flip_x()
		return [get_frame(direction, step), idle, ImageTexture.create_from_image(region), idle]
	var widest := 1
	var widest_span := -1
	for column in range(1, 5):
		var span := _stride_width(image, Vector2i(column, row) * size, size)
		if span > widest_span:
			widest_span = span
			widest = column
	return [get_frame(direction, widest), idle]


## How different the left and right foot are in the bottom quarter of a frame.
static func _foot_asymmetry(image: Image, origin: Vector2i, size: Vector2i) -> int:
	var lowest := [0, 0]
	var mass := [0, 0]
	for y in range(size.y * 3 / 4, size.y):
		for x in size.x:
			if image.get_pixelv(origin + Vector2i(x, y)).a > 0.5:
				var half := 0 if x < size.x / 2 else 1
				mass[half] += 1
				lowest[half] = maxi(lowest[half], y)
	return absi(lowest[0] - lowest[1]) * 10 * 32 / size.y + absi(mass[0] - mass[1])


## Horizontal extent of the feet (bottom fifth) in a frame.
static func _stride_width(image: Image, origin: Vector2i, size: Vector2i) -> int:
	var left := size.x
	var right := -1
	for y in range(size.y * 4 / 5, size.y):
		for x in size.x:
			if image.get_pixelv(origin + Vector2i(x, y)).a > 0.5:
				left = mini(left, x)
				right = maxi(right, x)
	return right - left
