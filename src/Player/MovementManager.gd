extends Node2D

const LAND: = preload("res://src/Effect/LandParticle.tscn")

const FLOOR_NORMAL = Vector2.UP
const SNAP_DIRECTION = Vector2.DOWN

var speed = Vector2(0, 0)
var crouch_speed = 70.0
var ladder_speed = 90.0
var acceleration = 10.0
var ground_cof = 0.15
var air_cof = 0.02
var gravity = 0.0
var terminal_velocity = 500.0
var did_ceiling_step = false

# The last global position the player was standing before death
var last_grounded_position = Vector2.ZERO
var has_grounded_position = false


@export var debug = true

@export var base_speed = Vector2(90, 170)
@export var water_speed = Vector2(60, 140)
@export var base_gravity = 300
@export var water_gravity = 150

@export var coyote_time = 0.05 #0.05
#@export var minimum_direction_time = 1.0 #cave story forces you to jump a certain x distance when going max speed before jumping
#var jump_starting_move_dir_x: int
@export var min_x_velocity = 0.01 #0.001

### WIND ###
#Wind is its own velocity, added on top of the player's velocity only for move_and_slide (see move_and_slide_with_wind()).
#pc.velocity stays the player's "own" velocity, so input caps, friction and jumping never fight the wind.
@export var wind_speed_scale := 6.0
@export var wind_accel := 900.0
@export var ground_wind_scale := 1.0
@export var air_headwind_can_overcome := false
@export var updraft_fall_damp := 0.85
var wind_velocity := Vector2.ZERO
var wind_target := Vector2.ZERO
var is_in_updraft := false


var knockback_direction: Vector2
@export var knockback_speed = Vector2(40, 80) #(80, 180)
var knockback_velocity = Vector2.ZERO

var move_target = Vector2.ZERO
var is_moving_to_target: = false

var starting_direction #for acceleration

var states = {}
var current_state: Node
var cached_state: Node
var is_debug = true


@onready var w = get_tree().get_root().get_node("World")
@onready var pc = get_parent()
@onready var state_label = get_node("States/StateLabel")
@onready var sp = get_node("States")

@onready var coyote_timer: Timer = get_node("CoyoteTimer")

func _ready():
	initialize_states()

func initialize_states():
	for c in sp.get_children():
		if c.get_class() == "Node":
			states[c.name.to_lower()] = c
	change_state("run")
	return

func change_state(new_state: String, do_cache_state = true):
	var old_state: = ""
	if current_state:
		if do_cache_state: cached_state = current_state
		old_state = current_state.name.to_lower()
		current_state.exit(new_state)
	current_state = states[new_state]
	current_state.enter(old_state)


func _physics_process(_delta):
	if pc.disabled: return
	if is_debug:
		state_label.text = current_state.name.to_lower()
	speed = base_speed if not get_parent().is_in_water else water_speed
	gravity = base_gravity if not get_parent().is_in_water else water_gravity
	do_ceiling_push_check()
	pc.is_on_ssp = get_is_on_ssp()
	_update_wind(_delta)
	current_state.state_process(_delta)
	_check_wind_lift()
	if not pc.dead and pc.is_on_floor():
		last_grounded_position = pc.global_position
		has_grounded_position = true


func _update_wind(delta: float):
	var strongest_by_dir := {}
	for area in pc.wind_areas_inside:
		if !is_instance_valid(area): continue
		var key: Vector2 = area.wind_dir
		if not strongest_by_dir.has(key) or area.speed > strongest_by_dir[key].speed:
			strongest_by_dir[key] = area

	wind_target = Vector2.ZERO
	for strong_area in strongest_by_dir.values():
		wind_target += strong_area.wind_dir * strong_area.speed * wind_speed_scale
	is_in_updraft = wind_target.y < 0.0

	#a weak updraft doesn't lift juniper
	if pc.is_on_floor() && wind_target.y < 0.0 && -wind_target.y <= get_updraft_hover_speed():
		wind_target.y = 0.0

	var step := wind_accel * delta
	wind_velocity.x = move_toward(wind_velocity.x, wind_target.x, step)
	wind_velocity.y = move_toward(wind_velocity.y, wind_target.y, step)


func get_updraft_hover_speed() -> float:
	var g_step: float = gravity * get_physics_process_delta_time()
	return g_step * updraft_fall_damp / (1.0 - updraft_fall_damp)


func get_applied_wind() -> Vector2:
	var wind := wind_velocity
	if pc.is_on_floor():
		wind.x *= ground_wind_scale
	return wind

##Use instead of pc.move_and_slide() in wind
func move_and_slide_with_wind():
	var own: Vector2 = pc.velocity
	var wind := get_applied_wind()
	var total := own + wind
	if !air_headwind_can_overcome && !pc.is_on_floor() && wind.x != 0.0 && sign(own.x) == -sign(wind.x):
		#pushing against the wind midair
		total.x = maxf(total.x, 0.0) if wind.x > 0.0 else minf(total.x, 0.0)
	pc.velocity = total
	pc.move_and_slide()
	var post: Vector2 = pc.velocity
	pc.velocity = Vector2(
		_resolve_own_axis(own.x, total.x, post.x),
		_resolve_own_axis(own.y, total.y, post.y))

func _resolve_own_axis(own: float, pre: float, post: float) -> float:
	var delta := post - pre
	if is_zero_approx(delta) || own == 0.0 || sign(delta) == sign(own):
		return own
	var after := own + delta
	return 0.0 if sign(after) != sign(own) else after

func _check_wind_lift():
	if current_state != states["run"] || pc.is_on_floor() || wind_velocity.y >= 0.0:
		return
	pc.is_in_coyote = false
	coyote_timer.stop()
	$States/Jump.is_dropping = true
	change_state("jump")

func _input(event):
	if !pc.disabled:
		if event.is_action_pressed("direction_lock") && inp.can_act:
			pc.direction_lock = pc.look_dir
		if event.is_action_released("direction_lock"):
			pc.direction_lock = Vector2i.ZERO

func do_coyote_time():
	pc.is_in_coyote = true
	coyote_timer.stop()
	coyote_timer.start(coyote_time)

func land():
	am.play("pc_land")
	pc.is_in_coyote = false
	if pc.is_in_water: return
	var effect = LAND.instantiate()
	effect.position = pc.position
	w.middle_front.add_child(effect)

func jump():
	if pc.is_crouching: return
	change_state("jump")
	# Coyote Time debug
	if not pc.is_on_floor() and debug:
		am.play("gun_sword")
		var effect = LAND.instantiate()
		effect.position = pc.position
		w.middle_front.add_child(effect)

func drop():
	$States/Jump.is_dropping = true
	change_state("jump")
	pc.global_position.y += 2

### HELPERS ###

func do_ceiling_push_check():
	if current_state == states["jump"] \
	or current_state == states["knockback"]:
		if pc.get_node("CeilingL").is_colliding() \
		and not pc.get_node("ClearenceLF").is_colliding() \
		and pc.velocity.y < 0 \
		and not pc.move_dir.x < 0:
			pc.global_position.x += 2.0 if not pc.get_node("ClearenceLH").is_colliding() else 4.0
			pc.get_node("CollisionShape2D").set_deferred("disabled", false)

		elif pc.get_node("CeilingR").is_colliding() \
		and not pc.get_node("ClearenceRF").is_colliding() \
		and pc.velocity.y < 0 \
		and not pc.move_dir.x > 0:
			pc.global_position.x -= 2.0 if not pc.get_node("ClearenceRH").is_colliding() else 4.0
			pc.get_node("CollisionShape2D").set_deferred("disabled", false)


func get_is_on_ssp() -> bool:
	var out = false
	var p = pc.get_node("SSPCasts")
	#standing on a nodropssp is treated as world
	for cast in [p.get_node("SSPLeft"), p.get_node("SSPRight")]:
		if !cast.is_colliding(): continue
		var collider = cast.get_collider()
		if collider is CollisionObject2D && collider.get_collision_layer_value(20):
			return false
	if p.get_node("SSPLeft").is_colliding() || p.get_node("SSPRight").is_colliding():
		if !p.get_node("WorldLeft").is_colliding() && !p.get_node("WorldRight").is_colliding():
			out = true
	#elif p.get_node("SSPLeft").is_colliding():
		#if !p.get_node("WorldLeft").is_colliding() and !p.get_node("WorldRight").is_colliding():
			#out = true
	#elif p.get_node("SSPRight").is_colliding():
		#if !p.get_node("WorldLeft").is_colliding() and !p.get_node("WorldRight").is_colliding():
			#out = true
	return out


func disable_collision_shapes(array):
	for shape in array:
		shape.set_deferred("disabled", true)
		shape.visible = false

func enable_collision_shapes(array):
	for shape in array:
		shape.set_deferred("disabled", false)
		shape.visible = true





### SIGNALS ###

func _on_CrouchDetector_body_entered(_body):
	if !pc.forbid_crouching:
		pc.is_crouching = true
		if current_state != states["run"]: return

		var disable = [
			pc.get_node("CollisionShape2D"),
			pc.get_node("Hurtbox/CollisionShape2D")]
		var enable = [
			pc.get_node("CrouchingCollision"),
			pc.get_node("Hurtbox/CrouchingCollision")]
		disable_collision_shapes(disable)
		enable_collision_shapes(enable)


func _on_CrouchDetector_body_exited(_body):
	if pc.is_crouching:
		pc.is_crouching = false
		if current_state != states["run"]: return
		pc.get_node("CollisionShape2D").set_deferred("disabled", false)
		pc.get_node("CrouchingCollision").set_deferred("disabled", true)
		pc.get_node("Hurtbox/CollisionShape2D").set_deferred("disabled", false)
		pc.get_node("Hurtbox/CrouchingCollision").set_deferred("disabled", true)


func _on_CoyoteTimer_timeout():
	if not pc.is_in_coyote:
		return
	pc.is_in_coyote = false
	pc.position.y += 1
	pc.velocity.y += 20 #prevent us from walking across 1 tile gaps
	if not pc.is_on_floor() and current_state == states["run"]:
		$States/Jump.is_dropping = true
		change_state("jump")
