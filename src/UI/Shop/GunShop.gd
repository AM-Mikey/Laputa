extends MarginContainer

const GOT_GUN = preload("res://src/UI/GotGun.tscn")
const SOLD_STAMP_RED := Color(0.988, 0.22, 0.22)
const TOTAL_GUN_COLUMNS = 2

@onready var guns_tab_button: Button = %GunsTabButton
@onready var blueprints_tab_button = %BlueprintsTabButton
@onready var upgrade_tab_button = %UpgradeTabButton
@onready var rebuild_tab_button = %RebuildTabButton


@onready var gun_list: ItemList = %TabContainer.get_node("Guns/GunList")
@onready var buy_button: Button = %TabContainer.get_node("Guns/RCorner/HBox/BuyButton")

var is_swapping_guns
var gun_index_to_swap
var blueprint_resource_array = []
var selected_price: int = 0
var sold_stamps = {}

var last_hinted_tab: String = ""

	
@onready var w = get_tree().get_root().get_node("World")
@onready var gun_prices = shop.gun_prices.duplicate()

func _ready():
	
	_hide_buttons_for_demo() # Remove for full game! 
	#if OS.is_debug_build(): # also remove for debugging
		#f.pc().money = 1000
	
	
	_setup_shop_guns()
	
	# Whenever the gun list updates, place the sold stamps
	gun_list.draw.connect(_position_sold_stamps)
	_setup_blueprints()
	_setup_upgrade_guns()
	_setup_rebuild_guns()
	_update_money()
	%GunsTabButton.grab_focus()
	vs.scale_changed.connect(_resolution_scale_changed)
	_resolution_scale_changed(vs.menu_resolution_scale)
	f.db().busy = true

# TODO: remove in the future
func _hide_buttons_for_demo():
	blueprints_tab_button.visible = false
	set_button_hidden(upgrade_tab_button)
	set_button_hidden(rebuild_tab_button)

	%GunsTabButton.focus_neighbor_top = NodePath("../ExitButton")
	%GunsTabButton.focus_neighbor_bottom = NodePath("../ExitButton")
	%ExitButton.focus_neighbor_top = NodePath("../GunsTabButton")
	%ExitButton.focus_neighbor_bottom = NodePath("../GunsTabButton")
	

func _setup_shop_guns() -> void:
	gun_list.clear()

	for gun_id in gun_prices:
		var icon_id: String = gun_id

		# Note the hardcode!
		if gun_id == "Shotgun":
			icon_id = "Blunderbuss"

		var icon = load("res://assets/Gun/%sIcon.png" % icon_id) as Texture2D
		var index = gun_list.add_icon_item(icon)
		gun_list.set_item_metadata(index, gun_id)
		if f.pc().guns.has_node(gun_id):
			_mark_gun_sold(gun_list, index)
	buy_button.disabled = _first_available_gun(gun_list) == -1

func _setup_blueprints():
	%BlueprintBox.clear()
	blueprint_resource_array = []
	for i in f.pc().item_array:
		if i.type == "blueprint":
			blueprint_resource_array.append(i)
			%BlueprintBox.add_icon_item(i.texture, true)

func _setup_upgrade_guns():
	%UpgradeGunBox.clear()
	for g in f.pc().get_node("GunManager/Guns").get_children():
		var icon = load("res://assets/UI/GunIcon/%s.png" % g.name)
		%UpgradeGunBox.add_icon_item(icon, true)
		var can_upgrade = false
		var current_shop_level_upgrades = shop.upgrades_per_shop_level[shop.shop_level]
		for u in current_shop_level_upgrades:
			if g.name.capitalize() in u && g.max_unlocked_level < u[1]: #current_shop_level_upgrades gun upgrade level
				can_upgrade = true
		if !can_upgrade:
			%UpgradeGunBox.set_item_icon_modulate(g.get_index(), Color(0.0, 0.0, 0.0, 0.5))

