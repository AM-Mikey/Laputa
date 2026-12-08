extends Control

const EMPTY_SKY_MARKER = preload("res://src/Effect/EmptySkyMarker.gdshader")

@onready var sub_viewport: SubViewport = %SubViewport
@onready var camera: Camera2D = %Camera2D
@onready var base_position: Node2D = %BasePosition


func _ready() -> void:
	vs.connect("scale_changed", Callable(self, "_resolution_scale_changed"))
	_resolution_scale_changed(vs.resolution_scale)
	sub_viewport.world_2d = get_world_2d()
	get_viewport().canvas_cull_mask = 1
	sub_viewport.canvas_cull_mask = 2
	_add_empty_sky_marker()

func _process(_delta: float) -> void:
	var active_cam := get_viewport().get_camera_2d()
	if active_cam == null:
		return
	var canvas_transform = get_viewport().get_canvas_transform()
	var canvas_scale = canvas_transform.get_scale()
	var canvas_center = (-canvas_transform.get_origin() / canvas_scale) + ((get_viewport_rect().size / canvas_scale) / 2.0)
	base_position.global_position = canvas_center
	camera.zoom = active_cam.zoom



#Fills the world viewport with the empty sky marker before anything else draws, so screen-reading effects can tell
#empty sky from pure black art (see EmptySky.gdshaderinc). Alpha 0, so it never shows
func _add_empty_sky_marker() -> void:
	var layer := CanvasLayer.new()
	layer.name = "EmptySkyMarker"
	layer.layer = -128
	var rect := ColorRect.new()
	rect.visibility_layer = 2
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.material = ShaderMaterial.new()
	rect.material.shader = EMPTY_SKY_MARKER
	layer.add_child(rect)
	sub_viewport.add_child(layer)


### SIGNALS ###

func _resolution_scale_changed(_resolution_scale):
	var base_size : Vector2i = get_viewport().size
	sub_viewport.size = base_size.snappedi(2) + Vector2i(20,20)
