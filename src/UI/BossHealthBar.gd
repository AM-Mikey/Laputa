extends Control

const NAME_BACK_MIN_LETTERS := 4

const ALPHANUMERIC := "ABCDEFGHIJKLMNOPQRSTUVWXYZ1234567890"


const FRAMES_PER_SPIN := 3  # 3 frames total for slot transition 1, slot transition 2, and then letter
const SECRET_HOLD_FRAMES := 2 # the secret word appears for this amount of frames

const SPINS_BETWEEN_REVEALS := 2 # spins between one letter revealing and the next


const FILL_SOUND_COUNT := 20 # how many times the blip sounds will play while the hp bar is going up
var last_sound_step := 0

@export var boss: Actor = null: set = set_boss
@export var secret_word: String = "Laputa Team"
@export var secret_frame: int = 24 # frame the secret appears on

var in_show_animation: bool = false

signal anim_bar_filled_finished
signal anim_bar_hide_finished

@onready var fill_bar: TextureProgressBar = $MainBar/TextureProgressBar
@onready var fill_cap: TextureRect = $MainBar/TextureProgressBar/FillCap
@onready var boss_bar_name_back: NinePatchRect = %BossBarNameBack

@onready var letter_row: HBoxContainer = boss_bar_name_back.get_node("NameLetters")
@onready var letter_template: Label = letter_row.get_node("BossBarNameLetter")
@onready var bar_top: NinePatchRect = boss_bar_name_back.get_parent()
@onready var bar_top_min_width: float = bar_top.size.x

var name_to_display: String = ""
var name_letters: Array[Label] = []

func set_boss(val: Actor):
	if val:
		if val is Boss:
			name_to_display = val.display_name
			if name_to_display.is_empty():
				name_to_display = str(val.name)

		elif val is Enemy:
			name_to_display = str(val.name)
	else:
		name_to_display = ""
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
	if is_node_ready():
		_sync_boss_hp()

func _ready():
	visible = false
	for preview_letter: Label in letter_row.get_children():
		preview_letter.hide()
	vs.scale_changed.connect(_on_viewport_scale_changed)
	fill_bar.resized.connect(_update_fill)
	update_ui()
	if boss:
		_sync_boss_hp()
	_update_fill()


func show_ui():
	prepare_boss_name_ui()
	visible = true
	animate_name(name_to_display.to_upper())
	var hp_value := fill_bar.value
	fill_bar.value = 0.0
	last_sound_step = 0
	in_show_animation = true
	var tween: Tween = create_tween()
	tween.tween_property(fill_bar, "value", hp_value, 2.0)
	await tween.finished
	in_show_animation = false
	anim_bar_filled_finished.emit()

func hide_ui():
	visible = false
	await get_tree().process_frame
	anim_bar_hide_finished.emit()


### SIGNALS ###
func _sync_boss_hp():
	if boss is Boss:
		fill_bar.max_value = boss.max_hp
		fill_bar.value = boss.hp
	elif boss is Enemy:
		fill_bar.max_value = boss.hp
		fill_bar.value = boss.hp
	elif not boss:
		fill_bar.max_value = 10
		fill_bar.value = 5


func _on_hp_changed():
	if is_node_ready():
		fill_bar.value = boss.hp

func _on_value_changed(_value: float):
	if is_node_ready():
		_update_fill()
	if in_show_animation:
		_play_fill_sound()

func _on_viewport_scale_changed(rs_scale):
	update_ui()


### HELPERS ###

# Make room for the name and start each letter blank
func prepare_boss_name_ui():
	
	# Remove the old letters before building the new name
	for label in name_letters:
		label.hide()
		label.queue_free()
	name_letters.clear()
	

	var letter_count = name_to_display.to_upper().length()
	var extra_letters = maxi(letter_count - NAME_BACK_MIN_LETTERS, 0)
	var separation = letter_row.get_theme_constant("separation")
	var slot_width = letter_template.custom_minimum_size.x + separation
	
	bar_top.size.x = bar_top_min_width + (extra_letters * slot_width)

	# Now create the list of labels to store the letters
	for _index in range(letter_count):
		var label = letter_template.duplicate() as Label
		label.text = ""
		letter_row.add_child(label)
		label.show()
		name_letters.append(label)

func update_ui():
	size = Vector2(get_tree().root.size) / vs.resolution_scale

func _update_fill():
	var fill_ratio := fill_bar.ratio
	var cap_texture_size := fill_cap.texture.get_size()
	fill_cap.size.x = fill_bar.size.y * cap_texture_size.x / cap_texture_size.y
	fill_cap.position.x = roundf(fill_bar.size.x * fill_ratio - fill_cap.size.x / 2.0)
	fill_cap.visible = fill_ratio > 0.0

# Plays a blip each time the bar fills another 1/20th - do not play the blip every single frame!
func _play_fill_sound():
	var current_step := int(fill_bar.ratio * FILL_SOUND_COUNT)
	if current_step == last_sound_step:
		return

	last_sound_step = current_step
	am.play("npc_voice_normal")



func animate_name(display_name: String):
	# Spins before the first letter is revealed (always after the secret)
	var first_reveal_spins := ceili(secret_end_frame() / float(FRAMES_PER_SPIN))
	for index in range(display_name.length()):
		var label := name_letters[index]
		# iterate through the display name and secret letter at the same time
		var letter := display_name[index]
		var secret_letter := secret_word[index] if index < secret_word.length() else " "
		var spins := first_reveal_spins + (index * SPINS_BETWEEN_REVEALS)
		animate_letter(label, letter, spins, secret_letter.to_upper())

func secret_end_frame():
	return secret_frame + SECRET_HOLD_FRAMES

func animate_letter(label: Label, letter: String, spins: int, secret_letter: String):
	var flip: AnimatedSprite2D = label.get_node("LetterFlip")
	var target = ALPHANUMERIC.find(letter)
	var frame_offset = randi_range(0, FRAMES_PER_SPIN - 1)
	var reveal_frame = (spins * FRAMES_PER_SPIN) + frame_offset
	
	for frame in range(reveal_frame + 1):
		flip.hide()
		var is_frame_between = frame >= secret_frame and frame < secret_end_frame()
		var is_secret_time := not secret_word.is_empty() and is_frame_between
		if is_secret_time:
			label.text = secret_letter
		elif frame >= reveal_frame:
			label.text = letter
		elif target < 0:
			label.text = ""
		else:
			_show_spin_frame(label, flip, target, reveal_frame - frame)

		await get_tree().process_frame

func _show_spin_frame(label: Label, flip: AnimatedSprite2D, target: int, frames_until_reveal: int) -> void:
	# Check the spin frame where we have animated_slot_frame1, animated_slot_frame2, and the letter
	var spin_frame = posmod(-frames_until_reveal, FRAMES_PER_SPIN)
	
	# Get the slot animated frame
	if spin_frame < FRAMES_PER_SPIN - 1:
		label.text = "" # don't show the letter if showing animated slot frame
		flip.frame = spin_frame
		flip.show()
	else:
		var spins_left = ceili(float(frames_until_reveal) / FRAMES_PER_SPIN)
		var spin_letter_index = target - spins_left
		label.text = ALPHANUMERIC[posmod(spin_letter_index, ALPHANUMERIC.length())]
