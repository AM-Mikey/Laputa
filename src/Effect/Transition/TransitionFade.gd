extends Control

func _ready():
	vs.connect("scale_changed", Callable(self, "_resolution_scale_changed"))
	_resolution_scale_changed(vs.resolution_scale)

func _resolution_scale_changed(resolution_scale):
	var viewport_size = RenderAlign.sub_viewport.size / resolution_scale
	size = viewport_size * 4.0

func _on_AnimationPlayer_animation_finished(anim_name: StringName) -> void:
	queue_free()
