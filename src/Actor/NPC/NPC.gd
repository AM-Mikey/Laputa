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

var waypoints = {} #index -> WaypointGlobal, route waypoints only (not tagged "jump")
#Waypoints tagged "jump", by index: those sharing an index are connected, an NPC at one can jump to any other
var jump_groups = {} #index -> [WaypointGlobal, ...]
#follow_player's limits from waypoints tagged "follow_left" / "follow_right", x only. Unlimited without them.
var follow_min_x := -INF
var follow_max_x := INF
var waypoint_order = [] #waypoint indexes, ascending (indexes may skip numbers)
var target_tolerance = 1
var target_waypoint: Node
var target_pos = null
var bail_time = 6.0

#States an NPC can start in. A String enum, so the in-game editor shows a dropdown (PROPERTY_HINT_ENUM, see
#Inspector.gd) while levels keep storing the state's name.
@export_enum("idle", "wander_platform", "wander_platform_jump", "wander_waypoint", "wander_waypoint_jump", "patrol", "patrol_constant", "face_player", "follow_player", "away") var starting_state: String = "idle"
@export var walk_speed = Vector2(50, 50)
@export var run_speed = Vector2(100, 50)
#Moves at run_speed with the Run animation instead of walk_speed and Walk, in every state that moves
@export var running := false: set = set_running
#face_player state: horizontal distance (px) that counts as "near". Closer than this the NPC idles (ahead) or
#glances back (behind); farther ahead it looks into the distance, farther behind it turns around.
@export var near_distance := 64.0
#wander_platform_jump / wander_waypoint_jump: chance (0-1) to take a jump when passing a jump waypoint
@export var jump_chance := 0.5
#Height (px) of a jump's arc above the higher of its two ends
@export var jump_height := 16.0
#follow_player: stays this far (px, x only) behind the player once caught up
@export var follow_distance := 32.0
#follow_player: sets off when the player is farther than this, so small player moves don't make it twitch
@export var follow_start_distance := 56.0
#follow_player: runs instead of walking while the player is farther than this, back to walking once caught up
@export var follow_catch_up_distance := 96.0
#follow_player: seconds before setting off after the player moves away
@export var follow_reaction_time := 0.3
#Starts following when the player comes within follow_trigger_distance, from whatever it was doing, and goes back
#to that once the player is farther than follow_leave_distance
@export var follow_when_near := false
#follow_when_near: distance (px) at which the player is close enough to be followed
@export var follow_trigger_distance := 64.0
#follow_when_near: stops following once the player is farther than this. Always kept at least
#FOLLOW_LEAVE_MARGIN past follow_trigger_distance, so it can't start and stop at the same spot.
@export var follow_leave_distance := 160.0
#Per-NPC animation sync groups, group name -> animation names. See change_animation().
@export var anim_sync_groups: Dictionary[String, PackedStringArray] = {}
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
	return super() + ["npc_dialog_json", "voiced", "voice_sfx", "voice_delay", "anim_sync_groups"]

func setup():
	home = global_position
	speed = Vector2.ZERO
	setup_states()
	setup_slopes()
	#NPCs spawned by a mission are added deferred, set their own conversations to avoid timing conflict
	ms.setup_npc_conversations(self)
	if starting_state == "away": #hide right away, so an NPC that hasn't entered yet never shows before link()
		change_state("away")
	w.emit_signal("finished_spawn_entities_step")

func link():
	find_waypoints()
	if state != starting_state:
		change_state(starting_state)


func disable():
	disabled = true

func enable():
	disabled = false

func _physics_process(_delta):
	if disabled: return
	if state != "":
		check_follow_trigger()
		do_state()
	if state == "away": #outside the level: no gravity, no movement
		return

	velocity = calc_velocity()
	move_and_slide()
	apply_wind()


#Switching between two animations of the same anim_sync_groups group keeps the playhead position, so
#shared details (blinks, breathing) carry on uninterrupted. Animations in a group should share a length.
#TODO: random start can now work: seek(rng.randf_range(0, length), true) after play() applies the frame at once
func change_animation(animation: String):
	var ap: AnimationPlayer = $AnimationPlayer
	if animation == ap.current_animation:
		return
	if not ap.has_animation(animation):
		print("WARNING: animation: " + animation + " not found on npc with name: " + name)
		return

	var old = ap.current_animation
	var old_pos = ap.current_animation_position if old != "" else 0.0 #read before play() resets it
	ap.play(animation)
	if old != "" and is_anim_synced(old, animation):
		ap.seek(fmod(old_pos, ap.current_animation_length), true) #true = show that frame now, keys are discrete

