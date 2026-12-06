class_name DialogueSign
extends Interactable
## Something you read, like the village notice board: interacting opens
## `dialogue_id` (a file in data/dialogue/).

@export var dialogue_id: StringName
## Played when it's read (sfx/effects/<sound>.wav), e.g. &"knock".
@export var sound: StringName = &"knock"
## The village notice board: new side quests come first (see Quests).
@export var quest_board := false


func interact(player: Node) -> void:
	super(player)
	if dialogue_id != &"" and not DialogueManager.is_active():
		if player is Player:
			(player as Player).face_towards(global_position)
		AudioManager.play_effect(sound)
		var quest := Quests.board_dialogue() if quest_board else []
		if quest.is_empty():
			DialogueManager.start(dialogue_id)
		else:
			DialogueManager.start(quest[0], quest[1])
