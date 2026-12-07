class_name FarmAnimal
extends Node2D
## One animal in the pen (see Livestock): it strolls about, rests, and shows
## its product (wool, milk) above its head when it can be collected
## with E; a hen lays her egg on the ground instead, where she sat, and walks
## on (the egg is collected with E on it or on her). Babies and young animals hop along; adults walk with their walk
## pictures. The pictures face right and are mirrored walking left.

const ART := "res://assets/art/animals/%s_%s.png"
const SPEEDS := {"chicken": 16.0, "sheep": 11.0, "cow": 9.0}
const WALK_FPS := 6.0
const PRODUCT_SIZE := 9.0
const EGG_SIZE := 6.0

var pen: LivestockPen
var index := 0
var kind := ""

var _stage := -1
var _sprite := Sprite2D.new()
var _product := Sprite2D.new()
var _use := Interactable.new()
var _shape := CollisionShape2D.new()
var _stills: Array[Texture2D] = []
var _walk: Array[Texture2D] = []
var _height := 10.0
var _target: Variant = null
var _rest := 0.0
var _clock := 0.0
var _egg: Node2D


func _ready() -> void:
	_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	add_child(_sprite)
	_product.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_product.visible = false
	add_child(_product)
	_use.prompt = "Collect"
	_use.interacted.connect(_on_interact)
	_use.add_child(_shape)
	add_child(_use)
	_rest = randf_range(0.0, 2.0)


## Shows the animal as it is in GameState.animals[index].
func show_state(animal: Dictionary) -> void:
	if kind != animal["kind"]:
		kind = animal["kind"]
		_stills.clear()
		for stage_name in ["baby", "young", "adult"]:
			_stills.append(load(ART % [kind, stage_name]))
		_walk.clear()
		for i in range(1, 5):
			var path := ART % [kind, "walk_%d" % i]
			if ResourceLoader.exists(path):
				_walk.append(load(path))
		var product := Registry.get_item(StringName(Livestock.info(kind)["product"]))
		_product.texture = product.icon if product else null
		_stage = -1
	var stage := Livestock.stage(animal)
	if stage != _stage:
		_stage = stage
		_height = float(Livestock.info(kind)["heights"][stage])
		_show(_stills[stage])
		var shape := RectangleShape2D.new()
		shape.size = Vector2(_height * 1.4, _height)
		_shape.shape = shape
		_shape.position = Vector2(0, -_height / 2.0)
	var lays := kind == "chicken"
	_product.visible = animal["ready"] and not lays
	if lays:
		_show_egg(animal["ready"])
	if _product.texture:
		_product.scale = Vector2.ONE * PRODUCT_SIZE / maxf(_product.texture.get_width(), _product.texture.get_height())


## The egg on the ground while there is one to collect.
func _show_egg(laid: bool) -> void:
	if not laid:
		if _egg:
			_egg.queue_free()
			_egg = null
		return
	if _egg or _product.texture == null or pen == null:
		return
	_egg = Node2D.new()
	_egg.name = "Egg"
	var picture := Sprite2D.new()
	picture.texture = _product.texture
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	picture.scale = Vector2.ONE * EGG_SIZE / maxf(picture.texture.get_width(), picture.texture.get_height())
	picture.position.y = -picture.texture.get_height() * picture.scale.y / 2.0
	_egg.add_child(picture)
	var use := Interactable.new()
	use.prompt = "Collect"
	use.interacted.connect(func(player: Node) -> void:
		if is_instance_valid(self):
			_on_interact(player))
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	(shape.shape as RectangleShape2D).size = Vector2(10, 8)
	shape.position.y = -3.0
	use.add_child(shape)
	_egg.add_child(use)
	pen.add_child(_egg)
	# Beside her, a step behind where she is going.
	var back := -1.0 if not _sprite.flip_h else 1.0
	_egg.global_position = global_position + Vector2(back * _height * 0.6, 1.0)


func _exit_tree() -> void:
	if _egg:
		_egg.queue_free()
		_egg = null


func _show(texture: Texture2D) -> void:
	if texture == null:
		return
	_sprite.texture = texture
	var scale := _height / float(_stills[_stage].get_height())
	_sprite.scale = Vector2.ONE * scale
	_sprite.position.y = -texture.get_height() * scale / 2.0  # standing on its feet


func _process(delta: float) -> void:
	if _stage < 0 or pen == null:
		return
	_clock += delta
	_product.position = Vector2(0, -_height - 6.0 + sin(_clock * 3.0) * 1.0)
	if _target == null:
		_rest -= delta
		if _rest <= 0.0:
			var area := pen.area
			_target = Vector2(randf_range(area.position.x, area.end.x), randf_range(area.position.y, area.end.y))
		else:
			_show(_stills[_stage])
			return
	var to: Vector2 = _target - global_position
	var step: float = SPEEDS.get(kind, 10.0) * delta * (0.7 if _stage == Livestock.Stage.BABY else 1.0)
	if to.length() <= step:
		global_position = _target
		_target = null
		_rest = randf_range(1.5, 5.0)
		_sprite.position.y = -_sprite.texture.get_height() * _sprite.scale.y / 2.0
		return
	global_position += to.normalized() * step
	if absf(to.x) > 0.5:
		_sprite.flip_h = to.x < 0
	if _stage == Livestock.Stage.ADULT and not _walk.is_empty():
		_show(_walk[int(_clock * WALK_FPS) % _walk.size()])
	else:
		_show(_stills[_stage])
		_sprite.position.y -= absf(sin(_clock * 10.0)) * 1.5  # little hops


func _on_interact(player: Node) -> void:
	if player is Player:
		(player as Player).face_towards(global_position)
	var info := Livestock.info(kind)
	var animal: Dictionary = GameState.animals[index]
	var sound := str(info.get("sound", ""))
	if animal["ready"]:
		if GameState.collect_product(index):
			AudioManager.play_ui(&"pickup")
			if sound != "":
				AudioManager.play_effect(StringName(sound))
		else:
			AudioManager.play_ui(&"error")
		return
	if sound != "":
		AudioManager.play_effect(StringName(sound))
	var stage_names := ["baby", "young", "grown-up"]
	var message := "This %s %s is hungry: put %s in the trough" % [stage_names[_stage], str(info["name"]).to_lower(), Registry.get_item(StringName(info["feed"])).display_name.to_lower()] if animal["hungry"] \
		else "A happy %s %s" % [stage_names[_stage], str(info["name"]).to_lower()]
	if not animal["hungry"] and _stage != Livestock.Stage.ADULT:
		var days := int(info["adult_from"]) - int(animal["age"]) - 1
		message += ": grown up in %d fed day%s" % [days, "" if days == 1 else "s"]
	EventBus.notification_requested.emit(message)
