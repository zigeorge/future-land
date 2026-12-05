extends TestCase


func test_events_come_every_three_or_four_days() -> void:
	var event_days: Array[int] = []
	for day in range(1, TimeManager.DAYS_PER_YEAR + 1):
		if Weather.kind_for(day, 1, 0) != Weather.Kind.CLEAR:
			event_days.append(day)
	assert_true(event_days.size() > 80, "about one day in 3.5 (%d)" % event_days.size())
	assert_eq(event_days[0], 3, "the first event is on day 3, not the first days of the game")
	for i in range(1, event_days.size()):
		var gap := event_days[i] - event_days[i - 1]
		assert_true(gap == 3 or gap == 4, "gap %d after day %d" % [gap, event_days[i - 1]])


func test_each_season_has_its_own_event() -> void:
	var day := 3  # an event day
	assert_eq(Weather.kind_for(day, 1, 0), Weather.Kind.RAIN)
	assert_eq(Weather.kind_for(day, 1, 1), Weather.Kind.WIND)
	assert_eq(Weather.kind_for(day, 1, 2), Weather.Kind.LEAVES)
	assert_eq(Weather.kind_for(day, 1, 3), Weather.Kind.SNOW)
	assert_eq(Weather.kind_for(1, 1, 0), Weather.Kind.CLEAR)
