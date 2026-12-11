extends Node

const INVENTORY_ICON = preload("res://src/UI/Inventory/InventoryIcon.tscn")

const MAIN_MISSION = [ #[name, trigger_type, trigger_value, description]
	["talk_npc_a", "", "",
	"I need to talk to NPC A"],
	["talk_npc_b", "", "",
	"I need to talk to NPC B"],
	["talk_npc_c", "", "",
	"I need to talk to NPC C"],
	["talk_npc_d", "", "",
	"I need to talk to NPC D"],
	["celebrate", "", "",
	"I've completed the mission demo!"],
	["camera_test", "prop_activate", "lamp",
	"This is a test of the manual camera controls"],
	["camera_test_2", "", "",
	"This is a test of the manual camera controls, part 2"],
	["dialog_system_demo_start", "", "",
	"Start demo"],
	["textbox_demo", "", "",
	"Textbox related dialog commands demo"],
	["topics_demo", "", "",
	"topic related dialog commands demo"],
	["dialog_branching_demo", "", "",
	"Dialog branching dialog commands demo"],
	["entity_demo", "", "",
	"Entity related dialog commands demo"],
	["camera_demo", "", "",
	"camera related dialog commands demo"],
	["shop_test", "", "",
	"test of shopping features"],
	["findkids_a", "", "",
	"PLACEHOLDER: Find Kid A"],
	["findkids_b", "", "",
	"PLACEHOLDER: Find Kid B"],
	["findkids_c", "", "",
	"PLACEHOLDER: Find Kid C"],
	["findkids_done", "", "",
	"PLACEHOLDER: All kids found"],
	["boss_demo", "", "",
	"Treasure Hunter"],
	["boss_demo_talking", "", "",
	"Treasure Hunter talking"],
	["boss_demo_win", "", "",
	"Treasure Hunter Test Win"],
	#region BossTest
	["boss_test", "", "",
	"Boss Test"],
	["boss_test_intro_drop", "", "",
	"Boss Drop into the cutscene"],
	["boss_test_health_bar_filled_up", "", "",
	"Boss Health Bar filled up"],
	["boss_test_win", "", "",
	"Boss Test Win"],
	#endregion
	["boss_treasure_hunter", "", "",
	"Treasure Hunter"],
	["boss_treasure_hunter_talking", "", "",
	"Treasure Hunter talking"],
	["boss_treasure_hunter_win", "", "",
	"Treasure Hunter Test Win"],
]

var main_mission_stage: Array = MAIN_MISSION[0]
var side_missions: Array[SideMission]
var mission_progress_history: Array = [["Main", MAIN_MISSION[0][0]]] #[[MissionName, stage_string]] ##start with first main mission

@onready var w = get_tree().get_root().get_node("World")

#Back to the start of the game: first main stage, no side missions, history holding only the first main stage.
#Used when a level is entered without save data (new game, level select, debug reload).
func reset_missions():
	main_mission_stage = MAIN_MISSION[0]
	side_missions = []
	mission_progress_history = [["Main", MAIN_MISSION[0][0]]]
	print("missions reset")


#Side missions are loaded as fresh copies: a normal load() returns the cached resource, which keeps whatever
#current_stage it was last set to, so a restarted side mission would resume at its old stage.
func load_side_mission(path: String) -> SideMission:
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)


func progress_main_mission():
	var current_index = MAIN_MISSION.find(main_mission_stage)
	if current_index == -1 or current_index + 1 >= MAIN_MISSION.size():
		printerr("ERROR: cannot progress main mission past stage: ", main_mission_stage[0])
		return
	main_mission_stage = MAIN_MISSION[current_index + 1]
	mission_progress_history.append(["Main", main_mission_stage[0]])
	print("Main mission progress, new stage: " + main_mission_stage[0])
	update_level_via_mission()
	rebuild_npc_conversations()

#func seek_main_mission(seek_value): #no protection for correct seek_value #TODO: needs to iterate through all middle stages for this to work
	#main_mission_stage = seek_value
	#print("Main mission seek, new stage: " + main_mission_stage[0])
	#update_level_via_mission()

