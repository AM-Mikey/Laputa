extends PhysicsProp

const ICON = preload("res://assets/Prop/HealthUpgradeIcon.png")
const EXPLOSION = preload("res://src/Effect/Explosion.tscn")
const CRYSTAL = preload("res://src/Actor/Pickup/HealthUpgradeCrystal.tscn")

var broken = false
#spent is only triggered when we collect the crystal
var has_left_ground = false
@export var value := 1

func setup():
	if value > 1:
		$Sprite2D.texture = load("res://assets/Prop/HealthUpgradeDouble.png")
	w.emit_signal("finished_spawn_entities_step")

func on_break(_method = "cut"): #prevent from breaking midair?
	broken = true
	$CollisionShape2D.set_deferred("disabled", true)
	$BreakArea/CollisionShape2D.set_deferred("disabled", true)
	freeze = true
	am.play("health_upgrade_break", self)
	$AnimationPlayer.play("Break")
	var explosion = EXPLOSION.instantiate()
	explosion.global_position = global_position + Vector2(8.0, 8.0)
	w.middle_back.add_child(explosion)

func spawn_crystal():
	var crystal = CRYSTAL.instantiate()
	crystal.global_position = $CrystalPos.global_position
	crystal.value = value
	crystal.prop_owner = self
	w.player_back.add_child(crystal)

func _physics_process(_delta):
	if !broken && !spent:
		if !linear_velocity.y > 50.0:
			if has_left_ground:
				on_break()
		else:
			has_left_ground = true

func is_interactable(_player: Player):
	return false # Should never be interacted with the "inspect" button, but instead shot with a gun!

func expend_prop():
	spent = true
	visible = false

### SIGNALS ###

func _on_AnimationPlayer_animation_finished(anim_name: StringName) -> void:
	if anim_name == "Break":
		visible = false
