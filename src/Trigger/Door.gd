extends Trigger
class_name Door

const TRANSITION = preload("res://src/Effect/Transition/TransitionIris.tscn")
const LOCKED = preload("res://src/Effect/Locked.tscn")

signal level_change(level, door_index, trigger)

@export var same_level := false
@export_file("*.tscn") var level: String
@export var door_index: int = 0
@export var same_level_next_index: int = 0
@export var same_level_dont_reload: bool = false
@export var locked = false
@export var key_id = ""
@export var eat_key = true
var temporarily_locked : bool = true # Prevents the player entering the door multiple times in a row before the transition happens

var inspect_time = 0.5

func setup():
	var _err = connect("level_change", Callable(w, "change_level_via_trigger"), CONNECT_DEFERRED)
	trigger_type = "door"
	w.emit_signal("finished_spawn_entities_step")
	print("")
	await get_tree().create_timer(1.2).timeout
	temporarily_locked = false

func player_interact(p: Player):
	if !p.is_on_floor(): return
	if temporarily_locked: return
	if !locked || spent:
		enter_door(p)
	else:
		var has_key := false
		var key_index: int
		for i in p.item_array:
			if i.type == "key" && i.id == key_id:
				has_key = true
				key_index = p.item_array.find(i)
				continue
		if has_key:
			if eat_key == true:
				p.item_array.remove_at(key_index)
			spent = true
			locked = false
			enter_door(p)
		else:
			var locked_effect = LOCKED.instantiate()
			locked_effect.global_position = $CollisionShape2D.global_position
			w.farthest_front.add_child(locked_effect)
			#inspect
			var previous_look_dir = p.look_dir
			p.mm.change_state("inspect")
			p.inspect_target = $CollisionShape2D
			await get_tree().create_timer(inspect_time, false, true).timeout
			p.mm.change_state("run")
			p.look_dir = previous_look_dir

func enter_door(p: Player):
	assert(temporarily_locked == false)
	temporarily_locked = true
	inp.can_act = false
	await get_tree().physics_frame #prevents animation flicker
	p.inspect_target = $CollisionShape2D
	p.mm.change_state("inspect")
	p.move_to(global_position + Vector2($CollisionShape2D.shape.size.x * 0.5, $CollisionShape2D.shape.size.y))
	am.play("door")
	if !(same_level && same_level_dont_reload):
		var transition = TRANSITION.instantiate()
		if w.bl.has_node("TransitionIris"):
			w.bl.get_node("TransitionIris").free()
		w.bl.add_child(transition)
		await transition.get_node("AnimationPlayer").animation_finished
		await get_tree().physics_frame
		p.mm.change_state("run")
	else:
		await get_tree().create_timer(0.25).timeout
		p.visible = false
		#var next_door =
		#w.setup_door(same_level_next_index, null)
		var target_door: Door = null
		for door: Door in get_tree().get_nodes_in_group("Doors"):
			if door.door_index == self.same_level_next_index:
				target_door = door
				break
		assert(target_door != null)
		p.disable()
		var t := create_tween()
		var target_door_size: Vector2 = target_door.get_node("CollisionShape2D").shape.size
		var target_pos = target_door.global_position + Vector2(target_door_size.x * 0.5, target_door_size.y)
		t.tween_property(p, "global_position", target_pos, 1.6)
		await t.finished

	if same_level:
		if same_level_dont_reload:
			p.enable() # Also enables inp
			p.mm.change_state("run")
			await get_tree().physics_frame
			await get_tree().process_frame
			am.play("door")
			p.visible = true
		else:
			emit_signal("level_change", w.current_level.scene_file_path, same_level_next_index, self)
	else:
		#var level_path = str("res://src/Level/" + level + ".tscn")
		#if !FileAccess.file_exists(l):
			#printerr("ERROR: No Level With Name: ", level)
			#return
		emit_signal("level_change", level, door_index, self)
	await get_tree().create_timer(1.2).timeout
	temporarily_locked = false

func expend_trigger():
	spent = true
