extends Node2D

signal finished_spawn_entities_step

const HUD = preload("res://src/UI/HUD/HUD.tscn")
const INVENTORY = preload("res://src/UI/Inventory/Inventory.tscn")
const LEVEL_TEXT = preload("res://src/UI/LevelText.tscn")
const PAUSEMENU = preload("res://src/UI/PauseMenu.tscn")
const JUNIPER = preload("res://src/Player/Juniper.tscn")
const TITLE = preload("res://src/UI/Title/Title.tscn")
const TITLECAM = preload("res://src/UI/Title/TitleCam.tscn")

const SPAWN_STEP_TIMEOUT_MS := 3000

var current_level
var is_in_transition := false

@export var development_stage: String = "Alpha"
var internal_version: String = get_internal_version()
@export var release_version: String
@export var is_release = false
@export var do_skip_title = false #skipping title just loads the start_level without loading a save
@export var debug_visible = false
@export var default_gun_array: Array[String]
@export var default_topic_array: Array[String]
@export var default_item_array: Array[String]
@export var default_hp: int

@export var start_level_path: String
@onready var ui = $UILayer
@onready var hl = $HUDLayer
@onready var el = $EditorLayer
@onready var dl = $DebugLayer
@onready var bl = $BlackoutLayer
@onready var ml = $MenuLayer
@onready var il = $InventoryLayer
@onready var dll = $DialogLayer

@onready var farthest_back = $FarthestBack
@onready var middle_back = $MiddleBack
@onready var player_back = $PlayerBack
@onready var player_front = $PlayerFront
@onready var middle_front = $MiddleFront
@onready var farthest_front = $FarthestFront



func _ready():
	print(AudioServer.get_output_device_list())
	#AudioServer.output_device = de
	get_tree().get_root().connect("close_requested", Callable(self, "on_root_window_close_requested"))
	self.visibility_layer = 2
	self.child_entered_tree.connect(child_layer_set)
	for node: Node in [farthest_back, middle_back, player_back, player_front, middle_front, farthest_front]:
		if node is CanvasItem:
			node.visibility_layer = 2
		node.child_entered_tree.connect(child_layer_set)
	for node: Node in get_children():
		if node is CanvasLayer and !node.follow_viewport_enabled: #UI animates per rendered frame, not per physics tick, so don't physics-interpolate it
			node.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF

	if !do_skip_title:
		setup_title_and_background()
	else:
		first_time_level_setup()

	SaveSystem.load_options()

	# Grab the default viewport width and height
	var width = ProjectSettings.get_setting("display/window/size/viewport_width")
	var height = ProjectSettings.get_setting("display/window/size/viewport_height")

	# Apply them to the root window as the minimum size
	var main_window = get_tree().get_root()
	main_window.set_min_size(Vector2i(width, height))

	vs.connect("scale_changed", Callable(self, "_resolution_scale_changed"))
	_resolution_scale_changed(vs.resolution_scale)


func child_layer_set(c: Node): #set the visibility layer of all children to layer 2 so that they're rendered by the subviewport
	if c == self:
		return
	c.child_entered_tree.connect(child_layer_set)
	# ^ Makes the function recursive so it gets called for all descendants
	if c is CanvasItem:
		c.visibility_layer = 2

#the layer above is runtime-only. call these around PackedScene.pack() so it doesn't get saved onto every node in the scene file
func strip_visibility_layers(root: Node) -> Array:
	var nodes: Array = root.find_children("*", "CanvasItem", true, false)
	nodes.append(root)
	var stripped: Array = []
	for n in nodes:
		if n is CanvasItem and n.visibility_layer == 2:
			n.visibility_layer = 1
			stripped.append(n)
	return stripped

func restore_visibility_layers(stripped: Array):
	for n in stripped:
		n.visibility_layer = 2