func _setup_rebuild_guns():
	%RebuildGunBox.clear()
	for g in f.pc().get_node("GunManager/Guns").get_children():
		var icon = load("res://assets/UI/GunIcon/%s.png" % g.name)
		var can_rebuild = true if g.lifetime_xp >= g.xp_to_rebuild else false
		%RebuildGunBox.add_icon_item(icon, true)
		if !can_rebuild:
			%RebuildGunBox.set_item_icon_modulate(g.get_index(), Color(0.0, 0.0, 0.0, 0.5))

func _input(event: InputEvent):
	#if event.is_action_pressed("ui_accept") && %GunBox.has_focus() && %GunBox.get_selected_items().size() != 0:
		#if !is_swapping_guns:
			#is_swapping_guns = true
			#gun_index_to_swap = %GunBox.get_selected_items()[0]
			#am.play("ui_move")
		#elif is_swapping_guns:
			#is_swapping_guns = false
			#var current_index = %GunBox.get_selected_items()[0]
			#var guns = f.pc().get_node("GunManager/Guns")
			#var child1 = guns.get_child(gun_index_to_swap)
			#var child2 = guns.get_child(current_index)
			#guns.move_child(child1, current_index)
			#guns.move_child(child2, gun_index_to_swap)
			#var gun_manager = f.pc().get_node("GunManager")
			#var temp = gun_manager.gun_order[gun_index_to_swap]
			#gun_manager.gun_order[gun_index_to_swap] = gun_manager.gun_order[current_index]
			#gun_manager.gun_order[current_index] = temp
#
#
			#f.pc().emit_signal("guns_updated", guns.get_children())
			#am.play("ui_accept")
			#_setup_guns()
			#gun_manager.set_guns_visible()
			#%GunBox.select(current_index)
	if event.is_action_pressed("gun_left"):
		_switch_tab(-1)
	elif event.is_action_pressed("gun_right"):
		_switch_tab(1)

	var handled = false
	if gun_list.has_focus():
		handled = _handle_gun_list_input(event)
	elif buy_button.has_focus():
		handled = _handle_buy_button_input(event)
	elif guns_tab_button.has_focus():
		handled = _handle_guns_tab_input(event)
	#else:
		#handled = _handle_accept_on_other_lists(event)

	if handled:
		get_viewport().set_input_as_handled()


# Press right to go inside gun list and select first availible gun
func _handle_guns_tab_input(event: InputEvent) -> bool:
	if not event.is_action_pressed("ui_right"):
		return false
	_enter_gun_list(_first_available_gun(gun_list), true)
	return true


# For the buy button: up/down to the last/first gun respectively
# left or cancel goes back to the current selection
func _handle_buy_button_input(event: InputEvent):
	if event.is_action_pressed("ui_cancel"):
		_enter_gun_list(_first_available_gun(gun_list), false)
	elif event.is_action_pressed("ui_up"):
		_enter_gun_list(_first_available_gun(gun_list, true), true)
	elif event.is_action_pressed("ui_down"):
		_enter_gun_list(_first_available_gun(gun_list), true)
	elif event.is_action_pressed("ui_left"):
		_enter_gun_list(_first_available_gun(gun_list), false)
	else:
		return false
	return true


func _handle_gun_list_input(event: InputEvent):
	var selection = gun_list.get_selected_items()
	
	var current = -1 if selection.is_empty() else selection[0]

	# Go to buy button if we have a gun selected
	if event.is_action_pressed("ui_accept"):
		if current == -1:
			return false
		buy_button.grab_focus()
		return true

	# No selection, moving left and right will pick the first gun availible gun
	if current == -1 and (event.is_action_pressed("ui_left") or event.is_action_pressed("ui_right")):
		var first = _first_available_gun(gun_list)
		if first != -1:
			_select_gun(first)
			
		# if no guns, then going left will focus on the button
		elif event.is_action_pressed("ui_left"):
			%GunsTabButton.grab_focus()
		return true

	# Go to the left gun in the same row. If at first column, go to the guns tab button
	if event.is_action_pressed("ui_left"):
		var previous := _available_item_in_row(gun_list, current, -1, TOTAL_GUN_COLUMNS)
		if previous == -1:
			%GunsTabButton.grab_focus()
		else:
			_select_gun(previous)
		return true

	# Go to the right gun in the same row. If at last column, go to the buy button
	if event.is_action_pressed("ui_right"):
		var next := _available_item_in_row(gun_list, current, 1, TOTAL_GUN_COLUMNS)
		if next == -1:
			buy_button.grab_focus()
		else:
			_select_gun(next)
		return true

	# Select gun above or below selection
	if event.is_action_pressed("ui_up") or event.is_action_pressed("ui_down"):
		if current == -1:
			return false

		var direction = -1

		if event.is_action_pressed("ui_down"):
			direction = 1
		var index := _available_item_in_column(gun_list, current, direction, TOTAL_GUN_COLUMNS)
		if index != -1:
			_select_gun(index)
		elif direction == 1:
			# Otherwise, we were at the last row so go to the buy button
			buy_button.grab_focus()
		return true

	return false

