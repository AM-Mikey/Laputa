extends Control

var options = ["Yes", "No", "Option Three", "Option Four", "Option Five", "Option Six"]
var ids = []

var up_down_cooldown_time = 0.2

var selected_option = -1
var is_entering = false
var is_displaying = false
var is_exiting = false
var exit_action = "continue"

func _ready():
	pass
	#display_options()

func display_options():
	selected_option = -1
	is_entering = true
	print("displaying options")
	$Four.visible = false
	$Three.visible = false
	$Two.visible = false

	if options.size() > 4:
		$Up.visible = true
		$Down.visible = true
	else:
		$Up.visible = false
		$Down.visible = false

	if options.size() >= 4:
		$AnimationPlayer.play("ResetFour")
		$Four/First/Label.text = options[0]
		$Four/Second/Label.text = options[1]
		$Four/Third/Label.text = options[2]
		$Four/Forth/Label.text = options[3]
		$Four.visible = true
	elif options.size() == 3:
		$AnimationPlayer.play("ResetThree")
		$Three/First/Label.text = options[0]
		$Three/Second/Label.text = options[1]
		$Three/Third/Label.text = options[2]
		$Three.visible = true
	elif options.size() == 2:
		$AnimationPlayer.play("ResetTwo")
		$Two/First/Label.text = options[0]
		$Two/Second/Label.text = options[1]
		$Two.visible = true
	else:
		printerr("ERROR: OPTION COUNT ==: ", options.size())


func _physics_process(_delta):
	if !is_displaying:
		return
	var up = inp.pressed("ui_up", inp.pressbuffer, true)
	var down = inp.pressed("ui_down", inp.pressbuffer, true)
	if up and !down:
		$UpDownTimer.start(up_down_cooldown_time)
		option_up()
	elif down and !up:
		$UpDownTimer.start(up_down_cooldown_time)
		option_down()

func _input(event):
	if event.is_action_pressed("ui_accept") && is_displaying && !is_exiting:
		if selected_option == -1:
			am.play("ui_deny")
		else:
			hide_options()


func hide_options():
	var db = get_parent()
	var chose_never_mind = options[selected_option] == "Never Mind"
	is_displaying = false
	is_exiting = true
	get_parent().do_delay = false
	#print("set_delay_false")
	await get_tree().create_timer(0.1, true, false).timeout #wait for text to finish printing without delay #TODO: check if these flags are correct

	if chose_never_mind: #no branch to seek to, just close the dialog outright
		db.exit()
		is_exiting = false
		return

	#stop the prompt's caret, or its next tick writes the prompt back into the box we switch to
	db.get_node("FlashTimer").stop()
	db.flash_type = db.FLASH_NONE
	db.flash_step = 0

	db.dl.text = ""
	db.dl = db.get_node("NPC/DialogNPC")
	db.change_background(db.get_node("NPC"))
	db.clear_text()


	await get_parent().get_node("AnimationPlayer").animation_finished

	match exit_action:
		"continue":
			get_parent().progress_text()
		"options":
			get_parent().get_node("CommandHandler").on_select_branch(selected_option)
		"topics":
			get_parent().get_node("CommandHandler").on_select_branch(ids[selected_option])
		"mission_menu":
			get_parent().on_mission_menu_selected(selected_option)
	is_exiting = false

### HELPER ###

