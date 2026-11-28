extends "res://src/Gun/MPistol.gd"

func _ready():
	description = "A swift and powerful automatic weapon. Mark 2"
	icon_texture = load("res://assets/Gun/MPistolM2Icon.png")
	icon_small_texture = load("res://assets/Gun/MPistolM2IconSmall.png")

	sfx = "gun_pistol"
	bullet_scene = load("res://src/Bullet/MPistol.tscn")
	automatic = true
	ammo = 60
	rebuild_count = 1
	max_level = 3
	xp_loss_multiplier = 20
	set_level(level)

func _set_level(val: int) -> void:
	match val:
		1:
			damage = 1
			f_range = 160
			speed = 450
			cooldown_time = 0.2
			recoil = 8
			knockback_strength = 20
			max_ammo = 60
			max_xp = 20
			manual_cooldown_time = 0.7
			manual_burst_gap = 0.08
			manual_burst_shot = 3
		2:
			damage = 1
			f_range = 180
			speed = 450
			cooldown_time = 0.15
			recoil = 8
			knockback_strength = 20
			max_ammo = 80
			max_xp = 20
			manual_cooldown_time = 0.6
			manual_burst_gap = 0.06
			manual_burst_shot = 4
		3:
			damage = 2
			f_range = 200
			speed = 450
			cooldown_time = 0.15
			recoil = 8
			knockback_strength = 20
			max_ammo = 100
			max_xp = 10
			manual_cooldown_time = 0.45
			manual_burst_gap = 0.05
			manual_burst_shot = 4
