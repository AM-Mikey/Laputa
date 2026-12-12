extends Control

var assigned_item: Item
var waiting_for_confirm: bool = false
var previous_can_act: bool

@onready var w = get_tree().get_root().get_node("World")

func _ready():
	previous_can_act = inp.can_act
	inp.can_act = false

	if assigned_item:
		%ItemTitle.text = "Got the [color=f3b131]%s[/color]!" % assigned_item.display_name
		%ItemDescription.text = assigned_item.description
		%Item.texture = assigned_item.texture
		%ItemShadow.texture = assigned_item.texture
	vs.connect("scale_changed", Callable(self, "_resolution_scale_changed"))
	_resolution_scale_changed(vs.resolution_scale)


func assign_item(item: Item) -> void:
	assigned_item = item


func _input(event: InputEvent) -> void:
	if not waiting_for_confirm or not event.is_action_pressed("ui_accept"):
		return

	get_viewport().set_input_as_handled()
	waiting_for_confirm = false
	$AnimationPlayer.play("FloatOut")


### SIGNALS ###

func _on_AnimationPlayer_animation_finished(anim_name):
	match anim_name:
		"FloatIn":
			%ArrowPlayer.play("Flash")
			waiting_for_confirm = true
		"FloatOut":
			inp.can_act = previous_can_act
			queue_free()

func _resolution_scale_changed(scale: float):
	set_deferred("size", get_tree().get_root().size / vs.menu_resolution_scale)
