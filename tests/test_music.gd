extends "res://tests/test_case.gd"
## Which music plays when (AudioManager.mood_for).


func test_day_music_by_day() -> void:
	assert_eq(AudioManager.mood_for(10, Weather.Kind.CLEAR, 0, false), "day")


func test_calm_in_the_evening_and_at_night() -> void:
	assert_eq(AudioManager.mood_for(18, Weather.Kind.CLEAR, 0, false), "calm")
	assert_eq(AudioManager.mood_for(25 % 24, Weather.Kind.CLEAR, 2, false), "calm")


func test_calm_on_rain_and_snow() -> void:
	assert_eq(AudioManager.mood_for(10, Weather.Kind.RAIN, 0, false), "calm")
	assert_eq(AudioManager.mood_for(10, Weather.Kind.SNOW, 3, false), "calm")


func test_summer_rain_is_the_storm() -> void:
	assert_eq(AudioManager.mood_for(10, Weather.Kind.RAIN, 1, true), "storm")
	assert_eq(AudioManager.mood_for(10, Weather.Kind.RAIN, 1, false), "calm")


func test_wind_and_leaves_keep_the_day_music() -> void:
	assert_eq(AudioManager.mood_for(10, Weather.Kind.WIND, 1, true), "day")
	assert_eq(AudioManager.mood_for(10, Weather.Kind.LEAVES, 2, false), "day")
