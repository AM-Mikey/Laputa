extends Control

signal dialog_finished

@export var do_delay = true
var print_delay: float = 0.03
var punctuation_delay: float = 0.3
#var auto_input_delay = 0.5
var do_print_sfx = true
var print_sfx = "npc_voice_normal"

var busy = false #executing commands, ignore input
var awaiting_merge = false
var do_force_end = false
var end_via_subprint = false
var subprint_json
var subprint_conversation
var auto_input = false
var active = false #actively printing
var print_session := 0 #increments every time we start printing
var tracked_conversation := "" #conversation being shown, recorded as read when it finishes
var mission_menu_choices: Array = [] #options shown by /mission_menu: the choices from NPC.get_talk_choices(), or a Topics submenu's choices
var pending_mission_menu := false #insert /mission_menu into the next conversation that starts printing
var current_dialog_json
var current_text_array
var text_stripped_of_commands
var step := 0 #step in printing dialog
var character_shown_count := 0
var character_is_newline_count := 0
var character_is_bbcode_count := 0
#var carat_visible_character_size := 2
var is_sign = false
var is_flavor = false
var is_exiting = false

var scroll_tween: Tween
var last_pushed_line := -1

var flash_original_text = ""
enum {FLASH_NONE, FLASH_NORMAL, FLASH_END}
var flash_type = FLASH_NONE
var flash_step: int = 0
var dl: Node


@onready var w = get_tree().get_root().get_node("World")
@onready var pc = f.pc()


func _ready():
	for e in get_tree().get_nodes_in_group("Enemies"):
		e.disable()

	$NPC.visible = false
	$Flat.visible = false
	$Response.visible = false
	$Name.visible = false
	$Face.visible = false
	$Options.visible = false

	vs.connect("scale_changed", Callable(self, "_resolution_scale_changed"))
	_resolution_scale_changed()

func start_printing(dialog_json, conversation: String, next_state = "inspect", skip_align = false):
	print_session += 1
	current_dialog_json = dialog_json
	active = true
	var dialog = _load_dialog_json(dialog_json)
	conversation = conversation.to_lower()

	if !dialog.has(conversation): #null convo
		printerr("ERROR: No conversation in file: ", dialog_json, " with name: ", conversation)
		exit()
		return
	else:
		current_text_array = split_text(dialog[conversation]) #contains array of: command, newline as blank string, text string
		if pending_mission_menu:
			pending_mission_menu = false
			insert_command_on_last_line("/mission_menu")
		text_stripped_of_commands = get_text_stripped_of_commands(0)

	#a conversation chained in an open box (after a menu choice, subprint) swaps backgrounds instead of showing both
	var box = $NPC if get_text_array_starts_with_face() else $Flat
	if !change_background(box):
		box.visible = true
	dl = $NPC/DialogNPC if box == $NPC else $Flat/DialogFlat
	dl.text = ""
	dl.scroll_to_line(0) #don't keep the previous conversation's scroll
	last_pushed_line = -1

	if !skip_align: align_box()
	pc.mm.cached_state = pc.mm.current_state
	pc.mm.change_state(next_state)
	dl.text = text_stripped_of_commands
	dl.visible_characters = 0
	run_text_array(current_text_array, print_session)


#dialog_json = "" plays from the level's dialog json; NPC menu prompts and topic replies come from the NPC's own json
func start_npc_conversation(conversation: String, skip_align = false, dialog_json = ""):
	tracked_conversation = conversation
	start_printing(get_dialog_json_or_level(dialog_json), conversation, "inspect", skip_align)


func get_dialog_json_or_level(dialog_json: String) -> String:
	return dialog_json if dialog_json != "" else w.current_level.dialog_json


#Plays a level-enter conversation as a cutscene; it is recorded as read when it finishes, so it plays once.
func start_level_enter_conversation(conversation: String):
	tracked_conversation = conversation
	start_printing(w.current_level.dialog_json, conversation, "cutscene")