#func set_debug_visible(vis = !debug_visible): #makes triggers and visutils visible #TODO redo this system
	#debug_visible = vis
	#for t in get_tree().get_nodes_in_group("TriggerVisuals"):
		#t.visible = vis
	#for u in get_tree().get_nodes_in_group("VisualUtilities"):
		#u.visible = vis
	#print("debug_visible == ", debug_visible)


func _input(event):
	if event.is_action_pressed("inventory") && f.pc():
		if !il.has_node("Inventory") && !get_tree().paused && !f.pc().disabled && inp.can_act && !dll.has_node("DialogBox"):
			il.add_child(INVENTORY.instantiate())

	if event.is_action_pressed("pause") && !ml.has_node("Title") && !el.has_node("Editor"):
		if !ml.has_node("PauseMenu") && !get_tree().paused && !f.pc().dead:
			ml.add_child(PAUSEMENU.instantiate())

	if event.is_action_pressed("window_maximize"):
		if DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_MAXIMIZED:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
		else:
			DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)


### LEVEL CHANGE ###

func setup_title_and_background():
	SaveSystem.current_slot = SaveSystem.get_last_valid_slot()
	print(SaveSystem.get_last_valid_slot())
	if SaveSystem.current_slot == -1:
		SaveSystem.current_slot = 0
		current_level = load(start_level_path).instantiate()

	else:
		SaveSystem.has_save = true
		var data = SaveSystem.read_from_file(SaveSystem.save_path)
		current_level = load(data["player_data"]["current_level"]).instantiate()

	bl.visible = true #TODO: this is a bandaid solution to saving in editor causing world.gd to have some layers invisible. since it's only supposed to save the current level, I'm not sure why this is affecting the world node
	ui.visible = true
	current_level.ignore_music_for_title = true
	add_child(current_level)
	ml.add_child(TITLE.instantiate())
	add_child(TITLECAM.instantiate())
	await spawn_entities()
	#await get_tree().physics_frame
	#await get_tree().physics_frame #wait for npcs to spawn #caused by camera reset time #TODO: is this actally needed without player camera?
	setup_missions(false, "first_time")


func ensure_hud():
	if not f.hud():
		get_node("HUDLayer/HUDGroup").add_child(HUD.instantiate())

# Used for revival
func restore_hud(pc):
	# Reinstantiate the HUD and level music
	ensure_hud()
	pc.setup_hud()

	am.stop_music()
	if current_level.music != "":
		am.play_music(current_level.music)


func first_time_level_setup():
	print("first time level setup")
	SaveSystem.current_slot = SaveSystem.get_last_valid_slot()
	if SaveSystem.current_slot == -1:
		SaveSystem.current_slot = 0
	else:
		SaveSystem.has_save = true
	bl.visible = true #TODO: this is a bandaid solution to saving in editor causing world.gd to have some layers invisible. since it's only supposed to save the current level, I'm not sure why this is affecting the world node
	ui.visible = true
	var pc = JUNIPER.instantiate()
	add_child(pc)
	ensure_hud()
	current_level = load(start_level_path).instantiate()
	add_child(current_level)
	if current_level.debug_guns_on_enter != []:
		pc.gm.setup_guns(current_level.debug_guns_on_enter)
	else:
		pc.gm.setup_guns(default_gun_array)
	if current_level.debug_topics_on_enter != []:
		pc.setup_topics(current_level.debug_topics_on_enter)
	else:
		pc.setup_topics(default_topic_array)
	if current_level.debug_items_on_enter != []:
		pc.setup_items(current_level.debug_items_on_enter)
	else:
		pc.setup_items(default_item_array)
	if current_level.debug_hp_on_enter != 0:
		pc.max_hp = current_level.debug_hp_on_enter
		pc.hp = pc.max_hp
	else:
		pc.max_hp = default_hp
		pc.hp = pc.max_hp
	pc.setup_hud()
	await spawn_entities()

	$Juniper.global_position = get_spawn_point().global_position
	$Juniper/PlayerCamera.reset() #TODO: REMOVE THESE AWAITS IT CAUSES SHIT TO MULTITHREAD

	#wipe would go here if we want one
	display_level_text(current_level)
	await get_tree().physics_frame
	await get_tree().physics_frame #wait for npcs to spawn #caused by camera reset time
	setup_missions(false, "first_time")
	run_conversation_on_enter(current_level) #after setup_missions, which sets the mission state it depends on


