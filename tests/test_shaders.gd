extends TestCase
## Shaders that must work on every computer the game runs on.

## Godot's canvas renderer binds a shader's own textures to units 1, 2, 3...
## and keeps the top units for itself. With 16 units (Mac OpenGL; Chrome and
## Edge on Windows, through ANGLE), unit 9 holds a plain white texture, so a
## 9th sampler reads white there. Linux usually has 32 units and hides it.
const MAX_SAMPLERS := 8


func test_no_shader_uses_more_than_8_textures() -> void:
	var shaders := _find_shaders("res://src")
	assert_true(not shaders.is_empty(), "found the game's shaders")
	for path in shaders:
		var count := RegEx.create_from_string("(?m)^\\s*uniform\\s+sampler").search_all(FileAccess.get_file_as_string(path)).size()
		assert_true(count <= MAX_SAMPLERS, "%s uses %d textures; at most %d work on Mac and Windows browsers" % [path, count, MAX_SAMPLERS])


func _find_shaders(dir_path: String) -> Array[String]:
	var found: Array[String] = []
	for file in DirAccess.get_files_at(dir_path):
		if file.ends_with(".gdshader"):
			found.append(dir_path.path_join(file))
	for sub in DirAccess.get_directories_at(dir_path):
		found.append_array(_find_shaders(dir_path.path_join(sub)))
	return found
