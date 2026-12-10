extends PhysicsProp

const ICON = preload("res://assets/Prop/BreakBlockExperienceIcon.png")
const EXPLOSION = preload("res://src/Effect/Explosion.tscn")
const EXPERIENCE = preload("res://src/Actor/Pickup/Experience.tscn")

var broken = false
var crush_targets = []
var is_grounded = true

@export var reward: int = 3
@export var break_on_fall = false
@export var has_gravity = true
@export var crush_players = false
@export var crush_enemies = true
@export var squish_enemies = true
@export var squish_players = true
var crush_min_fall_speed := 40.0


func setup():
	breakaway_speed = 35.0
	if !has_gravity:
		$Sprite2D.frame = 3
		base_gravity_scale = 0.0
		water_gravity_scale = 0.0
		gravity_scale = 0.0
	else:
		$Sprite2D.frame = 0
	$GroundLeft.enabled = break_on_fall
	$GroundRight.enabled = break_on_fall
	w.emit_signal("finished_spawn_entities_step")

func on_break(method = "cut"):
	broken = true
	$CollisionShape2D.set_deferred("disabled", true)
	$BreakArea/CollisionShape2D.set_deferred("disabled", true)
	$CrushDetector/CollisionShape2D.set_deferred("disabled", true)
	self.set_deferred("freeze", true)
	am.play("block_break", self)
	var explosion = EXPLOSION.instantiate()
	explosion.global_position = global_position + Vector2(8.0, 8.0)
	w.middle_front.add_child(explosion)

	for ray in [$GroundLeft, $GroundRight]:
		if !ray.enabled:
			ray.enabled = true
			ray.force_raycast_update()
	if $GroundLeft.is_colliding() && $GroundRight.is_colliding() && !rests_on_minecart():
		match method:
			"cut":
				$Sprite2D.frame = 1
			"burn":
				$Sprite2D.frame = 2
	else:
		$Sprite2D.visible = false
	spawn_experience()

func spawn_experience():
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



func _physics_process(_delta):
	if !broken:
		if !linear_velocity.y > 50.0 || is_supported():
			if !is_grounded:
				is_grounded = true
				am.play("block_thud", self)
				if break_on_fall:
					on_break()
		else:
			is_grounded = false
	else:
		is_grounded = true


	if !($GroundLeft.is_colliding() || $GroundRight.is_colliding()) && broken:
		$Sprite2D.visible = false
	if !broken && !crush_targets.is_empty() && linear_velocity.y >= crush_min_fall_speed && !is_supported():
		for t in crush_targets.duplicate():
			crush(t[0], t[1])
			crush_targets.erase(t)
	if !broken:
		squish_pinned($SquishDetector, $CrushDetector, squish_enemies, squish_players)


func _integrate_forces(state: PhysicsDirectBodyState2D):
	if !broken:
		settle_on_ground(state) #sit exactly level with tiles/carts


func crush(type, target):
	if ignore_if_dead_player(target): return
	if spares(target): return #lands on it instead of crushing or breaking
	match type:
		"player":
			if crush_players:
				f.pc().invincible = false
				target.hit(999, Vector2.ZERO, $CrushDetector)
			else:
				on_break()
		"enemy":
			if crush_enemies:
				target.hit(999, Vector2.ZERO, $CrushDetector)
			else:
				on_break()


### SIGNALS ###

func _on_CrushDetector_body_entered(body): #TODO: other crush interactions
	var target
	if body.get_collision_layer_value(1):
		target = ["player", body.get_parent()]
		if !crush_targets.has(target):
			crush_targets.append(target)
	elif body.get_collision_layer_value(2):
		target = ["enemy", body]
		if !crush_targets.has(target):
			crush_targets.append(target)

func _on_CrushDetector_body_exited(body):
	var target
	if body.get_collision_layer_value(1):
		target = ["player", body.get_parent()]
		crush_targets.erase(target)
	elif body.get_collision_layer_value(2):
		target = ["enemy", body]
		crush_targets.erase(target)
