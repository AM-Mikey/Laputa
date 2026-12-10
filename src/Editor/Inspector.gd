extends MarginContainer

const PROPERTY_BUTTON = preload("res://src/Editor/Button/PropertyButton.tscn")
const LAYER_BUTTON = preload("res://src/Editor/Button/LayerButton.tscn")
const SAVE_BUTTON = preload("res://src/Editor/Button/SaveButton.tscn")
const EXPORT = PropertyUsageFlags.PROPERTY_USAGE_SCRIPT_VARIABLE + PropertyUsageFlags.PROPERTY_USAGE_STORAGE + PropertyUsageFlags.PROPERTY_USAGE_EDITOR

@onready var w = get_tree().get_root().get_node("World")
@onready var editor = get_parent().get_parent().get_parent()

var active = null
var active_type: String
var active_property: String #only use for referencing file dialog's user
var has_selected_this_frame = false

var copied_entity = null

func _physics_process(_delta):
	display_tool_labels()
	if has_selected_this_frame:
		has_selected_this_frame = false

func exit():
	on_deselected()


### SELECTING

func on_selected(selection, selection_type, from_set = false):
	if selection.is_in_group("Previews"): return
	if has_selected_this_frame: return
	#if active == selection: return #don't reselect
	has_selected_this_frame = true

	if active: #deselect old
		if active.has_method("on_editor_deselect"): active.on_editor_deselect()
		for c in $Margin/VBox/Scroll/VBox.get_children():
			if c.is_in_group("PropertyButtons"):
				c.disabled = true
	active = selection
	active_type = selection_type
	if active: #select new
		if active.has_method("on_editor_select"): active.on_editor_select()
	display_data()
	if !from_set:
		_do_editor_grab()


func _do_editor_grab():
	var mouse_pos = w.get_global_mouse_position()
	#var grid_pos = editor.get_cell(mouse_pos)
	if active_type in ["background", "tile_map", "trigger_spawn", "vu_rect", "level", "note"]: return
	editor.pre_grab_tool = editor.active_tool
	editor.pre_grab_subtool = editor.subtool
	editor.set_tool("entity", "grab")
	editor.grab_offset = active.global_position - mouse_pos



func on_deselected():
	if active:
		if active.has_method("on_editor_deselect"): active.on_editor_deselect()
		for c in $Margin/VBox/Scroll/VBox.get_children():
			if c.is_in_group("PropertyButtons"):
				c.disabled = true
	active = null
	active_type = ""
	active_property = ""
	clear_data()
	if editor.get_node("Main/Win/Tab").current_tab == 0: #tiles
		on_selected(w.current_level.get_node("TileMap").get_node("Front"), "tile_map")


### DISPLAY DATA

