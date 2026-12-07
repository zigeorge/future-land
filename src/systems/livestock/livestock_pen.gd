class_name LivestockPen
extends Node2D
## The pen by the barn: shows GameState.animals as FarmAnimals strolling
## inside `area`. It sits in the y-sorted Entities, so the animals sort with
## the player and the fence. In the morning what they give (eggs, milk,
## wool) is left in a row by the barn door, each picked up with E.

## Where the animals stroll (world units).
@export var area := Rect2(776, 560, 110, 76)

## Where the first product lies (world units): beside the barn door.
@export var products_at := Vector2(714, 613)
const PRODUCT_SIZE := 8.0
const PRODUCT_STEP := Vector2(10, 0)
const PER_ROW := 4

var _animals: Array[FarmAnimal] = []
var _products := {}  # animal index -> Node2D lying by the door


func _ready() -> void:
	y_sort_enabled = true
	add_to_group(&"livestock_pen")
	EventBus.animals_changed.connect(_sync)
	EventBus.game_loaded.connect(_sync)
	_sync()


func _sync() -> void:
	while _animals.size() > GameState.animals.size():
		_animals.pop_back().queue_free()
	for i in GameState.animals.size():
		if i == _animals.size():
			var animal := FarmAnimal.new()
			animal.pen = self
			animal.index = i
			add_child(animal)
			animal.global_position = Vector2(randf_range(area.position.x, area.end.x), randf_range(area.position.y, area.end.y))
			_animals.append(animal)
		_animals[i].show_state(GameState.animals[i])
	_sync_products()


## One product by the barn door for each animal that has given one.
func _sync_products() -> void:
	var ready: Array[int] = []
	for i in GameState.animals.size():
		if GameState.animals[i]["ready"]:
			ready.append(i)
	for i: int in _products.keys():
		if not i in ready:
			_products[i].queue_free()
			_products.erase(i)
	for n in ready.size():
		var i := ready[n]
		if not _products.has(i):
			_products[i] = _make_product(i)
		_products[i].global_position = products_at + PRODUCT_STEP * (n % PER_ROW) + Vector2(5, 7) * (n / PER_ROW)


func _make_product(index: int) -> Node2D:
	var item := Registry.get_item(StringName(Livestock.info(GameState.animals[index]["kind"])["product"]))
	var product := Node2D.new()
	product.name = "Product%d" % index
	product.set_meta("animal", index)
	var picture := Sprite2D.new()
	picture.texture = item.icon
	picture.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	picture.scale = Vector2.ONE * PRODUCT_SIZE / maxf(item.icon.get_width(), item.icon.get_height())
	picture.position.y = -item.icon.get_height() * picture.scale.y / 2.0
	product.add_child(picture)
	var use := Interactable.new()
	use.prompt = "Collect"
	var shape := CollisionShape2D.new()
	shape.shape = RectangleShape2D.new()
	(shape.shape as RectangleShape2D).size = Vector2(9, 8)
	shape.position.y = -3.0
	use.add_child(shape)
	use.interacted.connect(func(player: Node) -> void:
		if player is Player:
			(player as Player).face_towards(product.global_position)
		if GameState.collect_product(index):
			AudioManager.play_ui(&"pickup")
		else:
			AudioManager.play_ui(&"error"))
	product.add_child(use)
	add_child(product)
	return product


## The products lying by the door (for the bots).
func product_nodes() -> Array:
	return _products.values()


func animal_nodes() -> Array[FarmAnimal]:
	return _animals
