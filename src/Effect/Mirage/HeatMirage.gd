extends Node2D

#TODO: needs to be adapted from being on fan for other uses
@export var full_strength_speed := 20.0
@export var fade_time := 0.6

var _target := 0.0
var _strength := 0.0
var is_stopping := false

@onready var _world_rect: ColorRect = $World
@onready var _bg_rect: ColorRect = $Background


func _ready():
	for r: ColorRect in [_world_rect, _bg_rect]:
		r.material = r.material.duplicate() #strength and size are per column
	(_world_rect.material as ShaderMaterial).set_shader_parameter(&"skip_empty", true)
	remove_child(_bg_rect)
	_bg_rect.visibility_layer = 1 #main viewport only
	get_tree().root.add_child.call_deferred(_bg_rect)
	_apply_strength()


func _exit_tree():
	if is_instance_valid(_bg_rect):
		_bg_rect.queue_free()


##Fit to the area (global rect).
func set_column(rect: Rect2, speed: float):
	_world_rect.global_position = rect.position
	_bg_rect.position = rect.position
	for r: ColorRect in [_world_rect, _bg_rect]:
		r.size = rect.size
		(r.material as ShaderMaterial).set_shader_parameter(&"rect_size", rect.size)
	_target = clampf(speed / full_strength_speed, 0.0, 1.0) if full_strength_speed > 0.0 else 1.0


func _process(delta):
	var goal := 0.0 if is_stopping else _target
	_strength = move_toward(_strength, goal, delta / maxf(fade_time, 0.001))
	_apply_strength()
	if is_stopping and _strength <= 0.0:
		queue_free()


func _apply_strength():
	for r: ColorRect in [_world_rect, _bg_rect]:
		(r.material as ShaderMaterial).set_shader_parameter(&"strength", _strength)
		r.visible = _strength > 0.0 #no screen copy while it does nothing


##Fade out, then free
func stop():
	is_stopping = true
