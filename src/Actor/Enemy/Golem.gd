extends Enemy

const ICON = preload("res://assets/Actor/Enemy/GolemIcon.png")
const TX_0 = preload("res://assets/Actor/Enemy/Golem.png")
const TOOLTIPS = [
"LV 0: Walks along ground, charges when hit. Wall-slams when charging wall. Standable",
]

var move_dir = Vector2.LEFT
@export var difficulty := 0
var max_difficulty = 0
var wallslam_time := 1.2
var walk_speed = Vector2(40, 40)
var charge_speed = Vector2(100, 100)
var normal_damage = 2
var charge_damage = 4
var horn_damage = 3
var horn_charge_damage = 6
var _horn_player_areas := [] #player hurtboxes currently inside HitboxHorn
var killed_by_stalactites := true #a stalactite landing on the Standable kills the golem instead of staking on it
@export var charge_impulse_curve : Curve
var standable_max_move_speed := 120.0 #px/s
var standable_max_turn_speed := 150.0 #degrees/s

var on_floor := false
var bridging := false
var _was_supported := false
const MAX_BRIDGE_GAP := 16.0
var floor_normal := Vector2.UP
var on_wall := false
var on_edge := false

var move_velocity := Vector2.ZERO
var gravity_velocity := Vector2.ZERO

var prop_crush_immune := true
var platform_velocity := Vector2.ZERO
var _last_standable_position := Vector2.ZERO
var measured_velocity := Vector2.ZERO
var _last_position := Vector2.ZERO
var _rider_query_shape := RectangleShape2D.new()
var _standable_tracks := {}
var riders := []


const SHAPE_SETS := ["Hurtbox", "Hitbox", "HitboxHorn"]
var _shape_bases := {}
var _active_shape_name := ""
var _shapes_flipped := false



#see Actor.get_editor_hidden_properties()
func get_editor_hidden_properties() -> Array:
	return super() + ["charge_impulse_curve"]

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
	$WallslamTime.wait_time = wallslam_time
	is_wind_affected = false
	move_dir = $VUVector.direction.snappedf(1.0)
	$Sprite2D.flip_h = sign(move_dir.x) == 1 #face the starting direction
	add_collision_exception_with($Standable)
	_last_position = global_position
	$Standable.sync_to_physics = false
	floor_constant_speed = true
	floor_snap_length = 4.0
	setup_standable_tracks()
	apply_standable_pose()
	_last_standable_position = $Standable.global_position
	setup_shapes()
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
	move()


func enter_stuck(_last_state):
	speed = Vector2(0, 0)
	$AnimationPlayer.play("Stand")

func do_stuck(_delta):
	velocity = calc_velocity(Vector2.ZERO)
	move()
	if !is_blocked(move_dir.x):
		change_state("walk")
	elif !is_blocked(-move_dir.x):
		change_state("turn")


func enter_charge(_last_state):
	$AnimationPlayer.play("Charge")
	speed = charge_speed
	hit_enemies_on_contact = true
	update_contact_damage()

func exit_charge(_next_state):
	hit_enemies_on_contact = false
	update_contact_damage.call_deferred() #state only changes after exit_, so wait for it

func do_charge(_delta):
	if on_wall:
		change_state("wallslam")
		return
	velocity = calc_velocity(move_dir)
	move()


func enter_wallslam(_last_state):
	$AnimationPlayer.play("WallSlam")
	$HitboxStomp.set_deferred("monitoring", false)
	$HitboxStomp.set_deferred("monitorable", false)
	speed = Vector2(0, 0)
	gravity_velocity = Vector2.ZERO
	$WallslamTime.start()

func do_wallslam(_delta):
	calc_velocity(move_dir)
	if !on_wall:
		end_wallslam()

func exit_wallslam(_next_state):
	gravity_velocity = Vector2.ZERO
	$HitboxStomp.set_deferred("monitoring", true)
	$HitboxStomp.set_deferred("monitorable", true)
	$WallslamTime.stop()

func end_wallslam():
	if has_floor_both_sides():
		change_state("turn")
	else:
		move_dir.x = -move_dir.x
		$Sprite2D.flip_h = sign(move_dir.x) == 1
		change_state("fall")

var _fall_id := 0 #tracks TurnFall waits

func enter_fall(last_state):
	_fall_id += 1
	var fall_id := _fall_id
	if last_state == "wallslam" && $AnimationPlayer.has_animation("TurnFall"):
		$Sprite2D.flip_h = false #don't mirror
		$AnimationPlayer.play("TurnFall")
		await get_tree().create_timer($AnimationPlayer.get_animation("TurnFall").length, false).timeout
		if state != "fall" || fall_id != _fall_id || dead: return
		$Sprite2D.flip_h = sign(move_dir.x) == 1
	$AnimationPlayer.play("Fall")

