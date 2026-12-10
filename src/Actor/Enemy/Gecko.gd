extends Enemy

const ICON = preload("res://assets/Actor/Enemy/GeckoIcon.png")

const TX_0 = preload("res://assets/Actor/Enemy/Gecko.png")
const TOOLTIPS = [
"LV 0: need to write.",
]

var move_dir = Vector2.LEFT
var normal_dir = Vector2.UP
var wall_dir = Vector2.LEFT:
	set(val):
		up_direction = -val
		wall_dir = val
var active_player: Node
var player_in_detector := false


var crawl_speed = Vector2(20, 20)
var flee_speed = Vector2(100, 100)
var avoid_speed = Vector2(50, 50)
var idle_min_time = 1.0
var idle_max_time = 10.0
var crawl_min_time = 2.0
var crawl_max_time = 6.0
var flee_min_time = 1.0
var flee_max_time = 4.0
var avoid_min_time = 3.0
var avoid_max_time = 6.0
var flip_cooldown_time = 2.0

var fall_land_dir := Vector2.ZERO #global dir to crawl in after landing (zero = random)
var fall_drift_dir := Vector2.ZERO #global dir to drift in while falling
var fall_time := 0.0
var fall_start_y := 0.0
var min_fall_distance := 4.0 #px dropped before a floor contact counts as landing
var fall_drift_speed := 40.0
var land_time := 0.3

var avoid_cooldown_time := 1.5
var avoid_cooldown_left := 0.0 #wall/edge hit while this is > 0 sends avoid straight to flee
var flee_keep_dir := false #set when move_dir was already turned around before entering flee
var startup_flip_grace := 0.25
const BODY_CENTER_OFFSET := 7.0 #fall shape centre is 7px off the surface (matches the (0, -7) shape positions)


var nearby_comrade: = []

#TODO: dust particles for when running (ala minecraft cats)


func setup():
	normal_dir = $NormalVector.direction.normalized()
	wall_dir = normal_dir * -1
	rotation = normal_dir.angle() + deg_to_rad(90)
	update_gravity()
	if normal_dir.is_equal_approx(Vector2.DOWN):
		global_position -= (normal_dir * BODY_CENTER_OFFSET) * 2.0
	elif normal_dir.is_equal_approx(Vector2.LEFT) or normal_dir.is_equal_approx(Vector2.RIGHT):
		global_position -= (normal_dir * BODY_CENTER_OFFSET)
	var tangent = normal_dir.rotated(deg_to_rad(90))
	var crawl_x = sign($CrawlVector.direction.dot(tangent))
	if crawl_x == 0.0:
		crawl_x = 1.0
	move_dir = Vector2(crawl_x, 0.0).rotated(rotation)
	update_facing()
	refresh_casts()
	$FlipCooldown.start(startup_flip_grace)
	hp = 2
	damage_on_contact = 2
	w.emit_signal("finished_spawn_entities_step")
	change_state("idle")

func set_is_in_water(val):
	update_gravity()
	is_in_water = val
	WATER_PIXEL_SNAP.set_active(self, val) #keeps the sprite crisp under the water distortion

func update_gravity():
	if state == "fall":
		gravity	= base_gravity if !is_in_water else water_gravity
	else:
		gravity = 0.0

func link():
	change_state("crawl")

func _on_physics_process(_delta):
	if disabled or dead or Engine.is_editor_hint(): return
	if state == "fall":
		velocity = calc_velocity(move_dir) #gravity + horizontal drift
	else:
		velocity = Vector2(move_dir.x * speed.x, move_dir.y * speed.y)
	move_and_slide()



func enter_idle(_last_state):
	$FleeTimer.stop()
	$AnimationPlayer.play("Idle")
	speed = Vector2.ZERO
	$IdleTimer.start(randf_range(idle_min_time, idle_max_time))
	$WallCheckMercy.start()

func do_idle(_delta):
	if player_in_detector:
		stop_all_timers()
		change_state("avoid")
	elif is_on_wall_surface() && is_stuck():
		change_state("stuck")
	elif !is_on_wall_surface():
		change_state("fall")


func exit_idle(_next_state):
	$WallCheckMercy.stop()


func enter_crawl(_last_state):
	$FleeTimer.stop()
	$AnimationPlayer.play("Crawl")
	speed = crawl_speed
	$AnimationPlayer.speed_scale = 0.75
	$CrawlTimer.start(randf_range(crawl_min_time, crawl_max_time))

