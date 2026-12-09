extends Boss

const ICON = preload("res://assets/Icon/BossIcon.png")
const FLARE_BULLET = preload("res://src/Bullet/Enemy/Flare.tscn")
const SPARK = preload("res://src/Bullet/Enemy/Spark.tscn")
const SMOKE = preload("res://src/Effect/GunSmoke.tscn")
const MALFUNCTION_SPARK = preload("res://src/Effect/BulletFizzleDistance.tscn")
const RUSH = preload("res://src/Effect/LandParticle.tscn")


@onready var ap = $AnimationPlayer

@export var gun_nozzle_position: Vector2 = Vector2(14, -18):
	set(val):
		gun_nozzle_position = val
		update_animation()
var reload_sound = null


var fly_speed: = Vector2(60.0, 60.0)
var take_off_speed: = 200.0
var ground_rush_speed := 300.0
var look_dir: = Vector2.LEFT:
	set(val):
		look_dir = val
		update_animation()
var move_dir: = Vector2.LEFT
var player_in_close_range := false

signal change_to_phase_2
var phase_2_threshold: float = 30.0
var phase_2_active := false

var reloading: = false

func setup():
	display_name = "Artorias the Abysswalker" #todo: figure out name
	hp = 80
	max_hp = 80
	w.emit_signal("finished_spawn_entities_step")

func start_ai():
	sm.change_state("ground")

func keep_grounded(delta):
	velocity.x = 0.0
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y += gravity * delta
	move_and_slide()

func _on_hit(damage, _blood_direction, _hitbox):
	var remaining_hp = hp - damage
	if not phase_2_active and hp > phase_2_threshold and remaining_hp > 0 and remaining_hp <= phase_2_threshold:
		phase_2_active = true
		sm.change_state("trans_to_phase_2")

func do_death_animation():
	#Spawn Smoke
	$PropellerLoop.stop()
	$PropellerRevLoop.stop()
	sm.change_state("cutscene")
	ap.stop()
	ap.play("fly")
	process_mode = ProcessMode.PROCESS_MODE_DISABLED
	for i in range(0, 25):
		var sound = am.play("enemy_die", null, null)
		for j in range(0, 1 + randi() % 3):
			create_vfx("smoke", global_position + Vector2(20.0 * randf_range(-1.0, 1.0), 10.0 * randf_range(-1.0, 1.0)))
		await get_tree().create_timer(0.1).timeout
		if i in [23, 24, 25]:
			var offset = Vector2(randf_range(-18.0, 18.0), randf_range(-30.0, -4.0))
			create_vfx("explosion", global_position + offset)
			if sound:
				sound.volume_db = 5.0

	process_mode = ProcessMode.PROCESS_MODE_INHERIT



### UTILITY ###
func face_player():
	if pc == null:
		return
	var direction = sign(pc.global_position.x - global_position.x)
	if direction != 0.0:
		look_dir = Vector2(direction, 0.0)

func get_arena_rect() -> Rect2:
	return w.current_level.get_node("LevelLimiter").get_level_rect()

func get_opposite_arena_side() -> float:
	var arena_rect = get_arena_rect()
	var margin = 24.0
	if global_position.x < arena_rect.get_center().x:
		return arena_rect.end.x - margin
	return arena_rect.position.x + margin

func get_hover_height() -> float:
	var arena_rect = get_arena_rect()
	return arena_rect.position.y + arena_rect.size.y * 0.6

func fire(dir, prox_detect: = false):
	var flare_shot = FLARE_BULLET.instantiate()
	flare_shot.direction = dir
	flare_shot.global_position = $Hotspot/GunNozzle.global_position
	flare_shot.proximity_detection = prox_detect
	am.play("boss_treasure_hunter_flare_shot", self, null, 2.0)
	w.player_front.add_child(flare_shot)

func reload(anim_speed_scale := 1.0):
	ap.play("reload", -1.0, anim_speed_scale)
	if reload_sound:
		reload_sound.queue_free()
		reload_sound = null
	reload_sound = am.play("boss_treasure_hunter_flare_reload", self, null, 5.0)
	reload_sound.pitch_scale = 1.2
	reload_sound.finished.connect(set.bind("reload_sound", null))
	reload_sound.tree_exiting.connect(set.bind("reload_sound", null))


