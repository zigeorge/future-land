class_name Trees
## Trees on the farm and in the northern woods can be cut down with the axe:
## HITS chops (the tree shakes), then it falls and leaves a stump, which
## sprouts after SPROUT_AFTER days and is a full tree again after
## REGROW_AFTER. Cutting gives wood and sometimes the tree's seed.
## GameState.trees_cut remembers the day each tree was cut (by node name).

const HITS := 4
const SPROUT_AFTER := 14
const REGROW_AFTER := 28
const REACH := 22.0  # how far from the tile in front of the player a trunk may be
const WOOD := Vector2i(3, 5)
const SEED_CHANCE := 0.35
## The tree's seed, by tree scene.
const SEEDS := {
	"tree_oak": &"acorn", "tree_oak_2": &"acorn", "tree_pine": &"pine_cone",
	"tree_maple": &"maple_seed", "tree_cherry": &"cherry_pit", "tree_palm": &"coconut",
}
## What a cut tree leaves: a stump, then a sapling. Pines get the dark stump
## and a little pine; the rest the light stump and a leafy sapling.
const STUMP := preload("res://assets/art/environment/world/stump_leafy.png")
const STUMP_PINE := preload("res://assets/art/environment/world/stump_pine.png")
const SAPLING := preload("res://assets/art/environment/world/sapling_leafy.png")
const SAPLING_PINE := preload("res://assets/art/environment/world/sapling_pine.png")
const STUMP_WIDTH := 30.0  # world units
const SAPLING_HEIGHT := 40.0


static func is_tree(node: Node) -> bool:
	return node is Prop and (node as Node).scene_file_path.get_file().begins_with("tree_")


## Only on the farm and in the northern woods (the village's trees stay).
static func can_cut(tree: Node2D) -> bool:
	var area := Completion.area_at(tree.global_position)
	return is_tree(tree) and area in ["farm", "woods"] and not GameState.trees_cut.has(tree.name)


## The standing tree whose trunk is nearest `point`, or null.
static func tree_at(level: Node, point: Vector2) -> Node2D:
	var entities := level.get_node_or_null("Entities") if level else null
	if entities == null:
		return null
	var best: Node2D = null
	var best_distance := REACH
	for child in entities.get_children():
		if is_tree(child) and not GameState.trees_cut.has(child.name):
			var distance := (child as Node2D).global_position.distance_to(point)
			if distance < best_distance:
				best = child
				best_distance = distance
	return best


## One chop. Returns true when the tree falls.
static func chop(tree: Node2D) -> bool:
	var hits: int = tree.get_meta("hits", 0) + 1
	tree.set_meta("hits", hits)
	var sprite := tree.get_node("Sprite2D") as Node2D
	var shake := tree.create_tween()
	for x in [3.0, -3.0, 2.0, 0.0]:
		shake.tween_property(sprite, "position:x", x, 0.05)
	if hits < HITS:
		return false
	tree.remove_meta("hits")
	GameState.trees_cut[tree.name] = TimeManager.get_day_number()
	GameState.note_progress("discoveries", "tree_cut")
	_drop(tree)
	apply(tree)
	return true


static func _drop(tree: Node2D) -> void:
	var got: Array[String] = []
	var wood := randi_range(WOOD.x, WOOD.y)
	if GameState.inventory.add_item(Registry.get_item(&"wood"), wood) == 0:
		got.append("%d wood" % wood)
	var seed_id: StringName = SEEDS.get(tree.scene_file_path.get_file().get_basename(), &"")
	if seed_id != &"" and randf() < SEED_CHANCE:
		var seed := Registry.get_item(seed_id)
		if GameState.inventory.add_item(seed, 1) == 0:
			got.append("a %s" % seed.display_name.to_lower())
	EventBus.notification_requested.emit("Timber! You got %s" % " and ".join(got) if not got.is_empty() else "Timber! (Your backpack is full)")


## Shows each cut tree as it is today: a stump, a sprouting stump, or the
## tree again (then it's forgotten). Call when a map loads and each morning.
static func refresh(level: Node) -> void:
	var entities := level.get_node_or_null("Entities") if level else null
	if entities == null:
		return
	for tree_name: String in GameState.trees_cut.keys():
		var tree := entities.get_node_or_null(tree_name) as Node2D
		if tree == null:
			continue
		if TimeManager.get_day_number() - int(GameState.trees_cut[tree_name]) >= REGROW_AFTER:
			GameState.trees_cut.erase(tree_name)
		apply(tree)
	for child in entities.get_children():  # trees that have grown back
		if is_tree(child) and not GameState.trees_cut.has(child.name) and child.has_node("Cut"):
			apply(child)


static func apply(tree: Node2D) -> void:
	var sprite := tree.get_node("Sprite2D") as Sprite2D
	var cut := tree.get_node_or_null("Cut") as Sprite2D
	if not GameState.trees_cut.has(tree.name):
		sprite.visible = true
		if cut:
			cut.queue_free()
		return
	var age := TimeManager.get_day_number() - int(GameState.trees_cut[tree.name])
	var pine := tree.scene_file_path.get_file().begins_with("tree_pine")
	var sapling := age >= SPROUT_AFTER
	var texture: Texture2D
	if sapling:
		texture = SAPLING_PINE if pine else SAPLING
	else:
		texture = STUMP_PINE if pine else STUMP
	if cut == null:
		cut = Sprite2D.new()
		cut.name = "Cut"
		cut.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		tree.add_child(cut)
	cut.texture = texture
	var world := SAPLING_HEIGHT / texture.get_height() if sapling else STUMP_WIDTH / texture.get_width()
	var size := world / maxf(tree.scale.x, 0.01)
	cut.scale = Vector2.ONE * size
	cut.offset = Vector2(0, -texture.get_height() / 2.0 + 6.0 / size)
	sprite.visible = false