#
## Accept on the other lists moves focus to their action button.
#func _handle_accept_on_other_lists(event: InputEvent) -> bool:
	#if not event.is_action_pressed("ui_accept"):
		#return false
	#var pairs := [[%BlueprintBox, %BuildButton], [%UpgradeGunBox, %UpgradeButton]]
	#for pair in pairs:
		#if pair[0].has_focus() and not pair[0].get_selected_items().is_empty():
			#pair[1].grab_focus()
			#return true
	#return false
#

### SIGNALS ###
func _on_Blueprints_item_selected(index: int):
	#print("selected index %s" % index)
	var blueprint = blueprint_resource_array[index]
	shop.hint_blueprint(blueprint)
	if !shop.blueprint_prices.has(blueprint.id):
		%BlueprintsPriceLabel.text = ""
		return #no price
	%BlueprintsPriceLabel.text = str("$", shop.blueprint_prices[blueprint.id])
	selected_price = shop.blueprint_prices[blueprint.id]

func _on_UpgradeGunBox_item_selected(index: int):
	var player = f.pc()
	var gun_resource_name: String = player.get_node("GunManager/Guns").get_child(index).name
	var gun_in_player = player.get_node("GunManager/Guns").get_node(gun_resource_name)
	var price: int = -1
	for i in shop.upgrades_per_shop_level[shop.shop_level]:
		if gun_in_player.name.capitalize() in i && gun_in_player.max_unlocked_level < i[1]: #current_shop_level_upgrades gun upgrade level
			price = i[2]
	if price == -1:
		%UpgradePriceLabel.text = ""
		return #no price
	%UpgradePriceLabel.text = str("$", price)
	selected_price = price

func _on_RebuildGunBox_item_selected(index: int):
	var player = f.pc()
	var gun_resource_name: String = player.get_node("GunManager/Guns").get_child(index).name
	var gun_in_player = player.get_node("GunManager/Guns").get_node(gun_resource_name)
	if !shop.rebuild_prices.has(gun_in_player.name.capitalize()):
		%RebuildPriceLabel.text = ""
		return #no price
	var price = shop.rebuild_prices[gun_in_player.name.capitalize()]
	%RebuildPriceLabel.text = str("$", price)
	selected_price = price

func _on_BuyButton_pressed() -> void:
	var selection = gun_list.get_selected_items()
	if selection.is_empty():
		shop.deny_no_selection()
		am.play("ui_deny")
		return

	var gun_id: String = gun_list.get_item_metadata(selection[0])
	var player = f.pc()
	if player.guns.has_node(gun_id):
		print("already have gun!")
		am.play("ui_deny")
		return

	var price: int = gun_prices[gun_id]
	if player.money < price:
		am.play("ui_deny")
		shop.deny_gun_price()
		return

	var gun_path = "res://src/Gun/%s.tscn" % gun_id
	var gun_scene = load(gun_path) as PackedScene
	if gun_scene == null:
		am.play("ui_deny")
		return

	var instance = gun_scene.instantiate()
	var gun = instance as Gun
	if gun == null:
		instance.free()
		am.play("ui_deny")
		return
	
	player.money -= price
	player.gm.gun_order.push_front(gun)
	player.guns.add_child(gun)
	player.guns.move_child(gun, 0)
	player.emit_signal("guns_updated", player.guns.get_children(), "get_gun")
	player.gm.set_guns_visible()
	_setup_upgrade_guns()
	_setup_rebuild_guns()
	_update_money()
	_mark_gun_sold(gun_list, selection[0])
	%TabContainer.get_node("Guns/RCorner/HBox/GunPriceLabel").text = ""
	buy_button.disabled = _first_available_gun(gun_list) == -1
	if buy_button.disabled:
		%GunsTabButton.grab_focus()
	else:
		gun_list.grab_focus()



	am.play_interrupt("get_item")
	shop.buy_gun(gun_id)
	print("added gun '", gun.name, "' to guns")

	#var got_gun = GOT_GUN.instantiate()
	#got_gun.assign_gun(gun)
	#w.ui.add_child(got_gun)

