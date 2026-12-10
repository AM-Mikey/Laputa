@icon("res://assets/Icon/EnemyIcon.png")
extends Actor
class_name Enemy

const AMMO = preload("res://src/Actor/Pickup/Ammo.tscn")
const BLOOD = preload("res://src/Effect/EnemyBloodEffect.tscn")
const EXPERIENCE = preload("res://src/Actor/Pickup/Experience.tscn")
const EXPLOSION = preload("res://src/Effect/Explosion.tscn")
const HEART = preload("res://src/Actor/Pickup/Heart.tscn")
const STATE_LABEL = preload("res://src/Utility/StateLabel.tscn")

const DROP_GROUND_CLEARANCE := 8.0
const DROP_GROUND_MASK := (1 << 3) | (1 << 9) | (1 << 19) #world, ssp, nodropssp: what pickups collide with

var state: String

var disabled = false
var protected = false

var hp: int:
	set(val):
		var old_val = hp
		hp = val
		if old_val != hp:
			hp_changed.emit()
var damage_on_contact: int
var enemy_damage_on_contact: int
var hit_enemies_on_contact := false
var self_knockback := false
var knockback_velocity := Vector2.ZERO
var hurt_sound = "enemy_hurt"
var die_sound = "enemy_die"
var damage_number = null

var reward := 1
var heart_chance := 1
var experience_chance := 3
var ammo_chance := 1

signal hp_changed
signal killed
signal anim_death_finished

@export var debug := false
@export var id: String

@onready var pc = f.pc()



func _ready():
	home = global_position
	if disabled: return
	var state_label = STATE_LABEL.instantiate()
	add_child(state_label)
	state_label.visible = debug
	setup()

func setup(): #EVERY ENEMY MUST HAVE
	pass #to be determined in enemy script.

func disable():
	disabled = true

func enable():
	disabled = false

func _physics_process(delta):
	if disabled or dead: return
	if state != "":
		do_state(delta)
	if has_node("StateLabel"):
		get_node("StateLabel").text = state
	_on_physics_process(delta)
	if self_knockback && knockback_velocity != Vector2.ZERO:
		_do_self_knockback()
	apply_wind()


func _on_physics_process(_delta): #for child
	pass

func _do_self_knockback():
	print(knockback_velocity)
	if knockback_velocity.y != 0:
		velocity.y += knockback_velocity.y #set velocity y to this ONCE
		knockback_velocity.y = 0

	velocity.x += knockback_velocity.x
	knockback_velocity.x *= 0.5 #next frame it falls off
	if abs(knockback_velocity.x) < 1:
		knockback_velocity.x = 0

func calc_velocity(move_dir, do_gravity = true, do_acceleration = true, do_friction = true) -> Vector2:
	var out: = velocity
	var fractional_speed = speed
	var delta: = get_physics_process_delta_time()
	if is_in_water:
		fractional_speed = speed * Vector2(0.666, 0.666)
	#X
	if do_acceleration:
		if move_dir.x != 0:
			out.x = min(abs(out.x) + acceleration, fractional_speed.x)
			out.x *= move_dir.x
		elif do_friction:
			if is_on_floor():
				out.x = lerp(out.x, 0.0, ground_cof)
			else:
				out.x = lerp(out.x, 0.0, air_cof)
	else: #no acceleration
		out.x = fractional_speed.x * move_dir.x

	#Y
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


### STATES ###

func do_state(delta):
	if disabled: return
	var do_method = "do_" + state
	if has_method(do_method):
		call(do_method, delta)
	#else: printerr("ERROR: Enemy: " + name + " is missing state method with name: " + do_method)

func change_state(new):
	if disabled: return
	var last_state = state
	var next_state = new
	if has_node("StateTimer"): #this prevents previous states using the same timer from triggering things
		get_node("StateTimer").stop()
	var exit_method = "exit_" + state
	if has_method(exit_method):
		call(exit_method, next_state)
	state = new
	var enter_method = "enter_" + state
	if has_method(enter_method):
		call(enter_method, last_state)



### DAMAGE/DEATH ###

func hit(damage, blood_direction, hitbox, knockback_direction = Vector2.ZERO, knockback_strength = 0):
	_on_hit(damage, blood_direction, hitbox)
	hp -= damage
	var blood = BLOOD.instantiate()
	w.middle_front.add_child(blood)
	blood.global_position = $Sprite2D.global_position #more accurate for visual
	blood.reset_physics_interpolation()
	blood.direction = blood_direction

	if knockback_direction != Vector2.ZERO && self_knockback:
		knockback_velocity = Vector2(knockback_direction.x * knockback_strength, -1 * knockback_strength) #up and to one side

	set_damagenum(damage)

	if hp <= 0:
		die()
	else:
		am.play(hurt_sound, self)

func _on_hit(_damage, _blood_direction, _hitbox): #inhereted for enemies to do something on hit
	pass


### DAMAGE NUMBER ###

func set_damagenum(damage):
	var good_collision_shape = get_active_collision_shape()
	var y_offset = good_collision_shape.shape.get_rect().position.y - (good_collision_shape.shape.get_rect().size.y / 2.0) #Warning! this assumes that the rect2 is always centered

	if damage_number == null:
		damage_number = DAMAGE_NUMBER.instantiate()
		damage_number.value = damage
		damage_number.position = global_position
		damage_number.position.y += y_offset
		w.farthest_front.add_child(damage_number)
	else: #add time and add values
		damage_number.value += damage
		damage_number.reset()


