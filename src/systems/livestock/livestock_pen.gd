class_name LivestockPen
extends Node2D
## The pen by the barn: shows GameState.animals as FarmAnimals strolling
## inside `area`. It sits in the y-sorted Entities, so the animals sort with
## the player and the fence.

## Where the animals stroll (world units).
@export var area := Rect2(776, 560, 110, 76)

var _animals: Array[FarmAnimal] = []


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


func animal_nodes() -> Array[FarmAnimal]:
	return _animals