func _on_BuildButton_pressed():
	var player = f.pc()
	if %BlueprintBox.get_selected_items().size() == 0:
		am.play("ui_deny")
		return
	var index = %BlueprintBox.get_selected_items()[0]
	var blueprint = blueprint_resource_array[index]
	var gun_path = "res://src/Gun/%s.tscn" % blueprint.id
	if !ResourceLoader.exists(gun_path):
		printerr("ERROR: Can't find gun at: ", gun_path)
		am.play("ui_deny")
		return
	if player.guns.has_node(blueprint.id):
		print("WARNING: Gun: ", blueprint.id, " already in guns, ignoring")
		am.play("ui_deny")
		return
	if !player.money >= selected_price:
		am.play("ui_deny")
		shop.deny_gun_price()
		return
	player.money -= selected_price
	var gun = load(gun_path).instantiate()

	player.get_node("GunManager/Guns").add_child(gun)
	player.get_node("GunManager/Guns").move_child(gun, 0)
	player.emit_signal("guns_updated", player.guns.get_children(), "get_gun")
	player.gm.set_guns_visible()
	player.item_array.erase(blueprint)
	_setup_upgrade_guns()
	_setup_rebuild_guns()
	_setup_blueprints()
	_update_money()
	%BlueprintsPriceLabel.text = ""

	am.play_interrupt("get_item")
	var got_gun = GOT_GUN.instantiate()
	got_gun.assign_gun(gun)
	w.ml.add_child(got_gun)

	shop.build_blueprint()
	%BlueprintBox.grab_focus()
	print("added gun '", gun.name, "' to guns")


func _on_UpgradeButton_pressed():
	var player = f.pc()
	if %UpgradeGunBox.get_selected_items().size() == 0:
		am.play("ui_deny")
		return
	var index = %UpgradeGunBox.get_selected_items()[0]
	var gun_resource_name: String = player.get_node("GunManager/Guns").get_child(index).name
	var gun_in_player = player.get_node("GunManager/Guns").get_node(gun_resource_name)
	var can_upgrade = false
	var current_shop_level_upgrades = shop.upgrades_per_shop_level[shop.shop_level]
	for u in current_shop_level_upgrades:
		if gun_in_player.name.capitalize() in u && gun_in_player.max_unlocked_level < u[1]: #current_shop_level_upgrades gun upgrade level
			can_upgrade = true
	if !can_upgrade:
		am.play("ui_deny")
		return
	if !player.money >= selected_price:
		am.play("ui_deny")
		shop.deny_gun_price()
		return
	player.money -= selected_price
	gun_in_player.max_unlocked_level += 1 #TODO: upgrade more than one level at a time later?
	am.play_interrupt("get_item") #TODO: play a smaller jingle
	player.emit_signal("guns_updated", player.guns.get_children())
	_setup_upgrade_guns()
	_setup_rebuild_guns()
	_setup_blueprints()
	_update_money()
	%UpgradePriceLabel.text = ""

