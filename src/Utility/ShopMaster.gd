extends Node


var shop_level: int = 0

var blueprint_wait_duration: float = 600 #10 minutes
var fusion_wait_duration: float = 600
var rebuild_wait_duration: float = 600

var wait_timer: Node


# TODO: adjust prices
var gun_prices = {
	"Shotgun": 100,
	"GLauncher": 200,
}

var blueprint_prices = {
	"Roberta": 200,
	"TurnstileJumper": 400,
}

var upgrades_per_shop_level = {
	0: [["Revolver", 3, 100], ["Red7", 2, 150]],
	1: [["Blunderbuss", 2, 200], ["GLauncher", 2, 400]],
}

var rebuild_prices = {
	"MPistol": 50,
}

func hint_tab(tab_name):
	var tab_name_snake_case = tab_name.to_snake_case()
	var db = f.db()
	db.request_subprint("res://src/Dialog/ShopMaster.json", "tab_hint_%s" % tab_name_snake_case)


func hint_gun(gun_id: String) -> void:
	f.db().request_subprint("res://src/Dialog/ShopMaster.json", "guns_hint_%s" % gun_id.to_snake_case())


func hint_blueprint(blueprint):
	var gun_name_snake_case = blueprint.id.to_snake_case()
	var db = f.db()
	db.request_subprint("res://src/Dialog/ShopMaster.json", "blueprint_hint_%s" % gun_name_snake_case)


func build_blueprint():
	var db = f.db()
	db.request_subprint("res://src/Dialog/ShopMaster.json", "build_button")

func buy_gun(gun_id: String) -> void:
	var db = f.db()
	db.request_subprint("res://src/Dialog/ShopMaster.json", "gun_buy_%s" % gun_id.to_snake_case())
	
func deny_gun_price():
	var db = f.db()
	db.request_subprint("res://src/Dialog/ShopMaster.json", "deny_gun_price")

func deny_no_selection():
	var db = f.db()
	db.request_subprint("res://src/Dialog/ShopMaster.json", "deny_no_selection")