func do_crawl(_delta):
	# Prevent pixel gaps between the beetle and the terrain by making the beetle stick closer to the wall
	var collision := move_and_collide(wall_dir * 5, true)
	# The first move_and_collide doesn't move the body, instead it tests if the body *would* collide if moved
	if collision != null:
		if collision.get_travel().length() > 0.0001:
			move_and_collide(wall_dir * 5.0)

	flip_if_blocked()



	if player_in_detector:
		stop_all_timers()
		change_state("avoid")
	elif collision && is_stuck():
		change_state("stuck")
	elif !collision:
		change_state("fall")
	elif $CrawlTimer.time_left <= 0.0:
		if is_not_near_other_comrede():
			change_state("idle")

func exit_crawl(_next_state):
	$NotNearOtherMercy.stop()
	$AnimationPlayer.speed_scale = 1.0
	if (!$FlipCooldown.is_stopped()):
		$FlipCooldown.stop()


func enter_stuck(_prev_state):
	$FleeTimer.stop()
	speed = Vector2.ZERO
	stop_all_timers()
	$WallCheckMercy.start()
	$AnimationPlayer.play("Idle")

func do_stuck(_delta):
	if is_on_wall_surface():
		if player_in_detector:
			change_state("avoid")
		elif !is_stuck():
			change_state("crawl")
	elif !is_on_wall_surface():
		change_state("fall")

func exit_stuck(_next_state):
	move_dir.x = 1.0 if randi() % 2 == 0 else -1.0
	$WallCheckMercy.stop()

func enter_flee(_last_state):
	$AnimationPlayer.play("Crawl")
	$AnimationPlayer.speed_scale = 2.0
	speed = flee_speed
	$FleeTimer.start(randf_range(flee_min_time, flee_max_time))
	#if flee_keep_dir: #already turned around, don't flip back into it
		#flee_keep_dir = false
	#else:
		#move_dir *= -1.0
		#update_facing()

func do_flee(_delta):
	# Prevent pixel gaps between the beetle and the terrain by making the beetle stick closer to the wall
	var collision := move_and_collide(wall_dir * 5, true)
	# The first move_and_collide doesn't move the body, instead it tests if the body *would* collide if moved
	if collision != null:
		if collision.get_travel().length() > 0.0001:
			move_and_collide(wall_dir * 5)

	if !%FloorCastL.is_colliding() && !%FloorCastR.is_colliding(): #past edge
		var drift = Vector2(sign(move_dir.x), 0.0)
		if abs(move_dir.x) < 0.5: #crawling vertically on a side wall: fall away from the wall
			drift = Vector2(-sign(wall_dir.x), 0.0)
		fall_land_dir = drift
		fall_drift_dir = drift
		#stop_all_timers()
		change_state("fall")
		return
	elif is_heading_into_wall(): #At wall
		if is_on_floor_surface():
			force_flip() #flip cooldown must not let us run into the wall
		else:
			var away = get_wall_hit_away_dir()
			fall_land_dir = away
			fall_drift_dir = away
			#stop_all_timers()
			change_state("fall")
			return

	if $FleeTimer.time_left <= 0.0:
		if is_not_near_other_comrede():
			change_state("crawl")


func exit_flee(_next_state):
	$NotNearOtherMercy.stop()
	$AnimationPlayer.speed_scale = 1.0
	if (!$FlipCooldown.is_stopped()):
		$FlipCooldown.stop()


func enter_fall(_last_state):
	$AnimationPlayer.play("Fall")
	fall_time = 0.0
	global_position += (normal_dir * BODY_CENTER_OFFSET).round() + Vector2(0.0, BODY_CENTER_OFFSET)
	fall_start_y = global_position.y #after the move, so the translation doesn't count as falling
	#turn upright
	normal_dir = Vector2.UP
	wall_dir = Vector2.DOWN
	rotation = 0.0
	update_gravity()
	velocity = Vector2.ZERO
	move_dir = fall_drift_dir
	update_facing() #sprite was flipped for the old orientation; face the drift direction in the new one
	speed = Vector2(fall_drift_speed, fall_drift_speed)