func level_exists(level_path, from := "change_level_via_code") -> bool: #TRG-01: a blank or deleted level path plays "wrong" instead of crashing
	if ResourceLoader.exists(level_path): return true
	print("WARNING: %s leads to a missing level: '%s'" % [from, level_path]) #print, not push_warning: a running game's push_warning only shows in Debugger > Errors, not Output
	am.play("wrong")
	return false


func change_level_via_code(level_path, use_save_data, spawn_position = null, revive_iframes := false) -> bool:
	if !level_exists(level_path): return false
	print("changing level via code")
	inp.can_act = true
	if ml.has_node("Title"): ml.get_node("Title").exit()
	if ml.has_node("PauseMenu"): ml.get_node("PauseMenu").exit()
	if ui.has_node("Title"): ui.get_node("Title").queue_free()
	if ui.has_node("LevelSelect"): ui.get_node("LevelSelect").queue_free()
	if ui.has_node("GunShop"): ui.get_node("GunShop").queue_free()
	if has_node("DeathCamera"): get_node("DeathCamera").queue_free()
	if has_node("MenuLayer/LevelSelect"): get_node("MenuLayer/LevelSelect").queue_free()
	if f.db(): await f.db().exit()
	$HUDLayer/HUDAnimator.play("RESET")
	if f.hud():
		f.hud().free()
	clear_spawn_layers()
	for kb in get_tree().get_nodes_in_group("KillBoxes"):
		kb.forbid = true
	current_level.free()
	current_level = null
	am.stop_sfx()
	if f.pc() != null: f.pc().free()

	var pc = JUNIPER.instantiate()
	add_child(pc)
	pc.velocity = Vector2.ZERO
	ensure_hud()
	current_level = load(level_path).instantiate()
	add_child(current_level)
	if !use_save_data:
		if current_level.debug_guns_on_enter != []:
			pc.gm.setup_guns(current_level.debug_guns_on_enter)
		else:
			pc.gm.setup_guns(default_gun_array)
		if current_level.debug_topics_on_enter != []:
			pc.setup_topics(current_level.debug_topics_on_enter)
		else:
			pc.setup_topics(default_topic_array)
		if current_level.debug_items_on_enter != []:
			pc.setup_items(current_level.debug_items_on_enter)
		else:
			pc.setup_items(default_item_array)
		if current_level.debug_hp_on_enter != 0:
			pc.max_hp = current_level.debug_hp_on_enter
			pc.hp = pc.max_hp
		else:
			pc.max_hp = default_hp
			pc.hp = pc.max_hp
	pc.setup_hud()

	await spawn_entities()

	var respawn_position = spawn_position
	if respawn_position == null:
		respawn_position = get_spawn_point().global_position
	$Juniper.global_position = respawn_position
	$Juniper/PlayerCamera.reset()
	if revive_iframes:
		pc.do_iframes()

	#wipe would go here if we want one
	display_level_text(current_level)
	if use_save_data:
		SaveSystem.read_level_data_from_temp(current_level)
	await get_tree().physics_frame
	await get_tree().physics_frame #wait for npcs to spawn, takes 2 frames for some reason ##is it read_player_data from save related?
	setup_missions(use_save_data, "code")
	if !use_save_data: #new game, level select, debug reload; never when loading a save
		run_conversation_on_enter(current_level) #after setup_missions, which sets the mission state it depends on
	return true



