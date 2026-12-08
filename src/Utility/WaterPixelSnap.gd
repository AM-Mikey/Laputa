extends Node

#snaps bodies to y pixel alignment
const NODE_NAME := &"WaterPixelSnap"

var _body: Node2D
var _prev: Transform2D #body's transform at the end of the previous physics tick
var _curr: Transform2D #latest one
var _true: Transform2D #body's real transform while it's placed for drawing
var _placed := false
var _old_mode := Node.PHYSICS_INTERPOLATION_MODE_INHERIT


static func set_active(body: Node2D, active: bool):
	var snap := body.get_node_or_null(NodePath(NODE_NAME))
	if active and !snap:
		snap = load("res://src/Utility/WaterPixelSnap.gd").new()
		snap.name = NODE_NAME
		body.add_child(snap)
	elif !active and snap:
		snap.queue_free()


func _enter_tree():
	_body = get_parent() as Node2D
	_prev = _body.global_transform
	_curr = _prev
	_old_mode = _body.physics_interpolation_mode
	_body.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	process_physics_priority = 1000 #after the body (and its states) moved this tick
	RenderingServer.frame_pre_draw.connect(_place)
	RenderingServer.frame_post_draw.connect(_restore)


func _exit_tree():
	_restore()
	RenderingServer.frame_pre_draw.disconnect(_place)
	RenderingServer.frame_post_draw.disconnect(_restore)
	if is_instance_valid(_body):
		_body.physics_interpolation_mode = _old_mode
		if _body.is_inside_tree():
			_body.reset_physics_interpolation() #carry on from here, not from where it was when it entered the water


func _physics_process(_delta):
	_prev = _curr
	_curr = _body.global_transform


func _place():
	if _placed or !is_instance_valid(_body) or !_body.is_inside_tree():
		return
	_true = _body.global_transform
	var t := _prev.interpolate_with(_curr, Engine.get_physics_interpolation_fraction()) \
			if get_tree().physics_interpolation else _true
	#the sprite's top edge is what has to land on the grid: a centered sprite with an odd height is offset by half a px
	var top := t.origin.y
	var sprite := _body.get_node_or_null(^"Sprite2D") as Sprite2D
	if sprite and sprite.is_visible_in_tree():
		top += (sprite.global_position.y - _true.origin.y) + sprite.get_rect().position.y * sprite.global_scale.y
	t.origin.y += roundf(top) - top
	_placed = true
	_body.global_transform = t


func _restore():
	if !_placed:
		return
	_placed = false
	if is_instance_valid(_body):
		_body.global_transform = _true
