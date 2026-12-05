extends MarginContainer

signal property_selected(property_name)
signal property_changed(property_name, property_value)
signal property_reset(property_name)

var property_name: String
var property_value
var property_type
var enum_items := []
var disabled = false #TODO: when is this used?
var is_overridden = false #spawn property set on this spawn rather than taken from the scene: shows a reset button

var enabled_controls = []
var is_mouse_entered = false

@onready var button = %Button
@onready var button_bool = %Bool
@onready var button_color = %Color
@onready var button_enum = %Enum
@onready var button_int = %Int
@onready var button_float = %Float
@onready var button_load = %Load
@onready var button_string = %String
@onready var button_multiline = %Multiline
@onready var multiline_text = %MultilineText
@onready var button_multiline_save = %MultilineSave
@onready var button_vector2X = %Vector2X
@onready var button_vector2Y = %Vector2Y

func _input(event: InputEvent):
	if event.is_action_pressed("editor_lmb") and !is_mouse_entered:
		for i in enabled_controls:
			if i.has_focus():
				i.release_focus()

func _ready():
	button.text = property_name
	align_enum_menu()
	if is_overridden:
		add_reset_button()

	match property_type:
		"bool", Variant.Type.TYPE_BOOL:
			enabled_controls.append(button_bool)
			button_bool.button_pressed = property_value
		"color", Variant.Type.TYPE_COLOR:
			enabled_controls.append(button_color)
			button_color.color = property_value
		"enum":
			enabled_controls.append(button_enum)
			for i in enum_items:
				button_enum.add_item(i)

			if (property_value is String):
				button_enum.select(enum_items.find(property_value))
			else:
				button_enum.select(property_value)
		"int", Variant.Type.TYPE_INT:
			enabled_controls.append(button_int)
			if property_value != null: #"if property_value" doesn't trigger for value = 0
				button_int.text = "%d" % int(property_value)
		"float", Variant.Type.TYPE_FLOAT:
			enabled_controls.append(button_float)
			if property_value != null:
				button_float.text = "%.*f" % [get_decimal_digits(snapped(float(property_value), 0.001)), float(property_value)]
		"load":
			enabled_controls.append(button_load)
			if property_value != null:
				button_load.text = str(property_value)
		"string", Variant.Type.TYPE_STRING:
			enabled_controls.append(button_string)
			if property_value != null:
				button_string.text = String(property_value)
		"multiline":
			enabled_controls.append(button_multiline)
			custom_minimum_size.y = 128
			if property_value != null:
				multiline_text.text = String(property_value)

		"vector2", Variant.Type.TYPE_VECTOR2: #unused as we split this
			enabled_controls.append(button_vector2X)
			enabled_controls.append(button_vector2Y)
			if property_value != null:
				button_vector2X.text = "%.*f" % [get_decimal_digits(snapped(float(property_value.x), 0.001)), float(property_value.x)]
				button_vector2Y.text = "%.*f" % [get_decimal_digits(snapped(float(property_value.y), 0.001)), float(property_value.y)]
		_:
			enabled_controls.append(button_string)
			if property_value != null:
				button_string.text = str(property_value)

	for i in enabled_controls:
		i.visible = true
		i.connect("mouse_entered", Callable(self, "_on_mouse_entered"))
		i.connect("mouse_exited", Callable(self, "_on_mouse_exited"))

func add_reset_button():
	var reset_button: Button = button.duplicate(0) #same look as the name button, without its signals
	reset_button.unique_name_in_owner = false
	reset_button.name = "Reset"
	reset_button.text = "R"
	reset_button.tooltip_text = "Reset to the scene's default value"
	button.get_parent().add_child(reset_button)
	button.get_parent().move_child(reset_button, button.get_index() + 1)
	reset_button.pressed.connect(func(): if !disabled: emit_signal("property_reset", property_name))

func align_enum_menu(): ##TODO:why?
	#var menu = $Enum.get_popup()
	pass

func get_decimal_digits(number) -> int:
	var number_string = str(number)
	var decimal_index = number_string.find(".")
	if decimal_index != -1:
		return len(number_string) - decimal_index - 1
	else:
		return 0

### SIGNALS

func _on_mouse_entered():
	is_mouse_entered = true
func _on_mouse_exited():
	is_mouse_entered = false

func on_pressed():
	#print("button_pressed")
	emit_signal("property_selected", property_name)

func on_bool_toggled(button_pressed):
	if property_value != button_pressed and !disabled:
		property_value = button_pressed
		emit_signal("property_changed", property_name, property_value)
func on_color_changed():
	if property_value != button_color.color and !disabled:
		property_value = button_color.color
		emit_signal("property_changed", property_name, property_value)
func on_enum_selected(index):
	if (property_value is String):
		property_value = enum_items[index]
	else:
		property_value = index
	emit_signal("property_changed", property_name, property_value)

func _on_string_complete(_value = ""):
	var check_button = button_string if property_type == "string" else button_load
	if property_value != check_button.text and !disabled:
	#$HBox/HBox/String.release_focus()
		property_value = check_button.text
		emit_signal("property_changed", property_name, property_value)
func _on_multiline_save():
	if property_value != multiline_text.text and !disabled:
		property_value = multiline_text.text
		emit_signal("property_changed", property_name, property_value)
	button_multiline_save.disabled = true
	button_multiline_save.text = "Save"
	# This is a bit redundant as all of the buttons are re-created
	# every time a property is saved... Or at least this happened with multilines
	# Leaving this in here just in case the behaviour is changed so that
	# this doesn't break. -nero
func _on_multiline_text_changed() -> void:
	button_multiline_save.disabled = false
	button_multiline_save.text = "Save(*)"
func _on_int_complete(_value = 0):
	if property_value != int(button_int.text) and !disabled:
		property_value = int(button_int.text)
		emit_signal("property_changed", property_name, property_value)
func _on_float_complete(_value = 0):
	if compare_floats(property_value, float(button_float.text)) and !disabled:
		property_value = float(button_float.text)
		emit_signal("property_changed", property_name, property_value)

func _on_vector2x_complete(_value = 0):
	if compare_floats(property_value.x, float(button_vector2X.text)) and !disabled:
		property_value.x = float(button_vector2X.text)
		emit_signal("property_changed", property_name, property_value)
func _on_vector2y_complete(_value = 0):
	if compare_floats(property_value.y, float(button_vector2Y.text)) and !disabled:
		property_value.y = float(button_vector2Y.text)
		emit_signal("property_changed", property_name, property_value)

func compare_floats(float1, float2) -> bool:
	if abs(float1 - float2) > 0.001: #because we round to this much
		return true
	else:
		return false