func progress_side_mission(mission_name):
	var mission = mission_name_to_mission(mission_name)
	if mission == null:
		printerr("ERROR: cannot progress side mission that hasn't started: ", mission_name)
		return
	var current_index := -1
	var index := 0
	for s in mission.stages:
		if s[0] == mission.current_stage:
			current_index = index
		index += 1
	if current_index == -1 or current_index + 1 >= mission.stages.size():
		printerr("ERROR: cannot progress side mission %s past stage: " % mission_name, mission.current_stage)
		return
	mission.current_stage = mission.stages[current_index + 1][0]
	mission_progress_history.append([mission.resource_path.get_file().trim_suffix(".tres"), mission.current_stage])
	print("Side mission %s progress, new stage: " %mission_name + mission.current_stage)
	update_level_via_mission(mission_name)
	rebuild_npc_conversations()
	mission_progress_check()

func start_side_mission(mission_name):
	var is_duplicate := false
	for m in side_missions:
		if m.resource_path.get_file().trim_suffix(".tres") == mission_name:
			is_duplicate = true
	if !is_duplicate:
		side_missions.append(load_side_mission("res://src/Mission/%s.tres" %mission_name))
		var mission = mission_name_to_mission(mission_name)
		mission_progress_history.append([mission.resource_path.get_file().trim_suffix(".tres"), mission.current_stage])
		update_level_via_mission(mission_name)
		rebuild_npc_conversations()
		mission_progress_check()
		var inventory_icon = INVENTORY_ICON.instantiate()
		inventory_icon.type = "Mission"
		w.ui.add_child(inventory_icon)

#func seek_side_mission(mission_name, seek_value): #no protection for correct seek_value #TODO: needs to iterate through all middle stages for this to work
	#var mission = mission_name_to_mission(mission_name)
	#mission.current_stage = seek_value
	#print("Side mission %s seek, new stage: " %mission_name + mission.current_stage)
	#update_level_via_mission(mission_name)
	#mission_progress_check()

func end_side_mission(mission_name):
	var mission = mission_name_to_mission(mission_name)
	if mission == null:
		printerr("ERROR: cannot end side mission that hasn't started: ", mission_name)
		return
	mission.current_stage = "complete"
	print("Side mission %s completed" %mission_name)

	update_level_via_mission(mission_name)
	rebuild_npc_conversations()


func mission_progress_check(passed_variable = null):
	#side missions
	for m in ms.side_missions:
		var stage: Array
		for s in m.stages:
			if s[0] == m.current_stage:
				stage = s
		_progress_from_check("side", m, stage, passed_variable)
	#main mission
	_progress_from_check("main", "main",ms.main_mission_stage, passed_variable)

func _progress_from_check(type: String, mission, stage, passed_variable):
	var do_progress = false
	if stage.size() >= 3: #has trigger and value
		match stage[1]:
			"item": #search inventory for item
				for i in f.pc().item_array:
					if stage[2].to_pascal_case() == i.resource_path.get_file().trim_suffix(".tres"):
						do_progress = true
			"gun": #search guns for gun
				for g in f.pc().guns:
					if stage[2].to_pascal_case() == g.name:
						do_progress = true
			"topic": #search topic array for topic
				if f.pc().knows_topic(stage[2]): #topic id, as in /t
					do_progress = true
			"level_enter": #check if we entered the level with the given name
				if stage[2].to_pascal_case() ==  w.current_level.name:
					do_progress = true
			"boss_defeat": #check if we defeated a boss
				pass
			"prop_activate": #check if a prop was activated
				if passed_variable:
					if stage[2].to_pascal_case() == passed_variable.to_pascal_case():
						do_progress = true
	if do_progress:
		match type:
			"main": ms.progress_main_mission()
			"side": ms.progress_side_mission(mission.resource_path.get_file().trim_suffix(".tres"))



func setup_level_from_array(array, is_entering):
	for i in array:
		var mission_name = i[0]
		var mission_stage = i[1]
		update_level_via_mission(mission_name, mission_stage, is_entering)

func setup_level_from_mission_progress_history():
	print("from history: ", mission_progress_history)
	for i in mission_progress_history:
		var mission_name = i[0]
		var mission_stage = i[1]
		update_level_via_mission(mission_name, mission_stage, true)