func is_anim_synced(a: String, b: String) -> bool:
	for group in anim_sync_groups.values():
		if group.has(a) and group.has(b):
			return true
	return false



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
	change_animation("Idle")


#Stands still and keeps the facing it had on entering, tracking the player with its animations.
#Animation names are from the sprite's unflipped (left-facing) point of view, so they mirror with flip_h:
#  LookLeft  = looking ahead, LookRight = looking back over the shoulder.
#In interact range (either side) -> Notice, without turning
#Player ahead:  far -> LookLeft, near -> Idle
#Player behind: near -> LookRight, farther than near -> turn around
#Distances are horizontal (x) only.
func enter_face_player(_last_state):
	speed = Vector2.ZERO

func do_face_player():
	watch_player(f.pc())

#face_player's animations for one frame, also used by follow_player while it stands still
func watch_player(pc):
	if pc == null:
		change_animation("Idle")
		return
	var dx = pc.global_position.x - global_position.x
	var facing = 1.0 if $Sprite2D.flip_h else -1.0
	var distance = abs(dx)
	if is_in_interact_range(pc): #either side, no flip
		change_animation("Notice")
		return
	if dx * facing < 0.0: #behind
		if distance <= near_distance:
			change_animation("LookRight")
			return
		$Sprite2D.flip_h = !$Sprite2D.flip_h #turn around, the player is now ahead and far
		change_animation("LookLeft")
		return
	if distance <= near_distance:
		change_animation("Idle")
	else:
		change_animation("LookLeft")

#Follows the player along the ground (x only), keeping follow_distance behind them on whichever side it's on.
#  - sets off once the player is farther than follow_start_distance, after follow_reaction_time
#  - runs while farther than follow_catch_up_distance, walks again once within follow_start_distance
#  - stops at ledges, walls and the follow_left / follow_right waypoints, and won't set off toward a spot it
#    can't reach, so a player on another platform or past the limits is watched from the nearest spot
#  - while standing it turns to the player and plays face_player's animations (Notice in talking range)
#  - when the player can't be reached on foot, it takes a jump waypoint toward them (see update_follow_jump_plan)
const FOLLOW_ARRIVE_DISTANCE = 2.0
const FOLLOW_LEAVE_MARGIN = 32.0
#States follow_when_near may interrupt. Not talk, jump, away or walkto, which have their own ends.
const FOLLOW_TRIGGER_STATES = ["idle", "wait", "wander_platform", "wander_platform_jump", "wander_waypoint",
		"wander_waypoint_jump", "patrol", "patrol_constant", "face_player"]
var follow_return_state := "" #set while following because of follow_when_near: the state to go back to
var follow_moving := false
var follow_running := false
var follow_delay := 0.0
#Jumps while following: when the player can't be reached on foot, walks to the jump waypoint (follow_jump_from)
#whose connected waypoint (follow_jump_to) lands closest to the player, then jumps. Re-planned every
#FOLLOW_PLAN_INTERVAL while the player is on the ground (not mid-jump, so a hop doesn't change the plan).
const FOLLOW_PLAN_INTERVAL = 0.2
const FOLLOW_SAME_LEVEL = 24.0 #the player counts as reached when the ground walked to is within this of their feet
var follow_jump_from: Node = null
var follow_jump_to: Node = null
var follow_plan_time := 0.0

#follow_when_near: starts following when the player comes near, back to the previous state once they leave.
#An NPC that starts in follow_player (or is put in it by other means) has no state to go back to and keeps following.
func check_follow_trigger():
	if !follow_when_near:
		if state == "follow_player" and follow_return_state != "": #switched off mid-follow: stop now
			var back_to = follow_return_state
			follow_return_state = ""
			change_state(back_to)
		return
	var pc = f.pc()
	if pc == null:
		return
	var distance = global_position.distance_to(pc.global_position)
	if state in FOLLOW_TRIGGER_STATES and distance <= follow_trigger_distance:
		follow_return_state = state
		change_state("follow_player")
	elif state == "follow_player" and follow_return_state != "" \
	and distance > max(follow_leave_distance, follow_trigger_distance + FOLLOW_LEAVE_MARGIN):
		var back_to = follow_return_state
		follow_return_state = ""
		change_state(back_to)