func fire_spark(force: Vector2):
	var spark = SPARK.instantiate()
	spark.velocity = force
	spark.direction = force.normalized()
	spark.global_position = $Hotspot/PropellerTop.global_position
	w.player_front.add_child(spark)

func create_vfx(effect_name: String, pos: Vector2):
	match effect_name:
		"explosion":
			var explosion = EXPLOSION.instantiate()
			explosion.global_position = pos
			var explode_sound = am.play("explode", self, null, 5.0)
			if explode_sound:
				explode_sound.max_distance = 2000.0
			w.middle_front.add_child(explosion)
		"smoke":
			var smoke = SMOKE.instantiate()
			smoke.global_position = pos
			w.middle_front.add_child(smoke)
		"malfunction_spark":
			var malfunction_spark = MALFUNCTION_SPARK.instantiate()
			malfunction_spark.global_position = pos
			w.middle_front.add_child(malfunction_spark)
		"rush":
			var rush = RUSH.instantiate()
			rush.global_position = global_position
			rush.rotation = PI / 2.0 if look_dir.x >= 0.0 else -PI / 2.0
			rush.scale = Vector2.ONE * 3.0
			var tween = rush.create_tween()
			tween.tween_property(rush, "scale", Vector2.ONE * 8.0, 0.2)
			tween.tween_property(rush, "global_position", global_position - look_dir * 5.0, 0.2)
			w.middle_front.add_child(rush)

func play_sound_2d(sfx_name: String, volume = 0.0, pitch := 1.0, pitch_spread: = 0.0):
	var sound = am.play(sfx_name, self)
	if sound:
		sound.volume_db = volume
		sound.pitch_scale = pitch + randf_range(-pitch_spread / 2.0, pitch_spread / 2.0)

func play_sound_rev(start := true):
	var pitch = 1.0 if start else 0.6
	var time_play : = 0.5
	var sound = am.play("boss_treasure_hunter_flare_propeller_rev", self, null, 5.0, 0.0)
	sound.pitch_scale = pitch

func update_animation():
	if is_node_ready():
		$MeleeDetector.scale.x = 1.0 if look_dir.x < 0.0 else -1.0
		$SwingHitbox.scale.x = 1.0 if look_dir.x < 0.0 else -1.0
		$PropellerHitbox.scale.x = 1.0 if look_dir.x < 0.0 else -1.0
		$Sprite2D.flip_h = look_dir.x >= 0.0
		$Hotspot/GunNozzle.position = gun_nozzle_position
		$Hotspot/GunNozzle.position.x *= look_dir.x

func spawn_xp(values):
	for v in values:
		var experience = EXPERIENCE.instantiate()
		experience.value = v
		experience.position = global_position
		w.player_back.call_deferred("add_child", experience)

func is_at_x(target_x: float) -> bool:
	return abs(global_position.x - target_x) <= 0.5

func is_near_x(target_x: float) -> bool:
	return abs(global_position.x - target_x) <= 20.0

### SIGNALS ###
func _on_player_killed():
	$PropellerLoop.stop()
	$PropellerRevLoop.stop()

func _on_PlayerDetector_body_entered(_body: Node2D):
	player_in_close_range = true
	face_player()
	if sm.state in ["ground", "ground_shoot"]:
		sm.change_state("melee")

func _on_PlayerDetector_body_exited(_body: Node2D):
	player_in_close_range = false

func _on_SwingHitbox_area_entered(area: Area2D):
	if area.get_collision_layer_value(17):
		var player = area.get_parent()
		#player.get_node("PlayerCamera").shake(10.0, 0.6, 16.0)
		var knockback_direction = Vector2(look_dir.x * 100.0,-20.0)
		player.hit(3.0, knockback_direction, $SwingHitbox)
		#Engine.time_scale = 0.01
		#await get_tree().create_timer(0.4, false, true, true).timeout
		#Engine.time_scale = 1.0


func _on_PropellerHitbox_area_entered(area: Area2D) -> void:
	if area.get_collision_layer_value(17):
		#var knockback_direction = Vector2(look_dir.x * 100.0,-20.0)
		area.get_parent().hit(2.0, look_dir, $PropellerHitbox)


func _on_GroundRush_area_entered(area: Area2D) -> void:
	if area.get_collision_layer_value(17):
		var knockback_direction = Vector2(look_dir.x * 100.0,-20.0)
		area.get_parent().hit(2.0, knockback_direction, $GroundRush)