func change_level_via_trigger(level_path, door_index, trigger: Node = null):
	var from = "A trigger"
	if trigger: #e.g. door 'Triggers/Door' in Frog.tscn at (3760, 1808) (door index 0)
		from = "%s '%s' in %s at %s (door index %d)" % [trigger.trigger_type, current_level.get_path_to(trigger), current_level.scene_file_path.get_file(), Vector2i(trigger.global_position), door_index]
	if !level_exists(level_path, from):
		for t in ["TransitionIris", "TransitionWipe"]: #reopen the screen the door or load zone closed
			if bl.has_node(t): bl.get_node(t).play_out_animation()
		inp.can_act = true
		return
	print("changing level via trigger")
	inp.can_act = true
	SaveSystem.write_level_data_to_temp(current_level)
	if f.db(): await f.db().exit()
	$HUDLayer/HUDAnimator.play("RESET")
	clear_spawn_layers()
	for kb in get_tree().get_nodes_in_group("KillBoxes"):
		kb.forbid = true
	var old_level_path = current_level.scene_file_path
	current_level.free()
	current_level = null
	#Note: Juniper and HUD are never freed this way

	current_level = load(level_path).instantiate()
	add_child(current_level)

	await spawn_entities()

	$Juniper/PlayerCamera.reset()

	do_transition(old_level_path, level_path)

	SaveSystem.read_level_data_from_temp(current_level)
	await get_tree().process_frame
	await get_tree().process_frame #wait for npcs to spawn, takes 2 frames for some reason
	setup_missions(false, "trigger")
	setup_door(door_index, old_level_path)



func do_transition(old_level_path, level_path):
	is_in_transition = true
	inp.can_act = false
	if bl.has_node("TransitionWipe"): #LOADZONES
		await get_tree().create_timer(0.8).timeout
		$BlackoutLayer/TransitionWipe.play_out_animation()
		am.fade_sfx(0.8)
		await $BlackoutLayer/TransitionWipe.tree_exiting #wait for a bit of the animation to finish
		inp.can_act = true
		is_in_transition = false
		if old_level_path != level_path:
			display_level_text(current_level)
		run_conversation_on_enter(current_level)

	elif bl.has_node("TransitionIris"): #DOORS
		await get_tree().create_timer(0.4).timeout
		$BlackoutLayer/TransitionIris.play_out_animation()
		am.fade_sfx(0.4)
		await $BlackoutLayer/TransitionIris.tree_exiting #wait for a bit of the animation to finish
		inp.can_act = true
		is_in_transition = false
		if old_level_path != level_path:
			display_level_text(current_level)
		run_conversation_on_enter(current_level)


func setup_missions(use_save_data: bool, type = "first_time"):
	if !use_save_data and type != "trigger": #new game, level select, debug reload: start from the level's default or debug mission state
		ms.reset_missions()
	if !current_level.mission_level_update: return
	print("setting up missions")
	#main mission
	if use_save_data: #setup all main and side stages
		ms.setup_level_from_mission_progress_history()
	else:
		var is_entering = true

		if type != "trigger": #Don't if we're moving thru a door or loadzone
			if current_level.debug_main_mission_stage_name: #add all stages until we get to the one that matches.
				var main_array = []
				var main_array_completed = false
				for s in ms.MAIN_MISSION:
					if !main_array_completed:
						main_array.append(["Main", s[0]])
						if s[0] == current_level.debug_main_mission_stage_name:
							ms.main_mission_stage = s
							main_array_completed = true
				ms.mission_progress_history = main_array.duplicate(true) #so saving and loading replays up to the debug stage
				ms.setup_level_from_array(main_array, is_entering)
			else: #start with the very first main mission stage
				ms.main_mission_stage = ms.MAIN_MISSION[0]
				ms.update_level_via_mission("Main", "current", is_entering)
		else: #trigger
			var main_array = []
			var main_array_completed = false
			for s in ms.MAIN_MISSION:
				if !main_array_completed:
					main_array.append(["Main", s[0]])
					if s[0] == ms.main_mission_stage[0]:
						ms.main_mission_stage = s
						main_array_completed = true
			ms.setup_level_from_array(main_array, is_entering)


		#side missions
		for m in current_level.side_missions_on_enter: #never need to add these if we're loading save data
			ms.start_side_mission(m) #Note: this does runtime updates for these missions

		var side_array = []
		var side_array_completed = false
		for m in ms.side_missions:
			if !side_array_completed:
				for s in m.stages:
					if !side_array_completed:
						side_array.append([m.resource_path.get_file().trim_suffix(".tres"), s[0]])
						if s[0] == m.current_stage:
							side_array_completed = true
		ms.setup_level_from_array(side_array, is_entering)
		ms.mission_progress_check()

	#conversations come from the current stages only, never from the replay above
	ms.rebuild_npc_conversations()



