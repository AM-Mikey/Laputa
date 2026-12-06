extends Node2D

const DB = preload("res://src/Dialog/DialogBox.tscn")
const KILL_BOX = preload("res://src/Trigger/KillBox.tscn")
enum LevelType {NORMAL, PLAYERLESS_CUTSCENE}

@export var editor_hidden = false
@export var level_name: String
@export var level_type: LevelType
@export var music: String
var ignore_music_for_title: bool = false
@export_file("*.json") var dialog_json: String
@export_file("*.json") var mission_level_update: String
@export var debug_main_mission_stage_name: String
@export var side_missions_on_enter: Array[String]
@export var debug_guns_on_enter: Array[String] = []
@export var debug_topics_on_enter: Array[String] = []
@export var debug_items_on_enter: Array[String] = []
@export var debug_hp_on_enter: int
@export var controller_color_gradient: Gradient

var time_created: Dictionary

@onready var w = get_tree().get_root().get_node("World")


func _ready():
	add_to_group("Levels")
	setup_kill_box()
	if controller_color_gradient:
		oup.fade_to_gradient(controller_color_gradient) #fade directly to next gradient

	for i in $TileMap.get_children():
		i.fix_invalid_tiles()
	merge_one_way_ssp_tile()

	if !ignore_music_for_title:
		if !am.music_queue.is_empty():
			am.fade_music()
			await am.music_fadeout_finished
		else:
			await get_tree().process_frame #wait one frame for settings, so we can set audio volume
		if !w.has_node("UILayer/Title"):
			if music == "": pass
			else:
				am.play_music(music)

func merge_one_way_ssp_tile():
	for child in $Triggers.get_children():
		if (child is StaticBody2D):
			child.queue_free()

	# Generate merged ssp tilemap geometry (Assuming geometry does not have hole when merged)
	var TileTransformRadian: Dictionary = {
		0: 0,
		TileSetAtlasSource.TRANSFORM_TRANSPOSE | TileSetAtlasSource.TRANSFORM_FLIP_H: PI / 2,
		TileSetAtlasSource.TRANSFORM_FLIP_H | TileSetAtlasSource.TRANSFORM_FLIP_V: PI,
		TileSetAtlasSource.TRANSFORM_TRANSPOSE | TileSetAtlasSource.TRANSFORM_FLIP_V: 3 * PI / 2,
	}


	var used_tiles_ssp_collision: Array[PackedVector2Array] = []
	for layer: TileMapLayer in $TileMap.get_children():
		var cell_size: Vector2i = layer.tile_set.tile_size
		for cell in layer.get_used_cells():
			var cell_data: TileData = layer.get_cell_tile_data(cell)
			if not (cell_data):
				break
			var number_of_cell_polygon: int = cell_data.get_collision_polygons_count(1)
			if number_of_cell_polygon > 0:
				var rotated_flag: int = layer.get_cell_alternative_tile(cell) & (TileSetAtlasSource.TRANSFORM_TRANSPOSE | TileSetAtlasSource.TRANSFORM_FLIP_H | TileSetAtlasSource.TRANSFORM_FLIP_V)
				for p_idx in range(number_of_cell_polygon):
					var cell_polygon: PackedVector2Array = cell_data.get_collision_polygon_points(1, p_idx)
					var transformed_polygon: PackedVector2Array = []
					if (TileTransformRadian.has(rotated_flag)):
						var rotated_radian: float = TileTransformRadian[rotated_flag]
						for point in cell_polygon:
							transformed_polygon.append(point.rotated(rotated_radian) + (Vector2(cell) + Vector2.ONE / 2) * Vector2(cell_size))
					else:
						var flipped_normal = Vector2.ONE
						match rotated_flag:
							TileSetAtlasSource.TRANSFORM_FLIP_H:
								flipped_normal = Vector2(-1, 1)
							TileSetAtlasSource.TRANSFORM_FLIP_V:
								flipped_normal = Vector2(1, -1)
							TileSetAtlasSource.TRANSFORM_TRANSPOSE:
								flipped_normal = Vector2(-1, -1)
						for point in cell_polygon:
							transformed_polygon.append(point * flipped_normal + (Vector2(cell) + Vector2.ONE / 2) * Vector2(cell_size))
					used_tiles_ssp_collision.append(transformed_polygon)

	var merged_polygon: Array[PackedVector2Array] = []
	var old_size: int = used_tiles_ssp_collision.size() + 1
	while (old_size > used_tiles_ssp_collision.size()):
		old_size = used_tiles_ssp_collision.size()
		if (used_tiles_ssp_collision.size() < 2):
			break
		var polygon_a = used_tiles_ssp_collision.pop_back()
		var polygon_b = used_tiles_ssp_collision.pop_back()
		merged_polygon.append_array(Geometry2D.merge_polygons(polygon_a, polygon_b))
		while (used_tiles_ssp_collision.size() > 0):
			var new_polygon_in_merge = true
			for i in range(merged_polygon.size()):
				polygon_a = merged_polygon[i]
				polygon_b = used_tiles_ssp_collision[used_tiles_ssp_collision.size() - 1]
				var res_polygon = Geometry2D.merge_polygons(polygon_a, polygon_b)
				if (res_polygon.size() == 1):
					merged_polygon[i] = res_polygon[0]
					used_tiles_ssp_collision.pop_back()
					new_polygon_in_merge = false
					break
			if (new_polygon_in_merge):
				merged_polygon.append(used_tiles_ssp_collision.pop_back())
		used_tiles_ssp_collision = merged_polygon
		merged_polygon = []

	if get_node_or_null("SSPMerges"):
		$SSPMerges.free()
	var static_body: StaticBody2D = StaticBody2D.new()
	static_body.name = "SSPMerges"
	static_body.collision_layer = 0
	static_body.set_collision_layer_value(10, true)
	add_child(static_body)

	for polygon in used_tiles_ssp_collision:
		var polygon_node: CollisionPolygon2D = CollisionPolygon2D.new()
		polygon_node.polygon = polygon
		polygon_node.one_way_collision = true
		static_body.add_child(polygon_node)


