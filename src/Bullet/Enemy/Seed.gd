extends Bullet

var start_velocity
@onready var ap = $AnimationPlayer

func setup():
	ap.play("RotateLeft")
	velocity = get_initial_velocity()
	start_velocity = max((abs(velocity.x) + abs(velocity.y) / 2.0), 0.1) #used to calculate animation slowdown


func _on_physics_process(delta):
	velocity.y += gravity * delta
	move_and_slide()
	var current_velocity = abs(velocity.x) + abs(velocity.y) /2 #used to calculate animation slowdown
	ap.speed_scale = current_velocity / start_velocity
	if ap.speed_scale < .1:
		ap.stop()
	if wind_areas_inside.size() != 0: #Inside Wind
		if velocity.y < 0:
			velocity.y *= 0.9

func deflect(vel: Vector2):
	var bullet_sprite = get_node("Sprite2D")
	var new_bullet_position = bullet_sprite.global_position
	direction = vel.normalized()
	velocity = vel
	global_position = new_bullet_position
	reset_physics_interpolation()

### HELPERS ###

func get_initial_velocity() -> Vector2:
	var out = Vector2(\
	speed * direction.x,\
	speed * direction.y)
	return out
