extends Node

const OPTIONS = preload("res://src/UI/Options/Options.tscn")

var first_time_loading_settings := true
var save_path: String:
	get: return "user://save_%d.dat" % current_slot
var temp_path = "user://temp.dat"
var save_slot_pointer_path = "user://save_slot_pointer.dat"
var data = {
	"player_data" : {},
	"level_data" : {},
	"mission_data" : {},
	"other_data" : {},
	}
var current_slot := -1 #set by world.gd/first_time_level_setup and /setup_title_and_background
var has_save := false

@onready var w = get_tree().get_root().get_node("World")



### SAVE ###

func write_player_data_to_save(current_level):
	var pc = f.pc()
	var guns = pc.guns
	var gun_data = {}
	var item_data = []

	for g in guns.get_children():
		gun_data[g.name] = {
			"level" : g.level,
			"xp" : g.xp
			}
		if g.max_ammo != 0:
			gun_data[g.name]["ammo"] = g.ammo

	for i in pc.item_array:
		item_data.append(i.resource_path)

	data["player_data"] = {
		"current_level" : current_level.scene_file_path,
		"position" : pc.position,
		"hp" : pc.hp,
		"max_hp" : pc.max_hp,
		"money" : pc.money,
		"gun_data" : gun_data,
		"item_data" : item_data,
		"read_conversations" : pc.read_conversations.duplicate(true),
		"known_topics" : pc.known_topics.duplicate(true),
	}

	write_to_file(save_path, data)
	print("player data written to save")



func write_level_data_to_temp(current_level):
	var limited_props = []
	for p in get_tree().get_nodes_in_group("LimitedProps"):
		var scoped_data = {
			"name" : p.name,
			"spent" : p.spent
			}
		limited_props.append(scoped_data)

	var limited_triggers = []
	for t in get_tree().get_nodes_in_group("LimitedTriggers"):
		var scoped_data = {
			"name" : t.name,
			"spent" : t.spent
			}
		limited_triggers.append(scoped_data)

	data["level_data"][current_level.level_name] = {
		"limited_props": limited_props,
		"limited_triggers": limited_triggers
	}
	write_to_file(temp_path, data)
	print("level data saved to temp")



func write_mission_data_to_save(): #TODO: last session moved this to trigger save and load last, verify this works
	var side_missions_deconstructed = {}
	for m in ms.side_missions:
		side_missions_deconstructed[m.resource_path] = m.current_stage
	data["mission_data"] = {
		"main_mission_stage" : ms.main_mission_stage,
		"side_missions_deconstructed" : side_missions_deconstructed,
		"mission_progress_history" : ms.mission_progress_history,
		}
	write_to_file(save_path, data)
	print("mission data written to save")



func write_other_data_to_save(): #misc system data, not saved in temp
	data["other_data"]["unix_time"] = Time.get_unix_time_from_system()
	data["other_data"]["uptime"] = Uptime.get_total_uptime()
	write_to_file(save_path, data)



### RESET ###

#Empties the in-memory save data. Used on New Game, so a new file doesn't inherit the previous file's data.
func reset_data():
	data = {
		"player_data" : {},
		"level_data" : {},
		"mission_data" : {},
		"other_data" : {},
		}


#New Game: empty in-memory data, an empty temp file (doors read level data from temp) and a fresh uptime.
func start_new_game_data():
	reset_data()
	write_to_file(temp_path, data)
	Uptime.start_tracking_uptime(0)
	print("save data reset for new game")



### COPY ###

func copy_level_data_from_save_to_temp():
	var save_data = read_from_file(save_path)
	if !save_data.has("level_data"):
		print("no level data to copy from save to temp")
	var scoped_data = {}
	scoped_data["level_data"] = save_data["level_data"]
	write_to_file(temp_path, scoped_data)
	#every load goes through here: replace the in-memory copy with the loaded save, so later saves and temp writes
	#(which write the whole in-memory data) don't put this session's earlier data back over it
	reset_data()
	for key in data.keys():
		if save_data.has(key):
			data[key] = save_data[key].duplicate(true)
	print("level data copied from save to temp")



func copy_level_data_from_temp_to_save():
	var temp_data = read_from_file(temp_path)
	var save_data = read_from_file(save_path)
	if !temp_data.has("level_data"):
		print("no level data to copy from temp to save")
	var scoped_data = {}
	scoped_data["player_data"] = save_data["player_data"]
	scoped_data["level_data"] = temp_data["level_data"]
	scoped_data["mission_data"] = save_data["mission_data"]
	scoped_data["other_data"] = save_data.get("other_data", {}) #keep it, rather than relying on write_other_data_to_save() running next
	write_to_file(save_path, scoped_data)
	data["level_data"] = temp_data["level_data"].duplicate(true) #keep the in-memory copy in step with what was just saved
	print("level data copied from temp to save")