#conversation comes from MissionSystem.get_level_enter_conversation()
func do_conversation_on_enter(conversation: String, _hide_player = false): #TODO: implement the player hidden + switch camera option
	await get_tree().process_frame
	if f.db(): #clear old dialog box if there is one, and wait for it to close so only one box exists
		await f.db().exit()

	var dialog_box = DB.instantiate()
	dialog_box.connect("dialog_finished", Callable(self, "on_dialog_finished"))
	w.dll.add_child(dialog_box)
	dialog_box.start_level_enter_conversation(conversation)


func setup_kill_box():
	var ll = get_node("LevelLimiter")
	var forgiveness_bottom = 64
	var forgiveness_top = 128
	var forgiveness_side = 128
	var box_thickness = 5.0
	var level_rect = ll.get_level_rect()

	for dir in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		var kill_box = KILL_BOX.instantiate()
		var kill_box_shape = RectangleShape2D.new() # For some reason, using WorldBoundary2D will just instantly kill the player

		kill_box.name = "KillBoundary"
		var forgiveness = 0
		match dir:
			Vector2.UP:
				kill_box_shape.size = Vector2(level_rect.size.x + (forgiveness_side + box_thickness) * 2.0, box_thickness)
				kill_box.name += "U"
				forgiveness = forgiveness_top
			Vector2.DOWN:
				kill_box_shape.size = Vector2(level_rect.size.x + (forgiveness_side + box_thickness) * 2.0, box_thickness)
				kill_box.name += "D"
				forgiveness = forgiveness_bottom
			Vector2.LEFT:
				kill_box_shape.size = Vector2(box_thickness, level_rect.size.y + forgiveness_top + forgiveness_bottom + box_thickness * 2.0)
				kill_box.name += "L"
				forgiveness = forgiveness_side
			Vector2.RIGHT:
				kill_box_shape.size = Vector2(box_thickness, level_rect.size.y + forgiveness_top + forgiveness_bottom + box_thickness * 2.0)
				kill_box.name += "R"
				forgiveness = forgiveness_side
		kill_box.global_position = level_rect.get_center() + level_rect.size / 2.0 * dir + (forgiveness + box_thickness / 2.0) * dir
		kill_box.get_node("CollisionShape2D").shape = kill_box_shape
		$Triggers.add_child(kill_box)

func exit_level():
	queue_free()

func save_changes():
	var ll = get_node("LevelLimiter")
	ll.background_resource.texture = ll.texture
	ll.background_resource.layers = ll.layers
	ll.background_resource.layer_scales = ll.layer_scales
	ll.background_resource.layer_height_offsets = ll.layer_height_offsets
	ll.background_resource.horizontal_speed = ll.horizontal_speed
	ll.background_resource.tile_mode = ll.tile_mode
	ll.background_resource.back_tile_mode = ll.back_tile_mode

func on_dialog_finished():
	pass
