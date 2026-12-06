extends TestCase


func test_save_text_survives_encoding() -> void:
	var text := JSON.stringify({"version": 1, "state": {"money": 1234, "name": "Zoë's farm"}, "farm": {"_debris": {"3,4": "weed"}}})
	var packed := OnlineSaves.encode(text)
	assert_true(RegEx.create_from_string("^[A-Za-z0-9+/=]+$").search(packed) != null, "plain base64 for the sheet")
	assert_eq(OnlineSaves.decode(packed), text)


func test_big_saves_shrink() -> void:
	var debris := {}
	for x in 40:
		for y in 20:
			debris["%d,%d" % [x, y]] = ["weed", "stone", "branch", "tree"][(x * 7 + y) % 4]
	var text := JSON.stringify({"version": 1, "farm": {"_debris": debris}}, "\t")
	assert_true(OnlineSaves.encode(text).length() < text.length() / 2, "gzip at least halves it")


func test_pins_are_4_to_8_digits() -> void:
	assert_true(OnlineSaves.valid_pin("1234"))
	assert_true(OnlineSaves.valid_pin("12345678"))
	assert_false(OnlineSaves.valid_pin("123"))
	assert_false(OnlineSaves.valid_pin("123456789"))
	assert_false(OnlineSaves.valid_pin("12a4"))


func test_garbage_decodes_to_nothing() -> void:
	assert_eq(OnlineSaves.decode(""), "")
