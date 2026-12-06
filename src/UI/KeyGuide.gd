extends MarginContainer

const RETURN_ICON = preload("res://assets/UI/Options/IconReturn.png")
var exit_time := 0.4
@onready var w = get_tree().get_root().get_node("World")

func _ready():
	vs.connect("scale_changed", Callable(self, "_resolution_scale_changed"))
	_resolution_scale_changed(vs.resolution_scale)

func do_focus():
	%Return.grab_focus()


func _input(event):
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		%ExitTimer.start(exit_time)
	if event.is_action_released("ui_cancel") or event.is_action_released("pause"):
		%ExitTimer.stop()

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
