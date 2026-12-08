extends "res://src/Prop/PhysFan.gd"

##Starting state, set in the editor. Named apart from 'toggled' so a switch's preset can't override it.
@export var protected_toggled := true

func setup():
	toggled = protected_toggled
	super()

##Ignore switch presets
func preset_toggled(_on: bool):
	pass
