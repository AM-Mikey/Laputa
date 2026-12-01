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
#how fast the Standable may follow its animated pose. at 60fps: 2px and 2.5 degrees per frame, which keeps the
#walk bob intact and lifts the platform's ends under ~3px per frame (a 14 degree tilt takes about 6 frames)
@export var standable_max_move_speed := 120.0 #px/s
@export var standable_max_turn_speed := 150.0 #degrees/s

var on_floor := false
var bridging := false #charging over a small gap as if the floor continued
var _was_supported := false #on the floor or bridging last frame, so a fall can't turn into a bridge
const MAX_BRIDGE_GAP := 16.0 #one tile; a charge runs straight across gaps up to this wide
var floor_normal := Vector2.UP #from the last calc_velocity that found floor, used to follow slopes
var on_wall := false
var on_edge := false

var move_velocity := Vector2.ZERO
var gravity_velocity := Vector2.ZERO

var prop_crush_immune := true #falling breakblocks land on top instead of crushing
var platform_velocity := Vector2.ZERO #the Standable's real movement (golem + its animation), read by props riding it
var _last_standable_position := Vector2.ZERO
var measured_velocity := Vector2.ZERO #the golem's real movement, for animation speed
var _last_position := Vector2.ZERO
var _rider_query_shape := RectangleShape2D.new()
var _standable_tracks := {} #animation name -> [position track index, rotation track index] (-1 when missing)
var riders := [] #props resting on the Standable, excepted from the body's collision

#each of these holds a NormalShape, ChargeShape and TurnShape; only the one matching the animation is enabled
#the Standable is not here: it's one shape on an AnimatableBody2D, moved by the animations so riders are carried
const SHAPE_SETS := ["Hurtbox", "Hitbox", "HitboxHorn"]
var _shape_bases := {} #CollisionShape2D -> [base position, base shape, mirrored shape]
var _active_shape_name := ""
var _shapes_flipped := false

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
	$Sprite2D.flip_h = sign(move_dir.x) == 1 #face the starting direction (art faces left); shapes and Standable pose follow flip_h
	add_collision_exception_with($Standable)
	_last_position = global_position
	#sync_to_physics only tracks the body's local transform and snaps it back to the physics state each step,
	#so as a child of a moving actor it gets left behind. without it, the body follows the golem and its pose,
	#and physics still derives a velocity from each frame's movement, which riders inherit
	$Standable.sync_to_physics = false
	floor_constant_speed = true #gentle slopes that calc_velocity doesn't slide along keep full speed too
	floor_snap_length = 4.0 #stay on the ground when going from flat onto a downhill at charge speed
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
	move()


func enter_wallslam(_last_state):
	$AnimationPlayer.play("WallSlam")
	speed = Vector2(0, 0)
	gravity_velocity = Vector2.ZERO #the slam holds it in place, so a fall afterward starts from rest, not the pre-slam speed
	await get_tree().create_timer(wallslam_time, false, true).timeout
	if has_floor_both_sides():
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
	if has_floor_both_sides():
		change_state("walk")
		return
	velocity = calc_velocity(move_dir)
	move()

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

#the art faces left; flip_h means facing right (turn animations clear it, and their shapes are unflipped to match)
func update_shapes(force := false):
	var shape_name := get_shape_name_for_animation($AnimationPlayer.assigned_animation)
	var flipped: bool = $Sprite2D.flip_h
	if !force && shape_name == _active_shape_name && flipped == _shapes_flipped: return
	_active_shape_name = shape_name
	_shapes_flipped = flipped
	for set_name in SHAPE_SETS:
		for child in get_node(set_name).get_children():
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

#a horizontally mirrored copy (scene shapes are shared between golems, so never edit them in place)
func mirror_shape(shape: Shape2D) -> Shape2D:
	if shape is ConvexPolygonShape2D:
		var mirrored := ConvexPolygonShape2D.new()
		var points := PackedVector2Array()
		for i in range(shape.points.size() - 1, -1, -1): #reversed to keep the winding order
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
	return shape #rectangles, circles and capsules are symmetric about their own center

### STANDABLE POSE ###

#the art faces left and is flipped with flip_h, but the AnimationPlayer would write Standable:position/rotation
#unmirrored. so those tracks are disabled and evaluated here instead, mirrored to match the sprite
func setup_standable_tracks():
	for anim_name in $AnimationPlayer.get_animation_list():
		var anim: Animation = $AnimationPlayer.get_animation(anim_name)
		var pos_idx := anim.find_track(NodePath("Standable:position"), Animation.TYPE_VALUE)
		var rot_idx := anim.find_track(NodePath("Standable:rotation"), Animation.TYPE_VALUE)
		if pos_idx == -1 && rot_idx == -1: continue
		_standable_tracks[anim_name] = [pos_idx, rot_idx]
		#runtime only (resources aren't saved), and every golem shares these animations and uses this path
		if pos_idx != -1: anim.track_set_enabled(pos_idx, false)
		if rot_idx != -1: anim.track_set_enabled(rot_idx, false)

#the platform eases toward the animated pose instead of jumping to it, so a sudden change (e.g. the 14 degree tilt
#going from walk to charge) can't fling a standing player upward. delta < 0 snaps straight to the pose
func apply_standable_pose(delta := -1.0):
	var anim_name: String = $AnimationPlayer.assigned_animation
	if !_standable_tracks.has(anim_name): return
	var anim: Animation = $AnimationPlayer.get_animation(anim_name)
	var time: float = $AnimationPlayer.current_animation_position if $AnimationPlayer.is_playing() else anim.length #finished one-shots hold their last pose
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
	var base_drop := to.y - global_position.y #how far below the feet counts as floor on flat ground (16px)
	var dist: float = abs(from.x - global_position.x)
	#reach further both ways: up for uphill ground, down for a downhill that starts before the golem does.
	#the hit itself decides below whether that extra reach counts
	var max_slope_rise := dist * tan(floor_max_angle)
	from.y -= max_slope_rise
	to.y += max_slope_rise
	var query := PhysicsRayQueryParameters2D.create(from, to, detector.collision_mask, [get_rid(), $Standable.get_rid()])
	query.hit_from_inside = true
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty(): return false
	var normal: Vector2 = hit.normal
	if normal == Vector2.ZERO: return true #started inside ground, e.g. an uphill slope
	var depth: float = hit.position.y - global_position.y
	if depth <= base_drop: return true #ground within the normal step, or uphill
	#deeper ground only counts if it's a walkable slope that could have dropped that far over the probe's distance.
	#flat ground further down is still a ledge
	if abs(normal.angle_to(Vector2.UP)) > floor_max_angle: return false
	return depth <= base_drop + dist * abs(normal.x / normal.y) + 0.5

#floor under both edges of the body (not past them, so it still lands on a platform exactly its width)
func has_floor_both_sides() -> bool:
	return has_floor_ahead(-1.0, 0.0) && has_floor_ahead(1.0, 0.0)

#ground at the feet' height just past a one-tile gap ahead. the narrow foot loses the floor as soon as it's over
#the gap, so this checks the far side instead
func is_gap_bridgeable() -> bool:
	var ahead := Vector2(sign(move_dir.x) * (MAX_BRIDGE_GAP + 2.0), 0.0)
	var from := global_position + ahead + Vector2(0.0, -4.0)
	var to := global_position + ahead + Vector2(0.0, 2.0)
	var query := PhysicsRayQueryParameters2D.create(from, to, collision_mask, [get_rid(), $Standable.get_rid()])
	var hit := get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty(): return false
	return abs((hit.normal as Vector2).angle_to(Vector2.UP)) <= floor_max_angle

#move_and_slide, then pull down onto the floor. on_floor counts ground within ~1px as floor and stops gravity,
#and godot's own snap only applies after real contact, so without this the golem could hover up to a pixel up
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

#walk and charge play at the rate the golem is actually moving (slower in water, up slopes, when blocked)
func update_animation_speed():
	var nominal_speed := 0.0
	match state:
		"walk": nominal_speed = walk_speed.x
		"charge": nominal_speed = charge_speed.x
	if nominal_speed <= 0.0:
		$AnimationPlayer.speed_scale = 1.0
		return
	var actual_speed: float = measured_velocity.length() if on_floor else abs(measured_velocity.x) #along the slope when grounded
	$AnimationPlayer.speed_scale = actual_speed / nominal_speed

func update_riders():
	var standable_shape: CollisionShape2D = $Standable/CollisionShape2D
	if !standable_shape.shape: return
	var local_rect := standable_shape.shape.get_rect()
	var standable_bottom := (standable_shape.global_transform * local_rect).end.y #lowest point, even when tilted
	#a band a few px deep over the top, rotated with the platform, so riders still count while it bobs and tilts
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
	var body_rect := (body_shape.global_transform * body_shape.shape.get_rect()).grow(-0.5) #bounds of any shape type (now a capsule)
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
		on_wall = is_wall_normal(wall_collision.get_normal())
	else:
		on_wall = false

	if on_wall:
		move_velocity = Vector2.ZERO
	else:
		move_velocity = dir * fractional_speed

	var gravity_amount := gravity * delta

	#a charge only bridges when it was already grounded, so it can't catch itself mid-fall
	bridging = state == "charge" && !on_floor && _was_supported && is_gap_bridgeable()
	_was_supported = on_floor || bridging

	if bridging:
		gravity_velocity = Vector2.ZERO #hold height and keep full horizontal speed until the far side is under the feet
	elif !on_floor:
		if on_wall:
			var wall_normal = wall_collision.get_normal()
			gravity_velocity = (gravity_velocity + Vector2(0, gravity_amount)).slide(wall_normal)
		else:
			gravity_velocity.y += gravity_amount
	else:
		gravity_velocity = Vector2.ZERO #grounded; leftover fall speed would otherwise get slid along slopes
		var floor_normal_angle = floor_normal.angle()
		if (floor_normal_angle < -PI / 2.0 + floor_max_angle && floor_normal_angle > deg_to_rad(-80)) || \
			(floor_normal_angle > -PI / 2.0 - floor_max_angle && floor_normal_angle < deg_to_rad(-100)):
			#follow the slope at the full flat speed, uphill or down (slide alone would scale it by the slope's cosine)
			var surface_speed := move_velocity.length()
			move_velocity = move_velocity.slide(floor_normal).normalized() * surface_speed

	out = move_velocity + gravity_velocity
	return out