#Plays a DialogCue's conversation from the level's dialog json; recorded as read when it finishes, so it plays once.
#Juniper is put in inspect, as in NPC conversations, so commands like /pcanim and /stage work.
func start_dialog_cue_conversation(conversation: String):
	tracked_conversation = conversation
	start_printing(w.current_level.dialog_json, conversation, "inspect")


#Plays the NPC's menu prompt conversation, then an options menu with one option per choice (plus Never Mind).
#The prompt is never recorded as read; the chosen conversation is once it finishes.
func start_npc_menu(prompt_conversation: String, choices: Array, dialog_json = "", skip_align = false):
	mission_menu_choices = choices
	pending_mission_menu = true
	tracked_conversation = ""
	start_printing(get_dialog_json_or_level(dialog_json), prompt_conversation, "inspect", skip_align)


#Plays one of NPC.get_talk_choices(): a conversation, or a submenu (Topics) with its own prompt and choices
func play_npc_choice(choice: Dictionary, skip_align = false):
	if choice.has("submenu"):
		start_npc_menu(choice["submenu_prompt"], choice["submenu"], choice.get("dialog_json", ""), skip_align)
	else:
		start_npc_conversation(choice["conversation"], skip_align, choice.get("dialog_json", ""))


#Called by Options when the player picks a mission menu option (Never Mind is handled by Options itself).
func on_mission_menu_selected(index: int):
	if index < 0 or index >= mission_menu_choices.size():
		printerr("ERROR: mission menu option out of range: ", index)
		exit()
		return
	var choice = mission_menu_choices[index]
	mission_menu_choices = []
	reset_for_new_conversation()
	play_npc_choice(choice, true)


func start_printing_sign(text: String):
	print_session += 1
	$Flat.visible = true
	#size = Vector2(384, 78)
	_resolution_scale_changed() #to update after size
	dl = $Flat/DialogFlat
	dl.text = ""
	dl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	active = true
	do_delay = false
	auto_input = true
	is_sign = true
	current_text_array = split_text(text) #contains array of: command, newline as blank string, text string
	text_stripped_of_commands = get_text_stripped_of_commands(0)
	align_box()
	pc.mm.cached_state = pc.mm.current_state
	pc.mm.change_state("inspect")
	dl.text = text_stripped_of_commands
	#dl.visible_characters = 0
	#run_text_array(current_text_array) #this would alow the text to scroll, otherwise we can just print as is without these two lines


func start_printing_flavor_text(text: String):
	print_session += 1
	$Flat.visible = true
	#size = Vector2(384, 78)
	_resolution_scale_changed() #to update after size
	dl = $Flat/DialogFlat
	dl.text = ""
	active = true
	is_flavor = true
	current_text_array = split_text(text) #contains array of: command, newline as blank string, text string
	text_stripped_of_commands = get_text_stripped_of_commands(0)
	align_box()
	pc.mm.cached_state = pc.mm.current_state
	pc.mm.change_state("inspect")
	dl.text = text_stripped_of_commands
	dl.visible_characters = 0
	run_text_array(current_text_array, print_session)


func _load_dialog_json(dialog_json) -> Dictionary: #loads json and converts it into a dictionary
	var file = FileAccess.open(dialog_json, FileAccess.READ)
	var loaded_text = file.get_as_text().replace("\r\n", "\n") #replace long newlines with short ones
	var json = JSON.new()
	json.parse(loaded_text)
	var out = json.get_data()
	return out


func split_text(text) -> Array:
	var out = []
	if !is_sign:
		text = text.strip_edges().replace("\t", "") #remove first and last newlines, remove tabulation
	var regex = RegEx.new()
	regex.compile(r'(*NOTEMPTY)(?=\/)(\S*)(?=\r?\n|$| )|(?! )([^\r\n]+?)(?= \/|\r?\n|$)|(\r?\n)')
	for result in regex.search_all(text):
		out.append(result.get_string())
	return restore_command_spacing(out)

