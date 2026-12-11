extends Node #TODO: this script needs major cleanup

const INVENTORY_ICON = preload("res://src/UI/Inventory/InventoryIcon.tscn")
const GUN_SHOP = preload("res://src/UI/Shop/GunShop.tscn")
const FACE_DIR = "res://assets/Face/"
const DEFAULT_EXPRESSION = "Neutral"

@onready var w = get_tree().get_root().get_node("World")
@onready var pc = f.pc()
@onready var db = get_parent()



func parse_command(string, command_is_first):
	var command = string.split(",", true, 1)
	print("command: ", string)

	var function = command[0]
	var argument
	if command.size() > 1:
		argument = command[1]

	#print("function: ", function)
	#print("argument: ", argument)

	match await function:
		#/face, (face), (optional expression)
		#changes face_sprite to assets/Face/<face>/<expression>.png, Neutral if no expression is given
		"face":
			await face(argument, command_is_first)
		#/flipface, (string: direction)
		#flips the face sprite, to the opposite direction, or in a specified direction
		"flipface":
			flip_face(argument)
		#/name, (string)
		"name":
			if argument == "":
				printerr("COMMAND ERROR: no npc given for /name")
				return
			db.display_name(argument)
		"hidename":
			db.hide_name()
		"hideface":
			db.hide_name()
			await hide_face()
		"newchar": #/newchar, (face), (name), (optional expression)
			var a = string.split(",")
			if a.size() < 3:
				printerr("COMMAND ERROR: /newchar needs a face and a name: ", string)
				return
			face(a[1] + ("," + a[3] if a.size() > 3 else ""), command_is_first)
			db.display_name(a[2].to_lower())
			var npc_path = "res://src/Actor/NPC/%s.tscn" % a[1].capitalize()
			if ResourceLoader.exists(npc_path):
				var npc = load(npc_path).instantiate()
				voice(str(npc.voice_delay) + "," + str(npc.voiced) + "," + str(npc.voice_sfx))
				npc.free()
		"hide":#				/hide, (string: npc_id)									makes the npc with given id invisible
			set_visible(argument, false)
		"unhide":
			set_visible(argument, true)
		#/dexit, (string: npc_id)															the npc goes out through a door where it stands: door sound, then away
		"dexit":
			door_exit(argument)
		#/denter, (string: npc_id)															the npc comes in through a door where it stands: door sound, then back from away
		"denter":
			door_enter(argument)
		"voice":
			voice(argument)
		"uvoice":
			voice("%s,%s,%s" % [db.print_delay, db.do_print_sfx, db.print_sfx])

		"waypoint":#			/waypoint, (string: npc_id), (int: waypoint_index)
			waypoint(argument)
		"impactline": #adds a center line for impact #TODO: add clear command afterwards, while keeping the character_shown proper
			db.clear_text()
			db.dl.text = db.dl.text.insert(db.get_raw_index(), "\n")
			db.character_shown_count += 1

		"b":
			db.dl.text = db.dl.text.insert(db.get_raw_index(), "[b]")
			db.character_is_bbcode_count += 3
		"ub": #doesnt work at end of line
			db.dl.text = db.dl.text.insert(db.get_raw_index(), "[/b]")
			db.character_is_bbcode_count += 4
		"knockpc":
			var a = string.split(",")
			match a[1]:
				"left": pc.mm.knockback_direction = Vector2.LEFT
				"right": pc.mm.knockback_direction = Vector2.RIGHT
				_: #find an npc with that name
					var found_npcs = []
					for n in get_tree().get_nodes_in_group("NPCs"):
						if n.id.nocasecmp_to(a[1]) == 0:
							found_npcs.append(n)
					if found_npcs.is_empty():
						printerr("COMMAND ERROR: could not find NPC with id: " + a[1])
						return
					var x_dir = sign(pc.global_position.x - found_npcs[0].global_position.x)
					pc.mm.knockback_direction = Vector2(x_dir, 0)
			pc.mm.knockback_speed = Vector2(25, 40)
			pc.mm.change_state("knockback")
		#/pcanim, (string: animation) or /pcanim or /pcanim,reset
		#plays one of Juniper's AnimationPlayer animations in place of her inspect pose until reset or the dialog ends
		"pcanim":
			pc_anim(argument)
		#/npcanim, (string: npc_id), (string: animation) or /npcanim, (string: npc_id) or /npcanim, (string: npc_id), reset
		#plays an animation on an npc, overriding its state's animations until reset or the dialog ends
		"npcanim":
			npc_anim(argument)
		#/stage, (string: npc_id or "pc"/"player"), (int: stage waypoint index), (optional flags: jump, run, nowait, warp)
		#walks an actor to the WaypointGlobal tagged "stage" with that index, then they go back to what they were doing.
		#waits until they arrive unless nowait. jump: take jump waypoints when needed. run: npcs run (juniper always runs). warp: place instantly
		"stage":
			await stage(argument)
		#/stagewait																		waits until every actor sent with /stage,...,nowait has arrived
		"stagewait":
			await wait_for_staging(staging_actors)


		#"walk":#				/walk, (string: npc_id), (int: distance)				makes an npc walk a certain distance from their current pos
			#walk(argument)#																with negative being left and positive being right

		### Dialog Branching
		"yn":
			yes_no()
		"udb":
			merge_branch()
		"eb":
			end_branch()
		"options":
			options(argument)
		"topics":
			topics(argument)
		"mission_menu": #DONT USE. inserted automatically at the start of the last line of an NPC's menu prompt (DialogBox.start_npc_menu)
			var labels = []
			for c in db.mission_menu_choices:
				labels.append(c["label"])
			db.get_node("Options").options = labels
			show_response_options("mission_menu", true) #true = allow "Never Mind" answer
		"t": #/t,(topic_id) or /t,(topic_id),(paragraph_id)
			db.dl.text = db.dl.text.insert(db.get_raw_index(), "[b][color=#f3b131]") #bright gold
			db.character_is_bbcode_count += 18
			var t_args = argument.split(",")
			var paragraph = t_args[1].strip_edges() if t_args.size() > 1 else "basic"
			if pc.learn_topic(t_args[0], paragraph):
				ms.mission_progress_check()
				var inventory_icon = INVENTORY_ICON.instantiate()
				inventory_icon.type = "Book"
				w.ui.add_child(inventory_icon)
		"ut":
			db.dl.text = db.dl.text.insert(db.get_raw_index(), "[/color][/b]")
			db.character_is_bbcode_count += 12
			#db.dl.text += "[/color][/b] "
		"subprint":
			db.do_force_end = true
			db.end_via_subprint = true
			db.subprint_conversation = argument



		### Missions
		"progress_main_mission": #/progress_main_mission
			ms.progress_main_mission()
		"seek_main_mission", "seek_side_mission": #not implemented: MissionSystem's seek functions are commented out
			printerr("COMMAND ERROR: /%s is not implemented" % function)
		"start_side_mission": #/start_side_mission, (string: mission_name(filename))
			ms.start_side_mission(argument)
		"progress_side_mission": #/progress_side_mission, (string: mission_name(filename))
			ms.progress_side_mission(argument)
		"end_side_mission":#/end_side_mission, (string: mission_name(filename))
			ms.end_side_mission(argument)



		#"focus":#					/focus, (string: npc_id)							focuses PlayerCamera on an npc, doesn't work indoors
			#focus(argument)
		#"unfocus":#																		returns camera focus to the pc
			#unfocus()

		"lookat":#					/lookat, (string: npc_id), (string: target_npc_id) or ("player" or "pc") or ("notpc" or "notplayer")
			lookat(argument)
		"left":#					/left, (string: npc_id)								faces an npc left
			flip("left", argument)
		"right":#					/right, (string: npc_id)							faces an npc right
			flip("right", argument)

		"clear":#																		clears the text		(use at start of text)
			db.clear_text()
		"wait":#					/wait, (float: duration = 1.0)						clears text and hides db until duration
			await wait(argument)
		"auto":#																		blocks input and automatically progresses text
			if argument == "on":
				db.auto_input = true
				db.do_delay = true
			else:
				db.auto_input = false
		"autoinstant":
			if argument == "on":
				db.auto_input = true
				db.do_delay = false
			else:
				db.auto_input = false
				db.do_delay = true
		### Camera Control
		"cam":
			var a = string.split(",")
			var camera = pc.get_node("PlayerCamera")
			inp.can_act = false
			match a[1]:
				"to_pos":
					camera.control_add(["to_pos", float(a[2]), float(a[3]), float(a[4])])
				"to_player":
					camera.control_add(["to_player", float(a[2])])
				"to_waypoint":
					camera.control_add(["to_waypoint", int(a[2]), float(a[3])])
				"wait":
					camera.control_add(["wait", float(a[2])])
					db.busy = true
				"hold":
					camera.control_add(["hold"])
				"reset":
					camera.control_add(["reset"])

		### Shops
		"gun_shop":
			var gun_shop = GUN_SHOP.instantiate()
			await get_tree().create_timer(0.5).timeout #wait a brief period before opening the gun shop menu so that our dialog finishes properly
			w.ui.add_child(gun_shop)


