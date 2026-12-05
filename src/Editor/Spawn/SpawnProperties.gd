class_name SpawnProperties
#Shared by ActorSpawn, PropSpawn, TriggerSpawn and VUActor.
#A spawn's `properties` holds every exported property of its scene as [value, type, enum_hint_string], so the Inspector can show them all.

const VERSION = 1 #spawns at this version track overrides

const EXPORTED = 4102 #PROPERTY_USAGE_SCRIPT_VARIABLE | PROPERTY_USAGE_STORAGE | PROPERTY_USAGE_EDITOR


static func is_exported(p: Dictionary) -> bool:
	return p["usage"] & EXPORTED == EXPORTED

static func is_exported_prop(p: Dictionary) -> bool:
	return p["usage"] == 4102 || p["usage"] == 69638

static func get_hidden(scene: Node) -> Array: #Spawns don't store or set these
	if scene != null and scene.has_method("get_editor_hidden_properties"):
		return scene.get_editor_hidden_properties()
	return []

static func make_entry(scene: Node, p: Dictionary) -> Array:
	return [scene.get(p["name"]), p["type"], p["hint_string"] if p["hint"] == PROPERTY_HINT_ENUM else ""]


#Brings a placed spawn up to date with its scene. Run whenever the editor opens or the spawn's scene changes.
#- properties added to the scene appear with the scene's value, not overridden
#- properties removed from the scene (or no longer exported, or hidden) are dropped, along with their override
#- an override whose type changed is converted when that's lossless in meaning (int/float, String/StringName), otherwise dropped
static func refresh(spawn: Node, scene: Node, exported: Callable):
	if spawn.properties_version < VERSION: #saved before override tracking
		spawn.overridden = find_overrides(spawn.properties, scene, exported)
		spawn.properties_version = VERSION
	spawn.properties = rebuild(spawn.properties, spawn.overridden, scene, exported, spawn.name)
	for p_name in spawn.overridden.duplicate():
		if !spawn.properties.has(p_name):
			spawn.overridden.erase(p_name)


static func rebuild(old_properties: Dictionary, overridden: Array, scene: Node, exported: Callable, spawn_name := "") -> Dictionary:
	var out = {}
	var hidden = get_hidden(scene)
	for p in scene.get_property_list():
		if !exported.call(p) or hidden.has(p["name"]):
			continue
		var p_name = p["name"]
		if overridden.has(p_name) and old_properties.has(p_name):
			var value = fit_to_type(old_properties[p_name][0], p["type"])
			if value is Array and value.is_empty(): #[] = can't convert
				push_warning("%s: stored %s (%s) no longer fits its type, using the scene's value" % [spawn_name, p_name, var_to_str(old_properties[p_name][0])])
				overridden.erase(p_name)
				out[p_name] = make_entry(scene, p)
			else:
				out[p_name] = [value[0], p["type"], p["hint_string"] if p["hint"] == PROPERTY_HINT_ENUM else ""]
		else:
			out[p_name] = make_entry(scene, p)
	return out


#Returns [value] converted to the property's type, or [] when it can't be
static func fit_to_type(value, type: int) -> Array:
	var value_type = typeof(value)
	if type == TYPE_NIL or value_type == type: #untyped export, or same type
		return [value]
	if type == TYPE_OBJECT and value == null:
		return [value]
	var numbers = [TYPE_INT, TYPE_FLOAT]
	var strings = [TYPE_STRING, TYPE_STRING_NAME]
	if (type in numbers and value_type in numbers) or (type in strings and value_type in strings):
		return [type_convert(value, type)]
	return []


#For spawns saved before override tracking: a stored value is an override when it differs from the scene's current value.
#Stored names the scene no longer exports but can still set (a plain var) are kept as overrides too, since the old
#spawn() set them. Names it can't set at all (removed, or now a const) did nothing before and are dropped.
static func find_overrides(properties: Dictionary, scene: Node, exported: Callable) -> Array[String]:
	var out: Array[String] = []
	var exported_names = []
	var settable_names = [] #constants are not in the property list, though `in` finds them
	for p in scene.get_property_list():
		settable_names.append(p["name"])
		if exported.call(p):
			exported_names.append(p["name"])
	var hidden = get_hidden(scene)
	for p_name in properties:
		if hidden.has(p_name):
			continue
		if !exported_names.has(p_name):
			if settable_names.has(p_name):
				out.append(p_name)
		elif !values_equal(properties[p_name][0], scene.get(p_name)):
			out.append(p_name)
	return out


static func values_equal(a, b) -> bool:
	var number_types = [TYPE_INT, TYPE_FLOAT]
	if typeof(a) in number_types and typeof(b) in number_types:
		return is_equal_approx(float(a), float(b))
	if (typeof(a) == TYPE_STRING or typeof(a) == TYPE_STRING_NAME) and (typeof(b) == TYPE_STRING or typeof(b) == TYPE_STRING_NAME):
		return String(a) == String(b)
	if typeof(a) != typeof(b):
		return false
	if a is Resource and b is Resource: #same file, or a copy stored inside the level with the same contents
		return a == b or (a.resource_path != "" and a.resource_path == b.resource_path) or var_to_str(a) == var_to_str(b)
	return a == b


#Names to set on the spawned node (the freshly instantiated scene, to leave out its hidden properties)
static func get_applied(properties: Dictionary, overridden: Array, version: int, scene: Node = null) -> Array:
	var hidden = get_hidden(scene)
	var names = properties.keys() if version < VERSION else overridden
	return names.filter(func(p_name): return properties.has(p_name) and !hidden.has(p_name))


static func mark_overridden(spawn: Node, p_name: String):
	if !spawn.overridden.has(p_name):
		spawn.overridden.append(p_name)


static func reset_to_default(spawn: Node, p_name: String, scene_path: String):
	spawn.overridden.erase(p_name)
	if !spawn.properties.has(p_name) or scene_path == "":
		return
	var scene = load(scene_path).instantiate()
	spawn.properties[p_name][0] = scene.get(p_name)
	scene.free()
