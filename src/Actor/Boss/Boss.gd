@icon("res://assets/Icon/BossIcon.png")
extends Actor
class_name Boss

const AMMO = preload("res://src/Actor/Pickup/Ammo.tscn")
const BLOOD = preload("res://src/Effect/EnemyBloodEffect.tscn")
const EXPERIENCE = preload("res://src/Actor/Pickup/Experience.tscn")
const EXPLOSION = preload("res://src/Effect/Explosion.tscn")
const HEART = preload("res://src/Actor/Pickup/Heart.tscn")
const STATE_LABEL = preload("res://src/Utility/StateLabel.tscn")
const BOSS_HEALTH_BAR = preload("res://src/UI/BossHealthBar.tscn")
const FIZZLE_ARMOR = preload("res://src/Effect/BulletFizzleArmor.tscn")

#signal setup_ui(display_name, hp, max_hp)
#signal health_updated(hp)

@export var disabled = false
var protected = false

var hp: int:
	set(val):
		var old_val = hp
		hp = val
		if old_val != hp:
			hp_changed.emit()
var max_hp: int
var damage_on_contact: int
var enemy_damage_on_contact: int
var hit_enemies_on_contact := false
var invincible: = false
var self_knockback := false
var knockback_velocity := Vector2.ZERO
var hurt_sound = "enemy_hurt"
var die_sound = "enemy_die"
var damage_number = null

var reward := 1
var heart_chance := 1
var experience_chance := 3
var ammo_chance := 1

var hp_bar

signal hp_changed
signal killed
signal anim_death_finished
signal end_move_to

@export var debug := false
@export var id: String
@export var display_name: String

@onready var pc = f.pc()
@onready var sm: StateMachine = $StateMachine

func _ready(): #Reminder: no function called can use await
	home = global_position
	if disabled: return
	safe_margin = 0.001
	hp_bar = BOSS_HEALTH_BAR.instantiate()
	w.ui.add_child(hp_bar)
	if pc && !pc.killed.is_connected(_on_player_killed):
		pc.killed.connect(_on_player_killed)
	setup()
	hp_bar.boss = self

func setup():
	w.emit_signal("finished_spawn_entities_step")

func disable():
	disabled = true

func enable():
	disabled = false

func move_to(global_pos: Vector2, s: float = speed.length()) -> void:
	sm.get_node("MoveTo").target_position = global_pos
	sm.get_node("MoveTo").move_speed = s
	sm.change_state("move_to")

func start_ai():
	pass

func _physics_process(delta):
	if disabled or dead: return
	_on_physics_process(delta)
	if self_knockback && knockback_velocity != Vector2.ZERO:
		_do_self_knockback()
	apply_wind()

func _on_physics_process(_delta): #for child
	pass

## WIP: Unknown if this is necessary but just in case for later
func _do_self_knockback():
	#print(knockback_velocity)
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


### DAMAGE/DEATH ###

func hit(damage, blood_direction, hitbox, knockback_direction = Vector2.ZERO, knockback_strength = 0):
	if invincible:
		var fizzle = FIZZLE_ARMOR.instantiate()
		var hitbox_owner = hitbox.owner
		if hitbox_owner.has_node("End"):
			fizzle.global_position = hitbox_owner.get_node("End").global_position
		else:
			fizzle.global_position = hitbox.global_position
		w.player_front.add_child(fizzle)
		return
	_on_hit(damage, blood_direction, hitbox)
	hp -= damage
	var blood = BLOOD.instantiate()
	w.middle_front.add_child(blood)
	blood.global_position = $Sprite2D.global_position #more accurate for visual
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
	# Get an enabled col shape from the enemy, return the first collision shape if none found.
	var col_shapes: Array = get_children().filter(func (ele): return ele is CollisionShape2D or ele is CollisionPolygon2D)
	var enabled_col_shapes = col_shapes.filter(func (ele): return ele.disabled == false)
	var good_collision_shape = enabled_col_shapes.front() if !enabled_col_shapes.is_empty() else col_shapes.front()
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


### DEATH ###

func die(quietly = false):
	if dead: return
	dead = true
	killed.emit()

	if (f.pc()):
		f.pc().enemies_touching.erase(self)
	if !quietly:
		am.play(die_sound, self)
		await do_death_animation()
		print("Finish dying")
		anim_death_finished.emit()


## Boss death animation. Override this to customize their behaviour
func do_death_animation():
	#Spawn Smoke
	process_mode = ProcessMode.PROCESS_MODE_DISABLED
	var smoke_scene = preload("res://src/Effect/GunSmoke.tscn")
	var explosion_scene = preload("res://src/Effect/GrenadeExplosion.tscn")
	for i in range(0, 25):
		am.play("enemy_die", null, null)
		for j in range(0, 1 + randi() % 3):
			var smoke = smoke_scene.instantiate()
			smoke.global_position = global_position + Vector2(20.0 * randf_range(-1.0, 1.0), 10.0 * randf_range(-1.0, 1.0))
			w.player_front.add_child(smoke)
		await get_tree().create_timer(0.1).timeout
		if i in [23, 24, 25]:
			var explosion = explosion_scene.instantiate()
			explosion.size = "Large"
			explosion.global_position = global_position
			w.player_front.add_child(explosion)
			visible = false
			am.play("boss_die")
	await get_tree().create_timer(1.0).timeout
	queue_free()

func do_drop():
	if reward == 0: return

	var heart = HEART.instantiate()
	var ammo = AMMO.instantiate()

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
		heart.position = global_position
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
			experience.position = global_position
			w.player_back.call_deferred("add_child", experience)

	else: #drop ammo
		ammo.position = global_position
		match reward:
			1,2: ammo.value = 0.2
			3,4,5,6,7,8,9,10: ammo.value = 0.5
		w.player_back.call_deferred("add_child", ammo)



### SIGNALS ###
func _on_player_killed():
	pass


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