func _on_RebuildButton_pressed():
	var player = f.pc()
	if %RebuildGunBox.get_selected_items().size() == 0:
		am.play("ui_deny")
		return
	var index = %RebuildGunBox.get_selected_items()[0]
	var gun_resource_name: String = player.get_node("GunManager/Guns").get_child(index).name
	var old_gun_in_player = player.get_node("GunManager/Guns").get_node(gun_resource_name)
	var can_rebuild = true if old_gun_in_player.lifetime_xp >= old_gun_in_player.xp_to_rebuild else false
	if !can_rebuild:
		am.play("ui_deny")
		return
	var mark_designation = str("M", old_gun_in_player.rebuild_count + 2)
	var new_gun_name = gun_resource_name + mark_designation
	var gun_path = "res://src/Gun/%s.tscn" % new_gun_name
	if !ResourceLoader.exists(gun_path):
		printerr("ERROR: Can't find gun at: ", gun_path)
		am.play("ui_deny")
		return
	if player.guns.has_node(new_gun_name):
		print("WARNING: Gun: ", new_gun_name, " already in guns, ignoring")
		am.play("ui_deny")
		return
	if !player.money >= selected_price:
		am.play("ui_deny")
		shop.deny_gun_price()
		return
	player.money -= selected_price
	var gun = load(gun_path).instantiate()

	player.get_node("GunManager/Guns").add_child(gun)
	player.get_node("GunManager/Guns").move_child(gun, 0)
	var index_in_gun_order = player.get_node("GunManager").gun_order.find(old_gun_in_player) #find before freeing
	if index_in_gun_order != -1:
		player.get_node("GunManager").gun_order[index_in_gun_order] = gun #replace old with new
	old_gun_in_player.free()
	player.emit_signal("guns_updated", player.guns.get_children(), "get_gun")
	player.gm.set_guns_visible()
	_setup_upgrade_guns()
	_setup_rebuild_guns()
	_setup_blueprints()
	_update_money()
	%RebuildPriceLabel.text = ""

	am.play_interrupt("get_item")
	var got_gun = GOT_GUN.instantiate()
	got_gun.assign_gun(gun)
	w.ml.add_child(got_gun)

	shop.build_blueprint()
	%BlueprintBox.grab_focus()
	print("added gun '", gun.name, "' to guns")

func _on_ExitButton_pressed():
	f.db().busy = false
	shop.hint_tab("exit")
	queue_free()

func _on_GunsTabButton_focus_entered():
	%TabContainer.current_tab = 0
	gun_list.deselect_all()
	%TabContainer.get_node("Guns/RCorner/HBox/GunPriceLabel").text = ""
	_show_tab_hint("guns")
	
func _on_BlueprintsTabButton_focus_entered():
	%TabContainer.current_tab = 1
	_show_tab_hint("blueprints")

func _on_UpgradeTabButton_focus_entered():
	%TabContainer.current_tab = 2
	_show_tab_hint("upgrade")

func _on_RebuildTabButton_focus_entered():
	%TabContainer.current_tab = 3
	_show_tab_hint("rebuild")

func _resolution_scale_changed(_resolution_scale: float):
	set_deferred("size", Vector2(get_tree().root.size) / vs.menu_resolution_scale)
	
### HELPERS ###
func _update_money():
	var player = f.pc()
	%MoneyLabel.text = str("$", player.money)
	player.emit_signal("money_updated", player.money)

# Don't show the tab dialogue if already shown
func _show_tab_hint(tab_name: String):
	if tab_name == last_hinted_tab:
		return
	last_hinted_tab = tab_name
	shop.hint_tab(tab_name)

func _switch_tab(offset: int):
	var tab_buttons = [%GunsTabButton, %BlueprintsTabButton, %UpgradeTabButton, %RebuildTabButton]
	var index = %TabContainer.current_tab + offset
	var len = tab_buttons.size()
	tab_buttons[posmod(index, len)].grab_focus()

func _mark_gun_sold(gun_list: ItemList, index: int):
	gun_list.deselect(index)
	gun_list.set_item_selectable(index, false)
	gun_list.set_item_disabled(index, true)
	gun_list.set_item_icon_modulate(index, Color(0.6, 0.6, 0.6))

	var stamp = _create_sold_stamp()
	gun_list.add_child(stamp)
	sold_stamps[index] = stamp

