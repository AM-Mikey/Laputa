extends Area2D

#Colors go on $Sprite2D only, never this root node: levels don't save an instanced scene's children,
#so neither selection nor the gameplay target colors end up stored in the level file.
const BASE_COLOR := Color(1, 1, 1)
const JUMP_COLOR := Color(0.55, 0.85, 1.0) #tag_name "jump", also used by WaypointGlobalSpawn
const SELECTED_COLOR := Color.RED
const ACTIVE_COLORS = [Color.RED, Color.DARK_RED, Color.DARK_MAGENTA, Color.DARK_BLUE] #by how many actors target it, more = black

@export var owner_id: String
@export var tag_name: String: set = set_tag_name
@export var index : int = 0
@export var lock_x: bool = false
@export var lock_y: bool = false
var uses_spawn := false
var active_count = 0
var selected := false

@onready var w = get_tree().get_root().get_node("World")

func _ready():
	visible = w.debug_visible or w.el.get_child_count() > 0
	modulate = Color(1, 1, 1) #levels saved before colors moved to the sprite stored them here
	update_color()

#name
	var name_index = 0
	for wpg in get_tree().get_nodes_in_group("WaypointGlobals"):
		if wpg == self: break
		else: name_index +=1
		if name_index == 0: name = "WaypointGlobal"
		else: name = str("WaypointGlobal", name_index)

	await get_tree().process_frame #it seems like the WPGs set up too fast without this, and the signal doesn't have time to reset properly
	w.emit_signal("finished_spawn_entities_step")

func activate():
	active_count += 1
	update_color()

func deactivate():
	active_count -= 1
	update_color()

func set_tag_name(value: String):
	tag_name = value
	update_color()

#Selected beats targeted, targeted beats the tag color
func update_color():
	if !is_node_ready():
		return
	var color = JUMP_COLOR if tag_name == "jump" else BASE_COLOR
	if active_count > 0:
		color = ACTIVE_COLORS[active_count - 1] if active_count <= ACTIVE_COLORS.size() else Color.BLACK
	if selected:
		color = SELECTED_COLOR
	$Sprite2D.modulate = color

### SIGNALS

func on_editor_select():
	selected = true
	update_color()

func on_editor_deselect():
	selected = false
	update_color()

func _input_event(_viewport, event, _shape_idx): #selecting in editor
	var editor = w.get_node("EditorLayer/Editor")
	if event.is_action_pressed("editor_rmb"):
		editor.inspector.on_selected(self, "waypoint_global")