func enter_follow_player(_last_state):
	follow_moving = false
	follow_running = false
	follow_delay = 0.0
	follow_jump_from = null
	follow_jump_to = null
	follow_plan_time = 0.0
	speed = Vector2.ZERO
	var pc = f.pc()
	if pc != null:
		look_at_node(pc)

func do_follow_player():
	var pc = f.pc()
	if pc == null:
		stop_following_move()
		change_animation("Idle")
		return
	update_follow_jump_plan(pc)
	var dx = pc.global_position.x - global_position.x
	var gap = abs(dx)
	var goal_x = follow_jump_from.global_position.x if follow_jump_from != null else get_follow_goal_x(pc)
	var dir = get_dir_to_x(goal_x)

	if follow_jump_from != null and dir == 0: #at the takeoff
		var to = follow_jump_to
		follow_jump_from = null
		follow_jump_to = null
		stop_following_move()
		start_jump(to)
		return

	if follow_moving:
		if dir == 0 or is_wall_in_dir(dir) or is_ledge_in_dir(dir): #there, or can't go on
			stop_following_move()
			look_at_node(pc)
			watch_player(pc)
			return
		if gap > follow_catch_up_distance:
			follow_running = true
		elif gap < follow_start_distance:
			follow_running = false
		move_dir = Vector2(dir, 0)
		$Sprite2D.flip_h = dir > 0
		start_moving(follow_running)
		return

	var wants_to_move = gap > follow_start_distance or follow_jump_from != null
	if wants_to_move and dir != 0 and !is_wall_in_dir(dir) and !is_ledge_in_dir(dir):
		follow_delay += get_physics_process_delta_time()
		if follow_delay >= follow_reaction_time:
			follow_moving = true
			follow_running = gap > follow_catch_up_distance
			follow_delay = 0.0
	else:
		follow_delay = 0.0
	watch_player(pc)

#The spot follow_distance behind the player, on the NPC's side, within follow_min_x / follow_max_x
func get_follow_goal_x(pc) -> float:
	var side = sign(pc.global_position.x - global_position.x)
	if side == 0:
		side = 1.0 if $Sprite2D.flip_h else -1.0
	return clamp(pc.global_position.x - side * follow_distance, follow_min_x, follow_max_x)

#Direction (-1, 0 or 1) to x, 0 once within FOLLOW_ARRIVE_DISTANCE of it
func get_dir_to_x(x: float) -> float:
	var to_x = x - global_position.x
	if abs(to_x) <= FOLLOW_ARRIVE_DISTANCE:
		return 0.0
	return sign(to_x)

#Every FOLLOW_PLAN_INTERVAL, with the player on the ground: if the player can be reached on foot, no jump.
#Otherwise picks, from the jump waypoints the NPC can walk to (within the follow limits), the one whose connected
#waypoint lands closest to the player, if that's closer to the player than the takeoff is. Ties go to the takeoff
#nearer the NPC. No such jump: no plan, and the NPC waits where it can and watches.
func update_follow_jump_plan(pc):
	follow_plan_time -= get_physics_process_delta_time()
	if follow_plan_time > 0.0 or !pc.is_on_floor() or !is_on_floor():
		return
	follow_plan_time = FOLLOW_PLAN_INTERVAL
	follow_jump_from = null
	follow_jump_to = null
	var ground_y = get_walk_ground_y(get_follow_goal_x(pc))
	if !is_nan(ground_y) and abs(pc.global_position.y - ground_y) <= FOLLOW_SAME_LEVEL:
		return #reachable on foot

	var best_distance = INF
	var best_takeoff_distance = INF
	for group in jump_groups.values():
		for from in group:
			var from_x = from.global_position.x
			if from_x < follow_min_x or from_x > follow_max_x:
				continue
			var from_ground = get_landing_point(from.global_position)
			var walk_y = get_walk_ground_y(from_x)
			if is_nan(walk_y) or abs(walk_y - from_ground.y) > 4.0: #can't walk there, or it's on another level
				continue
			var from_distance = from_ground.distance_to(pc.global_position)
			var takeoff_distance = abs(from_x - global_position.x)
			for to in group:
				if to == from or to.global_position.x < follow_min_x or to.global_position.x > follow_max_x:
					continue
				var to_distance = get_landing_point(to.global_position).distance_to(pc.global_position)
				if to_distance >= from_distance:
					continue
				if to_distance < best_distance or (to_distance == best_distance and takeoff_distance < best_takeoff_distance):
					best_distance = to_distance
					best_takeoff_distance = takeoff_distance
					follow_jump_from = from
					follow_jump_to = to

