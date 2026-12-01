extends Node

class_name Cutscene

const CUTSCENE_CAMERA = preload("res://src/Cutscene/Base/CutsceneCamera.tscn")

@onready var TRANSITION = preload("res://src/Effect/Transition/TransitionFade.tscn")
@onready var w = get_tree().get_root().get_node("World")
var cutscene_camera: Camera2D = null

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
	cutscene_camera = CUTSCENE_CAMERA.instantiate()
	add_child(cutscene_camera)
	setup()

func setup():
	pass

func start():
	pass


func end():
	skippable = true
	pausable = true
	queue_free()
	_end()

func _end():
	pass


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
		await get_tree().create_timer(0.3).timeout
		var cutscene_skip_function = cutscene_skip_callable[cutscene_step_count]
		await cutscene_skip_function.call()
		cutscene_step_skipped = false
		cutscene_step_count += 1

## UTILITY

## Used to force game's resolution to [param to_limit_rect] via a transition.[br]
## Return the [Tween] responsible for the transition.
## To reset the LevelLimiter back to normal, use with LevelLimiter's default_limit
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
## To reset the LevelLimiter back to normal, use with LevelLimiter's default_limit
func set_level_limit(limit_rect: Rect2):
	var ll = get_level_limiter()
	ll.global_position = limit_rect.position
	ll.size = limit_rect.size
	ll.update_blackbars()
	ll.update_layers()

## Get the LevelLimiter of a level.
func get_level_limiter():
	return w.current_level.get_node("LevelLimiter")

# Camera
## Get PlayerCamera
func get_player_camera() -> Camera2D:
	var player = f.pc()
	if player:
		var camera = player.get_node_or_null("PlayerCamera")
		return camera
	return null

## Pan [param camera] to [param global_pos].[br]
## Return the [Tween] responsible for the camera pan.
func pan_camera_to(camera: Camera2D, global_pos: Vector2, time: float) -> Tween:
	var camera_pan: Tween = camera.create_tween()
	camera_pan.tween_property(camera, "global_position", global_pos, time)
	return camera_pan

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
func get_entity_with_id(group: String, id):
	return ms.get_entity_with_id(group, id)

## Get a Spawner with [param group], [param id].[br]
## Group includes: {NPCSpawners, EnemySpawners, BossSpawners, PropSpawners, TriggerSpawners}
func get_spawner_with_id(group: String, id):
	return ms.get_spawner_with_id(group, id)

## Get a Waypoint with [param group], [param id].[br]
## Group includes: {WaypointLocals, WaypointGlobals, WaypointGlobalSpawns}
func get_waypoint_with_id(group: String, id):
	return ms.get_waypoint_with_id(group, id)

## Await function. Force the spawner with [param group], [param id] to spawn.
func force_spawner_spawn(group: String, id):
	var spawner = get_spawner_with_id(group, id)
	var og_allow_spawn = spawner.allow_spawn
	spawner.allow_spawn = true
	spawner.spawn()
	await get_tree().process_frame
	spawner.allow_spawn = og_allow_spawn


## Return the dialog box
func create_dialog_box() -> Control:
	var dialog_box = DB.instantiate()
	#dialog_box.connect("dialog_finished", Callable(self, "on_dialog_finished"))
	w.dll.add_child(dialog_box)
	return dialog_box

## If [param dialog_box] is null, the first dialog box (if existed) will be closed instead
func hide_dialog_box(dialog_bos: Control = null):
	if dialog_bos:
		dialog_bos.exit()
	else:
		if f.db(): #clear old dialog box if there is one
			f.db().exit()
