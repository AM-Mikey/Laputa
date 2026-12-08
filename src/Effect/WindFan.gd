extends Node2D

var direction := Vector2.RIGHT
var tile_distance := 21.0
var column_rect := Rect2()
var fan_speed := 20.0
var delay = 4.0
var is_stopping := false

@export var px_per_fan_speed := 5.0
@export var min_particle_speed := 20.0
@export var particles_per_tile := 1.5
@export_range(0.05, 1.0) var spawn_keep_ratio := 0.8
@export var wobble_amplitude := 4.0
@export_range(0.0, 1.0) var wobble_strength_min := 0.5
@export var wobble_wavelength := 56.0
@export_range(0.0, 0.5) var wobble_wavelength_variation := 0.2
@export_range(0.0, 0.5) var wobble_wavelength_jitter := 0.15
@export_range(0.0, 1.0) var wobble_phase_randomness := 0.0
@export_range(0.0, 1.0) var spawn_jitter := 0.5
@export var spread_end_offset := 2.5
@export var emission_half_width := 0.0

var _speed := 0.0
var _length := -1.0
var _capacity := 0
var _gust_clock := 0.0
var _wavelength := 56.0
var _wobble_phase := 0.0
var _slot_offset := {}
var _focus_token := 0


func _ready():
	_wavelength = wobble_wavelength * randf_range(1.0 - wobble_wavelength_variation, 1.0 + wobble_wavelength_variation)
	_wobble_phase = randf()
	for e: GPUParticles2D in [$Left, $Right]:
		#make material unique
		var m: ParticleProcessMaterial = e.process_material.duplicate(true)
		m.tangential_accel_min = 0.0
		m.tangential_accel_max = 0.0
		m.tangential_accel_curve = null
		e.randomness = spawn_jitter
		_slot_offset[e] = randf()
		if emission_half_width > 0.0:
			m.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
			m.emission_box_extents = Vector3(0.0, emission_half_width, 0.0)
		var ramp := m.color_ramp
		m.color_ramp = null
		e.process_material = m
		e.material = e.material.duplicate() #column fade rect per fan
		var sm := e.material as ShaderMaterial
		if sm:
			if ramp:
				sm.set_shader_parameter(&"color_ramp", ramp)
				sm.set_shader_parameter(&"use_color_ramp", true)
			sm.set_shader_parameter(&"gust_seed", randf() * 1000.0)
			sm.set_shader_parameter(&"wobble_phase", _wobble_phase + (0.0 if e == $Left else 0.5))
			sm.set_shader_parameter(&"wobble_amplitude", wobble_amplitude)
			sm.set_shader_parameter(&"wobble_strength_min", wobble_strength_min)
			sm.set_shader_parameter(&"wobble_wavelength", _wavelength)
			sm.set_shader_parameter(&"wobble_wavelength_jitter", wobble_wavelength_jitter)
			sm.set_shader_parameter(&"wobble_phase_randomness", wobble_phase_randomness)
	update()
	$Left.emitting = true
	await get_tree().create_timer(delay, false, true).timeout
	if !is_stopping:
		$Right.emitting = true


func update():
	if is_stopping:
		return
	rotation = direction.angle()
	var length := tile_distance * 16.0
	if length <= 0.0:
		$Left.emitting = false
		$Right.emitting = false
		return
	$Left.emitting = true
	$Right.emitting = true
	_update_fade_rect()
	if _apply_speed():
		_length = -1.0
	var sprite_angle := 90.0 if direction.y != 0.0 else 0.0
	for e: GPUParticles2D in [$Left, $Right]:
		var pm: ParticleProcessMaterial = e.process_material
		if pm.angle_min != sprite_angle or pm.angle_max != sprite_angle:
			pm.angle_min = sprite_angle
			pm.angle_max = sprite_angle
	if is_equal_approx(length, _length):
		return #nothing to recompute
	_length = length

	var spread := rad_to_deg(atan(spread_end_offset / length))
	var cross_time := (length + 4.0) / (_speed * cos(deg_to_rad(spread)))
	var slots := maxi(1, ceili(length / 16.0 * particles_per_tile / spawn_keep_ratio))
	var grow := slots > _capacity
	if grow:
		_capacity = slots
	var slot_gap := _speed * cross_time / float(_capacity)
	var lifetime := cross_time + slot_gap / _speed

	var visible_rect := Rect2(-24.0, -24.0, length + 48.0, 48.0) #local space
	for e: GPUParticles2D in [$Left, $Right]:
		if grow:
			e.amount = _capacity
		e.lifetime = lifetime
		e.amount_ratio = spawn_keep_ratio * float(slots) / float(_capacity)
		e.visibility_rect = visible_rect
		var sm := e.material as ShaderMaterial
		if sm:
			sm.set_shader_parameter(&"particle_lifetime", lifetime)
		var m: ParticleProcessMaterial = e.process_material
		m.spread = spread
		e.position = Vector2(-slot_gap * float(_slot_offset[e]), 0.0) #local +x is wind dir


func _apply_speed() -> bool:
	var s := maxf(fan_speed * px_per_fan_speed, min_particle_speed)
	if is_equal_approx(s, _speed):
		return false
	_speed = s
	for e: GPUParticles2D in [$Left, $Right]:
		var pm: ParticleProcessMaterial = e.process_material
		pm.initial_velocity_min = s
		pm.initial_velocity_max = s
		var sm := e.material as ShaderMaterial
		if sm:
			sm.set_shader_parameter(&"particle_speed", s)
	return true


#Exclusive fullscreen visual garbo fix
func _notification(what):
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		var mode := get_window().mode
		if mode == Window.MODE_EXCLUSIVE_FULLSCREEN or mode == Window.MODE_MINIMIZED:
			_focus_token += 1
			visible = false
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN and !visible:
		_focus_token += 1
		var token := _focus_token
		for i in 2:
			await get_tree().process_frame
		if token == _focus_token and is_inside_tree():
			visible = true


func _process(delta):
	_gust_clock += delta
	for e: GPUParticles2D in [$Left, $Right]:
		var sm := e.material as ShaderMaterial
		if sm:
			sm.set_shader_parameter(&"gust_clock", _gust_clock)


func _update_fade_rect():
	var rect := Vector4(column_rect.position.x, column_rect.position.y, column_rect.size.x, column_rect.size.y)
	var axis := direction.abs()
	for e: GPUParticles2D in [$Left, $Right]:
		var sm := e.material as ShaderMaterial
		if !sm: continue
		if sm.get_shader_parameter(&"column_rect") != rect:
			sm.set_shader_parameter(&"column_rect", rect)
		if sm.get_shader_parameter(&"column_axis") != axis:
			sm.set_shader_parameter(&"column_axis", axis)
		if sm.get_shader_parameter(&"column_dir") != direction:
			sm.set_shader_parameter(&"column_dir", direction)


func stop():
	is_stopping = true
	$Left.emitting = false
	$Right.emitting = false
	await get_tree().create_timer($Left.lifetime, false, true).timeout
	queue_free()
