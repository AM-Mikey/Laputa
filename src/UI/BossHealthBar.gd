extends TextureProgressBar

const LETTER_ATLAS := preload("res://assets/UI/BossBar/BossBarNameFont.png")
const LETTER_ROWS := [" ABCDEFGHIJKLMN", "OPQRSTUVWXYZ"]
const LETTER_SIZE = Vector2(6, 8)
const LETTER_STEP = Vector2(7, 9)
const NAME_BACK_MIN_LETTERS := 4
const NAME_LETTER_SPACING := 8

# Used for animating individual letters
const ALPHABET := "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
const LETTER_FRAME_TIME := 0.016
const SPACE_WAIT_TIME := 0.1

const FILL_SOUND_COUNT := 20 # how many times the blip sounds will play while the hp bar is going up
var last_sound_step := 0

# These are the in-between frames in the AtlasTexture to show the letter being spun the next letter
const ANIM_LETTER_CHANGE_FRAME1 := Vector2(84, 9)
const ANIM_LETTER_CHANGE_FRAME2 := Vector2(91, 9)

@export var boss: Actor = null: set = set_boss

var in_show_animation: bool = false

signal anim_bar_filled_finished
signal anim_bar_hide_finished

@onready var fill_bar: TextureProgressBar = $MainBar/TextureProgressBar
@onready var fill_cap: TextureRect = $MainBar/TextureProgressBar/FillCap
@onready var boss_bar_name_back: NinePatchRect = %BossBarNameBack

@onready var first_letter: TextureRect = boss_bar_name_back.get_node("BossBarNameLetter")
@onready var bar_top: NinePatchRect = boss_bar_name_back.get_parent()
@onready var bar_top_min_width: float = bar_top.size.x

var name_to_display: String = ""

func set_boss(val: Actor):
	if val:
		if val is Boss:
			max_value = val.max_hp
			value = val.hp
			name_to_display = val.display_name
			if name_to_display.is_empty():
				name_to_display = str(val.name)

		elif val is Enemy:
			max_value = val.hp
			value = val.hp
			name_to_display = str(val.name)
	else:
		name_to_display = ""
		max_value = 10
		value = 5
	if boss:
		if boss.hp_changed.is_connected(_on_hp_changed):
			boss.hp_changed.disconnect(_on_hp_changed)
		if boss.tree_exiting.is_connected(queue_free):
			boss.tree_exiting.disconnect(queue_free)
	if val:
		if !val.hp_changed.is_connected(_on_hp_changed):
			val.hp_changed.connect(_on_hp_changed)
		if !val.tree_exiting.is_connected(queue_free):
			val.tree_exiting.connect(queue_free)

	boss = val

func _ready():
	step = 0.0
	fill_bar.step = 0.0
	visible = false
	vs.scale_changed.connect(_on_viewport_scale_changed)
	fill_bar.resized.connect(_update_fill)
	update_ui()
	_update_fill()


func show_ui():
	prepare_boss_name_ui()
	visible = true
	animate_name(name_to_display)
	in_show_animation = true
	var hp_value = value
	value = 0.0
	last_sound_step = 0
	var tween: Tween = create_tween()
	tween.tween_property(self, "value", hp_value, 2.0)
	await tween.finished
	in_show_animation = false
	anim_bar_filled_finished.emit()

func hide_ui():
	visible = false
	await get_tree().process_frame
	anim_bar_hide_finished.emit()


### SIGNALS ###
func _on_hp_changed():
	value = boss.hp

func _on_value_changed(_value: float):
	if is_node_ready():
		_update_fill()
	if in_show_animation:
		_play_fill_sound()

func _on_viewport_scale_changed(rs_scale):
	update_ui()


### HELPERS ###

# Make room for the boss letters and sets them all to blank!
func prepare_boss_name_ui():
	
	# Remove all letters except the first one... maybe create a BossLetterNameClass so we can instantiate rather
	# than doing this weird of preserving the first letter
	for child in boss_bar_name_back.get_children():
		if child != first_letter:
			boss_bar_name_back.remove_child(child)
			child.queue_free()

	var letters := name_to_display.to_upper()
	var extra_letters := maxi(letters.length() - NAME_BACK_MIN_LETTERS, 0)
	bar_top.size.x = bar_top_min_width + extra_letters * NAME_LETTER_SPACING
	first_letter.visible = not letters.is_empty()

	for index in range(letters.length()):
		var letter_rect: TextureRect = first_letter
		if index > 0:
			letter_rect = first_letter.duplicate()
			boss_bar_name_back.add_child(letter_rect)
		letter_rect.texture = letter_texture(" ") # leave it blank until animated
		letter_rect.position = first_letter.position + Vector2(index * NAME_LETTER_SPACING, 0)

func update_ui():
	size = Vector2(get_tree().root.size) / vs.resolution_scale

func _update_fill():
	fill_bar.ratio = ratio
	var fill_ratio := fill_bar.ratio
	var cap_texture_size := fill_cap.texture.get_size()
	fill_cap.size.x = fill_bar.size.y * cap_texture_size.x / cap_texture_size.y
	fill_cap.position.x = roundf(fill_bar.size.x * fill_ratio - fill_cap.size.x / 2.0)
	fill_cap.visible = fill_ratio > 0.0

# Plays a blip each time the bar fills another 1/20th - do not play the blip every single frame!
func _play_fill_sound():
	var current_step := int(ratio * FILL_SOUND_COUNT)
	if current_step == last_sound_step:
		return

	last_sound_step = current_step
	am.play("npc_voice_normal")

func animate_letter(letter_rect: TextureRect, letter: String):
	var target := ALPHABET.find(letter.to_upper())

	if target < 0:
		letter_rect.texture = letter_texture(" ")
		await get_tree().create_timer(SPACE_WAIT_TIME).timeout
		return

	for i in range(target + 1):
		var frames := [
			letter_texture_at(ANIM_LETTER_CHANGE_FRAME1),
			letter_texture_at(ANIM_LETTER_CHANGE_FRAME2),
			letter_texture(ALPHABET[i]),
		]
		for frame in frames:
			letter_rect.texture = frame
			await get_tree().create_timer(LETTER_FRAME_TIME).timeout

func animate_name(display_name: String):
	for index in range(display_name.length()):
		var letter_rect: TextureRect = boss_bar_name_back.get_child(index)
		await animate_letter(letter_rect, display_name[index])

# Map the letter to the texture location on the AtlasTexture
func letter_origin(letter: String):
	var uppercase := letter.to_upper()
	if uppercase.length() == 1:
		for row in range(LETTER_ROWS.size()):
			var column: int = LETTER_ROWS[row].find(uppercase)
			if column >= 0:
				return Vector2(column, row) * LETTER_STEP

	return Vector2.ZERO # For now... if it's invalid character just l

# Grab the letter given the location
func letter_texture_at(origin: Vector2) -> AtlasTexture:
	var texture := AtlasTexture.new()
	texture.atlas = LETTER_ATLAS
	texture.region = Rect2(Vector2(origin), Vector2(LETTER_SIZE))
	texture.filter_clip = true
	return texture

func letter_texture(letter: String) -> AtlasTexture:
	return letter_texture_at(letter_origin(letter))