#Replays one mission stage onto the level (spawns, positions, camera).
#Conversations are not part of this replay: rebuild_npc_conversations() and get_level_enter_conversation()
#work them out from the current stages only.
func update_level_via_mission(mission_name = "Main", mission_stage = "current", is_entering = false):
	var data = get_mission_level_data()
	if data.is_empty():
		return
	if mission_stage == "current":
		if mission_name == "Main":
			mission_stage = main_mission_stage[0]
		else:
			mission_stage = mission_name_to_mission(mission_name).current_stage

	var enemy_spawn_dict = get_matching_entities_values(data, mission_name, mission_stage, "enemy_set_spawn", "EnemySpawns", true)
	for k in enemy_spawn_dict.keys():
		var enemy = get_entity_with_id("Enemies", k.properties["id"][0])
		if enemy_spawn_dict[k]: #spawn
			k.allow_spawn = true
			if !enemy and !k.spawning:
				k.spawn()
		else: #free
			k.allow_spawn = false
			if enemy and !enemy.is_queued_for_deletion():
				enemy.free()


	var npc_spawn_dict = get_matching_entities_values(data, mission_name, mission_stage, "npc_set_spawn", "NPCSpawns", true)
	for k in npc_spawn_dict.keys():
		var npc = get_entity_with_id("NPCs", k.properties["id"][0])
		if npc_spawn_dict[k]: #spawn
			k.allow_spawn = true
			if !npc and !k.spawning:
				k.spawn()
		else: #free
			k.allow_spawn = false
			if npc and !npc.is_queued_for_deletion():
				npc.free()


	var prop_spawn_dict = get_matching_entities_values(data, mission_name, mission_stage, "prop_set_spawn", "PropSpawns", true)
	for k in prop_spawn_dict.keys():
		var prop = get_entity_with_id("Props", k.properties["id"][0])
		if prop_spawn_dict[k]: #spawn
			k.allow_spawn = true
			if !prop and !k.spawning:
				k.spawn()
		else: #free
			k.allow_spawn = false
			if prop and !prop.is_queued_for_deletion():
				prop.free()



	var trigger_spawn_dict = get_matching_entities_values(data, mission_name, mission_stage, "trigger_set_spawn", "TriggerSpawns", true)
	for k in trigger_spawn_dict.keys():
		var trigger = get_entity_with_id("Triggers", k.properties["id"][0])
		if trigger_spawn_dict[k]: #spawn
			k.allow_spawn = true
			if !trigger and !k.spawning:
				k.spawn()
		else: #free
			k.allow_spawn = false
			if trigger and !trigger.is_queued_for_deletion():
				trigger.free()


#position
	var enemy_position_dict = get_matching_entities_values(data, mission_name, mission_stage, "enemy_position", "Enemies", false)
	for k in enemy_position_dict.keys():
		k.global_position = array_to_vector2(enemy_position_dict[k])

	var npc_position_dict = get_matching_entities_values(data, mission_name, mission_stage, "npc_position", "NPCs", false)
	for k in npc_position_dict.keys():
		k.global_position = array_to_vector2(npc_position_dict[k])

	var prop_position_dict = get_matching_entities_values(data, mission_name, mission_stage, "prop_position", "Props", false)
	for k in prop_position_dict.keys():
		k.global_position = array_to_vector2(prop_position_dict[k])

	var trigger_position_dict = get_matching_entities_values(data, mission_name, mission_stage, "trigger_position", "Triggers", false)
	for k in trigger_position_dict.keys():
		k.global_position = array_to_vector2(trigger_position_dict[k])


#position_offset
	var enemy_position_offset_dict = get_matching_entities_values(data, mission_name, mission_stage, "enemy_position_offset", "Enemies", false)
	for k in enemy_position_offset_dict.keys():
		k.global_position += array_to_vector2(enemy_position_offset_dict[k])

	var npc_position_offset_dict = get_matching_entities_values(data, mission_name, mission_stage, "npc_position_offset", "NPCs", false)
	for k in npc_position_offset_dict.keys():
		k.global_position += array_to_vector2(npc_position_offset_dict[k])

	var prop_position_offset_dict = get_matching_entities_values(data, mission_name, mission_stage, "prop_position_offset", "Props", false)
	for k in prop_position_offset_dict.keys():
		k.global_position += array_to_vector2(prop_position_offset_dict[k])

	var trigger_position_offset_dict = get_matching_entities_values(data, mission_name, mission_stage, "trigger_position_offset", "Triggers", false)
	for k in trigger_position_offset_dict.keys():
		k.global_position += array_to_vector2(trigger_position_offset_dict[k])

#level_conversation_on_enter
	if data.has("level_conversation_on_enter"):
		if data["level_conversation_on_enter"].has(mission_name):
			for stage in data["level_conversation_on_enter"][mission_name]:
				if stage == mission_stage:
					w.current_level.conversation_on_enter = data["level_conversation_on_enter"][mission_name][stage]

