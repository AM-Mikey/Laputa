extends Bullet

var initial_velocity
var cool_speed_percent := 0.25
var free_speed := 8.0
var bounciness := 0.6
var air_cof := 0.10
var cool_time := 0.5
var free_time := 3.0
var cool := false

func setup():
	break_method = "cut"
	velocity = get_initial_velocity()
	initial_velocity = velocity
	$FreeTimer.start(free_time)
	$CoolTimer.start(cool_time)

func _on_physics_process(delta):
	velocity.x = lerp(velocity.x, 0.0, air_cof)
	velocity.y += gravity * delta
	if velocity.y < 0.0: #going up
		velocity.y = lerp(velocity.y, 0.0, air_cof)

	if velocity.length() < initial_velocity.length() * cool_speed_percent:
		cool_down()

	var collision = move_and_collide(velocity * delta)
	if collision:
		var collider = collision.get_collider()
		#spawned touching a breakable: the solid body is hit before the BreakArea overlap registers, so break it here
		if !cool && collider is not TileMapLayer && collider.is_in_group("BreakBlocks") && !collider.broken:
			collider.on_break(break_method)
			queue_free()
			return
		elif !cool && collider is not TileMapLayer && collider.get_collision_layer_value(6):
			if armor_check(collider):
				do_fizzle("armor")
		else:
			if velocity.length() > free_speed:
				velocity *= bounciness
				velocity = velocity.bounce(collision.get_normal())
				am.play("bullet_birdshot_bounce", self)
			else:
				velocity = Vector2.ZERO
				queue_free()
		cool_down()


func cool_down():
	if cool: return
	cool = true
	$PlayerCollisionDetector.set_deferred("monitoring", false)
	$PlayerCollisionDetector.set_deferred("monitorable", false)
	$AnimationPlayer.play("Cool")

### GETTERS ###

func get_initial_velocity() -> Vector2:
	var out = velocity
	direction = get_direction_from_spread_degrees()
	out.x = speed * direction.x
	out.y = speed * direction.y
	out += f.pc().get_real_velocity() #this fixes bullets traveling less because we're moving forward
	#if pc_on_floor and pc_held_down:  #look down on ground
		#out.y -= 50
	#elif pc_held_down: #look down midair
		#pass
	#else:
	out.y -= 50 #give us some ups to start with
	return out

func get_direction_from_spread_degrees() -> Vector2:
	var out = direction
	rng.randomize()
	var half_spread = spread_degrees / 2.0
	var angular_distance = randf_range(half_spread * -1, half_spread)
	out = out.rotated(deg_to_rad(angular_distance))

	##for regular equal spread use this
	#var out = direction
	#var half_spread = spread_degrees / 2.0
	#out = direction.rotated(deg_to_rad(half_spread * -1.0))
	#var bullet_angular_separation = spread_degrees / bullets_in_volley
	#var angular_distance = index * bullet_angular_separation
	#out = out.rotated(deg_to_rad(angular_distance))
	return out

### SIGNALS ###

func _on_CollisionDetector_body_entered(body):
	if cool || is_riders_cart(body): return
	if !body is TileMapLayer:
		if body.get_collision_layer_value(9): #breakable
			on_break(break_method)
		elif body.get_collision_layer_value(6): #armor
			if armor_check(body):
				do_fizzle("armor")


func _on_CollisionDetector_area_entered(area):
	if cool: return

	var main = area.get_parent()
	if area.get_collision_layer_value(18): #enemyhurt
		if blocked_by_armor_on_path() || main.dead: return
		var blood_dir = get_blood_dir(area.get_parent())
		main.hit(damage, blood_dir, $PlayerCollisionDetector, blood_dir, knockback_strength)
		queue_free()
	elif area.get_collision_layer_value(9): #breakable
		var is_breakable_enemy_bullet = area.get_collision_layer_value(14) || (main is CollisionObject2D && main.get_collision_layer_value(14))
		if (is_breakable_enemy_bullet && main.is_queued_for_deletion()) || (!is_breakable_enemy_bullet && main.broken): return
		area.get_parent().on_break(break_method)
		#on_break(break_method) produced two fizzle particles so instead do:
		queue_free()
	elif area.get_collision_layer_value(6): #armor
		do_fizzle("armor")


func _on_FreeTimer_timeout() -> void:
	queue_free()

func _on_CoolTimer_timeout() -> void:
	cool_down()
