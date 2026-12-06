@icon("res://assets/Icon/NPCIcon.png") #TODO: redo all these scenes as basenpc
extends Actor
class_name NPC

const DB = preload("res://src/Dialog/DialogBox.tscn")
const STATE_LABEL = preload("res://src/Utility/StateLabel.tscn")

var state: String #TODO: make npc states, player states and enemy states work the same
var cached_state: String
var predialog_state: String

var dialog_box: Node

var disabled = false
var move_dir = Vector2.LEFT

var waypoints = {}
#var current_waypoint := 0
var target_tolerance = 1
var target_waypoint: Node
var target_pos = null
var bail_time = 6.0

@export var starting_state := "idle"
@export var walk_speed = Vector2(50, 50)
#Set by MissionSystem.rebuild_npc_conversations(), one slot per mission with content for this NPC at its current stage:
#[{"mission": String, "label": String, "conversations": [[conversation_name, is_important], ...]}]
var conversation_slots: Array = []
#This NPC's own dialog, shared by every level it appears in (see get_npc_dialog()):
#  "menu", "menu_2", ...         prompts before the options menu, one picked at random
#  "topics_prompt", ...          prompts before the topics menu, one picked at random
#  "topic_<id>"                  reply about a topic, <id> being the Topic file's name in snake_case (Davey.tres -> davey)
#  "topic_<id>@<main stage>"     a later version of that reply, used from that main mission stage on
@export_file("*.json") var npc_dialog_json: String
var npc_dialog = null #parsed json
var last_random_conversations = {} #saves the conversation picked last time, so a prompt never plays twice in a row
@export var voiced = true
@export var voice_sfx : String = "npc_voice_normal"
@export var voice_delay: float = 0.03
@export var id: String


var camera_forgiveness = 16

func _ready():
	setup()

func get_editor_hidden_properties() -> Array:
	return super() + ["npc_dialog_json", "voiced", "voice_sfx", "voice_delay"]

func setup():
	home = global_position
	speed = Vector2.ZERO
	setup_states()
	#NPCs spawned by a mission are added deferred, set their own conversations to avoid timing conflict
	ms.setup_npc_conversations(self)
	w.emit_signal("finished_spawn_entities_step")

func link():
	find_waypoints()
	change_state(starting_state)


func disable():
	disabled = true

func enable():
	disabled = false

func _physics_process(_delta):
	if disabled: return
	if state != "":
		do_state()

	velocity = calc_velocity()
	move_and_slide()
	apply_wind()


func change_animation(animation: String): #, random_start = false): TODO: random start doesnt work with discrete animations because we could randomly start inbetween changing frames, thus keeping the old animation going until we hit a keyframe
	if animation == $AnimationPlayer.current_animation:
		return
	if not $AnimationPlayer.has_animation(animation):
		print("WARNING: animation: " + animation + " not found on npc with name: " + name)

	var start_time = 0
	#if random_start:
		#rng.randomize()
		#start_time = rng.randf_range(0, $AnimationPlayer.current_animation_length)

	$AnimationPlayer.play(animation, start_time)



### STATE MACHINE ###

func setup_states():
	var timer = Timer.new()
	timer.one_shot = true
	timer.name = "StateTimer"
	add_child(timer)

	var label = STATE_LABEL.instantiate()
	label.text = state
	label.name = "StateLabel"
	add_child(label)

func do_state():
	var do_method = "do_" + state
	if has_method(do_method):
		call(do_method)

func change_state(new):
	var last_state = state
	var next_state = new
	if state:
		var exit_method = "exit_" + state
		if has_method(exit_method):
			call(exit_method, next_state)
	state = new
	$StateLabel.text = state
	var enter_method = "enter_" + state
	if has_method(enter_method):
		call(enter_method, last_state)


### STATES ###
func enter_idle(_prev_state):
	speed = Vector2.ZERO

#func do_idle():
	#if target_waypoint:
		#change_state("walkto")


func do_walkto():
	change_animation("Walk")
	speed = walk_speed
	var tx = target_waypoint.global_position.x
	move_dir = Vector2(sign(tx - global_position.x), 0)
	$Sprite2D.flip_h = true if move_dir.x > 0 else false #set sprite to move_dir
	if abs(tx - global_position.x) < target_tolerance:
		speed = Vector2.ZERO
		if dialog_box:
			dialog_box.busy = false
		change_state(cached_state)
		return


