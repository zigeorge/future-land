extends TestCase


func test_stages_follow_days_per_stage() -> void:
	var crop := CropData.new()
	crop.days_per_stage = [1, 2]
	assert_eq(crop.get_total_days(), 3)
	assert_eq(crop.get_stage(0), 0)
	assert_eq(crop.get_stage(1), 1)
	assert_eq(crop.get_stage(2), 1)
	assert_eq(crop.get_stage(3), 2, "final stage = ready")
	assert_true(crop.is_ready(3))


func test_seasons_flags() -> void:
	var crop := CropData.new()
	crop.seasons = 0b0101  # Spring + Autumn
	assert_true(crop.grows_in(0))
	assert_false(crop.grows_in(1))
	assert_true(crop.grows_in(2))


func test_carrot_has_a_texture_per_stage() -> void:
	var crop := Registry.get_crop(&"carrot")
	assert_eq(crop.get_stage_count(), crop.days_per_stage.size() + 1, "growing stages + ripe")
	for stage in crop.get_stage_count():
		var texture := crop.get_stage_texture(stage)
		assert_eq(texture.get_width(), texture.get_height(), "stage %d is square" % stage)


func test_stage_strip_splits_at_any_resolution() -> void:
	for side in [16, 128]:
		var crop := CropData.new()
		# Each stage is a different colour, so the cut can be checked.
		var image := Image.create(side * 4, side, false, Image.FORMAT_RGBA8)
		for stage in 4:
			image.fill_rect(Rect2i(side * stage, 0, side, side), Color(stage / 4.0, 0, 0))
		crop.stage_strip = ImageTexture.create_from_image(image)
		assert_eq(crop.get_stage_count(), 4)
		var texture := crop.get_stage_texture(2)
		assert_eq(texture.get_size(), Vector2(side, side), "one square per stage")
		var piece := texture.get_image()
		assert_eq(piece.get_pixel(0, 0), image.get_pixel(side * 2, 0), "the 3rd stage's left edge")
		assert_eq(piece.get_pixel(side - 1, side - 1), image.get_pixel(side * 3 - 1, side - 1), "and its right edge")
