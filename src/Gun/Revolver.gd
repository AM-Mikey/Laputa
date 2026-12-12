extends Gun

func _ready(): #since preload, this happens on game start
	description = "Your first weapon."
	icon_texture = load("res://assets/Gun/RevolverIcon.png")
	icon_small_texture = load("res://assets/Gun/RevolverIconSmall.png")
	sfx = "gun_pistol"
	automatic = false
	max_ammo = 0
	max_level = 3
	max_unlocked_level = 3
	xp_loss_multiplier = 15
	cooldown_time = 0.13
	set_level(level)

func _set_level(val: int) -> void:
	match val:
		1:
			bullet_scene = load("res://src/Bullet/BulletRevolver1.tscn")
			damage = 1
			f_range = 60
			speed = 256
			max_xp = 10
		2:
			bullet_scene = load("res://src/Bullet/BulletRevolver2.tscn")
			damage = 1
			f_range = 96
			speed = 320
			max_xp = 15
		3:
			bullet_scene = load("res://src/Bullet/BulletRevolver3.tscn")
			damage = 2
			f_range = 128
			speed = 384
			max_xp = 20

func activate():
	var bullet = spawn_bullet(get_origin(), pc.shoot_dir)
	bullet.instant_fizzle_check()