func restore_command_spacing(tokens: Array) -> Array:
	#reinsert exactly one space wherever a run of commands separates two text tokens on the same line.
	var out = []
	var pending_command := false
	var has_prior_text_this_line := false
	for token in tokens:
		if token.begins_with("/"):
			pending_command = true
			out.append(token)
			continue
		var is_newline = token == "\n" or token == "\r\n" or token == ""
		if pending_command and has_prior_text_this_line and !is_newline:
			out.append(" ")
		out.append(token)
		pending_command = false
		has_prior_text_this_line = !is_newline
	return out


func get_text_stripped_of_commands(from_step: int, stop_at_branch := false) -> String:
	var out = ""
	var array_of_desirable_text = PackedStringArray([])
	var step_index := 0
	for i in current_text_array:
		if step_index < from_step:
			pass
		elif stop_at_branch and (i.begins_with("/db,") or i == "/m"):
			break #don't let prompt text (yn/options/topics) bleed into the branch replies that follow it
		elif !i.contains("/"):
			array_of_desirable_text.append(i)
		step_index += 1
	out = out.join(array_of_desirable_text)
	#print(out)
	return out

func get_prompt_visible_characters(from_step: int) -> int:
	#character_shown_count is an absolute index into the text starting at step 0.
	#When we rebuild a shorter string starting at from_step (see get_text_stripped_of_commands
	#above), we need to subtract however many characters were already shown *before* from_step
	#so the new dl.visible_characters lines up with the new, shorter dl.text.
	var shown_before := 0
	var step_index := 0
	for i in current_text_array:
		if step_index >= from_step:
			break
		elif !i.contains("/"):
			shown_before += i.length()
		step_index += 1
	return character_shown_count - shown_before

func get_branch_text(from_step: int) -> String:
	var out := PackedStringArray([])
	var step_index := 0
	for i in current_text_array:
		if step_index >= from_step:
			if i.begins_with("/db,") or i == "/m":
				break
			elif !i.contains("/"):
				out.append(i)
		step_index += 1
	return "".join(out)

func run_text_array(text_array, saved_print_session, from_input := false): #step is always the next step ready to do, not the one just done
	if saved_print_session != print_session: return #avoid printing if we start a newer session
	if step == text_array.size() || do_force_end:
		if end_via_subprint:
			setup_subprint_conversation()
			return
		active = false
		set_npcs_talking(false)
		if $Options.is_entering or $Options.is_displaying: #a prompt that ends in a menu: the options are the input, no end caret
			return
		if !is_sign:
			flash_type = FLASH_END
			flash_original_text = dl.text
			$FlashTimer.start(0.1)
		return
	var string = text_array[step]

	if string.begins_with("/"):
		var command_is_first = true if step == 0 else false
		await $CommandHandler.parse_command(string.lstrip("/"), command_is_first)
		if saved_print_session != print_session: return #avoid printing if we start a newer session
		step += 1
		#print("step: ", step)
		run_text_array(text_array, saved_print_session)

	elif string == "\n" or string == "\r\n" or string == "":
		if auto_input:
			await prepare_auto_input()
			if saved_print_session != print_session: return #avoid printing if we start a newer session
			from_input = true
		if from_input:
			step += 1
			character_shown_count += 1
			character_is_newline_count += max(string.length() - 1, 0)
			#print("step: ", step)
			run_text_array(text_array, saved_print_session)
		else:
			active = false #otherwise it sets active == false and ends the loop
			set_npcs_talking(false)
			if !is_sign:
				flash_type = FLASH_NORMAL
				flash_original_text = dl.text
				$FlashTimer.start(0.3)
				dl.text = flash_original_text.insert(get_raw_index(), "  ")
				dl.visible_characters += 2
				#print("starting carat")

	else:
		await run_text_string(string, saved_print_session)
		if saved_print_session != print_session: return #avoid printing if we start a newer session
		step += 1
		print("step: ", step)
		run_text_array(text_array, saved_print_session)