func display_data():
	clear_data()
	$Margin/VBox/Label.text = active.name

	match active_type:
		"background":
			#var level_rect = active.get_node("Margin/LevelRect") #never used
			var limiter = active.level_limiter
			create_button("background_resource", limiter.background_resource.resource_path, "load")
			create_button("texture", limiter.texture.resource_path, "load")
			create_button("layers", limiter.layers, "int")
			for l in limiter.layers:
				if limiter.layer_scales.has(l): create_button("layer_scales_%s"%l, limiter.layer_scales[l], "vector2")
				else: create_button("layer_scales_%s"%l, Vector2.ZERO, "vector2")
			for l in limiter.layers:
				if limiter.layer_scales.has(l): create_button("layer_height_offsets_%s"%l, limiter.layer_height_offsets[l], "float")
				else: create_button("layer_height_offsets_%s"%l, Vector2.ZERO, "float")
			create_button("horizontal_speed", limiter.horizontal_speed, "float")
			create_button("tile_mode", limiter.tile_mode, "enum", limiter.TileMode.keys())
			create_button("back_tile_mode", limiter.back_tile_mode, "enum", limiter.TileMode.keys())
			create_save_button("background")
		"actor_spawn", "vu_actor":
			if (active_type == "vu_actor"):
				var actor_path_str: String = active.actor_path
				if (ResourceUID.has_id(ResourceUID.text_to_id(actor_path_str))):
					actor_path_str = ResourceUID.uid_to_path(actor_path_str)

				create_button("actor_path", actor_path_str, "load")
				create_properties_button(active.get_property_list().filter(func (ele): return ele["name"] not in ["actor_path", "properties"]))
				var actor_label = $Margin/VBox/Label.duplicate()
				actor_label.text = actor_path_str.split("/")[-1].rstrip(".tscn")
				$Margin/VBox/Scroll/VBox.add_child.call_deferred(actor_label)
			for p in active.properties:
				if p == "dialog_json":
					create_button("dialog_json", active.properties[p][0], "load")
				var enum_string =  active.properties[p][2]
				if enum_string != "":
					var enum_keys = Array(enum_string.split(",", false))
					if (enum_string.find(":") != -1):
						enum_keys = enum_keys.map(func (ele): return ele.split(":", false)[0])
					create_button(p, active.properties[p][0], "enum", enum_keys)
				else:
					create_button(p, active.properties[p][0], get_property_type(active.properties[p][1], false))
		"prop_spawn":
			for p in active.properties:
				if p == "switch_type" || p == "flip":
					var enum_string =  active.properties[p][2]
					var enum_keys = Array(enum_string.split(",", false))
					if (enum_string.find(":") != -1):
						enum_keys = enum_keys.map(func (ele): return ele.split(":", false)[0])
					create_button(p, active.properties[p][0], "enum", enum_keys)
				#elif p == "flip":
					#create_button("flip", active.properties[p][0], "enum", load(active.tr))
				else:
					create_button(p, active.properties[p][0], get_property_type(active.properties[p][1], false))
		"trigger_spawn":
			for p in active.properties:
				if p == "direction":
					create_button("direction", active.properties[p][0], "enum", load(active.trigger_path).instantiate().Direction.keys())
				elif p == "text":
					create_button("text", active.properties[p][0], "multiline")
				elif p == "cutscene_path":
					var cutscene_path_str: String = active.properties[p][0]
					if (ResourceUID.has_id(ResourceUID.text_to_id(cutscene_path_str))):
						cutscene_path_str = ResourceUID.uid_to_path(cutscene_path_str)
					create_button("cutscene_path", cutscene_path_str, "load")
				else:
					var enum_string =  active.properties[p][2]
					if enum_string != "":
						var enum_keys = Array(enum_string.split(",", false))
						if (enum_string.find(":") != -1):
							enum_keys = enum_keys.map(func (ele): return ele.split(":", false)[0])
						create_button(p, active.properties[p][0], "enum", enum_keys)
					else:
						create_button(p, active.properties[p][0], get_property_type(active.properties[p][1], false))
		"level":
			create_button("level_name", active.level_name, "string")
			create_button("level_type", active.level_type, "enum", active.LevelType.keys())
			#create_button("tile_set", active.tile_set.resource_path, "load")
			create_button("music", active.music, "load")
			create_button("dialog_json", active.dialog_json, "load")
		"light":
			create_properties_button(active.get_property_list())
		"tile_map":
			for layer_id in range(0, get_child_count()):
				create_layer_button(layer_id)
		"title_preview", "waypoint_local", "waypoint_global", "waypoint_global_spawn", "vu_vector", "vu_rect":
			create_properties_button(active.get_property_list())
		"note":
			create_button("text", active.text, "multiline")
			create_button("color", active.color, "color")
			create_button("big_text", active.big_text, "bool")

func get_property_type(type_flag, _is_load) -> String:
	var out = ""
	match type_flag:
		Variant.Type.TYPE_BOOL: out = "bool"
		Variant.Type.TYPE_COLOR: out = "color"
		Variant.Type.TYPE_INT: out = "int"
		Variant.Type.TYPE_FLOAT: out = "float"
		Variant.Type.TYPE_STRING: out = "string"
		Variant.Type.TYPE_VECTOR2: out = "vector2"
	#TODO: add 	"enum" and "load"
	return out



### HELPERS ###

func clear_data():
	$Margin/VBox/Label.text = ""
	for c in $Margin/VBox/Scroll/VBox.get_children():
		c.queue_free()

func create_properties_button(property_list):
	for p in property_list:
		if p["usage"] & EXPORT == EXPORT:
			if p["hint"] & PROPERTY_HINT_ENUM == PROPERTY_HINT_ENUM:
				var enum_keys = Array(p["hint_string"].split(",", false))
				if (p["hint_string"].find(":") != -1):
					enum_keys = enum_keys.map(func (ele): return ele.split(":", false)[0])
				create_button(p["name"], active.get(p["name"]), "enum", enum_keys)
			else:
				create_button(p["name"], active.get(p["name"]), get_property_type(p["type"], false))