#Walks the ground from the NPC's feet toward x in 8 px steps, the way the ledge and wall checks judge it:
#no drop over MAX_STEP_DOWN, no surface steeper than MAX_WALK_SLOPE, no wall at knee height. Returns the ground's
#y at x, or NAN if something on the way stops the NPC.
func get_walk_ground_y(x: float) -> float:
	const STEP = 8.0
	const HALF_WIDTH = 6.0
	var space = get_world_2d().direct_space_state
	var exclude = [get_rid()]
	var dir = sign(x - global_position.x)
	var cur = global_position
	while dir != 0 and abs(x - cur.x) > 0.5:
		var next_x = cur.x + dir * min(STEP, abs(x - cur.x))
		var wall = space.intersect_ray(PhysicsRayQueryParameters2D.create(
				Vector2(cur.x, cur.y - 7), Vector2(next_x + dir * HALF_WIDTH, cur.y - 7), collision_mask, exclude))
		if !wall.is_empty() and is_too_steep(wall["normal"]):
			return NAN
		var ground = space.intersect_ray(PhysicsRayQueryParameters2D.create(
				Vector2(next_x, cur.y - 16), Vector2(next_x, cur.y + FLOOR_RAY_DEPTH), collision_mask, exclude))
		if ground.is_empty() or ground["position"].y - cur.y > MAX_STEP_DOWN or is_too_steep(ground["normal"]):
			return NAN
		cur = Vector2(next_x, ground["position"].y)
	return cur.y

func stop_following_move():
	follow_moving = false
	follow_running = false
	speed = Vector2.ZERO


#same range the player uses to talk: their Inspect area touching this NPC
func is_in_interact_range(pc) -> bool:
	var inspect = pc.get_node_or_null("Inspect")
	return inspect != null and inspect.overlaps_body(self)


#Outside the level (gone through a door, or not entered yet): invisible, intangible, frozen in place.
#Leave it with change_state() to any other state.
func enter_away(_last_state):
	speed = Vector2.ZERO
	velocity = Vector2.ZERO
	visible = false
	set_tangible(false)

func exit_away(_next_state):
	visible = true
	set_tangible(true)

func set_tangible(tangible: bool):
	$CollisionShape2D.set_deferred("disabled", !tangible)
	if has_node("PhysicsLayerBody/CollisionShape2D"):
		$PhysicsLayerBody/CollisionShape2D.set_deferred("disabled", !tangible)
	if has_node("PlayerDetector"):
		$PlayerDetector.set_deferred("monitoring", tangible)

#func do_idle():
	#if target_waypoint:
		#change_state("walkto")


func do_walkto():
	start_moving()
	var tx = target_waypoint.global_position.x
	move_dir = Vector2(sign(tx - global_position.x), 0)
	$Sprite2D.flip_h = true if move_dir.x > 0 else false #set sprite to move_dir
	if abs(tx - global_position.x) < target_tolerance:
		speed = Vector2.ZERO
		if dialog_box:
			dialog_box.busy = false
		change_state(cached_state)
		return


#Walks to this NPC's WaypointGlobals in ascending index order, then starts over from the lowest.
#Walking only (x axis): each waypoint must be reachable on foot from the one before.
#On reaching a waypoint it idles for a random time (same range as the wait state) before walking to the next.
#A wall in the way skips to the next waypoint rather than getting stuck.
var patrol_waiting := false

