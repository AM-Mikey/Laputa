extends Trigger
#Starts a conversation when Juniper walks in. Which one comes from the level's mission json, by this trigger's id:
#"dialog_cue_conversations": {mission_name: {id: {stage: conversation_name}}} (see MissionSystem.get_dialog_cue_conversation).
#Each conversation plays once; walking in again only plays a conversation the player hasn't finished yet.

const DB = preload("res://src/Dialog/DialogBox.tscn")


func setup():
	trigger_type = "dialog_cue"
	w.emit_signal("finished_spawn_entities_step")

func _on_body_entered(body):
	var p = body.get_parent()
	if !(p is Player) or p.dead:
		return
	active_pc = p
	if f.db() != null: #already in a conversation
		return
	var conversation = ms.get_dialog_cue_conversation(id)
	if conversation == "":
		return
	var dialog_box = DB.instantiate()
	w.dll.add_child(dialog_box)
	dialog_box.start_dialog_cue_conversation(conversation)

func _on_body_exited(_body):
	pass