func create_button(property, value, type = TYPE_NIL, enum_items = []):
	if property == "editor_hidden":
		return
	var button = PROPERTY_BUTTON.instantiate()
	button.property_name = property
	button.property_value = value
	button.property_type = type
	button.enum_items = enum_items
	button.is_overridden = is_spawn_property(property) and active.overridden.has(property)
	$Margin/VBox/Scroll/VBox.add_child.call_deferred(button)
	button.connect("property_changed", Callable(self, "on_property_changed"))
	button.connect("property_selected", Callable(self, "on_property_selected"))
	button.connect("property_reset", Callable(self, "on_property_reset"))

#a property stored in a spawn's properties, rather than a field of the spawn itself
func is_spawn_property(property) -> bool:
	if active_type not in ["actor_spawn", "vu_actor", "prop_spawn", "trigger_spawn"]:
		return false
	return active.properties.has(property) and "overridden" in active

func get_spawn_scene_path() -> String:
	match active_type:
		"actor_spawn", "vu_actor": return active.actor_path
		"prop_spawn": return active.prop_path
		"trigger_spawn": return active.trigger_path
	return ""

func create_layer_button(layer_id):
	var button = LAYER_BUTTON.instantiate()
	button.layer_id = layer_id
	if layer_id == editor.active_tile_map_layer:
		button.active = true
	button.tile_map = editor.tile_map
	$Margin/VBox/Scroll/VBox.add_child(button)
	button.connect("layer_changed", Callable(editor, "on_layer_changed"))
	editor.connect("layer_updated", Callable(button, "on_layer_updated"))

func create_save_button(save_target):
	var button = SAVE_BUTTON.instantiate()
	button.save_target = save_target
	$Margin/VBox/Scroll/VBox.add_child(button)
	button.connect("target_saved", Callable(self, "on_target_saved"))

func display_tool_labels():
	$Margin/VBox/HBox/Tool.text = editor.active_tool
	$Margin/VBox/HBox/Subtool.text = editor.subtool



### SIGNALS ###

func on_property_selected(property_name):
	active_property = property_name
	match active_type:
		"background":
			match property_name:
				"background_resource":
					$FileDialog.current_dir = "res://src/Background/"
					$FileDialog.set_filters(PackedStringArray(["*.tres"]))
					$FileDialog.popup()
				"texture":
					$FileDialog.current_dir = "res://assets/Background/"
					$FileDialog.set_filters(PackedStringArray(["*.png"]))
					$FileDialog.popup()
		"level":
			match property_name:
				"tile_set":
					$FileDialog.current_dir = "res://src/Tile/"
					$FileDialog.set_filters(PackedStringArray(["*.tres"]))
					$FileDialog.popup()
				"dialog_json":
					$FileDialog.current_dir = "res://src/Dialog/"
					$FileDialog.set_filters(PackedStringArray(["*.json"]))
					$FileDialog.popup()
				"music":
					$FileDialog.current_dir = "res://assets/Music/"
					$FileDialog.set_filters(PackedStringArray(["*.wav"]))
					$FileDialog.popup()
		"actor_spawn", "vu_actor":
			match property_name:
				"actor_path":
					if active_type == "vu_actor":
						var start_dir = "res://src/Actor"
						if (active.filter_team != active.ActorTeamFilter.NONE):
							if (active.filter_team == active.ActorTeamFilter.ENEMY):
								start_dir = "res://src/Actor/Enemy"
							else:
								start_dir = "res://src/Actor/NPC"
						var filter_actor = active.filter_actor.strip_edges().split(",", false)
						for i in range(0, filter_actor.size()):
							filter_actor[i] = filter_actor[i].strip_edges() + ".tscn"
						$FileDialog.current_dir = start_dir
						if (filter_actor.size() > 0):
							$FileDialog.set_filters(filter_actor)
						else:
							$FileDialog.set_filters(["*.tscn"])
						$FileDialog.popup()
				"dialog_json":
					$FileDialog.current_dir = "res://src/Dialog/"
					$FileDialog.set_filters(PackedStringArray(["*.json"]))
					$FileDialog.popup()
		"trigger_spawn":
			match property_name:
				"cutscene_path":
					$FileDialog.current_dir = "res://src/Cutscene/"
					$FileDialog.set_filters(PackedStringArray(["*.tscn", "*.gd"]))
					$FileDialog.popup()
				"level":
					$FileDialog.current_dir = "res://src/Level/"
					$FileDialog.set_filters(PackedStringArray(["*.tscn"]))
					$FileDialog.popup()