func enter_patrol(_last_state):
	if !has_waypoints_or_idle():
		return
	if target_waypoint == null:
		set_target(waypoints[waypoint_order[0]])
	patrol_waiting = false
	start_moving()

func do_patrol():
	patrol_step(true)

#Same route as patrol, but walks straight on at each waypoint without stopping
func enter_patrol_constant(last_state):
	enter_patrol(last_state)

func do_patrol_constant():
	patrol_step(false)

func patrol_step(wait_at_waypoints: bool):
	if patrol_waiting:
		if !$StateTimer.is_stopped():
			return
		patrol_waiting = false
		start_moving()
	var dx = target_waypoint.global_position.x - global_position.x
	if abs(dx) < target_tolerance:
		set_target(get_next_waypoint())
		if wait_at_waypoints:
			start_waypoint_wait()
			return
		dx = target_waypoint.global_position.x - global_position.x
	move_dir = Vector2(sign(dx), 0)
	if move_dir.x != 0:
		$Sprite2D.flip_h = move_dir.x > 0
	if is_wall_ahead():
		set_target(get_next_waypoint())


#Stands idle for a random time (same range as the wait state); the state's do_ function waits out
#$StateTimer while patrol_waiting is set
func start_waypoint_wait():
	patrol_waiting = true
	speed = Vector2.ZERO
	change_animation("Idle")
	$StateTimer.start(get_random_wait_time())

#Waypoint states need at least one WaypointGlobal; without any the NPC logs an error and idles
func has_waypoints_or_idle() -> bool:
	if waypoints.is_empty():
		printerr("ERROR: NPC %s is set to %s but has no WaypointGlobals with owner_id \"%s\"" % [name, state, id])
		change_state("idle")
		return false
	return true


#Like wander_platform (walks for a random time, then stops for a random time, and repeats), but always walks
#toward a random waypoint of its own, never the one it was just at. On arriving it waits like patrol does,
#then picks the next. A wall in the way makes it stop and pick a waypoint back the way it came.
#Walking only (x axis), and unlike wander_platform it doesn't stop at ledges, so waypoints below can be reached.
func enter_wander_waypoint(last_state):
	if !has_waypoints_or_idle():
		return
	#after a conversation or a jump, carry on to the same waypoint
	if !(last_state in ["talk", "jump"]) or target_waypoint == null:
		set_target(get_random_waypoint(false)) #not at any waypoint yet, so any of them will do
	wander_turned_back = false
	start_wander_walk()

func do_wander_waypoint():
	wander_waypoint_step(false)

#One frame of wander_waypoint / wander_waypoint_jump. Returns true while walking (not waiting or stopping).
func wander_waypoint_step(stop_at_ledges: bool) -> bool:
	if patrol_waiting:
		if !$StateTimer.is_stopped():
			return false
		start_wander_walk()
	var dx = target_waypoint.global_position.x - global_position.x
	if abs(dx) < target_tolerance: #arrived
		set_target(get_random_waypoint())
		start_waypoint_wait()
		return false
	if $StateTimer.is_stopped(): #walked for long enough, take a break on the way
		wander_turned_back = false
		start_waypoint_wait()
		return false
	move_dir = Vector2(sign(dx), 0)
	if wander_turned_back:
		move_dir.x = -move_dir.x
	$Sprite2D.flip_h = move_dir.x > 0
	if is_wall_ahead() or (stop_at_ledges and is_ledge_ahead()):
		var behind = get_random_waypoint_behind()
		if behind != null:
			set_target(behind)
			wander_turned_back = false
		else: #nothing to head back to: walk away from the edge for a while, then try the target again
			wander_turned_back = !wander_turned_back
		start_waypoint_wait()
		return false
	return true

#Set when blocked with no waypoint behind: the next walking stretch goes away from the target instead of toward it.
#With a jump waypoint near the edge, walking away and back again passes over it for another jump roll.
var wander_turned_back := false

func start_wander_walk():
	patrol_waiting = false
	start_moving()
	$StateTimer.start(get_random_walk_time())