func setup_door(door_index, old_level_path):
	var doors_found = 0

	for t in get_tree().get_nodes_in_group("LevelTriggers"):
		var do_door_check = false
		if t.is_in_group("Doors"):
			if t.same_level && t.door_index == door_index:
				do_door_check = true
		if t.level == old_level_path && t.door_index == door_index:
			do_door_check = true

		if do_door_check:
			doors_found += 1
			var size = t.get_node("CollisionShape2D").shape.size
			if t.is_in_group("LoadZones"):
				match t.direction:
					t.Direction.LEFT: $Juniper.global_position = t.global_position + Vector2(32, size.y)
					t.Direction.RIGHT: $Juniper.global_position = t.global_position + Vector2(-32, size.y)
					t.Direction.UP: $Juniper.global_position = t.global_position + Vector2((size.x * 0.5), -32)
					t.Direction.DOWN: $Juniper.global_position = t.global_position + Vector2((size.x * 0.5), 32)
					_: printerr("ERROR: Invalid direction on Load Zone")
			elif t.is_in_group("Doors"):
				$Juniper.global_position = t.global_position + Vector2(size.x * 0.5, size.y)
			$Juniper.reset_physics_interpolation() #teleport: don't interpolate from the old position

			if doors_found == 0:
				printerr("ERROR: could not find door with right index")
			if doors_found > 1:
				printerr("ERROR: more than one door with same index")



### HELPERS ###

func display_level_text(level):
	if ui.has_node("LevelText"):
		$UILayer/LevelText.free()
	var level_text = LEVEL_TEXT.instantiate()
	level_text.text = level.name #TODO: in final version switch this to display name
	ui.add_child(level_text)

func run_conversation_on_enter(level):
	var conversation = ms.get_level_enter_conversation()
	if conversation == "":
		return
	level.do_conversation_on_enter(conversation, level.level_type == level.LevelType.PLAYERLESS_CUTSCENE)

func clear_spawn_layers():
	for sl in [farthest_back, middle_back, player_back, player_front, middle_front, farthest_front]:
		for c in sl.get_children():
			c.free()


### SPAWN ENITITES ###

func spawn_entities():
	#TODO: Timing for setting allow_spawn (mission system) goes up here)
	#cleanup
	for wg in get_tree().get_nodes_in_group("WaypointGlobals"):
		if wg.uses_spawn:
			wg.queue_free()

	var level = current_level
	await _run_spawn_group("TriggerSpawns", "trigger")
	print("all triggers spawned")
	if current_level != level: return
	await _run_spawn_group("ActorSpawns", "actor")
	print("all actors spawned")
	if current_level != level: return
	await _run_spawn_group("WaypointGlobalSpawns", "waypoint_global") #NOTE: some wpg were null at a point, might cause issues
	print("all waypoint globals spawned")
	if current_level != level: return
	await _run_spawn_group("PropSpawns", "prop")
	print("all props spawned")
	if current_level != level: return


	for t in get_tree().get_nodes_in_group("Triggers"):
		if t.has_method("link"): t.link()
	for a in get_tree().get_nodes_in_group("Actors"):
		if a.has_method("link"): a.link()
	for wg in get_tree().get_nodes_in_group("WaypointGlobals"):
		if wg.has_method("link"): wg.link()
	for p in get_tree().get_nodes_in_group("Props"):
		if p.has_method("link"): p.link()
	print("link step completed")