func on_property_changed(property_name, property_value):
	match active_type:
		"background":
			match property_name:
				"background_resource":
					active.level_limiter.set(property_name, ResourceLoader.load(property_value, "", ResourceLoader.CACHE_MODE_REPLACE)) #don't pull from cache
					active.level_limiter.setup_background_resource()
					active.level_limiter.setup_layers()
				"texture":
					active.level_limiter.set(property_name, load(property_value))
					active.level_limiter.setup_layers()
				"layers":
					active.level_limiter.set(property_name, property_value)
					active.level_limiter.setup_layers()
				"layers", "tile_mode", "back_tile_mode", "horizontal_speed":
					active.level_limiter.set(property_name, property_value)
					active.level_limiter.setup_layers()
			if property_name.begins_with("layer_scales_"):
				var layer_index = int(property_name.trim_prefix("layer_scales_"))
				active.level_limiter.layer_scales[layer_index] = property_value
				active.level_limiter.setup_layers()
			if property_name.begins_with("layer_height_offsets_"):
				var layer_index = int(property_name.trim_prefix("layer_height_offsets_"))
				active.level_limiter.layer_height_offsets[layer_index] = property_value
				active.level_limiter.setup_layers()

		"actor_spawn", "vu_actor":
			if (active_type == "vu_actor" and property_name in ["actor_path" , "filter_team", "filter_actor", "tag_name"]):
				active.set(property_name, property_value)
			else:
				active.properties[property_name][0] = property_value
				SpawnProperties.mark_overridden(active, property_name)
			active.on_property_changed(property_name, property_value)
		"prop_spawn", "trigger_spawn":
			active.properties[property_name][0] = property_value
			SpawnProperties.mark_overridden(active, property_name)
			active.on_property_changed(property_name, property_value)
		"level":
			match property_name:
				"tile_set":
					active.set(property_name, load(property_value))
					editor.on_TileSet_tile_set_loaded(property_value)
					editor.on_TileSet_tile_set_loaded(property_value)
				_:
					active.set(property_name, property_value)
		"light":
			active.set(property_name, property_value)
			active.setup_colors()
		#"waypoint_local", "waypoint_global":
			#active.set(property_name, property_value)
		"note":
			active.set(property_name, property_value)
			active.update_text()
		_:
			active.set(property_name, property_value)


	display_data() #to reload
	editor.e_log.lprint(str("Changed ", active_type, " ", active.name, "'s ", property_name, " to ", property_value))
	print("Changed ", active_type, " ", active.name, "'s ", property_name, " to ", property_value)



func on_property_reset(property_name):
	if !is_spawn_property(property_name):
		return
	SpawnProperties.reset_to_default(active, property_name, get_spawn_scene_path())
	active.on_property_changed(property_name, active.properties[property_name][0])
	display_data() #to reload
	editor.e_log.lprint(str("Reset ", active_type, " ", active.name, "'s ", property_name, " to the scene default"))


func on_file_selected(path):
	on_property_changed(active_property, path)


func on_target_saved(save_target):
	match save_target:
		"background":
			$SaveDialog.current_dir = "res://src/Background/"
			$SaveDialog.filters = PackedStringArray(["*.tres"])
			$SaveDialog.popup()


func _on_SaveDialog_file_selected(path: String):
	if path.begins_with("res://src/Background/"):
		var new = Background.new()
		var ll = w.current_level.get_node("LevelLimiter")
		new.texture = ll.texture
		new.layers = ll.layers
		new.layer_scales = ll.layer_scales
		new.layer_height_offsets = ll.layer_height_offsets
		new.horizontal_speed = ll.horizontal_speed
		new.tile_mode = ll.tile_mode
		new.back_tile_mode = ll.back_tile_mode
		ResourceSaver.save(new, path)
		editor.e_log.lprint(str("Saved Current Background Resource to: ", path))
		print("Saved Current Background Resource to: ", path)
		on_property_changed("background_resource", path)