func do_fall(_delta):
	if is_on_floor():
		change_state("walk")
		return
	velocity = calc_velocity(move_dir)
	move()

func exit_fall(_next_state):
	$Sprite2D.flip_h = sign(move_dir.x) == 1
	land_shake()


func enter_turn(_last_state):
	speed = Vector2(0, 0)
	var turn_animation := "TurnLeft" if move_dir.x > 0 else "TurnRight"
	var turn_time := 0.1
	if $AnimationPlayer.has_animation(turn_animation):
		$Sprite2D.flip_h = false #don't mirror
		$AnimationPlayer.play(turn_animation)
		turn_time = $AnimationPlayer.get_animation(turn_animation).length
	await get_tree().create_timer(turn_time, false).timeout
	if state != "turn" || dead:
		$Sprite2D.flip_h = sign(move_dir.x) == 1
		return
	move_dir.x = -move_dir.x
	on_wall = false
	$Sprite2D.flip_h = sign(move_dir.x) == 1
	change_state("walk")

### SHAPES ###

func setup_shapes():
	var nodes := [$CollisionShape2D, $PhysicsLayerBody/CollisionShape2D, $Standable/CollisionShape2D]
	for set_name in SHAPE_SETS:
		for child in get_node(set_name).get_children():
			if child is CollisionShape2D:
				nodes.append(child)
	for n in nodes:
		_shape_bases[n] = [n.position, n.shape, mirror_shape(n.shape)]
	update_shapes(true)

func update_shapes(force := false):
	var shape_name := get_shape_name_for_animation($AnimationPlayer.assigned_animation)
	var flipped: bool = $Sprite2D.flip_h
	if !force && shape_name == _active_shape_name && flipped == _shapes_flipped: return
	_active_shape_name = shape_name
	_shapes_flipped = flipped
	for s in SHAPE_SETS:
		for child in get_node(s).get_children():
			if child is CollisionShape2D:
				var active: bool = child.name == shape_name
				child.set_deferred("disabled", !active)
				child.visible = active
	for n in _shape_bases:
		var base: Array = _shape_bases[n]
		n.position = Vector2(-base[0].x, base[0].y) if flipped else base[0]
		n.set_deferred("shape", base[2] if flipped else base[1])

func get_shape_name_for_animation(animation: String) -> String:
	if animation.begins_with("Turn"):
		return "TurnShape"
	if animation in ["Charge", "WallSlam"]:
		return "ChargeShape"
	return "NormalShape"

func mirror_shape(shape: Shape2D) -> Shape2D:
	if shape is ConvexPolygonShape2D:
		var mirrored := ConvexPolygonShape2D.new()
		var points := PackedVector2Array()
		for i in range(shape.points.size() - 1, -1, -1):
			points.append(Vector2(-shape.points[i].x, shape.points[i].y))
		mirrored.points = points
		return mirrored
	if shape is ConcavePolygonShape2D:
		var mirrored := ConcavePolygonShape2D.new()
		var segments := PackedVector2Array()
		for p in shape.segments:
			segments.append(Vector2(-p.x, p.y))
		mirrored.segments = segments
		return mirrored
	return shape

### STANDABLE POSE ###

func setup_standable_tracks():
	for anim_name in $AnimationPlayer.get_animation_list():
		var anim: Animation = $AnimationPlayer.get_animation(anim_name)
		var pos_idx := anim.find_track(NodePath("Standable:position"), Animation.TYPE_VALUE)
		var rot_idx := anim.find_track(NodePath("Standable:rotation"), Animation.TYPE_VALUE)
		if pos_idx == -1 && rot_idx == -1: continue
		_standable_tracks[anim_name] = [pos_idx, rot_idx]
		if pos_idx != -1: anim.track_set_enabled(pos_idx, false)
		if rot_idx != -1: anim.track_set_enabled(rot_idx, false)