func option_up():
	if selected_option == -1: #haven't selected yet
		selected_option = options.size() - 1
		match options.size():
			2: $AnimationPlayer.play("TwoNoneToSecond")
			3: $AnimationPlayer.play("ThreeNoneToThird")
			4: $AnimationPlayer.play("FourNoneToFourth")
		return

	if options.size() >= 4:
		if selected_option == 0:
			selected_option = options.size() - 1
			$AnimationPlayer.play("FourFirstToForth")
			$Four/First/Label.text = options[selected_option - 3]
			$Four/Second/Label.text = options[selected_option - 2]
			$Four/Third/Label.text = options[selected_option - 1]
			$Four/Forth/Label.text = options[selected_option]
		else:
			selected_option -= 1
			var optionsminustwo = options.size() - 2
			var optionsminusthree = options.size() - 3
			match selected_option:
				optionsminustwo: $AnimationPlayer.play("FourForthToThird")
				optionsminusthree: $AnimationPlayer.play("FourThirdToSecond")
				_:
					if selected_option == 0:
						$AnimationPlayer.play("FourSecondToFirst")
					else:
						$AnimationPlayer.play("FourScrollUp")

	elif options.size() == 3:
		if selected_option == 0:
			selected_option = 2
			$AnimationPlayer.play("ThreeFirstToThird")
		else:
			selected_option -= 1
			match selected_option:
				1: $AnimationPlayer.play("ThreeThirdToSecond")
				0: $AnimationPlayer.play("ThreeSecondToFirst")

	elif options.size() == 2:
		if selected_option == 0:
			selected_option = 1
			$AnimationPlayer.play("TwoFirstToSecond")
		elif selected_option == 1:
			selected_option = 0
			$AnimationPlayer.play("TwoSecondToFirst")




func option_down():
	if selected_option == -1: #haven't selected yet
		selected_option = 0
		match options.size():
			2: $AnimationPlayer.play("TwoNoneToFirst")
			3: $AnimationPlayer.play("ThreeNoneToFirst")
			4: $AnimationPlayer.play("FourNoneToFirst")
		return

	if options.size() >= 4:
		if selected_option == options.size() - 1:
			selected_option = 0
			$AnimationPlayer.play("FourForthToFirst")
			$Four/First/Label.text = options[0]
			$Four/Second/Label.text = options[1]
			$Four/Third/Label.text = options[2]
			$Four/Forth/Label.text = options[3]
		else:
			selected_option += 1
			match selected_option:
				1: $AnimationPlayer.play("FourFirstToSecond")
				2: $AnimationPlayer.play("FourSecondToThird")
				_:
					if selected_option == options.size() - 1:
						$AnimationPlayer.play("FourThirdToForth")
					else:
						$AnimationPlayer.play("FourScrollDown")

	elif options.size() == 3:
		if selected_option == 2:
			selected_option = 0
			$AnimationPlayer.play("ThreeThirdToFirst")
		else:
			selected_option += 1
			match selected_option:
				1:
					$AnimationPlayer.play("ThreeFirstToSecond")
				2:
					$AnimationPlayer.play("ThreeSecondToThird")

	elif options.size() == 2:
		if selected_option == 0:
			selected_option = 1
			$AnimationPlayer.play("TwoFirstToSecond")
		elif selected_option == 1:
			selected_option = 0
			$AnimationPlayer.play("TwoSecondToFirst")



func down_label_swap():
	#3 (1234) -> 4 (2345)
	$Four/First/Label.text = options[selected_option - 2]
	$Four/Second/Label.text = options[selected_option - 1]
	$Four/Third/Label.text = options[selected_option]
	$Four/Forth/Label.text = options[selected_option + 1]

func up_label_swap():
	#4 (2345) -> 3 (1234)
	$Four/First/Label.text = options[selected_option - 1]
	$Four/Second/Label.text = options[selected_option]
	$Four/Third/Label.text = options[selected_option + 1]
	$Four/Forth/Label.text = options[selected_option + 2]

## SIGNALS ###
func _on_MainAnimationPlayer_animation_finished(anim_name: StringName):
	if anim_name == "FlatToResponse" or anim_name == "NPCToResponse":
		is_displaying = true
		is_entering = false


func _on_UpDownTimer_timeout(): #hold-to-repeat
	if !is_displaying:
		return
	var up = inp.held("ui_up", 900000000, 0, true)
	var down = inp.held("ui_down", 900000000, 0, true)
	if up and down:
		return
	elif up:
		$UpDownTimer.start(up_down_cooldown_time)
		option_up()
	elif down:
		$UpDownTimer.start(up_down_cooldown_time)
		option_down()
