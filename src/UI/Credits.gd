extends MarginContainer

const RETURN_ICON = preload("res://assets/UI/Options/IconReturn.png")
const SPACER_SIZE = 24

const CREDIT_HEADING_COLOR := Color("#F3B131")

var exit_time := 0.4
@onready var w = get_tree().get_root().get_node("World")

func _ready():
	vs.connect("scale_changed", Callable(self, "_resolution_scale_changed"))
	_resolution_scale_changed(vs.resolution_scale)
	populate_credits()

func do_focus():
	%Return.grab_focus()


func _input(event):
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		%ExitTimer.start(exit_time)
	if event.is_action_released("ui_cancel") or event.is_action_released("pause"):
		%ExitTimer.stop()

func _physics_process(_delta):
	if !%ExitTimer.is_stopped():
		var percent_elapsed = (exit_time - %ExitTimer.time_left) / exit_time
		var time_elapsed_in_sixteenths: int = clamp(round(remap(percent_elapsed, 0.0, 1.0, 0.0, 16.0)), 0, 16)
		display_return_icon(time_elapsed_in_sixteenths)
		%ExitDecayTimer.start(exit_time - %ExitTimer.time_left)
	else:
		var time_left_in_sixteenths: int = clamp(round(remap(%ExitDecayTimer.time_left, 0.0, 1.0, 0.0, 16.0)), 0, 16)
		display_return_icon(time_left_in_sixteenths)

func display_return_icon(frame = 0):
	var return_icon = AtlasTexture.new()
	return_icon.atlas = RETURN_ICON
	return_icon.region = Rect2i(frame * 16, 0, 16, 16)
	%Return.icon = return_icon


func populate_credits():
	var credits_vbox: VBoxContainer = %CreditsVBox
	
	# Remove credits from the viewport
	for child in credits_vbox.get_children():
		credits_vbox.remove_child(child)
		child.queue_free()

	var scroll: ScrollContainer = credits_vbox.get_parent()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var lines := FileAccess.get_file_as_string("res://credits.txt").strip_edges().split("\n")
	for index in range(lines.size()):
		var line = lines[index].strip_edges()
		if line.is_empty():
			add_credit_spacer(credits_vbox)
			continue

		var parts = line.split(":", true, 1)
		if index == lines.size() - 1 or parts.size() == 1:
			add_credit_label(credits_vbox, line, Color.WHITE)
			continue

		add_credit_label(credits_vbox, parts[0].strip_edges(), CREDIT_HEADING_COLOR)
		
		var credits_text: String = parts[1]
		if index == 0:
			add_credit_label(credits_vbox, credits_text.strip_edges(), Color.WHITE)
		else:
			for entry in credits_text.split(",", false):
				add_credit_label(credits_vbox, entry.strip_edges(), Color.WHITE)
		
		# Add a gap if there's no blank line between two consectutive credits lines
		if not lines[index + 1].strip_edges().is_empty():
			add_credit_spacer(credits_vbox)


func add_credit_spacer(credits_vbox: VBoxContainer):
	var spacer := Control.new()
	spacer.custom_minimum_size.y = SPACER_SIZE
	credits_vbox.add_child(spacer)

func add_credit_label(credits_vbox: VBoxContainer, text: String, color: Color):
	var label = Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", color)
	
	#if color == CREDIT_HEADING_COLOR:
	#label.add_theme_font_size_override("font_size", 16)
	credits_vbox.add_child(label)

### SIGNALS ###

func _on_return():
	if w.has_node("MenuLayer/PauseMenu"):
		w.get_node("MenuLayer/PauseMenu").do_focus()
	if w.has_node("MenuLayer/Title"):
		w.get_node("MenuLayer/Title").do_focus()
	queue_free()

func _resolution_scale_changed(_resolution_scale):
	set_deferred("size", get_tree().get_root().size / vs.menu_resolution_scale)
	
	