#wander_waypoint, plus jumps (same roll as wander_platform_jump): on passing a jump waypoint it owns, it rolls
#jump_chance once, and on success jumps to a random other jump waypoint with the same index, then carries on to
#the waypoint it was heading for. It stops at ledges like wander_platform, so a waypoint across a gap is reached by
#jumping rather than by walking off the edge; at a ledge it picks a waypoint back the way it came instead, or with
#none on that side, wanders back from the edge for a while and tries again.
func enter_wander_waypoint_jump(last_state):
	enter_wander_waypoint(last_state)

func do_wander_waypoint_jump():
	if wander_waypoint_step(true):
		try_jump_here()

#A random waypoint on the side the NPC is walking away from (it's blocked ahead), or null if there are none
func get_random_waypoint_behind() -> Node:
	var behind = waypoint_order.filter(func(i): return sign(waypoints[i].global_position.x - global_position.x) == -move_dir.x)
	if behind.is_empty():
		return null
	rng.randomize()
	return waypoints[behind[rng.randi_range(0, behind.size() - 1)]]

#A random one of this NPC's waypoints, by default leaving out the current target (the one it's at or was heading to)
func get_random_waypoint(exclude_current := true) -> Node:
	var options = waypoint_order.duplicate()
	if exclude_current and target_waypoint != null and options.size() > 1:
		options.erase(target_waypoint.index)
	rng.randomize()
	return waypoints[options[rng.randi_range(0, options.size() - 1)]]


### SLOPES, WALLS AND LEDGES
#Tile slopes come in 1:2, 1:1 and tall 2:1. NPCs walk up and down 1:2 and 1:1; a tall 2:1 counts as a wall going up
#and a ledge going down, like a vertical wall or a drop. Decided by the angle of the surface the rays hit:
#1:1 is 45 degrees from flat, 2:1 is 63.4, so the limit sits between them.
const MAX_WALK_SLOPE = 0.9424778 #54 degrees
#The Floor rays start 16 px above the feet, 8 px ahead. They're lengthened to reach this far below the feet, past
#the ground 8 px ahead on a 1:1 slope down (8 px lower, plus the capsule's round bottom riding ~2.5 px above it).
const FLOOR_RAY_DEPTH = 16.0
#Ground ahead lower than this counts as a drop (a 1:1 slope 8 px ahead is ~10.5 px down)
const MAX_STEP_DOWN = 12.0

#Run once from setup(): the Floor rays in the NPC scenes only reach 8 px below the feet, too short for 1:1 slopes.
#Also keeps the NPC on the ground going down slopes (snap) at a steady pace on them (constant speed), like Juniper.
func setup_slopes():
	for ray in [$FloorL, $FloorR]:
		ray.target_position = Vector2(0, -ray.position.y + FLOOR_RAY_DEPTH)
	floor_max_angle = MAX_WALK_SLOPE
	floor_snap_length = 8.0
	floor_constant_speed = true

func is_wall_ahead() -> bool:
	return is_wall_in_dir(move_dir.x)

func is_ledge_ahead() -> bool:
	return is_ledge_in_dir(move_dir.x)

#A surface too steep to walk up (a wall, or a tall 2:1 slope) right in front, at the knees or the head
func is_wall_in_dir(dir: float) -> bool:
	if dir == 0:
		return false
	var rays = [$WallLB, $WallLT] if dir < 0 else [$WallRB, $WallRT]
	for ray in rays:
		if ray.is_colliding() and is_too_steep(ray.get_collision_normal()):
			return true
	return false

#No ground just ahead within reach, ground that drops too far, or a slope too steep to walk down (a tall 2:1)
func is_ledge_in_dir(dir: float) -> bool:
	if dir == 0:
		return false
	var ray: RayCast2D = $FloorL if dir < 0 else $FloorR
	if !ray.is_colliding():
		return true
	if ray.get_collision_point().y - global_position.y > MAX_STEP_DOWN:
		return true
	return is_too_steep(ray.get_collision_normal())

func is_too_steep(normal: Vector2) -> bool:
	return abs(normal.angle_to(Vector2.UP)) > MAX_WALK_SLOPE


#Starts walking, or running if `running` is set (or force_run): animation and speed
func start_moving(force_run := false):
	var run = running or force_run
	change_animation("Run" if run else "Walk")
	speed = run_speed if run else walk_speed