func do_fall(delta):
	fall_time += delta
	var collision = get_last_slide_collision()
	if collision:
		var collision_normal: Vector2 = collision.get_normal()
		if is_on_wall() and collision_normal.dot(Vector2.UP) > 0.9:
			#global_position.y = round(global_position.y) #snap to the exact pixel height
			if $FleeTimer.time_left > 0.0:
				change_state("flee")
			else:
				change_state("land")

func exit_fall(_next_state):
	update_gravity()


func enter_land(_last_state):
	$AnimationPlayer.play("Land")
	speed = Vector2.ZERO
	normal_dir = Vector2.UP
	wall_dir = Vector2.DOWN
	#velocity = Vector2.ZERO allow us to slide a bit
	$LandTimer.start(land_time)

func do_land(_delta):
	if !is_on_wall_surface():
		change_state("fall")

func exit_land(_next_state):
	$LandTimer.stop()


func enter_avoid(_last_state):
	$FleeTimer.stop()
	$AnimationPlayer.play("Crawl")
	$AnimationPlayer.speed_scale = 0.75
	speed = avoid_speed
	$AvoidTimer.start(randf_range(avoid_min_time, avoid_max_time))
	avoid_cooldown_left = avoid_cooldown_time


func do_avoid(delta):
	# Prevent pixel gaps between the beetle and the terrain by making the beetle stick closer to the wall
	var collision := move_and_collide(wall_dir * 5, true)
	# The first move_and_collide doesn't move the body, instead it tests if the body *would* collide if moved
	if collision != null:
		if collision.get_travel().length() > 0.0001:
			move_and_collide(wall_dir * 5)

	avoid_cooldown_left = max(avoid_cooldown_left - delta, 0.0)

	var local_dir_to_player = (active_player.global_position - global_position).rotated(-global_rotation)
	var away_x = -sign(local_dir_to_player.x)
	if away_x == 0.0: away_x = 1.0
	move_dir = Vector2(away_x, 0.0).rotated(global_rotation)
	speed = avoid_speed
	if $AnimationPlayer.current_animation != "Crawl":
		$AnimationPlayer.play("Crawl")
	update_facing()

	if is_heading_off_edge() || is_heading_into_wall():
		#if name == "Gecko14":
			#print(%LeftCast.is_colliding(), " ", %RightCast.is_colliding())
			#print("A: ", is_heading_off_edge(), " ", is_heading_into_wall())
		force_flip() #ignore the flip cooldown
		#stop_all_timers()
		speed = Vector2.ZERO
		$AnimationPlayer.play("Idle")
		if avoid_cooldown_left > 0.0 || player_in_detector: #cornered quickly (or player still near)
			change_state("flee")
			return
		else:
			if is_not_near_other_comrede():
				change_state("crawl")
				return

	if $AvoidTimer.time_left <= 0.0:
		if is_not_near_other_comrede():
			change_state("crawl")

func exit_avoid(_next_state):
	$NotNearOtherMercy.stop()
	$AnimationPlayer.speed_scale = 1.0
	if (!$FlipCooldown.is_stopped()):
		$FlipCooldown.stop()



### HELPERS ###

func _on_hit(_damage, _blood_direction, _hitbox):
	if state in ["crawl", "idle", "avoid"]:
		stop_all_timers()
		change_state("flee")

func is_on_floor_surface() -> bool:
	return wall_dir.dot(Vector2.DOWN) > 0.9

func is_on_wall_surface() -> bool:
	if $WallCheckMercy.time_left > 0.0: return true
	var collision = get_last_slide_collision()
	if collision:
		var collision_normal: Vector2 = collision.get_normal()
		if is_on_wall() and collision_normal.dot(normal_dir) > 0.7:
			return true
	return false

func is_not_near_other_comrede() -> bool:
	if nearby_comrade.size() == 0:
		return true
	return nearby_comrade.any(func (ele): return global_position.distance_to(ele.global_position) <= 5.0)


func flip_check():
	if $FlipCooldown.is_stopped():
		force_flip()

func force_flip():
	$FlipCooldown.start(flip_cooldown_time)
	move_dir *= -1.0
	update_facing()

func update_facing():
	var local_x = move_dir.rotated(-rotation).x
	if abs(local_x) < 0.01: return
	var facing = sign(local_x) #-1 = facing local left, +1 = facing local right
	$Sprite2D.scale.x = -facing
	$Hurtbox/CollisionShape2D.position = Vector2(-4.0 * facing, -7.0) #(4, -7) facing left, (-4, -7) facing right

