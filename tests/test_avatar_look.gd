extends TestCase


func test_every_look_has_colour_rules() -> void:
	for id in Registry.AVATAR_IDS:
		var parts := AvatarLook.parts(id)
		assert_true(parts.size() >= 3, "%s can recolour at least outfit, shirt and glow (%s)" % [id, parts])
		for part in parts:
			assert_true(AvatarLook.options(part).size() >= 2, "%s has choices" % part)
			assert_eq(AvatarLook.option_name(part, 0), "Original", "%s choice 0 keeps the art as drawn" % part)


func test_pilot_keeps_her_hair_and_skin() -> void:
	# Her blonde hair and her skin are the same colour, so neither can change on its own.
	var parts := AvatarLook.parts(&"avatar_4")
	assert_false(parts.has("hair"))
	assert_false(parts.has("skin"))


func test_material_carries_the_choice() -> void:
	var mat := AvatarLook.material(&"avatar_1", {"hair": 1})
	assert_eq(int(mat.get_shader_parameter("count")), AvatarLook.parts(&"avatar_1").size())
	var change: Array = mat.get_shader_parameter("change")
	var hair := AvatarLook.parts(&"avatar_1").find("hair")
	var black: Dictionary = AvatarLook.options("hair")[1]
	assert_true(is_equal_approx(change[hair].w, float(black.get("val", 1.0))), "the hair gets the chosen brightness")
	assert_eq(float(mat.get_shader_parameter("rows")), float(AvatarData.ROWS))
	assert_eq(float(AvatarLook.material(&"avatar_1", {}, true).get_shader_parameter("rows")), 1.0, "a portrait is one frame tall")


func test_colours_are_saved() -> void:
	GameState.avatar_colors = {"outfit": 3}
	var data := GameState.get_save_data()
	GameState.avatar_colors = {}
	GameState.load_save_data(data)
	assert_eq(int(GameState.avatar_colors.get("outfit", 0)), 3)
	GameState.avatar_colors = {}
