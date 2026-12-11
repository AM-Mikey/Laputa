extends Trigger

const TRANSITION = preload("res://src/Effect/Transition/TransitionWipe.tscn")

signal level_change(level, door_index, trigger)

enum Direction {LEFT, RIGHT, UP, DOWN}

@export_file("*.tscn") var level: String
@export var door_index: int = 0
@export var direction: Direction = Direction.RIGHT

func setup():
	var _err = connect("level_change", Callable(w, "change_level_via_trigger"), CONNECT_DEFERRED)
	trigger_type = "load_zone"
	w.emit_signal("finished_spawn_entities_step")


func _on_body_entered(body):
	active_pc = body.get_parent()
	active_pc.load_zones_inside.append(self)
	enter_load_zone()
func _on_body_exited(_body):
	active_pc.load_zones_inside.erase(self)

func enter_load_zone(): #see if you need the inspect state
	if f.pc().dead: return
	inp.can_act = false
	match direction:
		Direction.LEFT:
			if active_pc.is_on_floor():
				active_pc.move_to(Vector2(position.x - 16, position.y))
		Direction.RIGHT:
			if active_pc.is_on_floor():
				active_pc.move_to(Vector2(position.x + 16, position.y))
		Direction.UP:
			pass
		Direction.DOWN:
			pass


	am.play("door")

	var transition = TRANSITION.instantiate()
	match direction:
		Direction.LEFT: transition.animation = "WipeInLeft"
		Direction.RIGHT: transition.animation = "WipeInRight"
		Direction.UP: transition.animation = "WipeInUp"
		Direction.DOWN: transition.animation = "WipeInDown"

	if w.bl.has_node("TransitionWipe"):
		w.get_node("BlackoutLayer/TransitionWipe").free()
	w.bl.add_child(transition)

	await transition.get_node("AnimationPlayer").animation_finished


	active_pc.mm.change_state("run")
	#var level_path = str("res://src/Level/" + level + ".tscn")
	#if !FileAccess.file_exists(level_path):
		#printerr("ERROR: No Level With Name: ", level)
		#return
	emit_signal("level_change", level, door_index, self)
