extends PhysicsProp

const ICON = preload("res://assets/Prop/ChestGunIcon.png")
const GOT_GUN = preload("res://src/UI/GotGun.tscn")

var gun

@export var gun_name: String


func setup():
	var gun_scene = load("res://src/Gun/%s" % gun_name.to_pascal_case() + ".tscn")
	if gun_scene != null:
			gun = gun_scene.instantiate()
	else:
		printerr("ERROR: CAN'T FIND GUN WITH FILE PATH: res://src/Gun/%s" % gun_name.to_pascal_case() + ".tscn")
	w.emit_signal("finished_spawn_entities_step")

func _notification(what):
	#add gun to the tree if the player takes it, free it otherwise
	if what == NOTIFICATION_PREDELETE and is_instance_valid(gun) and !gun.is_inside_tree():
		gun.free()

func expend_prop(): #used when loading a spent prop
	$AnimationPlayer.play("Used")

func player_interact(p: Player):
	if !gun: return
	if spent:
		am.play("prop_deny")
		return
	var previous_look_dir = p.look_dir
	p.mm.change_state("inspect")
	p.inspect_target = $CollisionShape2D
	var popup = activate(p)
	if popup:
		await popup.tree_exited
	p.mm.change_state("run")
	p.look_dir = previous_look_dir


func activate(player: Player):
	am.play("chest_open")
	am.play_interrupt("get_item")
	$AnimationPlayer.play("Used")
	spent = true
	if gun:

		# Check if player owns the gun
		var owned_gun: Gun
		for g in player.guns.get_children():
			if g.name == gun.name:
				owned_gun = g
				break

		# if they don't, then add it to their gun list
		if not owned_gun:
			player.get_node("GunManager/Guns").add_child(gun)
			player.get_node("GunManager/Guns").move_child(gun, 0)
			player.emit_signal("guns_updated", player.guns.get_children(), "get_gun")
			player.gm.set_guns_visible()
			ms.mission_progress_check()
			print("added gun '", gun_name, "' to guns")
		else:
			print("WARNING: Gun: ", gun_name, " already in guns, ignoring")

		var popup_gun: Gun = gun
		if owned_gun:
			popup_gun = owned_gun
		var got_gun = GOT_GUN.instantiate()
		got_gun.assign_gun(popup_gun)
		w.ml.add_child(got_gun)
		return got_gun
	else:
		printerr("ERROR: INVALID GUN: ", gun_name)
		return null




#TODO: sparkle effects that descend, sparkle burst when opening
