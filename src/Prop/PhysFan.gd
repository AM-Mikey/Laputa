extends Prop

const ICON = preload("res://assets/Prop/PhysFanIcon.png")
const PHYS_WIND_COLUMN = preload("res://src/Utility/PhysWindColumn.tscn")

var wind_dir : Vector2
var distance: = 0.0
@export var speed := 20.0
var toggled := false

var phys_wind_column : Node
var fan_start_sfx_player: Node
var fan_loop_sfx_player: Node
var fan_vis_wind_up_duration := 3.33
var fan_vis_wind_down_duration := 6.66
var _sfx_token := 0 #bumped whenever the sfx state changes, so stale awaits in _do_sfx_start() bail out

var vis_scale := 0.0
var wind_up_from := 0.0
var wind_down_from := 0.0

func setup():
	wind_dir = $WindVector.direction.snapped(Vector2(1, 1)) #remove VUVector imprecision
	distance = ($Distance.position - Vector2(8.0, 8.0) - 8.0 * wind_dir).length()
	$WorldCast.enabled = false
	$WorldCast.target_position.x = -distance
	match wind_dir:
		Vector2.LEFT:
			$Sprite2D.frame_coords.y = 0
			$WorldCast.rotation_degrees = 0
		Vector2.RIGHT:
			$Sprite2D.frame_coords.y = 1
			$WorldCast.rotation_degrees = 180
		Vector2.UP:
			$Sprite2D.frame_coords.y = 2
			$WorldCast.rotation_degrees = 90
		Vector2.DOWN:
			$Sprite2D.frame_coords.y = 3
			$WorldCast.rotation_degrees = -90

	if toggled:
		vis_scale = speed / 5.0
		$AnimationPlayer.speed_scale = speed / 5.0
		$AnimationPlayer.play("On")
		_do_sfx_loop()
	else:
		$AnimationPlayer.speed_scale = 1.0
		$AnimationPlayer.play("Off")
	w.emit_signal("finished_spawn_entities_step")


func link():
	if toggled:
		create_phys_wind_column()
		$AnimationPlayer.play("On")

### STATE ###

func set_powered(on: bool):
	if on == toggled: return
	toggled = on
	if on:
		_start_wind_up()
		create_phys_wind_column()
		_do_sfx_start()
	else:
		_start_wind_down()
		destroy_phys_wind_column()
		_do_sfx_end()

##Called by switches that start toggled
func preset_toggled(on: bool):
	if on == toggled: return
	toggled = on
	$VisWindUp.stop()
	$VisWindDown.stop()
	if on:
		vis_scale = speed / 5.0
		$AnimationPlayer.play("On")
		create_phys_wind_column()
		_do_sfx_loop()
	else:
		$AnimationPlayer.play("Off")
		destroy_phys_wind_column()
		_sfx_token += 1
		_stop_fan_sfx()

### HELPERS ###

##portion of full wind strength
func get_wind_strength() -> float:
	if !toggled: return 0.0
	var max_speed_scale := speed / 5.0
	if is_zero_approx(max_speed_scale): return 1.0
	return clampf(vis_scale / max_speed_scale, 0.0, 1.0)

func create_phys_wind_column():
	if is_instance_valid(phys_wind_column):
		return
	phys_wind_column = PHYS_WIND_COLUMN.instantiate()
	phys_wind_column.wind_dir = wind_dir
	phys_wind_column.speed = speed * get_wind_strength()
	phys_wind_column.fan_speed = speed
	phys_wind_column.column_rect = get_column_rect()
	phys_wind_column.global_position = global_position + get_column_pos()
	w.current_level.add_child(phys_wind_column) #TODO: maybe put this on a custom misc layer?

func destroy_phys_wind_column():
	if is_instance_valid(phys_wind_column):
		if is_instance_valid(phys_wind_column.effect):
			phys_wind_column.effect.stop()
		phys_wind_column.queue_free()
	phys_wind_column = null

func get_column_pos() -> Vector2:
	match wind_dir:
		Vector2.LEFT:
			return Vector2(0, 8)
		Vector2.RIGHT:
			return Vector2(16, 8)
		Vector2.UP:
			return Vector2(8, 0)
		Vector2.DOWN:
			return Vector2(8, 16)
		_:
			printerr("ERROR: PhysFan wind_dir isn't ortagonal!")
			return Vector2.ZERO

