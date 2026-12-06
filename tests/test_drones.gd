extends "res://tests/test_case.gd"


func test_area_starts_at_the_faced_tile_and_reaches_away() -> void:
	var t := Vector2i(10, 10)
	assert_eq(Drones.area_ahead(t, Vector2.DOWN, 2), Rect2i(10, 10, 2, 2))
	assert_eq(Drones.area_ahead(t, Vector2.UP, 3), Rect2i(9, 8, 3, 3))
	assert_eq(Drones.area_ahead(t, Vector2.RIGHT, 3), Rect2i(10, 9, 3, 3))
	assert_eq(Drones.area_ahead(t, Vector2.LEFT, 4), Rect2i(7, 9, 4, 4))
	for facing in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		for size in [2, 3, 4]:
			assert_true(Drones.area_ahead(t, facing, size).has_point(t), "the faced tile is in the area")


func test_drives_rows_nearest_first_snaking() -> void:
	var cells := Drones._snake(Rect2i(0, 0, 2, 2), Vector2.DOWN)
	assert_eq(cells, [Vector2i(0, 0), Vector2i(1, 0), Vector2i(1, 1), Vector2i(0, 1)] as Array[Vector2i])
	cells = Drones._snake(Rect2i(0, 0, 2, 2), Vector2.UP)
	assert_eq(cells[0].y, 1, "facing up, the bottom row is nearest")
	cells = Drones._snake(Rect2i(0, 0, 3, 3), Vector2.LEFT)
	assert_eq(cells[0].x, 2, "facing left, the right column is nearest")
	assert_eq(cells.size(), 9)


func test_range_kits_grow_the_area() -> void:
	var saved: Array = GameState.upgrades
	GameState.upgrades = []
	assert_eq(Drones.area_size(), 2)
	GameState.upgrades = ["drone_range_2"]
	assert_eq(Drones.area_size(), 3)
	GameState.upgrades = ["drone_range_2", "drone_range_3"]
	assert_eq(Drones.area_size(), 4)
	GameState.upgrades = saved


func test_ethan_sells_each_upgrade_once_in_order() -> void:
	var saved: Array = GameState.upgrades
	GameState.upgrades = []
	var ids := Shop.upgrades_for(&"inventor").map(func(u: Dictionary) -> String: return u["id"])
	assert_true("drone_range_2" in ids and "drone_link" in ids)
	assert_false("drone_range_3" in ids, "the long-range kit needs the first kit")
	GameState.upgrades = ["drone_range_2"]
	ids = Shop.upgrades_for(&"inventor").map(func(u: Dictionary) -> String: return u["id"])
	assert_true("drone_range_3" in ids)
	assert_false("drone_range_2" in ids, "bought upgrades leave the list")
	assert_true(Shop.upgrades_for(&"merchant").is_empty())
	GameState.upgrades = saved


func test_buying_an_upgrade() -> void:
	var saved_money := GameState.money
	var saved: Array = GameState.upgrades
	GameState.upgrades = []
	GameState.money = 100
	assert_false(GameState.buy_upgrade(&"drone_link", 2500), "not enough money")
	GameState.money = 3000
	assert_true(GameState.buy_upgrade(&"drone_link", 2500))
	assert_eq(GameState.money, 500)
	assert_true(GameState.has_upgrade(&"drone_link"))
	assert_false(GameState.buy_upgrade(&"drone_link", 2500), "only once")
	GameState.money = saved_money
	GameState.upgrades = saved


func test_drones_are_tools_with_pictures_and_count_for_the_profile() -> void:
	for id in Drones.KINDS:
		var item := Registry.get_item(id)
		assert_true(Drones.is_drone(item))
		assert_true(item.display_name.ends_with("Drone"), item.display_name)
		for view in ["side", "front", "back"]:
			assert_true(ResourceLoader.exists(Drone.ART_DIR % [id, view]), "%s %s picture" % [id, view])
		assert_true(ResourceLoader.exists(Drone.ENGINE_DIR % id), "%s engine sound" % id)
	assert_false(Drones.is_drone(Registry.get_item(&"hoe")))
	var tools := Completion.all_of("tools")
	for id in ["cultivator", "drone_range_2", "drone_range_3", "drone_link"]:
		assert_true(id in tools, "%s counts as a tool" % id)