### COLLISION SHAPE ###

## The enemy's main collision shape: the first enabled CollisionShape2D/CollisionPolygon2D that is a direct child,
## or the first one if they're all disabled (e.g. mid corner-turn). Null if the enemy has none.
func get_active_collision_shape() -> Node2D:
	var first: Node2D = null
	for c in get_children():
		if !(c is CollisionShape2D or c is CollisionPolygon2D): continue
		if first == null: first = c
		if !c.disabled: return c
	return first

## Global center of the active collision shape, so things can spawn from the middle of the body instead of its origin
## (usually the feet). Follows the shape's offset and rotation. Falls back to global_position.
func get_center() -> Vector2:
	var shape_node := get_active_collision_shape()
	if shape_node is CollisionShape2D and shape_node.shape:
		return shape_node.global_transform * shape_node.shape.get_rect().get_center()
	if shape_node is CollisionPolygon2D and shape_node.polygon.size() > 0:
		var bounds := Rect2(shape_node.polygon[0], Vector2.ZERO)
		for point in shape_node.polygon:
			bounds = bounds.expand(point)
		return shape_node.global_transform * bounds.get_center()
	return global_position

## Where death drops spawn: the body's center, raised if needed so it's at least DROP_GROUND_CLEARANCE above the ground
## right under it. A pickup that starts inside a semisolid platform would fall straight through it.
func get_drop_position() -> Vector2:
	var pos := get_center()
	var space := get_world_2d().direct_space_state
	#a ray can't see a shape it starts inside, so first climb out of any ground the point is in (up to 2 tiles)
	var point := PhysicsPointQueryParameters2D.new()
	point.collision_mask = DROP_GROUND_MASK
	for i in 32:
		point.position = pos
		if space.intersect_point(point, 1).is_empty(): break
		pos.y -= 1.0
	var query := PhysicsRayQueryParameters2D.create(pos, pos + Vector2(0, DROP_GROUND_CLEARANCE), DROP_GROUND_MASK)
	var hit := space.intersect_ray(query)
	if !hit.is_empty():
		pos.y = hit.position.y - DROP_GROUND_CLEARANCE
	return pos


### DEATH ###

func die(quietly = false):
	if dead: return
	dead = true
	killed.emit()

	if (f.pc()):
		f.pc().enemies_touching.erase(self)
	if !quietly:
		am.play(die_sound, self)
		do_death_routine()
		do_death_drop()
		var explosion = EXPLOSION.instantiate()
		explosion.position = $Sprite2D.global_position #more accurate for visual
		w.middle_front.add_child(explosion)
		anim_death_finished.emit()
	queue_free()

func do_death_routine(): #shadow this for individual enemies ##note this doesnt wait for the function to finish, so anything that requires await will be cut short
	pass

func do_death_drop():
	if reward == 0: return
	var drop_position := get_drop_position()

	#ammo chance
	var player_needs_ammo = false
	if f.pc():
		for g in f.pc().get_node("GunManager/Guns").get_children():
			if g.ammo < g.max_ammo:
				player_needs_ammo = true
	if not player_needs_ammo: #doing it like this allows the xp_chance to stay the same
		heart_chance += ammo_chance
		ammo_chance = 0



	var total_chance = heart_chance + experience_chance + ammo_chance
	rng.randomize()
	var drop = rng.randf_range(0, total_chance)

	if drop <= heart_chance: # drop hp
		var heart = HEART.instantiate()
		heart.position = drop_position
		match reward:
			1,2: heart.value = 2
			3,4,5: heart.value = 4
			6,7,8,9,10 : heart.value = 8
		w.player_back.call_deferred("add_child", heart)

	elif drop > heart_chance and drop <= heart_chance + experience_chance: #drop xp
		var values = [1]

		match reward:
			1: pass
			2: values = [1,1]
			3: values = [1,1,1]
			4: values = [1,1,1,1]
			5: values = [5]
			6: values = [5,1]
			7: values = [5,1,1]
			8: values = [5,1,1,1]
			9: values = [5,1,1,1,1]
			10: values = [10]

		for v in values:
			var experience = EXPERIENCE.instantiate()
			experience.value = v
			experience.position = drop_position
			w.player_back.call_deferred("add_child", experience)

	else: #drop ammo
		var ammo = AMMO.instantiate()
		ammo.position = drop_position
		match reward:
			1,2: ammo.value = 0.2
			3,4,5,6,7,8,9,10: ammo.value = 0.5
		w.player_back.call_deferred("add_child", ammo)



### SIGNALS ###

func _on_hitbox_area_entered(area):
	if area.get_collision_layer_value(17): #playerhurt
		area.get_parent().enemy_entered(self)
	elif area.get_collision_layer_value(18) and hit_enemies_on_contact == true: #do they need iframes?
		if area.get_parent() != self:
			var enemy_damage = damage_on_contact
			if enemy_damage_on_contact:
				enemy_damage = enemy_damage_on_contact
			area.get_parent().hit(enemy_damage, Vector2(area.global_position - global_position).normalized(), $Hitbox)

func _on_hitbox_area_exited(area):
	if area.get_collision_layer_value(17): #playerhurt
		area.get_parent().enemy_exited(self)
	#elif area.get_collision_layer(18) and hit_enemies_on_contact == true:
