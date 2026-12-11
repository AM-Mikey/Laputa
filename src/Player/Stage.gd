extends Node
#Walks Juniper to a stage-tagged WaypointGlobal for the /stage dialog command, then goes back to the state she was in.
#With use_jumps she takes jump waypoints (via StageJump) when the mark can't be reached on foot.

const ARRIVE_DISTANCE = 1.0
const PLAN_INTERVAL = 0.2 #seconds between reachability / jump checks

@onready var w = get_tree().get_root().get_node("World")
@onready var pc = get_parent().get_parent().get_parent()
@onready var mm = pc.get_node("MovementManager")
@onready var move_to = pc.get_node("MovementManager/States/MoveTo")
@onready var stage_jump = pc.get_node("MovementManager/States/StageJump")

var target: Node = null
var use_jumps := false
var return_state := ""
var jump_from: Node = null
var jump_to: Node = null
var plan_time := 0.0


func start(mark: Node, jumps: bool):
	if !is_moving(): #a new direction mid-move keeps the state from before the first one
		return_state = mm.current_state.name.to_lower()
	target = mark
	use_jumps = jumps
	mm.change_state("stage", false) #keep cached_state: the dialog box set it

func is_moving() -> bool:
	return target != null and mm.current_state in [self, stage_jump]


func state_process(delta):
	if use_jumps:
		update_jump_plan(delta)
	var goal_x = jump_from.global_position.x if jump_from != null else target.global_position.x
	var to_x = goal_x - pc.global_position.x
	if abs(to_x) <= ARRIVE_DISTANCE:
		pc.move_dir.x = 0.0
		pc.velocity.x = 0.0
		if jump_from != null: #at the takeoff
			stage_jump.launch(jump_to) #comes back to this state once landed
			return
		target = null
		mm.change_state(return_state, false)
		return

	pc.move_dir.x = sign(to_x)
	pc.look_dir.x = pc.move_dir.x
	pc.velocity = move_to.calc_velocity()
	if abs(pc.velocity.x) * delta > abs(to_x): #don't step past the mark
		pc.velocity.x = to_x / delta
	pc.move_and_slide()
	move_to.animate()

func update_jump_plan(delta):
	plan_time -= delta
	if plan_time > 0.0 or !pc.is_on_floor():
		return
	plan_time = PLAN_INTERVAL
	jump_from = null
	jump_to = null
	if JumpPlanner.can_walk_to(pc, target.global_position):
		return
	var hop = JumpPlanner.find_jump_hop(pc, JumpPlanner.get_landing_point(pc, target.global_position), JumpPlanner.get_jump_groups(get_tree()))
	if !hop.is_empty():
		jump_from = hop[0]
		jump_to = hop[1]



### STATES ###

func enter(_prev_state: String) -> void:
	jump_from = null
	jump_to = null
	plan_time = 0.0
	pc.set_up_direction(mm.FLOOR_NORMAL)
	pc.set_floor_stop_on_slope_enabled(true)

func exit(_next_state: String) -> void:
	pc.move_dir.x = 0.0
