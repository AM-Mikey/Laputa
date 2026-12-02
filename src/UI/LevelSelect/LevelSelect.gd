extends Control

const LEVELBUTTON = preload("res://src/UI/LevelSelect/LevelButton.tscn")
const HIDDEN_LEVELS = ["res://src/Level/Default.tscn"] #template for new levels, not playable

const RETURN_ICON = preload("res://assets/UI/Options/IconReturn.png")
var exit_time := 0.4

const DIRECTION_SIDES = {"ui_up": SIDE_TOP, "ui_down": SIDE_BOTTOM, "ui_left": SIDE_LEFT, "ui_right": SIDE_RIGHT}
var repeat_delay := 0.4
var repeat_interval := 0.08
var held_direction := ""
var repeat_time_left := 0.0

@onready var w = get_tree().get_root().get_node("World")

func _ready():
	vs.connect("scale_changed", Callable(self, "_resolution_scale_changed"))
	_resolution_scale_changed(vs.resolution_scale)

	for i in get_level_array("res://src/Level"):
		if i.rfind(".tscn"):
			var level_button = LEVELBUTTON.instantiate()
			level_button.path = i
			%None.add_child(level_button)
	for j in get_level_array("res://src/Level/EnemyDebug"):
		if j.rfind(".tscn"):
			var level_button = LEVELBUTTON.instantiate()
			level_button.path = j
			%EnemyDebug.add_child(level_button)
			level_button.focus_neighbor_right = level_button.get_path_to(%Return)

	var first_button = %None.get_child(0)
	first_button.grab_focus()


func get_level_array(path) -> Array:
	var out = []
	var level_dir = DirAccess.open(path)
	level_dir.list_dir_begin()
	while true:
		var file = level_dir.get_next()
		if file == "":
			break
		elif not file.begins_with("."):
			if file.ends_with(".tscn") and not (path + "/" + file) in HIDDEN_LEVELS:
				out.append(path + "/" + file)
	level_dir.list_dir_end()
	return out


func _input(event):
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		%ExitTimer.start(exit_time)
	if event.is_action_released("ui_cancel") or event.is_action_released("pause"):
		%ExitTimer.stop()

	for direction in DIRECTION_SIDES:
		if event.is_action_pressed(direction, true):
			update_column_neighbor(get_viewport().gui_get_focus_owner(), direction)
		if event.is_action_pressed(direction) && !(event is InputEventKey):
			held_direction = direction
			repeat_time_left = repeat_delay


func _process(delta):
	if held_direction == "":
		return
	if !Input.is_action_pressed(held_direction):
		held_direction = ""
		return
	repeat_time_left -= delta
	if repeat_time_left <= 0.0:
		repeat_time_left = repeat_interval
		move_focus(held_direction)


func move_focus(direction: String):
	var focused = get_viewport().gui_get_focus_owner()
	if focused == null:
		return
	update_column_neighbor(focused, direction)
	var next = focused.find_valid_focus_neighbor(DIRECTION_SIDES[direction])
	if next != null:
		next.grab_focus()



func update_column_neighbor(focused: Control, direction: String):
	if focused == null:
		return
	var target_column: Control
	if direction == "ui_right" && focused.get_parent() == %None:
		target_column = %EnemyDebug
	elif direction == "ui_left" && focused.get_parent() == %EnemyDebug:
		target_column = %None
	else:
		return
	var closest: Control = null
	var focused_y = focused.get_global_rect().get_center().y
	for button in target_column.get_children():
		if closest == null || abs(button.get_global_rect().get_center().y - focused_y) < abs(closest.get_global_rect().get_center().y - focused_y):
			closest = button
	if closest == null:
		return
	if direction == "ui_right":
		focused.focus_neighbor_right = focused.get_path_to(closest)
	else:
		focused.focus_neighbor_left = focused.get_path_to(closest)


func _physics_process(_delta):
	if !%ExitTimer.is_stopped():
		var percent_elapsed = (exit_time - %ExitTimer.time_left) / exit_time
		var time_elapsed_in_sixteenths: int = clamp(round(remap(percent_elapsed, 0.0, 1.0, 0.0, 16.0)), 0, 16)
		display_return_icon(time_elapsed_in_sixteenths)
		%ExitDecayTimer.start(exit_time - %ExitTimer.time_left)
	else:
		var time_left_in_sixteenths: int = clamp(round(remap(%ExitDecayTimer.time_left, 0.0, 1.0, 0.0, 16.0)), 0, 16)
		display_return_icon(time_left_in_sixteenths)


func display_return_icon(frame = 0):
	var return_icon = AtlasTexture.new()
	return_icon.atlas = RETURN_ICON
	return_icon.region = Rect2i(frame * 16, 0, 16, 16)
	%Return.icon = return_icon



### SIGNALS ###

func _on_return():
	if w.has_node("MenuLayer/PauseMenu"):
		w.get_node("MenuLayer/PauseMenu").do_focus()
	if w.has_node("MenuLayer/Title"):
		w.get_node("MenuLayer/Title").do_focus()
	queue_free()

func _resolution_scale_changed(_resolution_scale):
	set_deferred("size", get_tree().get_root().size / vs.menu_resolution_scale)