func get_column_rect() -> Rect2:
	var column_pos = get_column_pos()
	var start_point = global_position + column_pos + Vector2(0, -8).rotated(wind_dir.angle())
	var end_point

	$WorldCast.position = column_pos
	$WorldCast.force_raycast_update() #results are otherwise a frame stale, or empty right after spawning
	if $WorldCast.is_colliding():
		end_point = $WorldCast.get_collision_point() + Vector2(0, 8).rotated(wind_dir.angle())
		#ensures continuous movement
		var collider = $WorldCast.get_collider()
		if collider is Node && collider.is_in_group("Minecarts"):
			end_point += wind_dir * 16.0
	else:
		#print("PhysFan didn't find a collision point, using PhysFan/WorldCast's length")
		end_point = $WorldCast.global_position + $WorldCast.target_position.rotated($WorldCast.rotation) + Vector2(0, 8).rotated(wind_dir.angle())

	var rect_pos = Vector2(min(start_point.x, end_point.x), min(start_point.y, end_point.y))
	var rect_size = Vector2(abs(start_point.x - end_point.x), abs(start_point.y - end_point.y))
	return Rect2(rect_pos, rect_size)



### SFX ###

func _stop_fan_sfx():
	if is_instance_valid(fan_start_sfx_player):
		am.clear_player_by_node(fan_start_sfx_player)
	if is_instance_valid(fan_loop_sfx_player):
		am.clear_player_by_node(fan_loop_sfx_player)
	fan_start_sfx_player = null
	fan_loop_sfx_player = null

func _do_sfx_start():
	_sfx_token += 1
	var token := _sfx_token
	_stop_fan_sfx()
	fan_start_sfx_player = am.play("fan_start", self, null, 0.8, 0.0)
	await get_tree().create_timer(am.get_sfx_duration("fan_start")).timeout
	if token != _sfx_token || !toggled:
		return #fan was toggled again during the start sound, that call owns the sfx now
	_do_sfx_loop()


func _do_sfx_loop():
	_sfx_token += 1
	_stop_fan_sfx()
	fan_loop_sfx_player = am.play("fan_loop", self, null, 0.8, 0.0)

func _do_sfx_end():
	_sfx_token += 1
	_stop_fan_sfx()
	am.play("fan_end", self, null, 0.8, 0.0)



func _start_wind_up():
	$VisWindDown.stop()
	wind_up_from = vis_scale
	$AnimationPlayer.play("On")
	$VisWindUp.start(fan_vis_wind_up_duration)

func _start_wind_down():
	$VisWindUp.stop()
	wind_down_from = vis_scale
	$AnimationPlayer.play("On")   # restart in case a previous wind-down stopped it
	$VisWindDown.start(fan_vis_wind_down_duration)


func _physics_process(_delta):
	var max_speed_scale = speed / 5.0

	if !$VisWindUp.is_stopped():
		var t = 1.0 - ($VisWindUp.time_left / fan_vis_wind_up_duration)
		vis_scale = lerpf(wind_up_from, max_speed_scale, t)
	elif !$VisWindDown.is_stopped():
		vis_scale = wind_down_from * ($VisWindDown.time_left / fan_vis_wind_down_duration)
		if vis_scale <= 0.01:
			$AnimationPlayer.stop()
	else:
		vis_scale = max_speed_scale if toggled else 0.0

	$AnimationPlayer.speed_scale = vis_scale

	if is_instance_valid(phys_wind_column):
		phys_wind_column.speed = speed * get_wind_strength()
		var rect := get_column_rect()
		if rect != phys_wind_column.column_rect || speed != phys_wind_column.fan_speed:
			phys_wind_column.fan_speed = speed
			phys_wind_column.column_rect = rect
			phys_wind_column.update()



### SIGNALS ###

func on_switch_toggled(switch_toggled):
	set_powered(switch_toggled)

func on_switch_timer_start():
	set_powered(true)

func on_switch_timer_timeout():
	set_powered(false)
