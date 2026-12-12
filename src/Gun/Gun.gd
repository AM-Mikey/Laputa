@icon("res://assets/Icon/GunIcon.png")
extends Node2D
class_name Gun

const MUZZLE_FLASH = preload("res://src/Effect/MuzzleFlashEffect.tscn")
const BULLET_CASING = preload("res://src/Effect/BulletCasing.tscn")
const BULLET_CASING_PHYSICAL = preload("res://src/Effect/BulletCasingPhysical.tscn")


@export var display_name: String = "Debug Gun"
var description: String = "Debug Description"

var icon_texture: CompressedTexture2D = load("res://assets/Gun/RevolverIcon.png")
var icon_small_texture: CompressedTexture2D = load("res://assets/Gun/RevolverIconSmall.png")
var sfx: String = "gun_pistol"
var bullet_scene: PackedScene = load("res://src/Bullet/BulletRevolver1.tscn")

var damage: int = 1
var f_range: int = 60
var f_time: float
var speed: int = 200
var cooldown_time: float = 0.2
var recoil: float = 0.0
var knockback_strength := 0.0

var automatic: bool = false
var do_muzzle_flash := true
var do_bullet_casing := true
var charging: bool = false
var bullets_per_activate: int = 1
var spread_degrees: float = 0.0
var ammo: int = 0
var max_ammo: int = 0

var xp: int = 0
var max_xp: int = 20
var xp_loss_multiplier: int = 20
var max_level: int = 1
var max_unlocked_level: int = 1
var lifetime_xp: int = 0
var xp_to_rebuild: int = 1000
var rebuild_count = 0
@export var level: int = 1: set = set_level

@onready var w = get_tree().get_root().get_node("World")
@onready var pc = get_parent().get_parent().get_parent()
@onready var cd = $CooldownTimer

func set_level(val: int) -> void:
	_set_level(val)
	level = val

func _set_level(_val: int) -> void: #Virtual function for derived classes
	pass

func fire(type):
	if cd.time_left == 0:
		if max_ammo == 0 or ammo != 0:
			if max_ammo != 0:
				ammo -= 1
			pc.emit_signal("guns_updated", pc.get_node("GunManager/Guns").get_children(), "fire")
			am.play(sfx)
			var recoil_dir = -pc.shoot_dir
			if pc.is_on_floor():
				recoil_dir.y = min(recoil_dir.y, 0.0)
			pc.velocity += recoil_dir * recoil
			if type == "manual":
				activate()
			elif type == "alternate":
				activate_alternate()
		else:
			print("out of ammo")
			am.play("click")

		if not charging:
			cd.start(cooldown_time)

func release_fire(type):
	if type == "manual":
		if charging:
			cd.start(cooldown_time)
		deactivate_manual()
	elif type == "alternate":
		if charging:
			cd.start(cooldown_time)
		deactivate_manual()
	#elif type == "automatic":
		#deactivate_auto()

func activate():
	pass
func activate_alternate():
	pass
func deactivate_manual():
	pass
func deactivate_auto():
	pass
func deactivate_alternate():
	pass

func spawn_bullet(bullet_pos, shoot_dir, layer = w.player_front, index = 0) -> Node:
	var bullet = bullet_scene.instantiate()

	bullet.damage = damage
	bullet.f_range = f_range
	bullet.f_time = f_time
	bullet.speed = speed
	bullet.spread_degrees = spread_degrees
	bullet.bullets_in_volley = bullets_per_activate
	bullet.index = index
	bullet.knockback_strength = knockback_strength
	bullet.direction = shoot_dir
	layer.add_child(bullet)
	bullet.global_position = bullet_pos
	bullet.reset_physics_interpolation()
	bullet.origin = bullet_pos

	if do_muzzle_flash:
		var muzzle_flash = MUZZLE_FLASH.instantiate()
		$Muzzle.add_child(muzzle_flash)
	if do_bullet_casing:
		var bullet_casing = BULLET_CASING_PHYSICAL.instantiate()
		bullet_casing.direction = Vector2(shoot_dir.x * -1, -1)
		bullet_casing.global_position = get_origin()
		w.middle_front.add_child(bullet_casing)
	return bullet



### GETTERS

func get_origin() -> Vector2: #bullet comes from origin, aligned with the muzzle position
	var bullet_origin = pc.get_node("BulletOrigin").global_position
	var out = $Muzzle.global_position

	if pc.shoot_dir.x != 0.0: #left or right
		out.x = bullet_origin.x
	elif pc.shoot_dir.y != 0.0: #up or down
		out.y = bullet_origin.y
	return out