func set_running(value: bool):
	running = value
	if is_node_ready() and speed != Vector2.ZERO and state != "jump": #already moving: switch over now
		start_moving()


#Walks for a random time, then waits (wait state) for a random time and walks again. Turns at ledges and walls.
#Also used by wander_platform_jump, which the wait state then returns to.
func enter_wander_platform(_last_state):
	var wander_state = state
	start_moving()
	if is_ledge_in_dir(-1) and move_dir.x < 0:
		move_dir = Vector2.RIGHT
	if is_ledge_in_dir(1) and move_dir.x > 0:
		move_dir = Vector2.LEFT
	$StateTimer.start(get_random_walk_time())
	await $StateTimer.timeout
	if state == wander_state:
		change_state("wait")
	return

func do_wander_platform():
	$Sprite2D.flip_h = true if move_dir.x > 0 else false #set sprite to move_dir

	if is_ledge_ahead():
		change_state("wait")
		return
	if is_wall_ahead():
		$Sprite2D.flip_h = !$Sprite2D.flip_h
		move_dir.x = move_dir.x * -1.0
		change_state("wait")
		return


#Walking stretch shared by wander_platform and wander_waypoint
func get_random_walk_time() -> float:
	rng.randomize()
	return rng.randf_range(1.0, 10.0)

#Pause length shared by the wait state, wander_waypoint and patrol's stops at waypoints
func get_random_wait_time() -> float:
	rng.randomize()
	return rng.randf_range(1.0, 5.0)

var wait_return_state := "wander_platform"

func enter_wait(last_state):
	if last_state in ["wander_platform", "wander_platform_jump"]:
		wait_return_state = last_state
	change_animation("Idle")
	speed = Vector2.ZERO
	$StateTimer.start(get_random_wait_time())
	await $StateTimer.timeout
	if state == "wait":
		change_state(wait_return_state)
	return


#wander_platform, plus jumps: on passing a jump waypoint it owns, it rolls jump_chance once. On success it stops
#and jumps to a random other jump waypoint with the same index; otherwise it walks on.
#Place jump waypoints a little in from a ledge, or the ledge check turns the NPC around before it reaches them.
var last_jump_waypoint: Node = null #the jump waypoint already rolled for, until the NPC leaves it
var landed_jump_waypoint: Node = null #ignored until the NPC is a tile away, so it doesn't jump straight back

func enter_wander_platform_jump(last_state):
	enter_wander_platform(last_state)

func do_wander_platform_jump():
	do_wander_platform()
	if state != "wander_platform_jump": #stopped at a ledge or wall
		return
	try_jump_here()

#Shared by the jump states: when at a jump waypoint not yet rolled for, rolls jump_chance once and on success
#starts a jump to a random other waypoint of its group
func try_jump_here():
	var here = get_jump_waypoint_here()
	if landed_jump_waypoint != null:
		if abs(landed_jump_waypoint.global_position.x - global_position.x) > 16.0:
			landed_jump_waypoint = null
		elif here == landed_jump_waypoint:
			here = null
	if here == last_jump_waypoint:
		return
	last_jump_waypoint = here
	if here == null:
		return
	var others = jump_groups[here.index].filter(func(wp): return wp != here)
	if others.is_empty():
		return
	rng.randomize()
	if rng.randf() < jump_chance:
		start_jump(others[rng.randi_range(0, others.size() - 1)])

#The jump waypoint the NPC is standing at, or null
func get_jump_waypoint_here() -> Node:
	for group in jump_groups.values():
		for wp in group:
			var offset = wp.global_position - global_position
			if abs(offset.x) <= JUMP_DETECT_X and abs(offset.y) <= JUMP_DETECT_Y:
				return wp
	return null

const JUMP_DETECT_X = 4.0 #more than a frame of running, so a waypoint can't be stepped over
const JUMP_DETECT_Y = 16.0 #a tile: only waypoints on the platform the NPC walks on


#Jumps to a waypoint in an arc, then goes back to the state that started it:
#  windup: Jump animation in place (a crouch that ends on the airborne frame)
#  air:    launched with the velocity that lands on the target, Aerial animation until it touches the floor
#  land:   Land animation in place
#An NPC without these animations skips that part (no wait), so it still jumps.
var jump_target: Node = null
var jump_return_state := ""
var jump_phase := ""
var jump_phase_time := 0.0