func enter_walk(_last_state):
	change_animation("Walk")
	speed = walk_speed
	if not $FloorL.is_colliding() and move_dir.x < 0:
		move_dir = Vector2.RIGHT
	if not $FloorR.is_colliding() and move_dir.x > 0:
		move_dir = Vector2.LEFT
	rng.randomize()
	$StateTimer.start(rng.randf_range(1.0, 10.0))
	await $StateTimer.timeout
	if state == "walk":
		change_state("wait")
	return

func do_walk():
	$Sprite2D.flip_h = true if move_dir.x > 0 else false #set sprite to move_dir

	if (not $FloorL.is_colliding() and move_dir.x < 0) \
	or (not $FloorR.is_colliding() and move_dir.x > 0):
		change_state("wait")
		return
	if ($WallLB.is_colliding() || $WallLT.is_colliding()) and move_dir.x < 0 \
	or ($WallRB.is_colliding() || $WallRT.is_colliding()) and move_dir.x > 0:
		$Sprite2D.flip_h = !$Sprite2D.flip_h
		move_dir.x = move_dir.x * -1.0
		change_state("wait")
		return


func enter_wait(_last_state):
	change_animation("Idle")
	speed = Vector2.ZERO
	rng.randomize()
	$StateTimer.start(rng.randf_range(1.0, 5.0))
	await $StateTimer.timeout
	if state == "wait":
		change_state("walk")
	return


func enter_talk(_last_state):
	if $AnimationPlayer.has_animation("Talk"):
		change_animation("Talk")
	else:
		change_animation("Idle")
	speed = Vector2.ZERO
	look_at_node(f.pc())

	f.pc().inspect_target = self
	if get_tree().get_nodes_in_group("DialogBoxes") != []:
		pass
	else:
		var choices = get_talk_choices(true)
		if choices.is_empty():
			print("no valid convos, stopping")
			change_state(predialog_state)
			return

		dialog_box = DB.instantiate()
		dialog_box.connect("dialog_finished", Callable(self, "on_dialog_finished"))
		w.dll.add_child(dialog_box)

		if choices.size() == 1:
			dialog_box.play_npc_choice(choices[0])
		else:
			var prompt = get_random_conversation("menu", true)
			if prompt == "":
				printerr("ERROR: NPC %s has several things to talk about but no \"menu\" prompt in its npc_dialog_json, playing the first" % id)
				dialog_box.play_npc_choice(choices[0])
			else:
				dialog_box.start_npc_menu(prompt, choices, npc_dialog_json)



### CONVERSATIONS

func get_talk_choices(remember = false) -> Array:
	var out = []
	for s in get_available_slots():
		out.append({"label": s["label"], "conversation": get_slot_next_conversation(s)[0], "dialog_json": ""})
	if out.size() != 1:
		var topics = get_topic_choices()
		if !topics.is_empty():
			var prompt = get_random_conversation("topics_prompt", remember)
			if prompt == "":
				printerr("ERROR: NPC %s shares topics with the player but has no \"topics_prompt\" in its npc_dialog_json" % id)
			else:
				out.append({"label": "Topics", "submenu_prompt": prompt, "submenu": topics, "dialog_json": npc_dialog_json})
	return out


func get_topic_choices() -> Array:
	var pc = f.pc()
	if pc == null:
		return []
	var known = {} #topic id -> Topic
	for t in pc.topic_array:
		known[t.get_id()] = t

	var current_stage = ms.get_main_stage_index(ms.main_mission_stage[0])
	var best = {} #topic id -> [from stage index, conversation], -1 = first
	for key in get_npc_dialog():
		if !key.begins_with("topic_"):
			continue
		var topic_id = key.trim_prefix("topic_")
		var from = -1
		if topic_id.contains("@"):
			var stage = topic_id.get_slice("@", 1)
			topic_id = topic_id.get_slice("@", 0)
			from = ms.get_main_stage_index(stage)
			if from == -1:
				printerr("ERROR: %s in %s names a main mission stage that doesn't exist" % [key, npc_dialog_json])
				continue
		if from > current_stage:
			continue
		if !best.has(topic_id) or from >= best[topic_id][0]:
			best[topic_id] = [from, key]

	var out = []
	for topic_id in best:
		if known.has(topic_id):
			out.append({"label": known[topic_id].topic_name, "conversation": best[topic_id][1], "dialog_json": npc_dialog_json})
	return out


