class_name AvatarLook
## The avatar creator's colour choices (data/avatars/colours.json): which
## parts each look can recolour, the choices for each part, and the material
## that shows a look with the chosen colours (avatar_colors.gdshader).
##
##   sprite.material = AvatarLook.material(&"avatar_1", {"hair": 2})
##
## Colours are a Dictionary of part -> choice index (0 = as drawn).

const DATA_PATH := "res://data/avatars/colours.json"
const SHADER := preload("res://src/entities/player/avatar_colors.gdshader")
const PARTS := 8

static var _data: Dictionary = {}


## Parts the look can recolour, in the creator's order ("skin", "hair", ...).
static func parts(avatar_id: StringName) -> Array[String]:
	var found: Array[String] = []
	for rule: Dictionary in _rules(avatar_id, false):
		if not found.has(rule["part"]):
			found.append(rule["part"])
	return found


static func label(part: String) -> String:
	return _load().get("labels", {}).get(part, part.capitalize())


## The choices for a part: [{"name": "Original"}, {"name": "Black", ...}, ...].
static func options(part: String) -> Array:
	return _load().get("options", {}).get(part, [{"name": "Original"}])


static func option_name(part: String, index: int) -> String:
	var list := options(part)
	return str(list[posmod(index, list.size())].get("name", ""))


## A material showing `avatar_id` with `colors`. `portrait`: for the portrait
## picture instead of the walk sheet.
static func material(avatar_id: StringName, colors: Dictionary, portrait := false) -> ShaderMaterial:
	var rules := _rules(avatar_id, portrait)
	var lo: Array[Vector4] = []
	var hi: Array[Vector4] = []
	var change: Array[Vector4] = []
	var base_hue: Array[float] = []
	for i in PARTS:
		if i < rules.size():
			var rule: Dictionary = rules[i]
			lo.append(Vector4(rule["hue"][0], rule["sat"][0], rule["val"][0], rule["y"][0]))
			hi.append(Vector4(rule["hue"][1], rule["sat"][1], rule["val"][1], rule["y"][1]))
			var choice: Dictionary = options(rule["part"])[posmod(int(colors.get(rule["part"], 0)), options(rule["part"]).size())]
			var brighten := float(rule.get("brighten", 1.0)) if choice.size() > 1 else 1.0  # not for "Original"
			change.append(Vector4(float(choice.get("hue", -1.0)), float(choice.get("sat", 1.0)), float(choice.get("sat_add", 0.0)), float(choice.get("val", 1.0)) * brighten))
			base_hue.append(_middle_hue(rule["hue"][0], rule["hue"][1]))
		else:
			lo.append(Vector4.ZERO)
			hi.append(Vector4.ZERO)
			change.append(Vector4(-1, 1, 0, 1))
			base_hue.append(0.0)
	var mat := ShaderMaterial.new()
	mat.shader = SHADER
	mat.set_shader_parameter("lo", lo)
	mat.set_shader_parameter("hi", hi)
	mat.set_shader_parameter("change", change)
	mat.set_shader_parameter("base_hue", base_hue)
	mat.set_shader_parameter("count", mini(rules.size(), PARTS))
	mat.set_shader_parameter("rows", 1.0 if portrait else float(AvatarData.ROWS))
	return mat


static func _rules(avatar_id: StringName, portrait: bool) -> Array:
	var preset: Dictionary = _load().get("presets", {}).get(String(avatar_id), {})
	return preset.get("portrait" if portrait else "sheet", [])


static func _middle_hue(a: float, b: float) -> float:
	return (a + b) / 2.0 if a <= b else fmod((a + b + 360.0) / 2.0, 360.0)


static func _load() -> Dictionary:
	if _data.is_empty() and FileAccess.file_exists(DATA_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(DATA_PATH))
		if parsed is Dictionary:
			_data = parsed
	return _data
