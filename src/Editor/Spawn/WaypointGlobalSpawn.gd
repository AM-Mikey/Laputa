extends Area2D

const WAYPOINT_GLOBAL = preload("res://src/Editor/VisualUtility/WaypointGlobal.tscn")
const WAYPOINT_GLOBAL_SCRIPT = preload("res://src/Editor/VisualUtility/WaypointGlobal.gd")

#Colors go on $Sprite2D only, never this root node: levels don't save an instanced scene's children,
#so the selection color doesn't end up stored in the level file.
const BASE_COLOR := Color(0.0, 0.502, 1.0)
const SELECTED_COLOR := Color.RED

#@export var properties = {} #TODO: save and export hese
@export var tag_name: String: set = set_tag_name
@export var index: int = 0
@export var lock_x: bool = false
@export var lock_y: bool = false

var prev_global_position
var selected := false
signal value_changed(what, old_val, val)

@onready var w = get_tree().get_root().get_node("World")

func _ready():
	if w.el.get_child_count() == 0: #not in editor
		visible = false
		input_pickable = false
	modulate = Color(1, 1, 1) #levels saved before colors moved to the sprite stored them here
	update_color()
#name
	var name_index = 0
	for wpgs in get_parent().get_children():
		if !wpgs.is_in_group("WaypointGlobalSpawns"): break
		if wpgs == self: break
		else: name_index +=1
		if name_index == 0: name = "WaypointGlobalSpawn"
		else: name = str("WaypointGlobalSpawn", name_index)

func _process(_delta):
	if w.el.get_child_count() > 0:
		if prev_global_position != global_position:
			value_changed.emit(self, prev_global_position, global_position)
		prev_global_position = global_position


func spawn():
	var saved_pos = global_position
	var waypoint_global = WAYPOINT_GLOBAL.instantiate()
	waypoint_global.global_position = saved_pos
	if "id" in get_parent():
		waypoint_global.owner_id = get_parent().id
	else:
		waypoint_global.owner_id = get_parent().properties["id"][0]
	waypoint_global.index = index
	waypoint_global.tag_name = tag_name
	waypoint_global.uses_spawn = true
	w.current_level.get_node("Waypoints").add_child(waypoint_global)


func set_tag_name(value: String):
	tag_name = value
	update_color()

func update_color():
	if !is_node_ready():
		return
	if selected:
		$Sprite2D.modulate = SELECTED_COLOR
	elif tag_name == "jump":
		$Sprite2D.modulate = WAYPOINT_GLOBAL_SCRIPT.JUMP_COLOR
	else:
		$Sprite2D.modulate = BASE_COLOR


### SIGNALS

func on_editor_select():
	selected = true
	update_color()

func on_editor_deselect():
	selected = false
	update_color()


func _input_event(_viewport, event, _shape_idx): #selecting in editor
	var inspector = w.get_node("EditorLayer/Editor").inspector
	if event.is_action_pressed("editor_rmb"):
		inspector.on_selected(self, "waypoint_global_spawn")