func apply_standable_pose(delta := -1.0):
	var anim_name: String = $AnimationPlayer.assigned_animation
	if !_standable_tracks.has(anim_name): return
	var anim: Animation = $AnimationPlayer.get_animation(anim_name)
	var time: float = $AnimationPlayer.current_animation_position if $AnimationPlayer.is_playing() else anim.length
	var tracks: Array = _standable_tracks[anim_name]
	var flipped: bool = $Sprite2D.flip_h
	if tracks[0] != -1:
		var pos: Vector2 = anim.value_track_interpolate(tracks[0], time)
		var target := Vector2(-pos.x, pos.y) if flipped else pos
		$Standable.position = target if delta < 0.0 else $Standable.position.move_toward(target, standable_max_move_speed * delta)
	if tracks[1] != -1:
		var rot: float = anim.value_track_interpolate(tracks[1], time)
		var target := -rot if flipped else rot
		$Standable.rotation = target if delta < 0.0 else rotate_toward($Standable.rotation, target, deg_to_rad(standable_max_turn_speed) * delta)

### HORN ###

#the player reads damage_on_contact when touched and again after its iframes, without knowing which area touched it,
#so damage_on_contact switches to the horn's value while the player is in the horn
func update_contact_damage():
	var charging := state == "charge"
	var body_damage: int = charge_damage if charging else normal_damage
	var horn: int = horn_charge_damage if charging else horn_damage
	damage_on_contact = max(body_damage, horn) if !_horn_player_areas.is_empty() else body_damage

func _on_hitbox_horn_area_entered(area):
	if area.get_collision_layer_value(17): #playerhurt
		if !_horn_player_areas.has(area):
			_horn_player_areas.append(area)
		update_contact_damage()
		area.get_parent().enemy_entered(self)
	elif area.get_collision_layer_value(18) && hit_enemies_on_contact: #enemyhurt
		if area.get_parent() != self:
			var damage: int = horn_charge_damage if state == "charge" else horn_damage
			area.get_parent().hit(damage, Vector2(area.global_position - global_position).normalized(), $HitboxHorn)

func _on_hitbox_horn_area_exited(area):
	if area.get_collision_layer_value(17): #playerhurt
		_horn_player_areas.erase(area)
		update_contact_damage()
		area.get_parent().enemy_exited(self)

func _on_HitboxStomp_area_entered(area: Area2D) -> void:
	if area.global_position.y > global_position.y:
		var crush_rect: Rect2 = Rect2($HitboxStomp/NormalShape.global_position - $HitboxStomp/NormalShape.shape.size / 2.0, $HitboxStomp/NormalShape.shape.size)
		if area.get_collision_layer_value(17): #playerhurt
			if area.global_position.x > crush_rect.position.x \
				&& area.global_position.x <= crush_rect.end.x:
					area.get_parent().enemy_entered(self)
		elif area.get_collision_layer_value(18): #enemyhurt
			var enemy = area.get_parent()
			if !enemy.is_in_group("Golems"):
				if area.global_position.x > crush_rect.position.x \
					&& area.global_position.x <= crush_rect.end.x:
						enemy.hit(999, Vector2(area.global_position - global_position).normalized(), $HitboxStomp)
		elif area.get_collision_layer_value(9): #Breakable
			area.get_parent().on_break("cut")

func _on_HitboxStomp_area_exited(area: Area2D) -> void:
	if area.get_collision_layer_value(17): #playerhurt
		area.get_parent().enemy_exited(self)

func _on_WallslamTime_timeout() -> void:
	end_wallslam()

### HELPERS ###

func is_blocked(dir_x: float) -> bool:
	if on_floor && !has_floor_ahead(dir_x):
		return true
	var collision := move_and_collide(Vector2(sign(dir_x), 0.0), true)
	return collision != null && is_wall_normal(collision.get_normal())

const LEDGE_PROBE_OFFSET := 2.0
func has_floor_ahead(dir_x: float, probe_offset := LEDGE_PROBE_OFFSET) -> bool:
	var detector: RayCast2D = $FloorDetectorL if dir_x < 0 else $FloorDetectorR
	var from := detector.global_position + Vector2(sign(dir_x) * probe_offset, 0.0)
	var to := from + detector.target_position
	var base_drop := to.y - global_position.y
	var dist: float = abs(from.x - global_position.x)
	var max_slope_rise := dist * tan(floor_max_angle)
	from.y -= max_slope_rise
	to.y += max_slope_rise
	var query := PhysicsRayQueryParameters2D.create(from, to, detector.collision_mask, [get_rid(), $Standable.get_rid()])
	query.hit_from_inside = true
	var raycast_hit := get_world_2d().direct_space_state.intersect_ray(query)
	if raycast_hit.is_empty(): return false
	var normal: Vector2 = raycast_hit.normal
	if normal == Vector2.ZERO: return true #started inside ground, e.g. an uphill slope
	var depth: float = raycast_hit.position.y - global_position.y
	if depth <= base_drop: return true #ground within the normal step, or uphill
	if abs(normal.angle_to(Vector2.UP)) > floor_max_angle: return false
	return depth <= base_drop + dist * abs(normal.x / normal.y) + 0.5

