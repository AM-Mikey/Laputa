extends Node

var _active := {} #control -> true, while it is being typed into
var _stripped := {} #action -> Array of [index, InputEventKey] that were taken out


func _ready():
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().node_added.connect(_on_node_added)
	_watch_tree(get_tree().root)


func _process(_delta):
	#safety net: a control can stop being typed into without telling us (freed mid-edit, window hidden, ...)
	for c in _active.keys():
		if !is_instance_valid(c) or !_is_typing(c):
			_active.erase(c)
	_update()


func is_typing() -> bool:
	return !_active.is_empty()


func restore_keys():
	for action in _stripped:
		if !InputMap.has_action(action): continue
		var events := InputMap.action_get_events(action)
		for entry in _stripped[action]:
			events.insert(mini(entry[0], events.size()), entry[1])
		InputMap.action_erase_events(action)
		for e in events:
			InputMap.action_add_event(action, e)
	_stripped.clear()


func _strip_keys():
	for action in InputMap.get_actions():
		var events := InputMap.action_get_events(action)
		var removed := []
		for i in events.size():
			if _types_a_character(events[i]):
				removed.append([i, events[i]])
		if removed.is_empty(): continue
		for entry in removed:
			InputMap.action_erase_event(action, entry[1])
		_stripped[action] = removed
		if Input.is_action_pressed(action):
			Input.action_release(action) #held key before menu is released


func _update():
	var typing := is_typing()
	if typing and _stripped.is_empty():
		_strip_keys()
	elif !typing and !_stripped.is_empty():
		restore_keys()


static func _types_a_character(e: InputEvent) -> bool:
	if !(e is InputEventKey): return false
	if e.ctrl_pressed or e.alt_pressed or e.meta_pressed: return false
	var code: int = e.keycode if e.keycode != KEY_NONE else e.physical_keycode
	if code == KEY_NONE: code = e.key_label
	if code >= KEY_KP_MULTIPLY and code <= KEY_KP_9: return true
	return code >= KEY_SPACE and code & KEY_SPECIAL == 0


static func _is_typing(c: Control) -> bool:
	if c is LineEdit: return c.is_editing()
	if c is TextEdit: return c.editable and c.has_focus()
	return false


### TRACKING ###

func _watch_tree(node: Node):
	_on_node_added(node)
	for child in node.get_children(true):
		_watch_tree(child)


func _on_node_added(node: Node):
	if !(node is LineEdit or node is TextEdit): return
	if node.has_meta(&"_text_input_guard"): return #re-added to the tree, already watched
	node.set_meta(&"_text_input_guard", true)
	if node is LineEdit:
		node.editing_toggled.connect(_on_state_maybe_changed.bind(node))
	else:
		node.focus_entered.connect(_on_state_maybe_changed.bind(true, node))
		node.focus_exited.connect(_on_state_maybe_changed.bind(false, node))
	node.tree_exiting.connect(_on_left_tree.bind(node))


func _on_state_maybe_changed(_hint: bool, c: Control):
	if _is_typing(c):
		_active[c] = true
	else:
		_active.erase(c)
	_update()


func _on_left_tree(c: Control):
	_active.erase(c)
	_update()
