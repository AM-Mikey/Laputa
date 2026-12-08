extends Node2D

const MAX_COLUMNS := 32

const GUST_PARAMS: Array[StringName] = [&"gust_length", &"gust_contrast", &"gust_bias", &"gust_detail", &"gust_seed"]

@onready var _world_rect: ColorRect = $World
@onready var _bg_rect: ColorRect = $Background


func _ready():
	for r: ColorRect in [_world_rect, _bg_rect]:
		r.material = r.material.duplicate() #every group has its own area
		r.visible = false
	(_world_rect.material as ShaderMaterial).set_shader_parameter(&"skip_empty", true)
	remove_child(_bg_rect)
	_bg_rect.visibility_layer = 1 #main viewport only
	get_tree().root.add_child.call_deferred(_bg_rect)


func _exit_tree():
	if is_instance_valid(_bg_rect):
		_bg_rect.queue_free()


func set_group(bounds: Rect2, wind_dir: Vector2, rects: Array[Rect2], strengths: PackedFloat32Array, fan_effect: Node):
	var count := mini(rects.size(), MAX_COLUMNS)
	var packed_rects := PackedVector4Array()
	var packed_strengths := PackedFloat32Array()
	packed_rects.resize(MAX_COLUMNS)
	packed_strengths.resize(MAX_COLUMNS)
	var any_on := false
	for i in count:
		var r := rects[i]
		packed_rects[i] = Vector4(r.position.x, r.position.y, r.size.x, r.size.y)
		packed_strengths[i] = strengths[i]
		any_on = any_on or strengths[i] > 0.0

	_world_rect.global_position = bounds.position
	_bg_rect.position = bounds.position #its parent is the root: position is global (and it may not be in the tree yet)
	for r: ColorRect in [_world_rect, _bg_rect]:
		r.size = bounds.size
		r.visible = any_on #no screen copy while it does nothing
		var m := r.material as ShaderMaterial
		m.set_shader_parameter(&"rect_size", bounds.size)
		m.set_shader_parameter(&"group_origin", bounds.position)
		m.set_shader_parameter(&"wind_dir", wind_dir)
		m.set_shader_parameter(&"column_count", count)
		m.set_shader_parameter(&"column_rects", packed_rects)
		m.set_shader_parameter(&"column_strengths", packed_strengths)
	_sync_flow(fan_effect)


func _sync_flow(fan_effect: Node):
	if !is_instance_valid(fan_effect) or !fan_effect.has_node("Left"):
		return
	var src := fan_effect.get_node("Left").material as ShaderMaterial
	if !src:
		return
	for r: ColorRect in [_world_rect, _bg_rect]:
		var m := r.material as ShaderMaterial
		m.set_shader_parameter(&"flow_clock", src.get_shader_parameter(&"gust_clock"))
		m.set_shader_parameter(&"flow_speed", src.get_shader_parameter(&"particle_speed"))
		for p in GUST_PARAMS:
			m.set_shader_parameter(p, src.get_shader_parameter(p))