### COMMANDS ###

func face(string, command_is_first):
	var face_node = db.get_node("Face")
	var face_sprite = face_node.get_node("Sprite2D")
	if string == "":
		printerr("COMMAND ERROR: no npc given for /face")
		return
	var n_face = string.split(",", true, 1)
	var id = n_face[0].strip_edges()
	var expression = n_face[1].strip_edges() if n_face.size() > 1 else ""

	face_node.visible = true
	face_sprite.texture = load_face_texture(id, expression)
	if !command_is_first: #run the full version if it's not the first command
		var change_was_needed = db.change_background(db.get_node("NPC"))
		db.dl.text = ""
		db.dl = db.get_node("NPC/DialogNPC")
		db.clear_text()
		if !change_was_needed:
			#db.dl.scroll_to_line(db.dl.get_character_line(db.current_character_index) + 1)
			db.get_node("AnimationPlayer").play("FaceEnter") #either play FlatToNPC or FaceIn, not both
		await db.get_node("AnimationPlayer").animation_finished




#Faces are folders with one 48x48 png per expression: assets/Face/<Face>/<Expression>.png.
#Names match case-insensitively. No expression, or one the face doesn't have, uses Neutral.
func load_face_texture(id: String, expression: String) -> Texture2D:
	var folder = find_resource_name(FACE_DIR, id + "/")
	if folder == "":
		printerr("COMMAND ERROR: no face folder %s%s" % [FACE_DIR, id])
		return null
	var path = FACE_DIR + folder
	if expression == "":
		expression = DEFAULT_EXPRESSION
	var file = find_resource_name(path, expression + ".png")
	if file == "" and expression.nocasecmp_to(DEFAULT_EXPRESSION) != 0:
		printerr("COMMAND ERROR: face %s has no expression %s, using %s" % [folder, expression, DEFAULT_EXPRESSION])
		file = find_resource_name(path, DEFAULT_EXPRESSION + ".png")
	if file == "":
		printerr("COMMAND ERROR: face %s has no %s.png" % [folder, DEFAULT_EXPRESSION])
		return null
	return load(path + file)

