extends Node

#Groups wind columns for the wind mirage: columns blowing the same way whose sides touch (and whose lengths overlap)
#are drawn by one WindMirage covering all of them, so a row of fans distorts as one block instead of each column
#having its own edges. Each column still fades in/out on its own (fan spin-up, switching off) and keeps its own
#build-up at the fan and fade at the far end: the mirage gets every column's rect and strength (WindMirage.gdshader).
#
#Created on demand under the World's PlayerBack layer, first in it so the mirages draw before the wind particles.
#PhysWindColumn calls register() / unregister(); everything else is polled from the columns every frame.

const WIND_MIRAGE = preload("res://src/Effect/Mirage/WindMirage.tscn")

const FULL_STRENGTH_SPEED := 20.0 #column speed (PhysFan.speed) at which a column's distortion is at full strength
const FADE_TIME := 0.6 #s for a column's distortion to fade fully in or out

static var _instance: Node

var _entries: Array[Dictionary] = []
var _mirages: Array[Node] = []
var _groups: Array = []
var _groups_dirty := true #this grouping is O(n^2)


static func register(column: Node):
	var m := _get_or_create(column)
	if !m:
		return
	m._entries.append({
		"id": column.get_instance_id(),
		"column": column,
		"rect": column.column_rect,
		"dir": column.wind_dir,
		"speed": column.speed,
		"effect": null,
		"strength": 0.0,
		"stopping": false,
	})
	m._groups_dirty = true


##The column is going: its distortion fades out from where it last was
static func unregister(column: Node):
	if !is_instance_valid(_instance):
		return
	var id := column.get_instance_id()
	for e in _instance._entries:
		if e.id == id:
			e.stopping = true
			e.column = null


static func _get_or_create(column: Node) -> Node:
	if !is_instance_valid(_instance) or !_instance.is_inside_tree():
		var world := column.get_tree().get_root().get_node_or_null("World")
		if !world:
			return null
		_instance = load("res://src/Effect/Mirage/WindMirageManager.gd").new()
		_instance.name = "WindMirageManager"
		world.player_back.add_child(_instance)
	_instance.get_parent().move_child(_instance, 0)
	return _instance


func _exit_tree():
	if _instance == self:
		_instance = null


func _process(delta):
	_update_entries(delta)
	if _groups_dirty:
		_groups = _make_groups()
		_groups_dirty = false
	var groups := _groups
	while _mirages.size() < groups.size():
		var mirage := WIND_MIRAGE.instantiate()
		add_child(mirage)
		_mirages.append(mirage)
	while _mirages.size() > groups.size():
		_mirages.pop_back().queue_free()
	for i in groups.size():
		var g: Array = groups[i]
		var bounds: Rect2 = g[0].rect
		var rects: Array[Rect2] = []
		var strengths := PackedFloat32Array()
		var effect: Node = null
		for e in g:
			bounds = bounds.merge(e.rect)
			rects.append(e.rect)
			strengths.append(e.strength)
			if !effect and is_instance_valid(e.effect):
				effect = e.effect
		_mirages[i].set_group(bounds, g[0].dir, rects, strengths, effect)


func _update_entries(delta: float):
	for e in _entries:
		if is_instance_valid(e.column):
			if e.rect != e.column.column_rect or e.dir != e.column.wind_dir:
				_groups_dirty = true
			e.rect = e.column.column_rect
			e.dir = e.column.wind_dir
			e.speed = e.column.speed
			e.effect = e.column.effect
		var target := 0.0 if e.stopping else clampf(e.speed / FULL_STRENGTH_SPEED, 0.0, 1.0)
		e.strength = move_toward(e.strength, target, delta / FADE_TIME)
	var count := _entries.size()
	_entries = _entries.filter(func(e): return !(e.stopping and e.strength <= 0.0))
	if _entries.size() != count:
		_groups_dirty = true


#Union-find over the columns: same direction, sides touching, lengths overlapping
func _make_groups() -> Array:
	var n := _entries.size()
	var parent := range(n)
	for i in n:
		for j in range(i + 1, n):
			if _are_neighbours(_entries[i], _entries[j]):
				var a := _find(parent, i)
				var b := _find(parent, j)
				if a != b:
					parent[b] = a
	var by_root := {}
	for i in n:
		var r := _find(parent, i)
		if !by_root.has(r):
			by_root[r] = []
		by_root[r].append(_entries[i])
	var groups: Array = by_root.values()
	#stable order, so each mirage keeps drawing roughly the same group from frame to frame
	groups.sort_custom(func(a, b): return _group_key(a) < _group_key(b))
	return groups


func _find(parent: Array, i: int) -> int:
	while parent[i] != i:
		parent[i] = parent[parent[i]]
		i = parent[i]
	return i


func _group_key(g: Array) -> Vector2:
	var p: Vector2 = g[0].rect.position
	for e in g:
		p = p.min(e.rect.position)
	return p


func _are_neighbours(a: Dictionary, b: Dictionary) -> bool:
	if !a.dir.is_equal_approx(b.dir):
		return false
	var along_axis: Vector2 = a.dir.abs()
	var across_axis := Vector2(along_axis.y, along_axis.x)
	var ra: Rect2 = a.rect
	var rb: Rect2 = b.rect
	#along the wind they have to share some length...
	var a0 := ra.position.dot(along_axis)
	var a1 := a0 + ra.size.dot(along_axis)
	var b0 := rb.position.dot(along_axis)
	var b1 := b0 + rb.size.dot(along_axis)
	if minf(a1, b1) - maxf(a0, b0) <= 0.0:
		return false
	#...and across it touch or overlap
	var c0 := ra.position.dot(across_axis)
	var c1 := c0 + ra.size.dot(across_axis)
	var d0 := rb.position.dot(across_axis)
	var d1 := d0 + rb.size.dot(across_axis)
	return c1 >= d0 - 0.5 and d1 >= c0 - 0.5