func _create_sold_stamp() -> Label:
	var border = StyleBoxFlat.new()
	border.draw_center = false
	border.border_color = SOLD_STAMP_RED
	border.set_border_width_all(2)
	border.content_margin_left = 4.0
	border.content_margin_top = 4.0
	border.content_margin_right = 4.0
	border.content_margin_bottom = 4.0

	var stamp := Label.new()
	stamp.text = "SOLD"
	stamp.add_theme_color_override("font_color", SOLD_STAMP_RED)
	stamp.add_theme_font_size_override("font_size", 16)
	stamp.add_theme_stylebox_override("normal", border)
	stamp.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	stamp.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# stamp.size = Vector2(19, 17)
	stamp.scale = Vector2(0.4, 0.4)
	stamp.rotation_degrees = -33.0
	stamp.z_index = 0
	stamp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stamp.hide()
	return stamp

func _position_sold_stamps():
	
	# For each sold item, place a stamp on them
	for index in sold_stamps:
		var item_rect = gun_list.get_item_rect(index, false)
		var stamp = sold_stamps[index]
		
		# get the new bounds of the stamp after rotating it and shift it down so it doesn't get clipped
		# this means we can select any rotation value and won't have to adjust it
		var stamp_transform = Transform2D(stamp.rotation, stamp.scale, 0.0, Vector2.ZERO)
		var stamp_bounds = stamp_transform * Rect2(Vector2.ZERO, stamp.size)
		stamp.position = item_rect.position - stamp_bounds.position
		stamp.show()


# When entering the gun list, select the given gun if nothing is selected
# or force_select is true. If no guns are available, focus the Guns button tab
func _enter_gun_list(index: int, force_select: bool) -> void:
	if index == -1:  # every gun is sold
		%GunsTabButton.grab_focus()
		return
	var selection = gun_list.get_selected_items()
	if selection.is_empty() or (force_select and selection[0] != index):
		_select_gun(index)
	gun_list.grab_focus()


func _select_gun(index: int) -> void:
	gun_list.select(index)
	_on_shop_gun_selected(index)

func _on_shop_gun_selected(index: int) -> void:
	var gun_id: String = gun_list.get_item_metadata(index)
	var price_label: RichTextLabel = %TabContainer.get_node("Guns/RCorner/HBox/GunPriceLabel")
	price_label.text = str("$", gun_prices[gun_id])
	shop.hint_gun(gun_id)



func _item_row(index: int, columns: int) -> int:
	return index / columns

func _item_column(index: int, columns: int) -> int:
	return index % columns

func _item_index(row: int, column: int, columns: int) -> int:
	return row * columns + column

# Check the same column first. If that gun is sold or missing,
# try the other columns before moving to the next row.
func _available_item_in_column(list: ItemList, selected_index: int, direction: int, columns: int) -> int:
	var column = _item_column(selected_index, columns)
	var row = _item_row(selected_index, columns)
	var rows = ceili(list.item_count / float(columns))

	var r = row + direction
	while r >= 0 and r < rows:
		for distance in columns:
			for c in [column - distance, column + distance]:
				if c < 0 or c >= columns:
					continue
				var index = _item_index(r, c, columns)
				if index >= list.item_count:
					continue
				if list.is_item_selectable(index) and not list.is_item_disabled(index):
					return index
		r += direction
	return -1

# Find the index of nearest available gun in the same row
func _available_item_in_row(list: ItemList, selected_index: int, direction: int, columns: int) -> int:
	var row = _item_row(selected_index, columns)
	var column = _item_column(selected_index, columns)
	var c = column + direction
	while c >= 0 and c < columns:
		var index = _item_index(row, c, columns)
		if index >= list.item_count:
			break
		if list.is_item_selectable(index) and not list.is_item_disabled(index):
			return index
		c += direction
	return -1

# Selects the index of first gun not sold starting from the beginning or end
func _first_available_gun(list: ItemList, from_end := false) -> int:
	var indices = range(list.item_count)
	if from_end:
		indices = range(list.item_count - 1, -1, -1)

	for index in indices:
		if list.is_item_selectable(index) and not list.is_item_disabled(index):
			return index

	return -1

func set_button_hidden(button: Button) -> void:
	button.modulate.a = 0.0
	button.disabled = true
	button.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.focus_mode = Control.FOCUS_NONE