func has_floor_both_sides() -> bool:
	return has_floor_ahead(-1.0, 0.0) && has_floor_ahead(1.0, 0.0)

func is_gap_bridgeable() -> bool:
	var ahead := Vector2(sign(move_dir.x) * (MAX_BRIDGE_GAP + 2.0), 0.0)
	var from := global_position + ahead + Vector2(0.0, -4.0)
	var to := global_position + ahead + Vector2(0.0, 2.0)
	var query := PhysicsRayQueryParameters2D.create(from, to, collision_mask, [get_rid(), $Standable.get_rid()])
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty(): return false
	return abs((hit.normal as Vector2).angle_to(Vector2.UP)) <= floor_max_angle

func move():
	move_and_slide()
	if on_floor:
		apply_floor_snap()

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
	apply_standable_pose(delta)
	if delta > 0.0:
		measured_velocity = (global_position - _last_position) / delta
		platform_velocity = ($Standable.global_position - _last_standable_position) / delta
	_last_position = global_position
	_last_standable_position = $Standable.global_position
	update_animation_speed()
	update_shapes()

const MIN_MOVE_ANIMATION_SPEED := 0.1

func update_animation_speed():
	var nominal_speed := 0.0
	match state:
		"walk": nominal_speed = walk_speed.x
		"charge": nominal_speed = charge_speed.x
	if nominal_speed <= 0.0:
		$AnimationPlayer.speed_scale = 1.0
		return
	var actual_speed: float = measured_velocity.length() if on_floor else abs(measured_velocity.x) #along the slope when grounded
	$AnimationPlayer.speed_scale = max(actual_speed / nominal_speed, MIN_MOVE_ANIMATION_SPEED) #never fully freezes, e.g. when pushing against something

func update_riders():
	var standable_shape: CollisionShape2D = $Standable/CollisionShape2D
	if !standable_shape.shape: return
	var local_rect := standable_shape.shape.get_rect()
	var standable_bottom := (standable_shape.global_transform * local_rect).end.y #lowest point, even when tilted
	_rider_query_shape.size = Vector2(local_rect.size.x - 2.0, 6.0)
	var query := PhysicsShapeQueryParameters2D.new()
	query.shape = _rider_query_shape
	query.transform = standable_shape.global_transform * Transform2D(0.0, Vector2(local_rect.get_center().x, local_rect.position.y - 2.0))
	query.collision_mask = collision_mask
	query.exclude = [get_rid(), $Standable.get_rid()]
	var current := []
	for h in get_world_2d().direct_space_state.intersect_shape(query, 16):
		var body = h.collider
		if body is PhysicsProp && !current.has(body) && body.global_position.y + PhysicsProp.SUPPORT_SIZE.y <= standable_bottom:
			current.append(body)

	var body_shape: CollisionShape2D = $CollisionShape2D
	var body_rect := (body_shape.global_transform * body_shape.shape.get_rect()).grow(-0.5)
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
		if on_floor:
			floor_normal = floor_collision.get_normal()
	else:
		on_floor = false

	if wall_collision:
		#if id == "golem_0":
			#print("A")
		on_wall = is_wall_normal(wall_collision.get_normal())
	else:
		#if id == "golem_0":
			#print("BB")
		on_wall = false

	if on_wall:
		move_velocity = Vector2.ZERO
	else:
		move_velocity = dir * fractional_speed

	var gravity_amount := gravity * delta

	bridging = state == "charge" && !on_floor && _was_supported && is_gap_bridgeable()
	_was_supported = on_floor || bridging

	if bridging:
		gravity_velocity = Vector2.ZERO
	elif !on_floor:
		if on_wall:
			var wall_normal = wall_collision.get_normal()
			gravity_velocity = (gravity_velocity + Vector2(0, gravity_amount)).slide(wall_normal)
		else:
			gravity_velocity.y += gravity_amount
	else:
		gravity_velocity = Vector2.ZERO
		var floor_normal_angle = floor_normal.angle()
		if (floor_normal_angle < -PI / 2.0 + floor_max_angle && floor_normal_angle > deg_to_rad(-80)) || \
			(floor_normal_angle > -PI / 2.0 - floor_max_angle && floor_normal_angle < deg_to_rad(-100)):
			var surface_speed := move_velocity.length()
			move_velocity = move_velocity.slide(floor_normal).normalized() * surface_speed

	out = move_velocity + gravity_velocity
	return out