func run_text_string(string, saved_print_session):
	var current_character_string_index = 0
	set_npcs_talking(true)
	for character in string:
		if saved_print_session != print_session: return #avoid printing if we start a newer session
		var is_last_character = current_character_string_index == string.length() - 1
		dl.visible_characters = character_shown_count + 1
		character_shown_count += 1
		check_line_overflow(character_shown_count - 1)
		if do_delay:
			if do_print_sfx:
				am.play(print_sfx)
			if is_last_character:
				return
			elif character in [",", ".", "?", "!", ":", ";"]:
				await get_tree().create_timer(punctuation_delay, true, false).timeout
			else:
				await get_tree().create_timer(print_delay, true, false).timeout
		else: #no delay
			if is_last_character:
				return
		current_character_string_index += 1

func _on_flash_timer_timeout():
	if busy: return
	if flash_type == FLASH_NORMAL:
		match flash_step:
			0:
				dl.text = flash_original_text.insert(get_raw_index(), " §") #needs to add cinc because windows probably treats it as two characters
			1:
				dl.text = flash_original_text.insert(get_raw_index(), "  ") #needs to add cinc because windows probably treats it as two characters
		flash_step = (flash_step + 1) % 2

	elif flash_type == FLASH_END:
		dl.visible_characters += 2
		match flash_step:
			0:
				dl.text = flash_original_text.insert(get_raw_index(), "[color=goldenrod] ¤[/color]")
				$FlashTimer.wait_time = 0.1
			1:
				dl.text = flash_original_text.insert(get_raw_index(), "[color=goldenrod] €[/color]")
				$FlashTimer.wait_time = 0.075
			2:
				dl.text = flash_original_text.insert(get_raw_index(), "[color=goldenrod] £[/color]")
				$FlashTimer.wait_time = 0.1
			3:
				dl.text = flash_original_text.insert(get_raw_index(), "[color=goldenrod] ¢[/color]")
				$FlashTimer.wait_time = 0.2
		flash_step = (flash_step + 1) % 4


func _input(event):
	if event.is_action_pressed("ui_accept") && !busy: #bypass inp.can_act
		if $Options.is_entering || $Options.is_displaying || $Options.is_exiting: return #so it doesn't input
		if is_sign:
			exit()
		elif awaiting_merge:
			awaiting_merge = false
			$CommandHandler.seek("/m")
		elif active: #if already active, speed text up
			do_delay = false
		else:
			check_line_overflow(character_shown_count + 1)
			progress_text()

func prepare_auto_input():
	await get_tree().create_timer(print_delay, true, false).timeout #auto_input_delay
	if awaiting_merge:
		awaiting_merge = false
		$CommandHandler.seek("/m")
	else:
		check_line_overflow(character_shown_count + 1)

func progress_text():
	if step == current_text_array.size() || do_force_end:
		mark_tracked_conversation_read()
		if end_via_subprint:
			setup_subprint_conversation()
		else:
			exit() #one talk = one conversation; chain further content inside it with /subprint
		return
	do_delay = true
	active = true
	$FlashTimer.stop()
	flash_step = 0
	dl.visible_characters -= 2
	dl.text = flash_original_text
	run_text_array(current_text_array, print_session, true)

#Records the tracked conversation that just finished in the player's read conversations.
#Not called when the box is closed early (level change, death), so an interrupted conversation stays unread.
func mark_tracked_conversation_read():
	if tracked_conversation == "":
		return
	var pc_node = f.pc()
	if pc_node != null and is_instance_valid(w.current_level):
		pc_node.mark_conversation_read(w.current_level.level_name, tracked_conversation)
	tracked_conversation = ""