func get_random_conversation(prefix: String, remember = false) -> String:
	var options = []
	for key in get_npc_dialog():
		if key.begins_with(prefix):
			options.append(key)
	if options.size() > 1:
		options.erase(last_random_conversations.get(prefix, ""))
	if options.is_empty():
		return ""
	var pick = options.pick_random()
	if remember:
		last_random_conversations[prefix] = pick
	return pick

func get_npc_dialog() -> Dictionary:
	if npc_dialog == null:
		npc_dialog = {}
		if npc_dialog_json != "":
			var file = FileAccess.open(npc_dialog_json, FileAccess.READ)
			var json = JSON.new()
			if file == null or json.parse(file.get_as_text().replace("
", "
")) != OK:
				printerr("ERROR: cannot read npc_dialog_json %s for NPC %s" % [npc_dialog_json, id])
			else:
				npc_dialog = json.get_data()
	return npc_dialog

#unimportant main convo is skipped when side convo present
func get_available_slots() -> Array:
	var out = []
	var has_side_slot = false
	for s in conversation_slots:
		if s["mission"] != "Main":
			has_side_slot = true
	for s in conversation_slots:
		if s["mission"] == "Main" and has_side_slot and !get_slot_next_conversation(s)[1]:
			continue
		out.append(s)
	return out

#first unread convo, then loops on the last convo
func get_slot_next_conversation(slot: Dictionary) -> Array:
	for c in slot["conversations"]:
		if !is_conversation_read(c[0]):
			return c
	return slot["conversations"][-1]

func is_conversation_read(conversation_name: String) -> bool:
	var pc = f.pc()
	if pc == null or !is_instance_valid(w.current_level):
		return false
	return pc.has_read_conversation(w.current_level.level_name, conversation_name)



### MISC

func is_interactable(_p: Player):
	if state == "talk":
		return false
	return !get_talk_choices().is_empty()

func player_interact(_p: Player):
	if inp.can_act:
		predialog_state = state
		change_state("talk")
		return

func get_center() -> Vector2:
	return $CollisionShape2D.global_position

func look_at_node(node, inverted = false):
	var look_dir: float
	if !inverted:
		look_dir = sign(node.global_position.x - global_position.x)
	else:
		look_dir = sign(global_position.x - node.global_position.x)
	$Sprite2D.flip_h = look_dir == 1


func calc_velocity(do_gravity = true) -> Vector2:
	var out: = velocity
	var fractional_speed = speed
	var delta: = get_physics_process_delta_time()
	if is_in_water:
		fractional_speed = speed * Vector2(0.666, 0.666)
	out.x = fractional_speed.x * move_dir.x
	if do_gravity:
		out.y += gravity * delta
		if move_dir.y < 0:
			out.y = fractional_speed.y * move_dir.y
	else:
		out.y = fractional_speed.y * move_dir.y
	if is_wind_affected && wind_areas_inside.size() > 0: #Inside Wind
		if out.y < 0.0:
			out.y *= 0.9
	return out


### NEW PATHFINDING

func find_waypoints():
	for wp in get_tree().get_nodes_in_group("WaypointGlobals"):
		if wp.owner_id.nocasecmp_to(id) == 0:
			waypoints[wp.index] = wp
	if !waypoints.is_empty():
		set_target(waypoints[0])

func set_target(new_target):
	if target_waypoint != null:
		target_waypoint.deactivate()
	target_waypoint = new_target
	target_waypoint.activate()
	#$WaypointBailTimer.start(bail_time)

func get_next_waypoint() -> Node:
	return(waypoints[(target_waypoint.index + 1) % waypoints.size()])

func walk_to_waypoint(index):
	set_target(waypoints[index])
	cached_state = "talk"
	if dialog_box:
		dialog_box.busy = true
	change_state("walkto")
	return

#func _on_waypoint_bail_timer_timeout(): #TODO: consider reimplementing (ala child.tscn)
	#pass
	##if disabled or waypoints.is_empty(): return
	##set_target(get_next_waypoint())

func on_dialog_finished():
	change_state(predialog_state)