func is_heading_into_wall() -> bool:
	var local_x = move_dir.rotated(-rotation).x
	if abs(local_x) < 0.01: return false
	if local_x < 0.0:
		return %LeftCast.is_colliding()
	else:
		return %RightCast.is_colliding()
	#return (%LeftCast.is_colliding() && local_x < 0.0) || (%RightCast.is_colliding() && local_x > 0.0)

func is_heading_off_edge() -> bool:
	var local_x = move_dir.rotated(-rotation).x
	return (!%FloorCastL.is_colliding() && local_x < 0.0) || (!%FloorCastR.is_colliding() && local_x > 0.0)

func is_stuck() -> bool:
	return (!%FloorCastL.is_colliding() || %LeftCast.is_colliding()) && (!%FloorCastR.is_colliding() || %RightCast.is_colliding())

func flip_if_blocked():
	if !(is_heading_off_edge() || is_heading_into_wall()): return
	var boxed_in = (%LeftCast.is_colliding() && %RightCast.is_colliding()) \
			|| (!%FloorCastL.is_colliding() && !%FloorCastR.is_colliding())
	if boxed_in:
		flip_check() #blocked both ways: keep the cooldown so it can't flip every frame
	else:
		force_flip()

func refresh_casts():
	for cast in [%LeftCast, %RightCast, %FloorCastL, %FloorCastR]:
		cast.force_raycast_update()

func start_not_near_other_timer():
	$NotNearOtherMercy.start(randf_range(1.0, 2.0))

func get_wall_hit_away_dir() -> Vector2:
	var side := 0.0 #local x side of the hit: -1 = left cast, +1 = right cast
	if %LeftCast.is_colliding(): side -= 1.0
	if %RightCast.is_colliding(): side += 1.0
	if side == 0.0: #both hit, go by travel direction
		side = sign(move_dir.rotated(-rotation).x)
	var wall_global = Vector2(side, 0.0).rotated(rotation)
	var away_x = -sign(wall_global.x)
	if abs(wall_global.x) < 0.5: #face away from the surface we were on
		away_x = -sign(wall_dir.x)
	return Vector2(away_x, 0.0)


func stop_all_timers():
	$IdleTimer.stop()
	$CrawlTimer.stop()
	$FleeTimer.stop()
	$AvoidTimer.stop()
	$LandTimer.stop()
	$WallCheckMercy.stop()
	$NotNearOtherMercy.stop()

### SIGNALS ###

func _on_IdleTimer_timeout():
	if player_in_detector:
		change_state("avoid")
	else:
		change_state("crawl")

func _on_CrawlTimer_timeout():
	start_not_near_other_timer()

func _on_FleeTimer_timeout():
	if player_in_detector: #flee again
		$FleeTimer.start(randf_range(flee_min_time, flee_max_time))
		$NotNearOtherMercy.stop()
	else:
		start_not_near_other_timer()

func _on_AvoidTimer_timeout():
	if player_in_detector: #avoid again
		$AvoidTimer.start(randf_range(flee_min_time, flee_max_time))
		$NotNearOtherMercy.stop()
	else:
		start_not_near_other_timer()

func _on_LandTimer_timeout():
	if state != "land" or dead: return
	var dir_x = sign(fall_land_dir.x)
	if dir_x == 0.0:
		dir_x = 1.0 if randf() < 0.5 else -1.0
	move_dir = Vector2(dir_x, 0.0)
	update_facing()
	if player_in_detector:
		change_state("avoid")
	else:
		change_state("crawl")

func _on_NotNearOtherMercy_timeout() -> void:
	match state:
		"crawl":
			change_state("idle")
		"flee":
			change_state("crawl")
		"avoid":
			change_state("crawl")


func _on_PlayerDetector_body_entered(body: Node2D):
	active_player = body.get_parent()
	player_in_detector = true

func _on_PlayerDetector_body_exited(body: Node2D):
	if body.get_parent() == active_player:
		player_in_detector = false


func _on_NearbyGeckoDetector_body_entered(body: Node2D) -> void:
	if body.is_in_group("Geckos"):
		nearby_comrade.append(body)

func _on_NearbyGeckoDetector_body_exited(body: Node2D) -> void:
	if body.is_in_group("Geckos"):
		nearby_comrade.erase(body)