#camera_control_add
	if !is_entering:
		if data.has("camera_control_add"):
			if data["camera_control_add"].has(mission_name):
				for stage in data["camera_control_add"][mission_name]:
					if stage == mission_stage:
						#inp.can_act = false
						for a in data["camera_control_add"][mission_name][stage]:
							f.pc().get_node("PlayerCamera").control_add(a)

#camera_control_add
	if !is_entering:
		if data.has("camera_control_add"):
			if data["camera_control_add"].has(mission_name):
				for stage in data["camera_control_add"][mission_name]:
					if stage == mission_stage:
						#inp.can_act = false
						for a in data["camera_control_add"][mission_name][stage]:
							f.pc().get_node("PlayerCamera").control_add(a)

### CONVERSATIONS ###

#The conversation to play as the player enters the current level, or "" for none.
#"level_conversation_on_enter" is {mission_name: {stage: conversation_name}}; an entry only applies while its own
#stage is current ("any" applies to every stage). Candidates are Main's current stage, then each started side
#mission's current stage in start order; the first one the player hasn't finished yet plays. Each plays once,
#being recorded in Player.read_conversations when it finishes.
func get_level_enter_conversation() -> String:
	var data = get_mission_level_data()
	if data.is_empty() or !data.has("level_conversation_on_enter"):
		return ""
	var pc = f.pc()
	var candidates = [["Main", main_mission_stage[0]]]
	for m in side_missions:
		candidates.append([m.resource_path.get_file().trim_suffix(".tres"), m.current_stage])
	for c in candidates:
		if !data["level_conversation_on_enter"].has(c[0]):
			continue
		var stages = data["level_conversation_on_enter"][c[0]]
		var conversation = ""
		if stages.has(c[1]):
			conversation = str(stages[c[1]])
		elif stages.has("any"):
			conversation = str(stages["any"])
		if conversation == "":
			continue
		if pc != null and pc.has_read_conversation(w.current_level.level_name, conversation):
			continue
		return conversation
	return ""


#Sets every NPC's conversation_slots from the *current* stage of each mission. Nothing is carried over from
#earlier stages, and which conversations have been read lives on the player (Player.read_conversations).
#Main's slot comes from "npc_main_conversations" under "Main"; each started side mission's slot comes from
#"npc_side_conversations" under that side mission's own name. Slots are ordered Main first, then side
#missions in the order they were started. Menu prompts and topics come from the NPC's own npc_dialog_json.
#Called on every mission change for the NPCs already in the level. NPCs that appear later (spawned by a mission,
#which adds them deferred) call setup_npc_conversations() themselves when they enter the tree.
func rebuild_npc_conversations():
	var data = get_mission_level_data()
	for npc in get_tree().get_nodes_in_group("NPCs"):
		_apply_npc_conversations(npc, data)


#Sets one NPC's conversations from the current mission state. Called by NPC.setup() when it enters the tree.
func setup_npc_conversations(npc: Node):
	_apply_npc_conversations(npc, get_mission_level_data())


func _apply_npc_conversations(npc: Node, data: Dictionary):
	npc.conversation_slots = []
	if data.is_empty():
		return

	_add_conversation_slot(npc, data, "npc_main_conversations", "Main", main_mission_stage[0], "Main")
	for m in side_missions:
		_add_conversation_slot(npc, data, "npc_side_conversations", m.resource_path.get_file().trim_suffix(".tres"), m.current_stage, m.display_name)


func _add_conversation_slot(npc: Node, data: Dictionary, data_key: String, mission_name: String, mission_stage: String, default_label: String):
	var value = get_npc_stage_value(data, data_key, mission_name, mission_stage, npc)
	if value == null:
		return
	var slot = get_conversation_slot(value, mission_name, default_label)
	if !slot["conversations"].is_empty():
		npc.conversation_slots.append(slot)


#data[data_key][npc id], matching the id case-insensitively. null if there is none.
func get_npc_value(data: Dictionary, data_key: String, npc: Node):
	if !data.has(data_key):
		return null
	for id in data[data_key]:
		if npc.id.nocasecmp_to(id) == 0:
			return data[data_key][id]
	return null


