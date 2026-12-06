class_name Accessories
extends RefCounted
## Hats, glasses and backpacks from the avatar creator
## (data/avatars/accessories.json), worn by a character sprite. The pictures
## are children of the sprite, so they share its scale; each frame they move
## to the head or back found in that frame of the sheet, and show the front,
## back or side picture for the way the character faces.
##
##   var worn := Accessories.new(sprite)    # an AnimatedSprite2D with sheet frames
##   worn.wear({"hat": 1, "back": 2})        # slot -> item number (0 = none)

const DATA_PATH := "res://data/avatars/accessories.json"
const ART := "res://assets/art/characters/accessories/%s.png"
const SLOTS: Array[String] = ["hat", "glasses", "back"]
## Where a hat's bottom edge sits, below the top of the hair (share of the
## frame's height): low enough that it sits on the head, not on the hair.
const HAT_BROW := 0.11

static var _data: Dictionary = {}
## Sheet region -> where the head and back are in that frame (frame pixels).
static var _anchors: Dictionary = {}

var _sprite: AnimatedSprite2D
var _worn: Dictionary = {}       # slot -> item Dictionary
var _pictures: Dictionary = {}   # slot -> Sprite2D


func _init(sprite: AnimatedSprite2D) -> void:
	_sprite = sprite
	sprite.frame_changed.connect(update)
	sprite.animation_changed.connect(update)


static func slot_label(slot: String) -> String:
	return str(_load().get("slots", {}).get(slot, {}).get("label", slot.capitalize()))


## "None" then the items' names.
static func names(slot: String) -> Array[String]:
	var found: Array[String] = ["None"]
	for item: Dictionary in _items(slot):
		found.append(str(item["name"]))
	return found


func wear(choices: Dictionary) -> void:
	_worn.clear()
	for slot in SLOTS:
		var index := int(choices.get(slot, 0))
		var items := _items(slot)
		if index > 0 and index <= items.size():
			_worn[slot] = items[index - 1]
	for slot in SLOTS:
		if not _pictures.has(slot):
			var picture := Sprite2D.new()
			picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
			_sprite.add_child(picture)
			_pictures[slot] = picture
		(_pictures[slot] as Sprite2D).visible = _worn.has(slot)
	update()


func update() -> void:
	if _worn.is_empty() or _sprite.sprite_frames == null:
		return
	var frame := _sprite.sprite_frames.get_frame_texture(_sprite.animation, _sprite.frame) as AtlasTexture
	if frame == null:
		return
	var anchor := _anchor(frame)
	var direction := String(_sprite.animation).get_slice("_", 1)  # down, up, left, right
	var size := frame.region.size
	for slot: String in _worn:
		var item: Dictionary = _worn[slot]
		var picture: Sprite2D = _pictures[slot]
		var view := 0 if direction == "down" else (1 if direction == "up" else 2)
		if slot == "back" and view < 2:
			view = 1 - view  # a backpack's outer face is what you see from behind
		# Glasses can't be seen from behind.
		picture.visible = not (slot == "glasses" and direction == "up")
		picture.texture = load(ART % item["pictures"][view])
		picture.flip_h = direction == "left"
		var side := -1.0 if direction == "left" else 1.0
		var tex := picture.texture.get_size()
		var width: float
		var at: Vector2
		match slot:
			"hat":
				width = anchor["head_width"] * float(item["width"])
				at = Vector2(anchor["head_x"], anchor["top"] + size.y * HAT_BROW)
				picture.offset = Vector2(0, -tex.y / 2.0)   # its bottom on the brow
				picture.show_behind_parent = false
			"glasses":
				width = anchor["head_width"] * float(item["width"]) * (0.55 if view == 2 else 1.0)
				at = Vector2(anchor["head_x"] + (anchor["head_width"] * 0.22 * side if view == 2 else 0.0), anchor["top"] + size.y * 0.105)
				picture.offset = Vector2.ZERO
				picture.show_behind_parent = false
			_:
				width = anchor["body_width"] * float(item["width"])
				at = Vector2(anchor["body_x"] - (anchor["body_width"] * 0.3 * side if view == 2 else 0.0), anchor["top"] + size.y * 0.36)
				picture.offset = Vector2.ZERO
				# Seen from behind it's on top; from the front or side, behind the body.
				picture.show_behind_parent = direction != "up"
				picture.flip_h = direction == "right"
		picture.scale = Vector2.ONE * width / tex.x
		# The sprite draws its frame centred on x and with its bottom on y = 0.
		picture.position = Vector2(at.x - size.x / 2.0, at.y - size.y) + _sprite.offset + Vector2(0, size.y / 2.0)


## Top of the head, the head's middle and width, and the body's middle and
## width in one frame, found from its pixels (cached).
static func _anchor(frame: AtlasTexture) -> Dictionary:
	var key := "%s:%s" % [frame.atlas.resource_path, frame.region]
	if _anchors.has(key):
		return _anchors[key]
	var image := frame.atlas.get_image()
	if image.is_compressed():
		image.decompress()
	var region := Rect2i(frame.region)
	var top := region.size.y
	for y in region.size.y:
		if _span(image, region, y).y >= 3:
			top = y
			break
	var head := _average_span(image, region, top + int(region.size.y * 0.05), top + int(region.size.y * 0.12))
	var body := _average_span(image, region, top + int(region.size.y * 0.3), top + int(region.size.y * 0.42))
	var found := {"top": float(top), "head_x": head.x, "head_width": head.y, "body_x": body.x, "body_width": body.y}
	_anchors[key] = found
	return found


## (middle, width) of the drawn pixels on row y of the frame.
static func _span(image: Image, region: Rect2i, y: int) -> Vector2:
	var first := -1
	var last := -1
	for x in region.size.x:
		if image.get_pixel(region.position.x + x, region.position.y + y).a > 0.4:
			if first < 0:
				first = x
			last = x
	return Vector2((first + last) / 2.0, last - first + 1) if first >= 0 else Vector2(region.size.x / 2.0, 0)


static func _average_span(image: Image, region: Rect2i, from: int, to: int) -> Vector2:
	var total := Vector2.ZERO
	var rows := 0
	for y in range(clampi(from, 0, region.size.y - 1), clampi(to, 1, region.size.y)):
		var span := _span(image, region, y)
		if span.y > 0:
			total += span
			rows += 1
	return total / rows if rows > 0 else Vector2(region.size.x / 2.0, region.size.x / 3.0)


static func _items(slot: String) -> Array:
	return _load().get("slots", {}).get(slot, {}).get("items", [])


static func _load() -> Dictionary:
	if _data.is_empty() and FileAccess.file_exists(DATA_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
		if parsed is Dictionary:
			_data = parsed
	return _data