func reset_for_new_conversation():
	do_delay = true #choosing an option speeds the prompt up, the next conversation types normally again
	flash_type = FLASH_NONE
	last_pushed_line = -1
	do_force_end = false
	end_via_subprint = false
	awaiting_merge = false
	$FlashTimer.stop()
	flash_step = 0
	dl.text = ""
	dl.visible_characters = 0
	character_shown_count = 0
	character_is_newline_count = 0
	character_is_bbcode_count = 0
	step = 0

func request_subprint(json_path: String, conversation: String): #NOTE: provides no protection against interrupted commands
	subprint_json = json_path
	subprint_conversation = conversation
	do_force_end = true
	end_via_subprint = true
	setup_subprint_conversation()

func setup_subprint_conversation():
	print("starting subprint conversation")
	reset_for_new_conversation()

	var dialog_json
	if subprint_json != null:
		dialog_json = subprint_json
	else:
		dialog_json = current_dialog_json
	start_printing(dialog_json, subprint_conversation, "inspect", true)


func exit():
	if is_exiting: return
	is_exiting = true
	emit_signal("dialog_finished")
	for n in get_tree().get_nodes_in_group("NPCs"): #drop any /npcanim pose the conversation didn't reset
		if n.has_method("clear_override_animation"): n.clear_override_animation()
	if is_instance_valid(pc):
		pc.mm.change_state("run") #change to run so we don't continue a jump
	for e in get_tree().get_nodes_in_group("Enemies"):
		e.enable()
	await align_out()
	if f.hud():
		f.hud().visible = true
	queue_free()



### HELPERS

#Talk while text reveals, TalkStop once it's done, for the NPC this conversation is with
func set_npcs_talking(talking: bool):
	for n in get_tree().get_nodes_in_group("NPCs"):
		if n.get("state") == "talk" and n.has_method("set_talking"):
			n.set_talking(talking)

