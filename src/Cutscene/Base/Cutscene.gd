extends Node

class_name Cutscene

## Node responsible for Cutscene event. Use [method start] to start a cutscene [br]
## Always end the cutscene with [method end] [br]
## [br]
## To properly setup for skipping cutscene, make a function to define the skip behaviour then append it to [member cutscene_skip_callable] in [method setup] for tracking. After that, properly keep track of [member cutscene_step_count] while scripting to make sure its skip to the correct scene.

@onready var TRANSITION = preload("res://src/Effect/Transition/TransitionFade.tscn")
@onready var w = get_tree().get_root().get_node("World")
@onready var camera: Camera2D = get_player_camera()

var skippable: = false
var pausable: = true

var cutscene_skip_callable: Array[Callable] = []
var cutscene_step_count: = 0
var cutscene_step_skipped: = false
var cutscene_skip_button: StringName = "fire_automatic"
var cutscene_skip_transition = null

var level_limit_transition: Tween = null

const DB = preload("res://src/Dialog/DialogBox.tscn")


func _ready():
	if !w.is_node_ready():
		await w.ready
	setup()


## Setup for the cutscene on tree enter. DO NOT override [method _ready], use this instead.
func setup():
	pass


## The starting point of the script
func start():
	pass

## The end point of the script. Will also delete the script itself
func end():
	skippable = true
	pausable = true
	queue_free()
	_end()

func _end():
	pass

## Skip cutscene
func skip():
	if skippable and !cutscene_step_skipped:
		if cutscene_step_count < 0 || cutscene_step_count >= cutscene_skip_callable.size():
			printerr("Cannot find skip step at idx: ",  cutscene_step_count)
			cutscene_step_skipped = true
			return
		if cutscene_skip_transition:
			cutscene_skip_transition.queue_free()
			cutscene_skip_transition = null
		cutscene_skip_transition = TRANSITION.instantiate()
		w.ml.add_child(cutscene_skip_transition)
		cutscene_step_skipped = true
		await get_tree().create_timer(0.25).timeout
		var cutscene_skip_function = cutscene_skip_callable[cutscene_step_count]
		await cutscene_skip_function.call()
		cutscene_step_skipped = false
		cutscene_step_count += 1

## UTILITY

## Used to force game's resolution to [param to_limit_rect] via a transition.[br]
## Return the [Tween] responsible for the transition.
## To reset the LevelLimiter back to normal, set [param to_limit_rect] to LevelLimiter's default_limit
func transition_level_limit(to_limit_rect: Rect2, time: float) -> Tween:
	if level_limit_transition:
		level_limit_transition.kill()
		level_limit_transition = null
	var ll = get_level_limiter()
	level_limit_transition = create_tween().set_trans(Tween.TRANS_LINEAR).set_ease(Tween.EASE_OUT)
	level_limit_transition.tween_method(set_level_limit, ll.get_level_rect(), to_limit_rect, time)
	level_limit_transition.finished.connect(set.bind("level_limit_transition", null))
	return level_limit_transition

## Used to force game's resolution to [param limit_rect] instantly. [br]
## To reset the LevelLimiter back to normal, set [param limit_rect] to LevelLimiter's [param default_limit]
func set_level_limit(limit_rect: Rect2):
	var ll = get_level_limiter()
	ll.global_position = limit_rect.position
	ll.size = limit_rect.size
	ll.update_blackbars()

## Get the LevelLimiter of a level.
func get_level_limiter():
	return w.current_level.get_node("LevelLimiter")

# Camera
func get_player_camera() -> Camera2D:
	var player = f.pc()
	if player:
		camera = player.get_node_or_null("PlayerCamera")
		return camera
	return null

# Remove all queue control in camera
func camera_refresh():
	camera.control_action_queue.clear()
	camera.stop_tweens()

func camera_move_to_posv(global_pos: Vector2, speed: float, bounce_at_end: bool = true):
	camera.control_add(["to_pos", global_pos.x, global_pos.y, speed, bounce_at_end])

func camera_move_to_pos(global_x: float, global_y: float, speed: float, bounce_at_end: bool = true):
	camera.control_add(["to_pos", global_x, global_y, speed, bounce_at_end])

func camera_move_to_posv_time(global_pos: Vector2, time: float, bounce_at_end: bool = true):
	var speed = camera.get_screen_center_position().distance_to(global_pos) / time
	camera.control_add(["to_pos", global_pos.x, global_pos.y, speed, bounce_at_end])

func camera_move_to_pos_time(global_x: float, global_y: float, time: float, bounce_at_end: bool = true):
	var speed = camera.get_screen_center_position().distance_to(Vector2(global_x, global_y)) / time
	camera.control_add(["to_pos", global_x, global_y, speed, bounce_at_end])

## May have a side effect of re-enable player's input
func camera_move_to_player(speed: float, bounce_at_end: bool = true):
	camera.control_add(["to_player", speed, bounce_at_end])

func camera_move_to_waypoint(waypoint_idx: int, speed: float, bounce_at_end: bool = true):
	camera.control_add(["to_waypoint", waypoint_idx, speed, bounce_at_end])

## Has a side effect of reenabled player's input
func camera_reset():
	camera.control_add(["reset"])

func camera_hold():
	camera.control_add(["hold"])

## Force the player to move to [param pos]
func move_player_to(pos: Vector2):
	var player = f.pc()
	player.move_to(pos)

func disable_player_input():
	inp.can_act = false
	var player = f.pc()
	player.invincible = true

func enable_player_input():
	inp.can_act = true
	var player = f.pc()
	player.invincible = false


## Get an Entity with [param group], [param id].[br]
## Group includes: {NPCs, Enemies, Bosses, Props, Triggers}
func get_entity_with_id(group: String, id: String):
	return ms.get_entity_with_id(group, id)

## Get a Spawner with [param group], [param id].[br]
## Group includes: {NPCSpawners, EnemySpawners, BossSpawners, PropSpawners, TriggerSpawners}
func get_spawner_with_id(group: String, id: String):
	return ms.get_spawner_with_id(group, id)

## Get a Waypoint with [param group], [param id].[br]
## Group includes: {WaypointLocals, WaypointGlobals, WaypointGlobalSpawns}
func get_waypoint_with_id(group: String, id: String):
	return ms.get_waypoint_with_id(group, id)

## Await function. Force the spawner with [param group], [param id] to spawn.
func spawner_force_spawn(group: String, id: String):
	var spawner = get_spawner_with_id(group, id)
	var og_allow_spawn = spawner.allow_spawn
	spawner.allow_spawn = true
	spawner.spawn()
	await get_tree().process_frame
	spawner.allow_spawn = og_allow_spawn


## Return the dialog box
func dialog_box_create() -> Control:
	var dialog_box = DB.instantiate()
	#dialog_box.connect("dialog_finished", Callable(self, "on_dialog_finished"))
	w.dll.add_child(dialog_box)
	return dialog_box

## If [param dialog_box] is null, the first dialog box (if existed) will be closed instead
func dialog_box_hide(dialog_bos: Control = null):
	if dialog_bos:
		dialog_bos.exit()
	else:
		if f.db(): #clear old dialog box if there is one
			f.db().exit()