func start_jump(target: Node):
	jump_target = target
	jump_return_state = state
	change_state("jump")

func enter_jump(_last_state):
	speed = Vector2.ZERO
	move_dir = Vector2(sign(jump_target.global_position.x - global_position.x), 0)
	if move_dir.x != 0:
		$Sprite2D.flip_h = move_dir.x > 0
	set_jump_phase("windup", "Jump")

func do_jump():
	jump_phase_time += get_physics_process_delta_time()
	match jump_phase:
		"windup":
			if jump_phase_time >= get_animation_length("Jump"):
				launch_jump()
		"air":
			if jump_phase_time > 0.1 and velocity.y >= 0.0 and is_on_floor():
				speed = Vector2.ZERO
				landed_jump_waypoint = jump_target
				set_jump_phase("land", "Land")
		"land":
			if jump_phase_time >= get_animation_length("Land"):
				change_state(jump_return_state)

func set_jump_phase(phase: String, animation: String):
	jump_phase = phase
	jump_phase_time = 0.0
	if $AnimationPlayer.has_animation(animation):
		change_animation(animation)

#Sets the takeoff velocity: up to jump_height above the higher end, then down onto the floor under the target.
#The flight time is counted frame by frame the way _physics_process moves the NPC (gravity added, then moved),
#so the landing x matches what the physics actually does rather than the ideal curve.
func launch_jump():
	var from = global_position #feet
	var to = get_landing_point(jump_target.global_position)
	var apex_y = min(from.y, to.y) - jump_height
	var vy = -sqrt(2.0 * gravity * (from.y - apex_y))

	var dt = get_physics_process_delta_time()
	var y = from.y
	var v = vy
	var flight_time = 0.0
	for frame in 600: #10 s cap
		v += gravity * dt
		y += v * dt
		flight_time += dt
		if v > 0.0 and y >= to.y: #the floor stops the fall partway through this frame, but not the x movement,
			break                   #so whole frames: x reaches the target on the frame it touches down

	var vx = (to.x - from.x) / flight_time
	move_dir = Vector2(sign(vx), 0)
	speed = Vector2(abs(vx), 0)
	velocity.y = vy
	set_jump_phase("air", "Aerial")

#Where the NPC's feet will stand at a waypoint: the floor under it. Waypoints sit at tile centers, above the
#floor, and aiming the feet at the waypoint itself made the NPC fall the rest of the way and overshoot.
#Without a floor within two tiles below, the waypoint's own position.
func get_landing_point(waypoint_pos: Vector2) -> Vector2:
	var query = PhysicsRayQueryParameters2D.create(waypoint_pos + Vector2(0, -4), waypoint_pos + Vector2(0, 32), collision_mask, [get_rid()])
	var hit = get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return waypoint_pos
	return Vector2(waypoint_pos.x, hit["position"].y)

func get_animation_length(animation: String) -> float:
	if $AnimationPlayer.has_animation(animation):
		return $AnimationPlayer.get_animation(animation).length
	return 0.0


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
	if state in ["talk", "away", "jump"]:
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
		if wp.owner_id.nocasecmp_to(id) != 0:
			continue
		match wp.tag_name:
			"jump":
				if !jump_groups.has(wp.index):
					jump_groups[wp.index] = []
				jump_groups[wp.index].append(wp)
			"follow_left":
				follow_min_x = wp.global_position.x
			"follow_right":
				follow_max_x = wp.global_position.x
			_:
				waypoints[wp.index] = wp
	waypoint_order = waypoints.keys()
	waypoint_order.sort()
	if !waypoint_order.is_empty():
		set_target(waypoints[waypoint_order[0]])

func set_target(new_target):
	if target_waypoint != null:
		target_waypoint.deactivate()
	target_waypoint = new_target
	target_waypoint.activate()
	#$WaypointBailTimer.start(bail_time)

func get_next_waypoint() -> Node:
	var i = waypoint_order.find(target_waypoint.index)
	return waypoints[waypoint_order[(i + 1) % waypoint_order.size()]]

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
