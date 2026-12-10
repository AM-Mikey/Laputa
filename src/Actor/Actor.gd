@icon("res://assets/Icon/ActorIcon.png")
extends CharacterBody2D
class_name Actor

const DAMAGE_NUMBER = preload("res://src/Effect/EnemyDamageNumber.tscn")
const WATER_PIXEL_SNAP = preload("res://src/Utility/WaterPixelSnap.gd")
const FLOOR_NORMAL: = Vector2.UP

var acceleration = 50
var ground_cof = 0.2
var air_cof = 0.05

var dead = false
var is_in_water = false: set = set_is_in_water
@export var do_bubbles = true
var is_wind_affected := false
var wind_areas_inside := []
var home := Vector2(0, 0)
var rng = RandomNumberGenerator.new()

@export var base_gravity: float = 300.0
@export var water_gravity: float = 150.0
@export var speed: = Vector2(150, 350)
@export var editor_hidden = true

@onready var gravity := water_gravity if is_in_water else base_gravity

@onready var w = get_tree().get_root().get_node("World")

#Exported properties kept out of the in-game editor: spawns never store or set them, so they always come from the scene.
#A subclass adds its own with: return super() + ["my_property"]
func get_editor_hidden_properties() -> Array:
	return ["do_bubbles", "base_gravity", "water_gravity", "speed", "editor_hidden"]

func set_is_in_water(val):
	gravity = base_gravity if !val else water_gravity
	is_in_water = val
	WATER_PIXEL_SNAP.set_active(self, val) #keeps the sprite crisp under the water distortion

func apply_wind():
	if !is_wind_affected: return
	var strongest_by_dir := {}

	for area in wind_areas_inside:
		var key: Vector2 = area.wind_dir
		if not strongest_by_dir.has(key) or area.speed > strongest_by_dir[key].speed:
			strongest_by_dir[key] = area

	for strong_area in strongest_by_dir.values():
		if is_on_floor() && (strong_area.wind_dir == Vector2.DOWN || (strong_area.wind_dir == Vector2.UP && strong_area.speed <= 4.0)):
			continue
		#print(strongest_by_dir.values().size(), " strong wind : ", strong_area.wind_dir, " , ", strong_area.speed)
		velocity += strong_area.wind_dir * strong_area.speed

#do not _ready() as it will be shadowed

#func on_editor_select():
	#modulate = Color(2,2,2)
#
#func on_editor_deselect():
	#modulate = Color(1,1,1)
