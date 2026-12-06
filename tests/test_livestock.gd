extends "res://tests/test_case.gd"


func test_every_animal_has_its_items_and_pictures() -> void:
	for kind: String in Livestock.kinds():
		var info := Livestock.info(kind)
		assert_true(Registry.get_item(StringName(info["feed"])) != null, "%s feed" % kind)
		assert_true(Registry.get_item(StringName(info["product"])) != null, "%s product" % kind)
		for picture in ["baby", "young", "adult", "walk_1"]:
			assert_true(ResourceLoader.exists(FarmAnimal.ART % [kind, picture]), "%s %s picture" % [kind, picture])
		assert_true(ResourceLoader.exists(str(info["icon"])))
	assert_eq(Shop.items_for(&"livestock").size(), 3, "Oliver sells the three feeds")


func test_chicken_grows_and_lays_on_fed_days_only() -> void:
	var animals := [Livestock.make("chicken")]
	var trough := {"chicken_feed": 10}
	assert_eq(Livestock.stage(animals[0]), Livestock.Stage.BABY)
	for day in 2:
		Livestock.new_day(animals, trough)
	assert_eq(Livestock.stage(animals[0]), Livestock.Stage.YOUNG, "young from day 3")
	assert_false(animals[0]["ready"])
	for day in 2:
		Livestock.new_day(animals, trough)
	assert_eq(Livestock.stage(animals[0]), Livestock.Stage.ADULT, "grown up on day 5")
	assert_true(animals[0]["ready"], "and lays its first egg")
	assert_eq(trough["chicken_feed"], 6, "one feed a day")
	# An empty trough: no growth, no product.
	animals[0]["ready"] = false
	var empty := {}
	assert_eq(Livestock.new_day(animals, empty), 1)
	assert_true(animals[0]["hungry"])
	assert_false(animals[0]["ready"])


func test_sheep_gives_wool_every_three_days() -> void:
	var sheep := Livestock.make("sheep")
	sheep["age"] = 11  # grown up
	var trough := {"sheep_grass": 99}
	var wool := 0
	for day in 9:
		Livestock.new_day([sheep], trough)
		if sheep["ready"]:
			wool += 1
			sheep["ready"] = false
	assert_eq(wool, 3)


func test_animals_only_eat_their_own_feed() -> void:
	var animals := [Livestock.make("cow"), Livestock.make("chicken")]
	var trough := {"chicken_feed": 1}
	assert_eq(Livestock.new_day(animals, trough), 1, "the cow found no hay")
	assert_true(animals[0]["hungry"])
	assert_false(animals[1]["hungry"])
	assert_true(trough.is_empty())


func test_buying_filling_and_collecting() -> void:
	var saved := GameState.get_save_data()
	GameState.animals = []
	GameState.trough = {}
	GameState.money = 350
	assert_true(GameState.buy_animal("chicken"))
	assert_eq(GameState.money, 50)
	assert_false(GameState.buy_animal("cow"), "not enough money")
	GameState.money = 100000
	while GameState.animals.size() < Livestock.capacity():
		GameState.buy_animal("chicken")
	assert_false(GameState.buy_animal("chicken"), "the pen is full")
	GameState.inventory.add_item(Registry.get_item(&"chicken_feed"), 7)
	assert_eq(GameState.fill_trough(), 7)
	assert_eq(GameState.inventory.count_item(&"chicken_feed"), 0)
	assert_eq(GameState.trough["chicken_feed"], 7)
	GameState.animals[0]["ready"] = true
	var eggs := GameState.inventory.count_item(&"egg")
	assert_true(GameState.collect_product(0))
	assert_eq(GameState.inventory.count_item(&"egg"), eggs + 1)
	assert_false(GameState.collect_product(0), "only once")
	assert_true("egg" in GameState.progress.get("livestock", []))
	# Oliver buys grown animals back.
	assert_false(GameState.sell_animal("chicken"), "no grown chicken yet")
	GameState.animals[2]["age"] = 10
	var money := GameState.money
	assert_true(GameState.sell_animal("chicken"))
	assert_eq(GameState.money, money + 450)
	assert_eq(GameState.animals.size(), Livestock.capacity() - 1)
	GameState.load_save_data(saved)