#The entry of dir named wanted (case-insensitive), as list_directory spells it; folders end in "/". "" if none.
#list_directory rather than DirAccess so it also works in exported builds, where pngs are remapped.
func find_resource_name(dir: String, wanted: String) -> String:
	for n in ResourceLoader.list_directory(dir):
		if n.nocasecmp_to(wanted) == 0:
			return n
	return ""


func flip_face(argument):
	if not argument:
		db.flip_face()
	else:
		db.flip_face(argument)

func hide_face():
	db.change_background(db.get_node("Flat"))
	db.dl = db.get_node("Flat/DialogFlat")
	db.clear_text()
	await db.get_node("AnimationPlayer").animation_finished


#NPCs matching id (any case); prints a COMMAND ERROR naming command if there are none
func find_npcs(id, command: String) -> Array:
	var out = []
	if id == null or id.strip_edges() == "":
		printerr("COMMAND ERROR: no npc given for /" + command)
		return out
	for n in get_tree().get_nodes_in_group("NPCs"):
		if n.id.nocasecmp_to(id.strip_edges()) == 0:
			out.append(n)
	if out.is_empty():
		printerr("COMMAND ERROR: could not find NPC with id: " + id)
	return out

func door_exit(id):
	for n in find_npcs(id, "dexit"):
		if n.state == "away":
			continue
		am.play("door", n)
		n.change_state("away")

func door_enter(id):
	for n in find_npcs(id, "denter"):
		if n.state != "away":
			continue
		am.play("door", n)
		n.change_state(n.starting_state if n.starting_state != "away" else "idle")


func set_visible(string, visible):
	if string == "":
		printerr("COMMAND ERROR: no npc given for /hide or /unhide")
		return
	var id = string.to_lower()
	for n in get_tree().get_nodes_in_group("NPCs"):
		if n.id.nocasecmp_to(id) == 0:
			n.visible = visible

func voice(string):
	var a = string.split(",")
	db.print_delay = float(a[0])
	db.punctuation_delay = float(a[0]) * 10.0
	match a[1]:
		"true": db.do_print_sfx = true
		"false": db.do_print_sfx = false
	db.print_sfx = a[2]


