extends Enemy

const ICON = preload("res://assets/Actor/Enemy/GolemIcon.png")
const TX_0 = preload("res://assets/Actor/Enemy/Golem.png")
const TOOLTIPS = [
"LV 0: Walks along ground, charges when hit. Wall-slams when charging wall. Standable",
]

var move_dir = Vector2.LEFT
@export var difficulty := 0
var max_difficulty = 0
@export var wallslam_time := 1.2
var walk_speed = Vector2(40, 40)
var charge_speed = Vector2(100, 100)
var normal_damage = 2
var charge_damage = 4
@export var charge_impulse_curve : Curve

var on_floor := false
var on_wall := false
var on_edge := false

var move_velocity := Vector2.ZERO
var gravity_velocity := Vector2.ZERO

var prop_crush_immune := true #falling breakblocks land on top instead of crushing
var platform_velocity := Vector2.ZERO #read by props riding the Standable
var _last_position := Vector2.ZERO
var riders := [] #props resting on the Standable, excepted from the body's collision
var _rider_query_shape := RectangleShape2D.new()

#charge when in front of or shot at enough times
#charge kills enemies with 999 damage when ran into
#charge does massive damage to juniper and flings ala shield
#charge hitting wall forces golem to get stuck and stay in place for a while (for good platforming)
#charge can make golem fall off ledges
#golem is invulerable to spikes
#golem can be shot at while on it, for cool riding fast part



func setup():
	self_knockback = true
	match difficulty:
		0:
			$Sprite2D.texture = TX_0
			hp = 20
			reward = 5
			damage_on_contact = normal_damage
			enemy_damage_on_contact = 999
			speed = walk_speed

	is_wind_affected = false
	move_dir = $VUVector.direction.snappedf(1.0)
	add_collision_exception_with($Standable)
	_last_position = global_position
	w.emit_signal("finished_spawn_entities_step")

func link():
	change_state("walk")

### STATES ###
func enter_walk(_last_state):
	speed = walk_speed
	$AnimationPlayer.play("Walk")

func do_walk(_delta):
	velocity = calc_velocity(move_dir)
	if is_blocked(move_dir.x):
		change_state("stuck" if is_blocked(-move_dir.x) else "turn")
		return
	move_and_slide()


func enter_stuck(_last_state):
	speed = Vector2(0, 0)
	$AnimationPlayer.play("Stand")

func do_stuck(_delta):
	velocity = calc_velocity(Vector2.ZERO)
	move_and_slide()
	if !is_blocked(move_dir.x):
		change_state("walk")
	elif !is_blocked(-move_dir.x):
		change_state("turn")


func enter_charge(_last_state):
	$AnimationPlayer.play("Charge")
	speed = charge_speed
	damage_on_contact = charge_damage
	hit_enemies_on_contact = true

func exit_charge(_next_state):
	damage_on_contact = normal_damage
	hit_enemies_on_contact = false

func do_charge(_delta):
	if on_wall:
		change_state("wallslam")
		return
	velocity = calc_velocity(move_dir)
	move_and_slide()


func enter_wallslam(_last_state):
	$AnimationPlayer.play("WallSlam")
	speed = Vector2(0, 0)
	await get_tree().create_timer(wallslam_time, false, true).timeout
	if $FloorDetectorL.is_colliding() && $FloorDetectorR.is_colliding():
		change_state("turn")
	else:
		move_dir.x = -move_dir.x
		$Sprite2D.flip_h = sign(move_dir.x) == 1
		change_state("fall")


var _fall_id := 0 #lets a stale TurnFall wait from an earlier fall know it's outdated

func enter_fall(last_state):
	_fall_id += 1
	var fall_id := _fall_id
	if last_state == "wallslam" && $AnimationPlayer.has_animation("TurnFall"):
		$Sprite2D.flip_h = false #drawn for one direction only, so never mirror it
		$AnimationPlayer.play("TurnFall")
		await get_tree().create_timer($AnimationPlayer.get_animation("TurnFall").length, false).timeout
		if state != "fall" || fall_id != _fall_id || dead: return #landed or interrupted, exit_fall restored facing
		$Sprite2D.flip_h = sign(move_dir.x) == 1
	$AnimationPlayer.play("Fall")