func align_box():
	var world_view_size = get_tree().get_root().size / vs.resolution_scale #the game world's view, for comparing world positions
	var viewport_size = get_tree().get_root().size / vs.dialog_resolution_scale #the DialogLayer's space, which this box is placed in
	var pc_pos = pc.global_position
	var camera = get_viewport().get_camera_2d()
	var camera_center = camera.get_screen_center_position()


	var tween = create_tween()
	var tween2 = create_tween()
	if pc_pos.y < camera_center.y + (world_view_size.y / 6): #bottom
		position.y = viewport_size.y
		tween.tween_property(self, "position", Vector2(position.x, viewport_size.y - (size.y + 16)), 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		modulate = Color.TRANSPARENT
		tween2.tween_property(self, "modulate", Color.WHITE, 0.1)

	else: #top
		position.y = 0 - size.y
		tween.tween_property(self, "position", Vector2(position.x, 16), 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		modulate = Color.TRANSPARENT
		tween2.tween_property(self, "modulate", Color.WHITE, 0.1)
		if f.hud():
			f.hud().visible = false

func align_out():
	var world_view_size = get_tree().get_root().size / vs.resolution_scale #the game world's view, for comparing world positions
	var viewport_size = get_tree().get_root().size / vs.dialog_resolution_scale #the DialogLayer's space, which this box is placed in
	var pc_pos = pc.global_position
	var camera = get_viewport().get_camera_2d()
	var camera_center = camera.get_screen_center_position()

	var tween = create_tween()
	var tween2 = create_tween()
	if pc_pos.y < camera_center.y + (world_view_size.y / 6): #bottom
		position.y = viewport_size.y - (size.y + 16)
		tween.tween_property(self, "position", Vector2(position.x, viewport_size.y), 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		modulate = Color.WHITE
		tween2.tween_property(self, "modulate", Color.TRANSPARENT, 0.1)
		await tween.finished

	else: #top
		position.y = 16
		tween.tween_property(self, "position", Vector2(position.x, 0 - size.y), 0.2).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		modulate = Color.WHITE
		tween2.tween_property(self, "modulate", Color.TRANSPARENT, 0.1)
		await tween.finished


func display_name(d_name: String):
	$Name/Shadow.global_position = $Name/HBox/Label.global_position - Vector2.ONE
	$Name/HBox/Label.text = d_name.capitalize()
	$Name/Shadow.text = d_name.capitalize()
	await get_tree().physics_frame
	await get_tree().physics_frame
	$Name.visible = true
	$Name/Shadow.size = $Name/HBox/Label.size
	$Name/Panel.size.x = $Name/HBox/Label.size.x + 19

func hide_name():
	$Name.visible = false


func flip_face(dir = "auto"):
	if dir == "auto":
		match $Face.get_index():
			0: dir = "right"
			1: dir = "left"
	match dir:
		"left":
			$Face/Sprite2D.flip_h = false
		"right":
			$Face/Sprite2D.flip_h = true


func change_background(node_to_show) -> bool:
	if node_to_show == $Flat:
		if $Flat.visible:
			return false
		elif $NPC.visible:
			$AnimationPlayer.play("NPCToFlat")
			return true
		elif $Response.visible:
			$AnimationPlayer.play("ResponseToFlat")
			return true
	elif node_to_show == $NPC:
		if $NPC.visible:
			return false
		elif $Flat.visible:
			$AnimationPlayer.play("FlatToNPC")
			return true
		elif $Response.visible:
			$AnimationPlayer.play("ResponseToNPC")
			return true
	elif node_to_show == $Response:
		if $Response.visible:
			return false
		elif $Flat.visible:
			$AnimationPlayer.play("FlatToResponse")
			return true
		elif $NPC.visible:
			$AnimationPlayer.play("NPCToResponse")
			return true
	return false

func clear_text():
	dl.text = get_text_stripped_of_commands(step)
	dl.visible_characters = 0
	character_shown_count = 0
	character_is_newline_count = 0
	character_is_bbcode_count = 0


### GETTERS ###

func get_text_array_starts_with_face() -> bool:
	if current_text_array[0].containsn("/newchar") || current_text_array[0].containsn("/face"):
		return true
	else:
		return false

#Inserts a command at the start of the conversation's last line, after any commands already there
#(e.g. /newchar), so it runs where a writer would put /yn or /options.
func insert_command_on_last_line(command: String):
	var insert_at = 0
	for i in current_text_array.size():
		var t = current_text_array[i]
		if t == "\n" or t == "\r\n" or t == "":
			insert_at = i + 1
	while insert_at < current_text_array.size() and current_text_array[insert_at].begins_with("/"):
		insert_at += 1
	current_text_array.insert(insert_at, command)

func get_raw_index(extra := 0) -> int:
	return character_shown_count + character_is_newline_count + character_is_bbcode_count + extra

func check_line_overflow(character_index: int):
	var line = dl.get_character_line(character_index)
	if line >= 2 and line != last_pushed_line:
		last_pushed_line = line
		push_scroll_to_line(line - 2)

func push_scroll_to_line(target_line: int, duration := 0.12):
	var v_scroll = dl.get_v_scroll_bar()
	var start_value = v_scroll.value
	dl.scroll_to_line(target_line) #let RTL compute the correct pixel target
	var target_value = v_scroll.value
	v_scroll.value = start_value #revert instantly, we'll animate to it ourselves

	if scroll_tween and scroll_tween.is_valid():
		scroll_tween.kill()
	scroll_tween = create_tween()
	scroll_tween.tween_property(v_scroll, "value", target_value, duration)\
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


### SIGNALS ###

func _resolution_scale_changed(_resolution_scale = vs.dialog_resolution_scale):
	var viewport_size = get_tree().get_root().size / vs.dialog_resolution_scale
	#size.x = min(viewport_size.x, 400)
	position.x = (viewport_size.x - size.x) / 2.0
	#position.y = viewport_size.y - 80