#data[data_key][mission_name][npc id][stage], falling back to the "any" stage. null if there is none.
func get_npc_stage_value(data: Dictionary, data_key: String, mission_name: String, mission_stage: String, npc: Node):
	if !data.has(data_key) or !data[data_key].has(mission_name):
		return null
	for id in data[data_key][mission_name]:
		if npc.id.nocasecmp_to(id) == 0:
			var stages = data[data_key][mission_name][id]
			if stages.has(mission_stage):
				return stages[mission_stage]
			if stages.has("any"):
				return stages["any"]
	return null


#Builds one NPC slot: {"mission": String, "label": String, "conversations": [[conversation_name, is_important], ...]}
#The JSON value is either a conversation list, or {"label": "...", "conversations": <conversation list>}.
#A conversation list is "name" or an array whose entries are each "name", [name] or [name, is_important].
#Conversations are important unless marked false. Always builds new arrays, so the cached JSON is never modified.
func get_conversation_slot(value, mission_name: String, default_label: String) -> Dictionary:
	var label = default_label
	var conversation_list = value
	if value is Dictionary:
		label = str(value.get("label", default_label))
		conversation_list = value.get("conversations", [])

	var conversations = []
	if conversation_list is String:
		conversation_list = [conversation_list]
	if !(conversation_list is Array):
		printerr("ERROR: conversations for %s must be a string or an array, got: " % mission_name, conversation_list)
		conversation_list = []
	for a in conversation_list:
		if a is String:
			a = [a]
		if !(a is Array) or a.is_empty() or str(a[0]) == "":
			printerr("ERROR: invalid conversation entry in %s: " % mission_name, a)
			continue
		var is_important = true
		if a.size() > 1:
			if a[1] is bool:
				is_important = a[1]
			else:
				printerr("ERROR: conversation entry's second value must be true/false (is_important) in %s: " % mission_name, a)
		if a.size() > 2:
			printerr("ERROR: too many values in conversation entry in %s (format is [name, is_important]): " % mission_name, a)
		conversations.append([str(a[0]), is_important])

	return {"mission": mission_name, "label": label, "conversations": conversations}


### HELPER ###

func get_mission_level_data() -> Dictionary:
	if !is_instance_valid(w.current_level) or !w.current_level.mission_level_update:
		return {}
	var json = load(w.current_level.mission_level_update)
	if json == null:
		printerr("ERROR: cannot load mission level update: ", w.current_level.mission_level_update)
		return {}
	return json.get_data()


#Index of a main mission stage in MAIN_MISSION, -1 if there is no stage with that name
func get_main_stage_index(stage_name: String) -> int:
	for i in MAIN_MISSION.size():
		if MAIN_MISSION[i][0] == stage_name:
			return i
	return -1


func get_matching_entities_values(data, mission_name, mission_stage, data_key, group, is_spawn) -> Dictionary:
	var out = {} #node, value
	if !data.has(data_key):
		return out
	if !data[data_key].has(mission_name):
		return out
	for id in data[data_key][mission_name]:
		for n in get_tree().get_nodes_in_group(group):
			var correct_id = false
			if is_spawn:
				if n.properties["id"][0].nocasecmp_to(id) == 0: correct_id = true
			else:
				if n.id.nocasecmp_to(id) == 0: correct_id = true
			if correct_id:
				if data[data_key][mission_name][id].has(mission_stage):
					out[n] = data[data_key][mission_name][id][mission_stage]
				elif data[data_key][mission_name][id].has("any"):
					out[n] = data[data_key][mission_name][id]["any"]
	return out


func get_waypoint_with_id(waypoint_group: String, id: String):
	for e in get_tree().get_nodes_in_group(waypoint_group):
		if e.tag_name.nocasecmp_to(id) == 0:
			#printerr("ERROR: entity with id: ", id, " already exists!")
			return e
	return null

func get_entity_with_id(entity_group: String, id: String):
	for e in get_tree().get_nodes_in_group(entity_group):
		if e.id.nocasecmp_to(id) == 0:
			#printerr("ERROR: entity with id: ", id, " already exists!")
			return e
	return null

func get_spawner_with_id(entity_group: String, id: String):
	for e in get_tree().get_nodes_in_group(entity_group):
		if e.properties["id"][0].nocasecmp_to(id) == 0:
			#printerr("ERROR: entity with id: ", id, " already exists!")
			return e
	return null

func array_to_vector2(array) -> Vector2:
	return Vector2(array[0], array[1])


func mission_name_to_mission(mission_name) -> SideMission:
	var out: SideMission
	for m in side_missions:
		if m.resource_path.get_file().trim_suffix(".tres") == mission_name:
			out = m
	return out
