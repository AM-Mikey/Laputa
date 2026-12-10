extends MarginContainer

const TITLE = preload("res://src/UI//Title/Title.tscn")

@export var debug: bool = true

var _last_ticks := Time.get_ticks_usec()

@onready var w = get_tree().get_root().get_node("World")

func _ready():
	vs.connect("scale_changed", Callable(self, "_resolution_scale_changed"))
	_resolution_scale_changed(vs.resolution_scale)
	$VBox/HBox/Continue.visible = SaveSystem.has_save
	$VBox/HBox/DebugReload.visible = debug
	$VBox/HBox/DebugRevive.visible = debug
	$VBox/HBox/DebugReloadRevive.visible = debug
	do_focus()


func do_focus():
	if $VBox/HBox/Continue.visible:
		$VBox/HBox/Continue.grab_focus()
	elif debug:
		$VBox/HBox/DebugReloadRevive.grab_focus()
	else:
		$VBox/HBox/Quit.grab_focus()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	var real_delta := (now - _last_ticks) / 1_000_000.0
	_last_ticks = now
	$AnimationPlayer.advance(real_delta)

### SIGNALS ###

func _on_Continue_pressed():
	resume_time()
	visible = false
	clear_death_effects()
	clear_spawn_layers()
	SaveSystem.read_player_data_from_save()
	SaveSystem.read_level_data_from_save(w.current_level)
	SaveSystem.copy_level_data_from_save_to_temp()
	SaveSystem.read_mission_data_from_save()
	queue_free()

func _on_DebugReloadRevive_pressed():
	var pc = f.pc()
	if pc and pc.mm.has_grounded_position:
		reload_level(pc.mm.last_grounded_position, true)
	else:
		print("No prev ground location to spawn from...")

func _on_DebugReload_pressed():
	reload_level()


func _on_DebugRevive_pressed():
	var pc = f.pc()
	if not pc or not pc.revive():
		print("No prev ground location to spawn from...")
		return

	resume_time()
	# Set the camera back to the player
	pc.get_node("PlayerCamera").make_current()
	clear_death_effects()
	w.restore_hud(pc)
	hide()
	queue_free()

func _on_Quit_pressed():
	resume_time()
	visible = false
	clear_death_effects()
	clear_spawn_layers()
	if !w.ml.has_node("Title"):
		w.ml.add_child(TITLE.instantiate())
	queue_free()
	#TODO: instead, return to a demo screen/level preview


func _resolution_scale_changed(resolution_scale):
	set_deferred("size", get_tree().get_root().size / resolution_scale)

### HELPERS ###
func clear_spawn_layers():
	var pc = f.pc()
	if pc and not pc.mm.get_node("States/Death").die_via_kill_box:
		w.clear_spawn_layers()


func clear_death_effects():
	for n in ["DeathCamera", "DeathTransition"]:
		if w.has_node(n):
			w.get_node(n).queue_free()


func resume_time():
	if f.pc():
		f.pc().mm.get_node("States/Death").stop_slowdown()
	else:
		Engine.time_scale = 1.0

func reload_level(spawn_position = null, revive_iframes = false):
	resume_time()
	visible = false
	clear_death_effects()
	DebugHotkeys.reload_level(spawn_position, revive_iframes)
	queue_free()
