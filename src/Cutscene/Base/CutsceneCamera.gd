extends Camera2D

@onready var w = get_tree().get_root().get_node("World")
@onready var pc = f.pc()

#@onready var previous_camera_pos = pc.get_node("PlayerCamera").get_screen_center_position()
@onready var ll = w.current_level.get_node_or_null("LevelLimiter")

@export var restricted_by_level_liimter: bool = false:
	set(val):
		if restricted_by_level_liimter != val:
			if val:
				on_limit_camera(ll.offset_left, ll.offset_right, ll.offset_top, ll.offset_bottom)
		restricted_by_level_liimter = val

func _ready():
	#global_position = previous_camera_pos
	vs.connect("scale_changed", Callable(self, "_resolution_scale_changed"))
	_resolution_scale_changed(vs.resolution_scale)
	ll.limit_camera.connect(on_limit_camera)
	await get_tree().process_frame
	await get_tree().process_frame
	position_smoothing_enabled = true

func on_limit_camera(left, right, top, bottom):
	if !restricted_by_level_liimter:
		return

	var window_width = get_window().get_size().x
	var window_height = get_window().get_size().y

	if window_width > (right - left) * vs.resolution_scale:
		#print("WARNING: window width larger than camera limit")
		var thickness = ((window_width / vs.resolution_scale) - (right - left))/2

		limit_left = left - thickness
		limit_right = right + thickness
	else:
		limit_left = left
		limit_right = right

	if (get_window().get_size().y > (bottom - top) * vs.resolution_scale):
		#print("WARNING: window height larger than camera limit")
		var thickness = (window_height / vs.resolution_scale - (bottom - top))/2

		limit_top = top - thickness
		limit_bottom = bottom + thickness
	else:
		limit_top = top
		limit_bottom = bottom

func _resolution_scale_changed(resolution_scale):
	zoom = Vector2(resolution_scale, resolution_scale)
