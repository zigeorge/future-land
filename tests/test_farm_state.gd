extends TestCase

const SPRING := 0
const SUMMER := 1
const CELL := Vector2i(2, 3)


func test_must_till_before_planting() -> void:
	var farm := FarmState.new()
	assert_false(farm.plant(CELL, &"carrot"))
	assert_true(farm.till(CELL))
	assert_true(farm.plant(CELL, &"carrot"))


func test_watered_crop_grows_until_harvestable() -> void:
	var farm := _planted_farm()
	for day in Registry.get_crop(&"carrot").get_total_days():
		assert_false(farm.can_harvest(CELL), "not ready on day %d" % day)
		farm.water(CELL)
		farm.advance_day(SPRING)
	assert_true(farm.can_harvest(CELL))
	assert_eq(farm.harvest(CELL).id, &"carrot")
	assert_false(farm.get_tile(CELL).has_crop())


func test_dry_crop_does_not_grow() -> void:
	var farm := _planted_farm()
	farm.advance_day(SPRING)
	assert_eq(farm.get_tile(CELL).days_grown, 0)


func test_soil_dries_overnight() -> void:
	var farm := _planted_farm()
	farm.water(CELL)
	farm.advance_day(SPRING)
	assert_false(farm.get_tile(CELL).watered)


func test_out_of_season_crop_dies() -> void:
	var farm := _planted_farm()
	var withered := farm.advance_day(SUMMER)
	assert_false(farm.get_tile(CELL).has_crop())
	assert_true(farm.is_tilled(CELL), "soil stays tilled")
	assert_eq(withered, [Registry.get_crop(&"carrot").display_name], "reported so the player is told")
	assert_eq(farm.advance_day(SUMMER), [], "nothing left to wither")


func test_save_round_trip() -> void:
	var farm := _planted_farm()
	farm.water(CELL)
	var loaded := FarmState.new()
	loaded.from_data(JSON.parse_string(JSON.stringify(farm.to_data())))
	var tile := loaded.get_tile(CELL)
	assert_true(tile != null)
	assert_eq(tile.crop_id, &"carrot")
	assert_true(tile.watered)


func _planted_farm() -> FarmState:
	var farm := FarmState.new()
	farm.till(CELL)
	farm.plant(CELL, &"carrot")
	return farm


func test_sprinkler_waters_neighbours_every_morning() -> void:
	var farm := FarmState.new()
	var sprinkler := Vector2i(5, 5)
	farm.till(CELL)
	var square: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT,
		Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(1, 1)]
	for side in square:
		farm.till(sprinkler + side)
		farm.plant(sprinkler + side, &"carrot")
	farm.till(sprinkler + Vector2i(2, 0))
	assert_true(farm.place_sprinkler(sprinkler, 4))  # an old save's reach: the 3 x 3 square all the same
	assert_false(farm.till(sprinkler), "can't till under a sprinkler")
	for day in Registry.get_crop(&"carrot").get_total_days():
		farm.advance_day(SPRING)
	for side in square:
		assert_true(farm.can_harvest(sprinkler + side), "crop in the 3 x 3 square grew without watering (%s)" % side)
	assert_false(farm.get_tile(sprinkler + Vector2i(2, 0)).watered, "two tiles away stays dry")
	assert_false(farm.get_tile(CELL).watered, "tiles out of range stay dry")


func test_sprinklers_are_saved() -> void:
	var farm := FarmState.new()
	farm.place_sprinkler(Vector2i(3, 4), 4)
	var loaded := FarmState.new()
	loaded.from_data(JSON.parse_string(JSON.stringify(farm.to_data())))
	assert_true(loaded.has_sprinkler(Vector2i(3, 4)))
	assert_true(loaded.tiles.is_empty(), "sprinklers aren't tiles")


func test_debris_needs_the_right_tool() -> void:
	var farm := FarmState.new()
	farm.debris[CELL] = "weed"
	farm.debris[Vector2i(9, 9)] = "branch"
	assert_false(farm.till(CELL), "can't till over a weed")
	assert_eq(farm.clear_debris(CELL, ItemData.ToolType.AXE), "", "the axe doesn't cut weeds")
	assert_eq(farm.clear_debris(CELL, ItemData.ToolType.SCYTHE), "weed")
	assert_true(farm.till(CELL), "cleared ground can be tilled")
	assert_eq(farm.clear_debris(Vector2i(9, 9), ItemData.ToolType.AXE), "branch")


func test_young_tree_takes_three_chops() -> void:
	var farm := FarmState.new()
	farm.debris[CELL] = "tree"
	assert_eq(farm.hit_debris(CELL, ItemData.ToolType.SCYTHE), "", "the sickle can't cut a tree")
	assert_eq(farm.hit_debris(CELL, ItemData.ToolType.AXE), "hit")
	assert_eq(farm.hit_debris(CELL, ItemData.ToolType.AXE), "hit")
	assert_eq(farm.hit_debris(CELL, ItemData.ToolType.AXE), "tree", "the 3rd chop fells it")
	assert_false(farm.debris.has(CELL))
	farm.debris[CELL] = "tree"
	farm.hit_debris(CELL, ItemData.ToolType.AXE)
	farm.advance_day(0)
	assert_eq(farm.hit_debris(CELL, ItemData.ToolType.AXE), "hit", "a half-chopped tree starts over the next day")
	assert_eq(farm.hit_debris(Vector2i(9, 9), ItemData.ToolType.AXE), "", "nothing there")


func test_clearing_gives_items_to_ship() -> void:
	assert_eq(FarmState.drops_for("weed"), {&"fiber": 1}, "a bush gives fiber")
	var stone := FarmState.drops_for("stone")
	assert_true(stone[&"stone"] >= 1 and stone[&"stone"] <= 2, "a stone gives 1-2 stone")
	assert_eq(FarmState.drops_for("branch"), {&"wood": 1}, "a branch gives wood")
	var tree := FarmState.drops_for("tree")
	assert_true(tree[&"wood"] >= 2 and tree[&"wood"] <= 3, "a young tree gives 2-3 wood")
	for kind: String in FarmState.DROPS:
		for item_id: String in FarmState.DROPS[kind]:
			var item := Registry.get_item(StringName(item_id))
			assert_true(item != null and item.sell_price > 0, "%s can be shipped" % item_id)


func test_debris_is_saved() -> void:
	var farm := FarmState.new()
	farm.debris[Vector2i(4, 4)] = "stone"
	farm.debris_generated = true
	var loaded := FarmState.new()
	loaded.from_data(JSON.parse_string(JSON.stringify(farm.to_data())))
	assert_eq(loaded.debris.get(Vector2i(4, 4)), "stone")
	assert_true(loaded.debris_generated)