#func walk(string):
	#db.busy = true
	#
	#var walk = string.split(",", true, 1)
	#var id = walk[0]
	#var distance = int(walk[1])
	#
	#if walk[1] == null:
		#printerr("COMMAND ERROR: not enough arguments for /walk")
		#return
	#
	#for n in get_tree().get_nodes_in_group("NPCs"):
		#if n.id.nocasecmp_to(id) == 0:
			#n.target_pos = Vector2(n.global_position.x + (distance * 16), 0)
			#print("npc target position: ", n.target_pos)
			#
			#if n.global_position.x < n.target_pos.x: #npc to the left of target
				#n.move_dir = Vector2.RIGHT
			#if n.global_position.x > n.target_pos.x: #npc to the right of target
				#n.move_dir= Vector2.LEFT
		#
			#n.move_to_target_x()

func pc_anim(argument):
	var animation = argument.strip_edges() if argument != null else ""
	if animation.nocasecmp_to("reset") == 0:
		animation = ""
	var inspect = pc.mm.states["inspect"]
	if pc.mm.current_state != inspect: #dialog normally runs in inspect; any other state animates itself and would overwrite the pose
		printerr("COMMAND ERROR: /pcanim needs Juniper in the inspect state, she is in: " + pc.mm.current_state.name)
		return
	inspect.set_override_animation(animation.to_lower())


func npc_anim(argument):
	if argument == null or argument.strip_edges() == "":
		printerr("COMMAND ERROR: no npc given for /npcanim")
		return
	var a = argument.split(",")
	var id = a[0].strip_edges()
	var animation = a[1].strip_edges() if a.size() > 1 else ""
	var found_npcs = []
	for n in get_tree().get_nodes_in_group("NPCs"):
		if n.id.nocasecmp_to(id) == 0:
			found_npcs.append(n)
	if found_npcs.is_empty():
		printerr("COMMAND ERROR: could not find NPC with id: " + id)
		return
	for n in found_npcs:
		if animation == "" or animation.nocasecmp_to("reset") == 0:
			n.clear_override_animation()
		elif !n.set_override_animation(animation):
			printerr("COMMAND ERROR: NPC %s has no animation: %s" % [id, animation])


var staging_actors = [] #actors sent with /stage, for /stagewait

func stage(argument):
	var a = argument.split(",") if argument != null else PackedStringArray()
	if a.size() < 2 or !a[1].strip_edges().is_valid_int():
		printerr("COMMAND ERROR: /stage needs an actor and a stage waypoint index: ", argument)
		return
	var actor_id = a[0].strip_edges()
	var index = int(a[1])
	var flags = []
	for i in range(2, a.size()):
		flags.append(a[i].strip_edges().to_lower())
	var mark = JumpPlanner.get_stage_mark(get_tree(), index)
	if mark == null:
		printerr("COMMAND ERROR: no WaypointGlobal tagged stage with index %d" % index)
		return

	var actors = []
	if actor_id.to_lower() in ["pc", "player"]:
		actors.append(pc)
	else:
		for n in get_tree().get_nodes_in_group("NPCs"):
			if n.id.nocasecmp_to(actor_id) == 0:
				actors.append(n)
		if actors.is_empty():
			printerr("COMMAND ERROR: could not find NPC with id: " + actor_id)
			return

	for actor in actors:
		if "warp" in flags:
			actor.global_position = JumpPlanner.get_landing_point(actor, mark.global_position)
			actor.velocity = Vector2.ZERO
		elif actor == pc:
			pc.mm.states["stage"].start(mark, "jump" in flags)
		else:
			actor.start_stage(mark, "jump" in flags, "run" in flags)
		if !staging_actors.has(actor):
			staging_actors.append(actor)
	if !("nowait" in flags):
		await wait_for_staging(actors)

func is_staging(actor) -> bool:
	if !is_instance_valid(actor):
		return false
	if actor == pc:
		return pc.mm.states["stage"].is_moving()
	return actor.is_staging()

func wait_for_staging(actors: Array):
	db.busy = true
	while actors.any(is_staging):
		await get_tree().physics_frame
	staging_actors = staging_actors.filter(is_staging)
	db.busy = false


func waypoint(string):
	var a = string.split(",")
	var id = a[0]
	var index = int(a[1])
	for n in get_tree().get_nodes_in_group("NPCs"):
		if n.id.nocasecmp_to(id) == 0:
			n.walk_to_waypoint(index)


func focus(string):
	if string == "":
		printerr("COMMAND ERROR: no npc given for /focus")
		return
	var id = string
	for n in get_tree().get_nodes_in_group("NPCs"):
		if n.id.nocasecmp_to(id) == 0:
			pc.get_node("PlayerCamera").global_position = n.global_position


func unfocus():
	pc.get_node("PlayerCamera").position = Vector2.ZERO


