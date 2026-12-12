extends Node

const LEVELUP = preload("res://src/Effect/LevelUp.tscn")
const LEVELDOWN = preload("res://src/Effect/LevelDown.tscn")

var gun_order = []
var disabled = false #this is only because of a func in pc.ladder?

@onready var w = get_tree().get_root().get_node("World")
@onready var pc = get_parent()

#func _ready():
	#set_guns_visible()

func _physics_process(_delta: float):
	if not can_shoot():
		return
	var active_gun = $Guns.get_child(0)

	if inp.pressed("fire_manual"):
		active_gun.fire("manual")
	if inp.pressed("fire_alternate"):
		active_gun.fire("alternate")
	if inp.held("fire_automatic") and active_gun.automatic:
		active_gun.fire("automatic")
	if inp.released("fire_manual"):
		active_gun.release_fire("manual")
	if inp.pressed("fire_alternate"):
		active_gun.release_fire("alternate")
	if inp.released("fire_automatic"):
		active_gun.release_fire("automatic")

	if $Guns.get_child_count() > 1: #only swap if more than one gun
		if Input.is_action_just_pressed("gun_left"):
			shift_gun("left")
		if Input.is_action_just_pressed("gun_right"):
			shift_gun("right")
		if Input.is_action_just_pressed("gun_0"):
			set_gun(0)
		if Input.is_action_just_pressed("gun_1"):
			set_gun(1)
		if Input.is_action_just_pressed("gun_2"):
			set_gun(2)
		if Input.is_action_just_pressed("gun_3"):
			set_gun(3)
		if Input.is_action_just_pressed("gun_4"):
			set_gun(4)
		if Input.is_action_just_pressed("gun_5"):
			set_gun(5)

	if Input.is_action_just_pressed("debug_level_up") and active_gun.level < active_gun.max_level:
			level_up(true)
	if Input.is_action_just_pressed("debug_level_down") and active_gun.level != 1:
			level_down(true)


func can_shoot() -> bool:
	return not pc.disabled and !disabled and inp.can_act and $Guns.get_child_count() > 0 and pc.mm.current_state != pc.mm.states["inspect"]


func setup_guns(gun_array):
	for g in gun_array:
		var gun_scene = load("res://src/Gun/%s.tscn" % g).instantiate()
		gun_order.append(gun_scene)
		$Guns.add_child(gun_scene)
	set_guns_visible()


func shift_gun(direction, audio: bool = true):
	# Stop the active gun from erroneously firing when it's no longer active
	if $Guns.get_child_count() < 2: #no guns to swap, bozo!
		return
	var active_gun = $Guns.get_child(0)
	active_gun.release_fire("manual")
	active_gun.release_fire("alternate")

	match direction:
		"left":
			var child_to_move = $Guns.get_child($Guns.get_child_count() - 1)
			$Guns.move_child(child_to_move, 0)
			pc.emit_signal("guns_updated", $Guns.get_children(), "shift_left")
		"right":
			var child_to_move = $Guns.get_child(0)
			$Guns.move_child(child_to_move, $Guns.get_child_count() - 1)
			pc.emit_signal("guns_updated", $Guns.get_children(), "shift_right")

	set_guns_visible()

	#pc.emit_signal("xp_updated", $Guns.get_child(0).xp, $Guns.get_child(0).max_xp, $Guns.get_child(0).level, $Guns.get_child(0).max_level)
	if audio:
		am.play("gun_shift")

	# The new active gun should continue firing even when we swap between guns
	active_gun = $Guns.get_child(0)
	if Input.is_action_pressed("fire_manual"):
		active_gun.fire("manual")
	if Input.is_action_pressed("fire_automatic") && active_gun.automatic:
		active_gun.fire("automatic")



func set_gun(index: int, audio: bool = true):
	if $Guns.get_child_count() < 2: #no guns to swap, bozo!
		return
	var active_gun = $Guns.get_child(0)
	active_gun.release_manual_fire()
	active_gun.release_auto_fire()

	var rotated_order = gun_order.slice(index, gun_order.size()) + gun_order.slice(0, index)
	for i in rotated_order.size():
		$Guns.move_child(rotated_order[i], i)
	pc.emit_signal("guns_updated", $Guns.get_children(), "set")
	set_guns_visible()
	if audio:
		am.play("gun_shift")
	# The new active gun should continue firing even when we swap between guns
	active_gun = $Guns.get_child(0)
	if Input.is_action_pressed("fire_manual"):
		active_gun.fire("manual")
	if Input.is_action_pressed("fire_automatic") and active_gun.automatic:
		active_gun.fire("automatic")


func level_up(debug):
	var current_gun = $Guns.get_child(0)
	var last_max_xp = current_gun.max_xp
	current_gun.level += 1
	current_gun.xp = 0 if debug else current_gun.xp - last_max_xp
	get_parent().emit_signal("guns_updated", $Guns.get_children(), "level_up")

	var effect = LEVELUP.instantiate()
	w.farthest_front.add_child(effect)
	effect.position = pc.global_position
	effect.reset_physics_interpolation()


func level_down(debug):
	var current_gun = $Guns.get_child(0)
	current_gun.level -= 1
	current_gun.xp = 0 if debug else current_gun.xp + current_gun.max_xp
	if pc.dead:
		return

	get_parent().emit_signal("guns_updated", $Guns.get_children(), "level_down")

	var effect = LEVELDOWN.instantiate()
	w.farthest_front.add_child(effect)
	effect.position = pc.global_position
	effect.reset_physics_interpolation()



func disable(): #Unused
	disabled = true
	pc.get_node("GunManager").visible = false
#
func enable():
	disabled = false
	pc.get_node("GunManager").visible = true


### HELPERS

func set_guns_visible():
	var active_gun = $Guns.get_child(0)
	for g in $Guns.get_children():
		g.visible = false
	active_gun.visible = true
