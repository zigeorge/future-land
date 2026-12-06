class_name Livestock
## Chickens, sheep and cows (data/animals.json), bought from Oliver and kept
## in the pen by the barn on the farm.
##
## Each animal is a Dictionary in GameState.animals:
##   kind    "chicken", "sheep" or "cow"
##   age     days it has been fed (it only grows on days it eats)
##   since   fed days since its last product
##   ready   its product (egg, wool, milk) is waiting to be collected (E)
##   hungry  it found nothing to eat this morning
##
## Feed goes into the trough (GameState.trough: feed id -> count). Every
## morning each animal eats one of its own feed from it, if there is any:
## then it grows, and an adult makes its product every `every` fed days.

const DATA_PATH := "res://data/animals.json"
enum Stage { BABY, YOUNG, ADULT }

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
		_data = parsed if parsed is Dictionary else {"capacity": 0, "animals": {}}
	return _data


static func kinds() -> Array:
	return data()["animals"].keys()


static func info(kind: String) -> Dictionary:
	return data()["animals"].get(kind, {})


static func capacity() -> int:
	return int(data()["capacity"])


static func stage(animal: Dictionary) -> Stage:
	var kind := info(animal["kind"])
	var age := int(animal["age"]) + 1  # its first day counts as day 1
	if age >= int(kind["adult_from"]):
		return Stage.ADULT
	if age >= int(kind["young_from"]):
		return Stage.YOUNG
	return Stage.BABY


static func make(kind: String) -> Dictionary:
	return {"kind": kind, "age": 0, "since": 0, "ready": false, "hungry": false}


## The morning: each animal eats from `trough` (changed in place) and grows;
## returns how many went hungry.
static func new_day(animals: Array, trough: Dictionary) -> int:
	var hungry := 0
	for animal: Dictionary in animals:
		var kind := info(animal["kind"])
		var feed := str(kind["feed"])
		if int(trough.get(feed, 0)) <= 0:
			animal["hungry"] = true
			hungry += 1
			continue
		trough[feed] = int(trough[feed]) - 1
		if int(trough[feed]) == 0:
			trough.erase(feed)
		animal["hungry"] = false
		animal["age"] = int(animal["age"]) + 1
		if stage(animal) == Stage.ADULT and not animal["ready"]:
			animal["since"] = int(animal["since"]) + 1
			if int(animal["since"]) >= int(kind["every"]):
				animal["ready"] = true
				animal["since"] = 0
	return hungry


## Every feed id the animals eat.
static func feeds() -> Array:
	var result := []
	for kind: String in kinds():
		result.append(str(info(kind)["feed"]))
	return result