func _run_spawn_group(group: String, label: String) -> void:
	var level = current_level
	var spawners = get_tree().get_nodes_in_group(group).filter(func(s): return is_instance_valid(s))
	var state := {"count": 0}
	var on_step := func(): state.count += 1
	finished_spawn_entities_step.connect(on_step)
	for s in spawners:
		s.spawn()
	var deadline := Time.get_ticks_msec() + SPAWN_STEP_TIMEOUT_MS
	while state.count < spawners.size():
		if current_level != level:
			break
		if Time.get_ticks_msec() > deadline:
			printerr("Spawn group '%s' timed out: %d/%d finished" % [label, state.count, spawners.size()])
			breakpoint
			break
		await get_tree().process_frame
	finished_spawn_entities_step.disconnect(on_step)


func _run_spawn_step(spawner: Node, label: String, level):
	var desc = "%s (%s)" % [spawner.name, spawner.get_path()]
	var state := {"done": false}
	var on_done := func(): state.done = true
	finished_spawn_entities_step.connect(on_done, CONNECT_ONE_SHOT)
	spawner.spawn()
	var deadline := Time.get_ticks_msec() + SPAWN_STEP_TIMEOUT_MS
	while !state.done: #skipped entirely if setup() emitted synchronously
		if current_level != level: # level was swapped out, abandon quietly
			if finished_spawn_entities_step.is_connected(on_done):
				finished_spawn_entities_step.disconnect(on_done)
			return
		if Time.get_ticks_msec() > deadline:
			if finished_spawn_entities_step.is_connected(on_done):
				finished_spawn_entities_step.disconnect(on_done)
			printerr("ERROR: Spawn step '%s' timed out on %s" % [label, desc])
			breakpoint
			return
		await get_tree().process_frame

### GETTERS ###

func get_internal_version() -> String:
	var current_date = Time.get_date_dict_from_system()
	var years_since = current_date["year"] - 2021
	var months_since = current_date["month"] - 3
	var days_since = current_date["day"] - 18

	months_since += 12 * years_since
	if days_since < 0:
		var days_last_month
		match current_date["month"]:
			1, 2, 4, 6, 8, 9, 11:
				days_last_month = 31
			3:
				days_last_month = 28
			5, 7, 10, 12:
				days_last_month = 30
		return(str(months_since -1) + "m" + str(days_last_month + days_since) + "d")
	else:
		return(str(months_since) + "m" + str(days_since) + "d")


func get_spawn_point() -> Node:
	var out
	var spawn_point_count = 0
	for s in get_tree().get_nodes_in_group("SpawnPoints"):
		out = s
		spawn_point_count += 1
	if spawn_point_count == 0:
		printerr("ERROR: LEVEL HAS NO SPAWN POINT FOR PC")
		return null
	elif spawn_point_count > 1:
		printerr("ERROR: LEVEL HAS MORE THAN ONE SPAWN POINT FOR PC")
		return null
	return out



### SIGNALS ###

func _resolution_scale_changed(resolution_scale):
	ui.scale = Vector2(resolution_scale, resolution_scale)
	hl.scale = Vector2(resolution_scale, resolution_scale)
	bl.scale = Vector2(resolution_scale, resolution_scale)
	var half_scale = max(ceil(vs.menu_resolution_scale / 2.0), 1)
	el.scale = Vector2(half_scale, half_scale)
	dl.scale = Vector2(half_scale, half_scale)
	ml.scale = Vector2(vs.menu_resolution_scale, vs.menu_resolution_scale)
	il.scale = Vector2(vs.inventory_resolution_scale, vs.inventory_resolution_scale)
	dll.scale = Vector2(vs.dialog_resolution_scale, vs.dialog_resolution_scale)

func on_root_window_close_requested():
	print("Closing Window")
	for kb in get_tree().get_nodes_in_group("KillBoxes"):
		kb.forbid = true
	#delete temp on game exit
	if FileAccess.file_exists(SaveSystem.temp_path):
		DirAccess.remove_absolute(SaveSystem.temp_path)
