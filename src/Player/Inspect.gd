extends Node

@onready var w = get_tree().get_root().get_node("World")
@onready var pc = get_parent().get_parent().get_parent()
@onready var mm = pc.get_node("MovementManager")

@onready var sprite = pc.get_node("Sprite2D")
@onready var guns = pc.get_node("GunManager/Guns")
@onready var ap = pc.get_node("AnimationPlayer")

#set by the /pcanim dialog command: plays this animation instead of "inspect" until reset or the state exits
var override_animation := ""
var override_texture: Texture2D
var override_started := false


func state_process(_delta):
	pc.velocity = calc_velocity()
	pc.move_and_slide()
	var new_velocity = pc.velocity
	pc.velocity.y = new_velocity.y #only set y portion because we're doing move and slide with snap
	animate()
	if pc.is_on_wall():
		new_velocity.y = max(pc.velocity.y, new_velocity.y)

#	if Input.is_action_pressed("move_left") \ #exit early
#	or Input.is_action_pressed("move_right") \
#	or Input.is_action_pressed("jump"):
#		pc.mm.change_state(pc.mm.cached_state.name.to_lower())


func animate():
	var animation = "inspect"
	var reference_texture = preload("res://assets/Player/Inspect.png")
	if override_animation != "":
		animation = override_animation
		reference_texture = override_texture

	#for runtime, set the frame counts before the animation starts
	sprite.hframes = int(reference_texture.get_width() / 32.0)
	sprite.vframes = int(reference_texture.get_height() / 32.0)

	if pc.inspect_target:
		var dx = pc.inspect_target.global_position.x - pc.global_position.x
		if abs(dx) >= 2.0: #when roughly lined up with the target (e.g. after moveto, which stops within 1px), keep the current facing
			pc.look_dir.x = sign(dx)
	sprite.frame_coords.y = get_vframe()
	if override_animation != "":
		if not override_started: #play once: looping animations loop on their own, one-shots hold their last frame
			override_started = true
			ap.speed_scale = 1.0 #Run scales this by velocity for run animations
			ap.stop()
			ap.play(animation, 0.0, 1.0)
	elif not ap.is_playing() or ap.current_animation != animation:
		ap.stop()
		ap.play(animation, 0.0, 1.0)


#animation = "" goes back to "inspect". Returns false if the animation can't be used.
func set_override_animation(animation: String) -> bool:
	if animation == "":
		override_animation = ""
		override_texture = null
		return true
	if not ap.has_animation(animation):
		printerr("COMMAND ERROR: Juniper has no animation: " + animation)
		return false
	var texture = get_animation_texture(animation)
	if texture == null:
		printerr("COMMAND ERROR: animation %s has no Sprite2D:texture key" % animation)
		return false
	override_animation = animation
	override_texture = texture
	override_started = false
	return true



### GETTERS ###

func calc_velocity():
	var out = pc.velocity
	#Y
	out.y += mm.gravity * get_physics_process_delta_time()
	#X
	if pc.is_on_floor():
		out.x = lerp(out.x, 0.0, mm.ground_cof * 2)
	else:
		out.x = lerp(out.x, 0.0, mm.air_cof * 2)
	if abs(out.x) < mm.min_x_velocity: #clamp velocity
		out.x = 0
	return out

#sheets put the left-facing rows in the top half and the right-facing rows in the bottom half
#(Inspect/Death: 2 rows, Aerial/Edge: 6, Stand/Run/...: 8), so right is the first row of the bottom half
func get_vframe() -> int:
	var out = 0
	match pc.look_dir.x:
		-1:
			out = 0
		1:
			out = int(sprite.vframes / 2.0)
	return out

#the texture an animation's Sprite2D:texture track starts on, since animation names don't always match their png (aerial_fall -> Aerial.png)
func get_animation_texture(animation: String) -> Texture2D:
	var anim = ap.get_animation(animation)
	var track = anim.find_track(NodePath("Sprite2D:texture"), Animation.TYPE_VALUE)
	if track == -1 or anim.track_get_key_count(track) == 0:
		return null
	return anim.track_get_key_value(track, 0)



### STATES ###

func enter(_prev_state: String) -> void:
	guns.visible = false
	pc.set_up_direction(mm.FLOOR_NORMAL)
	pc.set_floor_stop_on_slope_enabled(true)

func exit(_next_state: String) -> void:
	guns.visible = true
	set_override_animation("") #don't carry a dialog pose into the next chest or door
