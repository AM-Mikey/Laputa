@icon("res://assets/Icon/PlayerIcon.png")
extends CharacterBody2D
class_name Player

#const POPUP = preload("res://src/UI/PopupText.tscn")
const EXPLOSION = preload("res://src/Effect/Explosion.tscn")
const WATER_PIXEL_SNAP = preload("res://src/Utility/WaterPixelSnap.gd")
const DEATH_CAMERA = preload("res://src/UI/DeathScreen/DeathCamera.tscn")
const EXPERIENCE_GET = preload("res://src/Effect/ExperienceGet.tscn")
const HEART_GET = preload("res://src/Effect/HeartGet.tscn")
const HEART_GET_MAX = preload("res://src/Effect/HeartGetMax.tscn")
const AMMO_GET = preload("res://src/Effect/AmmoGet.tscn")
const PLAYER_DAMAGE_NUMBER = preload("res://src/Effect/PlayerDamageNumber.tscn")
const EXPERIENCE_NUMBER = preload("res://src/Effect/ExperienceNumber.tscn")
const HEART_NUMBER = preload("res://src/Effect/HeartNumber.tscn")

signal hp_updated(hp, max_hp, cause)
signal guns_updated(guns, cause, do_xp_flash)
signal xp_updated(xp, max_xp, level, max_level, do_xp_flash, cause)
signal money_updated(money)
signal invincibility_end()
signal end_move_to
signal killed


@export var hp: int = 16
@export var max_hp: int = 16
@export var money: int = 0
@export var iframe_time: float = 1.5
@export var controller_death_gradient: Gradient

#STATES

var invincible: bool = false
var disabled: bool = false
@export var die_from_falling: bool = true

#var is_on_conveyor = false
var enemies_touching: Array = []
var is_on_ssp: bool = false
var is_crouching: bool = false
var forbid_crouching: bool = false
var is_in_water: bool = false:
	set(val):
		is_in_water = val
		WATER_PIXEL_SNAP.set_active(self, val) #keeps the sprite crisp under the water distortion
var is_in_coyote: bool = false
var load_zones_inside: Array = []
var wind_areas_inside: Array = []
var dead: bool = false
var do_bubbles: bool = true
@export var controller_id: int = 0


var item_array: Array[Item]
var topic_array: Array[Topic] #known topics in the order they were learned; follows known_topics, change it with learn_topic()
var known_topics: Dictionary = {} #{topic_id: [paragraph_id, ...]} what the book knows about each topic, saved with player data
var read_conversations: Dictionary = {} #{level_name: {conversation_name: true}} conversations the player has finished, saved with player data
var inspect_target: Node = null
var experience_number: Node = null
var damage_number: Node = null
var heart_number: Node = null

var move_dir := Vector2.LEFT
var look_dir := Vector2i.LEFT
var direction_lock := Vector2i.ZERO
var shoot_dir := Vector2.LEFT


enum SoundProfile {NORMAL, UNDERWATER}
var sound_profile = SoundProfile.NORMAL:
	set(val):
		if val == sound_profile: return
		sound_profile = val
		am.underwater_attenuate(sound_profile == SoundProfile.UNDERWATER)


@onready var w = get_tree().get_root().get_node("World")
@onready var mm = get_node("MovementManager")
@onready var gm = get_node("GunManager")
@onready var guns = get_node("GunManager/Guns")
@onready var iframe_timer = %IframeTimer


func disable():
	disabled = true
	inp.can_act = false
	invincible = true
	mm.change_state("disabled")
	return

func enable():
	disabled = false
	inp.can_act = true
	invincible = false
	if mm.cached_state:
		#print("change state via player enable to cached state")
		mm.change_state(mm.cached_state.name.to_lower())
		return
	else:
		mm.change_state("run")
		return


### ACTIONS ###

func move_to(pos):
	mm.is_moving_to_target = true
	mm.move_target = pos
	mm.change_state("moveto")