### LOAD ###

func read_mission_data_from_save():
	var scoped_data = read_from_file(save_path)
	var mission_data = scoped_data["mission_data"]
	ms.main_mission_stage = mission_data["main_mission_stage"]
	ms.side_missions = []
	for path in mission_data["side_missions_deconstructed"].keys():
		var side_mission = ms.load_side_mission(path)
		side_mission.current_stage = mission_data["side_missions_deconstructed"][path] #the key's value is the current stage
		ms.side_missions.append(side_mission)
	ms.mission_progress_history = mission_data["mission_progress_history"]
	print("mission data loaded from save")



func read_player_data_from_save():
	var scoped_data = read_from_file(save_path)
	var player_data = scoped_data["player_data"]

	#wait for the whole level change: it places the player at the spawn point after spawning entities (several frames),
	#so the saved data must be applied afterwards, and to the new player rather than the one being replaced
	if !await w.change_level_via_code(player_data["current_level"], true): return #the saved level no longer exists

	var pc = f.pc()
	var guns = pc.guns
	pc.get_node("PlayerCamera").reset()
	pc.position = player_data["position"]
	pc.reset_physics_interpolation() #teleport: don't interpolate from the old position
	pc.hp = player_data["hp"]
	pc.max_hp = player_data["max_hp"]
	pc.money = player_data["money"]
	pc.read_conversations = player_data.get("read_conversations", {}).duplicate(true) #older saves have no read conversations
	pc.set_known_topics(player_data.get("known_topics", {}))

	pc.item_array.clear()
	for i in player_data["item_data"]:
		var item_resource = load(i)
		pc.item_array.append(item_resource)


	for g in guns.get_children():
		g.free()

	for d in player_data["gun_data"]:
		var gun_scene = load("res://src/Gun/%s" %d + ".tscn")
		if gun_scene == null:
			printerr("ERROR: cannot find gun scene at: res://src/Gun/%s" %d + ".tscn")
			return
		guns.add_child(gun_scene.instantiate())

	for g in guns.get_children():
		g.visible = (g == guns.get_child(0))
		g.level = player_data["gun_data"][g.name]["level"]
		g.xp = player_data["gun_data"][g.name]["xp"]
		if g.max_ammo != 0:
			g.ammo = player_data["gun_data"][g.name]["ammo"]

	pc.emit_signal("hp_updated", pc.hp, pc.max_hp, "load_game")
	pc.emit_signal("guns_updated", guns.get_children(), "load_game")
	pc.emit_signal("money_updated", pc.money)
	#pc.update_inventory()
	pc.emit_signal("invincibility_end")
	print("player data loaded")



func read_level_data_from_temp(current_level):
	var level_data := _read_level_data(temp_path)
	if !level_data.has(current_level.level_name):
		print("no previous level data in temp")
		return
	var current_level_data = level_data[current_level.level_name]
	set_props_spent(current_level_data["limited_props"])
	set_triggers_spent(current_level_data["limited_triggers"])
	print("level data loaded from temp")


func read_level_data_from_save(current_level):
	var level_data := _read_level_data(save_path)
	if !level_data.has(current_level.level_name):
		print("no previous level data in save")
		return
	var current_level_data = level_data[current_level.level_name]
	set_props_spent(current_level_data["limited_props"])
	set_triggers_spent(current_level_data["limited_triggers"])
	print("level data loaded from save")



func read_other_data_from_save(): #misc system data, not saved in temp
	var scoped_data = read_from_file(save_path)
	Uptime.start_tracking_uptime(scoped_data["other_data"]["uptime"])
	print("other data loaded from save")

#### HELPER ###

func _read_level_data(file_path) -> Dictionary:
	if !FileAccess.file_exists(file_path):
		return {}
	var scoped_data = read_from_file(file_path)
	if !(scoped_data is Dictionary) or !(scoped_data.get("level_data") is Dictionary):
		printerr("ERROR: no level data in file: " + file_path)
		return {}
	return scoped_data["level_data"]


func read_from_file(file_path):
	var read_data
	var file = FileAccess.open(file_path, FileAccess.READ)
	if file:
		read_data = file.get_var()
	else:
		printerr("ERROR: cannot read file at: " + file_path)
	return read_data


func write_to_file(file_path, written_data):
	var file = FileAccess.open(file_path, FileAccess.WRITE)
	if file: #if this doesnt work try file.get_error() == OK
		file.store_var(written_data)
		file.close()
	else:
		printerr("ERROR: cannot write data to " + file_path)


