class_name FeedTrough
extends Interactable
## The feeding trough by the pen: E puts in all the animal feed the player
## carries, and says what's in it (see Livestock).


func interact(player: Node) -> void:
	super(player)
	if player is Player:
		(player as Player).face_towards(global_position)
	var added := GameState.fill_trough()
	if added > 0:
		AudioManager.play_ui(&"confirm")
	EventBus.notification_requested.emit(("Put %d feed in. " % added if added > 0 else "") + contents())


## "The trough holds 5 chicken feed and 2 cow hay", or how to fill it.
static func contents() -> String:
	var parts: Array[String] = []
	for feed: String in Livestock.feeds():
		var count := int(GameState.trough.get(feed, 0))
		if count > 0:
			parts.append("%d %s" % [count, Registry.get_item(StringName(feed)).display_name.to_lower()])
	if parts.is_empty():
		return "The trough is empty: buy feed from Oliver, then press E here"
	return "The trough holds " + (", ".join(parts.slice(0, -1)) + " and " + parts[-1] if parts.size() > 1 else parts[0])