func cancel_move_to():
	mm.is_moving_to_target = false
	mm.change_state("run")

func do_step(): #TODO: this is a failsafe, only works with run animations. for some reason it was playing twice on animation blend time
	if $Sprite2D.frame_coords.x == 1 or $Sprite2D.frame_coords.x == 7:
		am.play("pc_step")


func enemy_entered(enemy):
	enemies_touching.append(enemy)
	var damage = enemy.damage_on_contact
	var touching_distance = abs((global_position.x /16.0) - (enemy.global_position.x /16.0)) #this calculation returns a number between -1 and 1 based on how many tiles they are away
	var touching_dir = sign(global_position.x - enemy.global_position.x)
	var knockback_direction = Vector2((min(touching_distance, 1) * touching_dir), 0) #note this will always return the max direction for enemies of size greater than one tile.
	#print("kb: ", knockback_direction)
	hit(damage, knockback_direction, enemy.get_node("Hitbox"))


func enemy_exited(enemy):
	enemies_touching.erase(enemy)


func hit(damage, knockback_direction, _hitbox):
	if !disabled && !invincible:
		mm.knockback_direction = knockback_direction
		if damage > 0:
			hp -= damage
			am.play("pc_hurt")
			oup.vibrate_impulse(1)
			emit_signal("hp_updated", hp, max_hp, "take_damage")
			if experience_number != null: experience_number.queue_free()
			if heart_number != null: heart_number.queue_free()
			if damage_number == null: #no damage_number
				damage_number = PLAYER_DAMAGE_NUMBER.instantiate()
				damage_number.value = damage
				if hp <= 0:
					damage_number.position = global_position
					damage_number.position.y -= 18
					w.farthest_front.add_child(damage_number)
					die()
				else:
					damage_number.position.y -= 18
					add_child(damage_number)
					do_iframes()
			else: #already have a damage_number
				damage_number.value += damage
				damage_number.reset()
				do_iframes()
				if hp <= 0:
					damage_number.position = global_position
					damage_number.position.y -= 18
					damage_number.reparent(w.middle_front)
					die()


			var active_gun = guns.get_child(0)
			if active_gun != null:
				#print(roundi(1.5 * (damage / float(max_hp)) * active_gun.xp_loss_multiplier))
				active_gun.xp -= roundi(1.5 * (damage / float(max_hp)) * active_gun.xp_loss_multiplier) #NOTE: if we have an issue here put a cap to the loss to the bottom of the previous level (can't lose two levels then)

				if active_gun.level == 1:
					active_gun.xp = max(active_gun.xp, 0)
				if active_gun.xp < 0:
					$GunManager.level_down(false)
				emit_signal("guns_updated", guns.get_children(), "take_damage")

		if knockback_direction != Vector2.ZERO && !dead && mm.current_state != mm.states["minecart"]: #no kb while riding
			#print("Knockback in Dir: " + str(knockback_direction))
			mm.knockback_direction = knockback_direction
			mm.change_state("knockback")


func do_iframes(time := iframe_time):
	if dead: return
	invincible = true
	$EffectPlayer.play("FlashIframe")
	iframe_timer.start(max(time, iframe_timer.time_left))


func hit_again(): #TODO: prioritize this for all forms of damage, not just enemies
	var toughest_enemy
	var toughtest_damage = 0

	for e in enemies_touching:
		if e.damage_on_contact >= toughtest_damage:
			toughest_enemy = e
			toughtest_damage = e.damage_on_contact

	var knockback_direction = Vector2(sign(global_position.x - toughest_enemy.global_position.x), 0)
	hit(toughtest_damage, knockback_direction, toughest_enemy.get_node("Hitbox"))


