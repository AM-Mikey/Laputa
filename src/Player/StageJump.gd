extends Node
#A scripted jump between jump waypoints for Stage, using the same arc as NPC jumps (JumpPlanner.get_launch_velocity).
#No input or air control: the launch velocity is worked out to land on the target's floor, then Stage takes over again.

const JUMP_HEIGHT = 16.0 #apex above the higher of takeoff and landing, same as NPCs

@onready var w = get_tree().get_root().get_node("World")
@onready var pc = get_parent().get_parent().get_parent()
@onready var mm = pc.get_node("MovementManager")
@onready var jump = pc.get_node("MovementManager/States/Jump")

var target: Node = null
var x_speed := 0.0
var air_time := 0.0


func launch(to: Node):
	target = to
	mm.change_state("stagejump", false)


func state_process(delta):
	air_time += delta
	pc.velocity.x = x_speed
	pc.velocity.y += mm.gravity * delta
	pc.move_and_slide()
	jump.animate() #the regular aerial rise / top / fall animations
	if air_time > 0.1 and pc.velocity.y >= 0.0 and pc.is_on_floor():
		pc.velocity.x = 0.0
		mm.change_state("stage", false)



### STATES ###

func enter(_prev_state: String) -> void:
	var landing = JumpPlanner.get_landing_point(pc, target.global_position)
	var v = JumpPlanner.get_launch_velocity(pc.global_position, landing, mm.gravity, JUMP_HEIGHT, get_physics_process_delta_time())
	x_speed = v.x
	pc.velocity = v
	if v.x != 0.0:
		pc.look_dir.x = sign(v.x)
		pc.move_dir.x = sign(v.x)
	air_time = 0.0
	pc.set_up_direction(mm.FLOOR_NORMAL)

func exit(_next_state: String) -> void:
	pc.move_dir.x = 0.0