func flip(direction, string):
	var id = string
	var found_npcs = 0
	for n in get_tree().get_nodes_in_group("NPCs"):
		if n.id.nocasecmp_to(id) == 0:
			found_npcs += 1
			n.get_node("Sprite2D").flip_h = direction == "right"
	if found_npcs == 0:
		printerr("COMMAND ERROR: could not find NPC with id: " + id)


func lookat(string): #TODO: enable multiple lookers
	var a = string.split(",")
	var npc_id = a[0]
	var target_id = a[1]

	var found_npcs = []
	for n in get_tree().get_nodes_in_group("NPCs"):
		if n.id.nocasecmp_to(npc_id) == 0:
			found_npcs.append(n)
	if found_npcs.is_empty():
		printerr("COMMAND ERROR: could not find NPC with id: " + npc_id)
		return

	var found_target = Node
	var inverted = false
	if target_id in ["pc", "player"]:
		found_target = pc
	elif target_id in ["not_pc", "not_player"]:
		found_target = pc
		inverted = true
	else:
		for n in get_tree().get_nodes_in_group("NPCs"):
			if n.id.nocasecmp_to(target_id) == 0:
				found_target = n
		if found_target == null:
			printerr("COMMAND ERROR: could not find NPC with id: " + target_id)
			return

	for n in found_npcs: #only looks at last n
		n.look_at_node(found_target, inverted)




func wait(string):
	var wait_time = float(string) if string != null and float(string) > 0 else 1.0
	db.busy = true
	await get_tree().create_timer(wait_time, true, false).timeout #TODO: check if these flags are correct
	db.busy = false

### BRANCHING ###

func yes_no():
	db.get_node("Options").options = ["Yes", "No"]
	show_response_options("options")


func options(string):
	var a = string.split(",")
	var capitalized_array = []
	for s in a:
		var capitalized = s.capitalize()
		capitalized_array.append(capitalized)
	db.get_node("Options").options = capitalized_array
	show_response_options("options")


func topics(argument):
	var npc_topics = argument.split(",")
	var final_topics = [] #labels of the topics the player knows, in the order given
	var final_ids = [] #their branch: /db,<index in the command>
	for i in npc_topics.size():
		var topic = pc.get_known_topic(npc_topics[i].strip_edges())
		if topic != null:
			final_topics.append(topic.topic_name)
			final_ids.append(i)
	if final_topics.size() == 0:
		printerr("ERROR: NO TOPICS FOR /TOPICS")
	else:

		db.get_node("Options").options = final_topics
		db.get_node("Options").ids = final_ids
		show_response_options("topics", true) #true = use "Never Mind" answer


#used by yn/options/topics/mission_menu
func show_response_options(action: String, add_never_mind := false):
	var options_node = db.get_node("Options")
	if add_never_mind:
		options_node.options.append("Never Mind")
	options_node.display_options()

	var from_step = db.step - 1
	var new_text = db.get_text_stripped_of_commands(from_step, true)
	var new_visible_characters = db.get_prompt_visible_characters(from_step)

	db.change_background(db.get_node("Response"))
	db.dl = db.get_node("Response/DialogResponse")
	db.dl.text = new_text
	db.dl.visible_characters = new_visible_characters
	db.character_shown_count = new_visible_characters
	db.character_is_newline_count = 0
	db.character_is_bbcode_count = 0 #/t highlights aren't in the stripped text
	db.last_pushed_line = -1
	options_node.exit_action = action


func on_select_branch(branch):
	if branch != null:
		var seek_target = String("/db," + str(branch))
		seek(seek_target)


func merge_branch():
	print("merging branch")
	db.awaiting_merge = true
	db.flash_type = db.FLASH_NORMAL
	db.flash_original_text = db.dl.text
	db.get_node("FlashTimer").start(0.3)

func end_branch():
	print("ending branch")
	db.do_force_end = true
	#db.flash_type = db.FLASH_END
	#db.flash_original_text = db.dl.text
	#db.get_node("FlashTimer").start(0.1)

func seek(string):
	print("seeking: ", string)
	var found = false
	for i in db.current_text_array:
		if i == string:
			found = true
			db.step = db.current_text_array.find(i)
			db.dl.text = db.get_branch_text(db.step + 1)
			db.character_shown_count = 0
			db.character_is_newline_count = 0
			db.character_is_bbcode_count = 0
			db.dl.visible_characters = 2 #since progress_text(): db.dl.visible_characters -= 2
			db.flash_original_text = db.dl.text
			db.progress_text()
	if !found:
		printerr("ERROR: Branch " + string + " Not Found")