func revive():
	if not dead or not mm.has_grounded_position:
		return false

	global_position = mm.last_grounded_position

	velocity = Vector2.ZERO
	move_dir = Vector2.ZERO
	mm.knockback_velocity = Vector2.ZERO


	# not sure if these are needed actually,
	# but these are sort of edge cases with collision that can occur
	# if the player dies while jumping or crouching
	mm.disable_collision_shapes([$JumpCollision, $CrouchingCollision])
	mm.enable_collision_shapes([$CollisionShape2D])


	# Show the player and their guns again
	show()
	guns.show()

	# Restore the flags
	hp = max_hp
	dead = false
	inp.can_act = true
	mm.change_state("run", false)
	do_iframes()

	return true



func die(via_kill_box = false):
	if !dead:
		# if mm.has_grounded_position:
		# 	print("Last grounded position: ", mm.last_grounded_position)
		inp.can_act = false
		dead = true
		mm.get_node("States/Death").die_via_kill_box = via_kill_box
		invincible = true

		$EffectPlayer.play("RESET")
		#$Sprite2D.modulate = Color.WHITE
		#$GunManager/Guns.modulate = Color.WHITE

		var dc = DEATH_CAMERA.instantiate()
		w.add_child(dc)
		killed.emit()

		var explosion = EXPLOSION.instantiate()
		explosion.position = global_position
		explosion.process_mode = Node.PROCESS_MODE_ALWAYS
		w.middle_front.add_child(explosion)
		if !via_kill_box:
			get_tree().paused = true
			await get_tree().create_timer(0.5).timeout
			get_tree().paused = false
		mm.change_state("death")
		am.play("pc_die")
		am.play_music("gameover")
		oup.fade_to_gradient(controller_death_gradient, 0.1)

		if f.hud():
			f.hud().free()



### SIGNALS ###

func _on_IframeTimer_timeout() -> void:
	if dead: return
	$EffectPlayer.stop()
	if mm.current_state == mm.states["fly"]: return
	invincible = false
	emit_signal("invincibility_end")
	if !enemies_touching.is_empty():
		hit_again()


func _on_ItemDetector_area_entered(area):
	if disabled: return

	if area.get_collision_layer_value(11): #pickup
		var pickup = area.get_parent()
		oup.vibrate_impulse(0.1)


		if pickup.is_in_group("HeartPickups"):
			var hp_before = hp
			hp += pickup.value
			hp = min(hp, max_hp)
			am.play("get_hp")
			var heart_get = HEART_GET.instantiate()
			heart_get.position = pickup.global_position

			if hp - hp_before > 0: #health gained
				if damage_number != null: damage_number.queue_free()
				if experience_number != null: experience_number.queue_free()
				if heart_number == null:
					heart_number = HEART_NUMBER.instantiate()
					heart_number.value = hp - hp_before
					heart_number.position.y -= 18
					add_child(heart_number)
				else:
					heart_number.value += hp - hp_before
					heart_number.reset()

			w.farthest_front.add_child(heart_get)
			emit_signal("hp_updated", hp, max_hp, "hp_pickup")
			pickup.queue_free()


		elif pickup.is_in_group("HealthUpgradeCrystalPickups"):
			max_hp += pickup.value
			hp = max_hp
			am.play_interrupt("get_health_upgrade")
			var heart_get_max = HEART_GET_MAX.instantiate()
			heart_get_max.position = pickup.global_position
			w.farthest_front.add_child(heart_get_max)
			emit_signal("hp_updated", hp, max_hp, "hp_upgrade")
			pickup.exit()


		elif pickup.is_in_group("ExperiencePickups"):
			var active_gun = guns.get_child(0)
			money += pickup.value
			active_gun.xp += pickup.value
			active_gun.lifetime_xp += pickup.value
			if active_gun.xp >= active_gun.max_xp:
				if active_gun.level == active_gun.max_unlocked_level:
					active_gun.xp = active_gun.max_xp
					#TODO: Flash MAX on HUD
				else:
					$GunManager.level_up(false)
			am.play("get_xp")
			var experience_get = EXPERIENCE_GET.instantiate()
			experience_get.position = pickup.global_position
			w.farthest_front.add_child(experience_get)

			if damage_number != null: damage_number.queue_free()
			if heart_number != null: heart_number.queue_free()
			if experience_number == null:
				experience_number = EXPERIENCE_NUMBER.instantiate()
				experience_number.value = pickup.value
				experience_number.position.y -= 18
				add_child(experience_number)
			else:
				experience_number.value += pickup.value
				experience_number.reset()

			emit_signal("money_updated", money)
			emit_signal("guns_updated", guns.get_children(), "xp", true)
			pickup.queue_free()


		elif pickup.is_in_group("AmmoPickups"):
			for g in guns.get_children():
				if g.max_ammo != 0:
					g.ammo += int(g.max_ammo * pickup.value) #percent of max ammo
					g.ammo = min(g.ammo, g.max_ammo)
			am.play("get_ammo")
			var ammo_get = AMMO_GET.instantiate()
			ammo_get.position = pickup.global_position
			w.farthest_front.add_child(ammo_get)
			emit_signal("guns_updated", guns.get_children(), "get_ammo")
			pickup.queue_free()