func do_fall(_delta):
	if $FloorDetectorL.is_colliding() && $FloorDetectorR.is_colliding():
		change_state("walk")
		return
	velocity = calc_velocity(move_dir)
	move_and_slide()

func exit_fall(_next_state):
	$Sprite2D.flip_h = sign(move_dir.x) == 1 #in case it lands mid-TurnFall
	land_shake()


func enter_turn(_last_state):
	speed = Vector2(0, 0)
	var turn_animation := "TurnLeft" if move_dir.x > 0 else "TurnRight" #named for the direction it ends up facing
	var turn_time := 0.1 #fallback until the animation exists
	if $AnimationPlayer.has_animation(turn_animation):
		$Sprite2D.flip_h = false #turn animations are drawn per direction, so never mirror them
		$AnimationPlayer.play(turn_animation)
		turn_time = $AnimationPlayer.get_animation(turn_animation).length
	#a timer rather than animation_finished, which never fires if the animation is interrupted
	await get_tree().create_timer(turn_time, false).timeout
	if state != "turn" || dead:
		$Sprite2D.flip_h = sign(move_dir.x) == 1 #restore facing the turn animation cleared
		return
	move_dir.x = -move_dir.x
	on_wall = false
	$Sprite2D.flip_h = sign(move_dir.x) == 1
	change_state("walk")

### HELPERS ###

func is_blocked(dir_x: float) -> bool:
	if on_floor && !has_floor_ahead(dir_x):
		return true
	var collision := move_and_collide(Vector2(sign(dir_x), 0.0), true)
	return collision != null && is_wall_normal(collision.get_normal())

const LEDGE_PROBE_OFFSET := 2.0
func has_floor_ahead(dir_x: float) -> bool:
	var detector: RayCast2D = $FloorDetectorL if dir_x < 0 else $FloorDetectorR
	var from := detector.global_position + Vector2(sign(dir_x) * LEDGE_PROBE_OFFSET, 0.0)
	var query := PhysicsRayQueryParameters2D.create(from, from + detector.target_position, detector.collision_mask, [get_rid(), $Standable.get_rid()])
	return !get_world_2d().direct_space_state.intersect_ray(query).is_empty()

func is_wall_normal(normal: Vector2) -> bool:
	var angle := normal.angle()
	return abs(angle) >= PI / 2.0 + floor_max_angle || abs(angle) <= PI / 2.0 - floor_max_angle

func _on_hit(_damage, _blood_direction, _hitbox):
	if !state in ["charge", "wallslam", "fall", "stuck"]:
		change_state("charge")

func charge_shake():
	am.play("enemy_stomp", self, null, 0.8, 0.1)
	if f.pc():
		var player_distance = f.pc().global_position.distance_to(global_position)
		var max_distance := 512
		var max_shake_pixels := 4.0
		var shake_pixels = remap(player_distance, 0, max_distance, max_shake_pixels, 0.0)
		shake_pixels = clampf(shake_pixels, 0.0, max_shake_pixels)
		#f.pc().get_node("PlayerCamera").shake(shake_pixels, 0.2, 4.0)
		f.pc().get_node("PlayerCamera").impulse(Vector2.DOWN, shake_pixels, 0.2, charge_impulse_curve)

func slam_shake():
	am.play("enemy_slam", self)
	if f.pc():
		var player_distance = f.pc().global_position.distance_to(global_position)
		var max_distance := 512
		var max_shake_pixels := 16.0
		var shake_pixels = remap(player_distance, 0, max_distance, max_shake_pixels, 0.0)
		shake_pixels = clampf(shake_pixels, 0.0, max_shake_pixels)
		f.pc().get_node("PlayerCamera").shake(shake_pixels, 0.6, 16.0)

func land_shake():
	am.play("enemy_slam", self)
	if f.pc():
		var player_distance = f.pc().global_position.distance_to(global_position)
		var max_distance := 512
		var max_shake_pixels := 8.0
		var shake_pixels = remap(player_distance, 0, max_distance, max_shake_pixels, 0.0)
		shake_pixels = clampf(shake_pixels, 0.0, max_shake_pixels)
		f.pc().get_node("PlayerCamera").shake(shake_pixels, 0.4, 8.0)

func _on_physics_process(delta):
	platform_velocity = (global_position - _last_position) / delta if delta > 0.0 else Vector2.ZERO
	_last_position = global_position
	update_animation_speed()

#walk and charge play at the rate the golem is actually moving (slower in water, up slopes, when blocked)
func update_animation_speed():
	var nominal_speed := 0.0
	match state:
		"walk": nominal_speed = walk_speed.x
		"charge": nominal_speed = charge_speed.x
	if nominal_speed <= 0.0:
		$AnimationPlayer.speed_scale = 1.0
		return
	$AnimationPlayer.speed_scale = abs(platform_velocity.x) / nominal_speed

func update_riders():
	var standable_shape: CollisionShape2D = $Standable/CollisionShape2D
	var standable_size: Vector2 = standable_shape.shape.size
	var standable_top := standable_shape.global_position.y - standable_size.y / 2.0
	_rider_query_shape.size = Vector2(standable_size.x - 2.0, 4.0)
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = _rider_query_shape
	query.transform = Transform2D(0.0, Vector2(standable_shape.global_position.x, standable_top))
	query.collision_mask = collision_mask
	query.exclude = [get_rid(), $Standable.get_rid()]
	var current := []
	for h in get_world_2d().direct_space_state.intersect_shape(query, 16):
		var body = h.collider
		if body is PhysicsProp && !current.has(body) && body.global_position.y + PhysicsProp.SUPPORT_SIZE.y <= standable_top + 2.0:
			current.append(body)

	var body_shape: CollisionShape2D = $CollisionShape2D
	var body_rect := Rect2(body_shape.global_position - body_shape.shape.size / 2.0, body_shape.shape.size).grow(-0.5)
	for r in riders.duplicate():
		if !is_instance_valid(r):
			riders.erase(r)
		elif !current.has(r) && !body_rect.intersects(Rect2(r.global_position, PhysicsProp.SUPPORT_SIZE)):
			remove_collision_exception_with(r)
			riders.erase(r)
	for r in current:
		if !riders.has(r):
			add_collision_exception_with(r)
			riders.append(r)

func break_blocks_ahead(step_x: float):
	var motion := Vector2(sign(move_dir.x) * (abs(step_x) + 1.0), 0.0)
	for i in 8:
		var collision := move_and_collide(motion, true)
		if !collision: return
		var collider = collision.get_collider()
		if collider is TileMapLayer || !is_instance_valid(collider) || !collider.is_in_group("BreakBlocks"): return
		if riders.has(collider): return #never break boxes riding on top
		if !collider.broken:
			collider.on_break("cut")
		add_collision_exception_with(collider)

func calc_velocity(dir, _do_gravity = true, _do_acceleration = true, _do_friction = true) -> Vector2:
	var out: = Vector2.ZERO
	var fractional_speed = speed
	var delta := get_physics_process_delta_time()
	if is_in_water:
		fractional_speed = speed * Vector2(0.666, 0.666)

	update_riders()
	if state == "charge":
		break_blocks_ahead(dir.x * fractional_speed.x * delta)

	var floor_collision: KinematicCollision2D = move_and_collide(Vector2.DOWN, true)
	var wall_collision: KinematicCollision2D = move_and_collide(move_dir.sign(), true)

	if floor_collision:
		var floor_normal_angle = floor_collision.get_normal().angle()
		on_floor = floor_normal_angle < -PI / 2.0 + floor_max_angle && floor_normal_angle > -PI / 2.0 - floor_max_angle
	else:
		on_floor = false

	if wall_collision:
		on_wall = is_wall_normal(wall_collision.get_normal())
	else:
		on_wall = false

	if on_wall:
		move_velocity = Vector2.ZERO
	else:
		move_velocity = dir * fractional_speed

	var gravity_amount := gravity * delta

	if !on_floor:
		if on_wall:
			var wall_normal = wall_collision.get_normal()
			gravity_velocity = (gravity_velocity + Vector2(0, gravity_amount)).slide(wall_normal)
		else:
			gravity_velocity.y += gravity_amount
	else:
		var floor_normal = floor_collision.get_normal()
		var floor_normal_angle = floor_normal.angle()
		if (floor_normal_angle < -PI / 2.0 + floor_max_angle && floor_normal_angle > deg_to_rad(-80)) || \
			(floor_normal_angle > -PI / 2.0 - floor_max_angle && floor_normal_angle < deg_to_rad(-100)):
			move_velocity = move_velocity.slide(floor_normal)

	out = move_velocity + gravity_velocity
	return out