func get_save_file_indices() -> Array[int]:
	var out: Array[int] = []
	var prefix =  "save_"
	var dir := DirAccess.open("user://")
	if dir == null:
		printerr("ERROR: Could not open user folder")
		return([-1])
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while file_name != "":
		if !dir.current_is_dir():
			if file_name.begins_with(prefix) && !file_name.contains("save_slot_pointer"):
				var index: int = int(file_name.get_basename().trim_prefix(prefix))
				out.append(index)
		file_name = dir.get_next()
	dir.list_dir_end()
	return out

func get_last_valid_slot() -> int:
	var out := -1
	#var latest_unix_time := 0
	if !FileAccess.file_exists(save_slot_pointer_path):
		var save_file_indices = get_save_file_indices()
		if save_file_indices.size() == 0:
			print("no save files found")
			return out #-1, no save files
		else:
			print("no save slot pointer file found, getting highest index save slot")
			out = get_save_file_indices()[-1] #last one
			return out

	var save_slot_pointer_array = read_from_file(save_slot_pointer_path)
	var pointed_index = int(save_slot_pointer_array["current_slot"])
	if pointed_index in get_save_file_indices():
		out = pointed_index
	else:
		print("no save file at where pointer points, getting highest index save slot")
		out = get_save_file_indices()[-1] #last one
	return out

func get_next_available_slot() -> int:
	var incides = get_save_file_indices()
	return incides.max() + 1

func write_save_slot_pointer():
	var save_slot_pointer_data = {}
	save_slot_pointer_data["current_slot"] = current_slot
	save_slot_pointer_data["unix_time"] = Time.get_unix_time_from_system()
	write_to_file(save_slot_pointer_path, save_slot_pointer_data)
	print("wrote save slot pointer")


func set_props_spent(limited_props):
	await get_tree().create_timer(0.01, true, false).timeout #wait for props to spawn #TODO: check if these flags are correct
	for saved in limited_props:
		for current in get_tree().get_nodes_in_group("LimitedProps"):
			if saved["name"] == current.name:
				if saved["spent"]:
					current.spent = true
					current.expend_prop()

func set_triggers_spent(limited_triggers):
	await get_tree().create_timer(0.01, true, false).timeout #wait for triggers to spawn #TODO: check if these flags are correct
	for saved in limited_triggers:
		for current in get_tree().get_nodes_in_group("LimitedTriggers"):
			if saved["name"] == current.name:
				if saved["spent"]:
					await get_tree().process_frame
					current.spent = true
					current.expend_trigger()

func file_select_copy_save(from_index) -> int:
	var new_index = get_next_available_slot()
	var dir := DirAccess.open("user://")
	var from_path = "user://save_%d.dat" % from_index
	var to_path = "user://save_%d.dat" % new_index
	var err = dir.copy_absolute(from_path, to_path)
	#failed to open save_0.dat
	if err != OK:
		printerr("ERROR: failed to copy save")
		return -1
	print("copied save")
	return new_index

func file_select_delete_save(deleted_index: int):
	var dir := DirAccess.open("user://")
	dir.remove("save_%d.dat" % deleted_index)

	var indices = get_save_file_indices()
	indices.sort()
	var remap_slots := {}
	for n in indices.size():
		var old_i: int = indices[n]
		var new_i: int = n
		remap_slots[old_i] = new_i
		if old_i != new_i:
			dir.rename("save_%d.dat" % old_i, "save_%d.dat" % new_i)

	# fix up the pointer file
	var pointed := -1
	if FileAccess.file_exists(save_slot_pointer_path):
		pointed = int(read_from_file(save_slot_pointer_path)["current_slot"])

	if indices.size() == 0:
		dir.remove("save_slot_pointer.dat")
		current_slot = -1
		has_save = false
		return

	var new_pointed: int
	if remap_slots.has(pointed):
		new_pointed = remap_slots[pointed]
	else: # pointed at the deleted save (or nothing): land on the file that took its place
		new_pointed = clampi(deleted_index, 0, indices.size() - 1)

	# keep the in-memory slot in sync so the next save doesn't hit the wrong file
	if remap_slots.has(current_slot):
		current_slot = remap_slots[current_slot]
	else:
		current_slot = new_pointed

	var pointer_data = {"current_slot": new_pointed, "unix_time": Time.get_unix_time_from_system()}
	write_to_file(save_slot_pointer_path, pointer_data)
	print("deleted save")



### OPTIONS ###

func load_options():
	var options = OPTIONS.instantiate()
	options.ishidden = true
	w.ml.add_child(options)
	options.tabs.get_node("Settings").load_settings()
	options.tabs.get_node("KeyConfig").rm.load_input_map() #TODO: migrate to Inputconfig script
	#options.tabs.get_node("ControllerConfig").load_input_map()
	await get_tree().process_frame
	options.queue_free()