func _on_Ear_area_entered(_area):
	sound_profile = SoundProfile.UNDERWATER

func _on_Ear_area_exited(area):
	for a in $Ear.get_overlapping_areas():
		if a != area && a.is_inside_tree():
			return
	sound_profile = SoundProfile.NORMAL



### MISC

func setup_hud():
	emit_signal("hp_updated", hp, max_hp, "set_up")
	emit_signal("guns_updated", guns.get_children(), "set_up")
	emit_signal("money_updated", money)

#Entries are topic ids ("topic", "Topic" works too), optionally with a paragraph: "topic:paragraph"
func setup_topics(topic_string_array):
	for t in topic_string_array:
		var parts = t.split(":")
		learn_topic(parts[0], parts[1] if parts.size() > 1 else "basic")


func learn_topic(topic_id: String, paragraph := "basic") -> bool:
	topic_id = topic_id.strip_edges().to_snake_case()
	var topic = Topic.load_by_id(topic_id)
	if topic == null:
		return false
	if paragraph != "basic" and !topic.has_paragraph(paragraph):
		printerr("ERROR: topic %s has no paragraph %s, teaching only basic" % [topic_id, paragraph])
		paragraph = "basic"
	var is_new = false
	if !known_topics.has(topic_id):
		known_topics[topic_id] = []
		topic_array.append(topic)
		is_new = true
	for p in ["basic", paragraph]:
		if !known_topics[topic_id].has(p):
			known_topics[topic_id].append(p)
			is_new = true
	return is_new

func knows_topic(topic_id: String) -> bool:
	return known_topics.has(topic_id.to_snake_case())

func get_known_topic(topic_id: String) -> Topic:
	topic_id = topic_id.to_snake_case()
	for t in topic_array:
		if t.get_id() == topic_id:
			return t
	return null

func get_known_paragraphs(topic_id: String) -> Array:
	return known_topics.get(topic_id.to_snake_case(), [])

func set_known_topics(saved: Dictionary):
	known_topics = {}
	topic_array.clear()
	for topic_id in saved:
		var topic = Topic.load_by_id(topic_id)
		if topic == null:
			continue
		known_topics[topic_id] = Array(saved[topic_id]).duplicate()
		topic_array.append(topic)

func mark_conversation_read(level_name: String, conversation_name: String):
	if !read_conversations.has(level_name):
		read_conversations[level_name] = {}
	read_conversations[level_name][conversation_name] = true

func has_read_conversation(level_name: String, conversation_name: String) -> bool:
	return read_conversations.has(level_name) and read_conversations[level_name].has(conversation_name)

func setup_items(item_string_array):
	for i in item_string_array:
		var item = load("res://src/Item/%s.tres" % i)
		item_array.append(item)
