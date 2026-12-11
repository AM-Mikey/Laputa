extends State

enum SweepPhase { MOVING_TO_START, TELEGRAPH_SWEEPING, SWEEPING, LOOPING, END_LAG}

@onready var propeller_hitbox = main.get_node("PropellerHitbox")
@onready var propeller_sfx = main.get_node("PropellerLoop")

@export var sweep_speed := 230.0
@export var overshoot_distance := 10.0
@export var ground_approach_rate := 10.0
@export var loop_duration := 1.3
@export var flip_duration := 0.25
@export var ground_clearance := 48.0

var arena_rect := Rect2()
var left_end_x := 0.0
var right_end_x := 0.0
var hover_height := 0.0
var start_x := 0.0
var sweep_end_x := 0.0
var start_y := 0.0
var loop_base_y := 0.0
var loop_radius_x := 0.0
var loop_height := 0.0
var sweep_direction := 0.0
var sweep_progress := 0.0
var loop_progress := 0.0
var flip_elapsed := 0.0
var sweep_phase: SweepPhase = SweepPhase.MOVING_TO_START



func state_start(_prev_state: StringName):
	#if !propeller_sfx:
		#propeller_sfx = main.get_node("PropellerLoop")

	propeller_hitbox.monitoring = true
	propeller_hitbox.monitorable = true
	arena_rect = main.get_arena_rect()
	left_end_x = arena_rect.position.x + 48.0
	right_end_x = arena_rect.end.x - 48.0
	hover_height = main.get_hover_height()
	start_x = left_end_x if abs(main.global_position.x - left_end_x) < abs(main.global_position.x - right_end_x) else right_end_x
	sweep_direction = -1.0 if start_x == right_end_x else 1.0
	var opposite_end_x = right_end_x if sweep_direction > 0.0 else left_end_x
	loop_radius_x = 16.0
	sweep_end_x = opposite_end_x - sweep_direction * loop_radius_x + sweep_direction * overshoot_distance
	loop_base_y = arena_rect.end.y - ground_clearance
	loop_height = 60.0
	sweep_phase = SweepPhase.MOVING_TO_START
	sweep_progress = 0.0
	loop_progress = 0.0
	flip_elapsed = 0.0
	main.look_dir = Vector2(sign(start_x - main.global_position.x), 0.0)
	main.ap.play("propeller_lunge_air")
	#main.ap.queue("fly_fast_spin")
	propeller_sfx.play()

	if main.is_at_x(start_x):
		begin_sweep_telegraph()


func state_end(_next_state: StringName):
	propeller_hitbox.monitoring = false
	propeller_hitbox.monitorable = false
	propeller_sfx.pitch_scale = 1.5
	propeller_sfx.stop()
	$EndLag.stop()
	$Telegraph.stop()


func state_physics_process(delta: float):
	match sweep_phase:
		SweepPhase.MOVING_TO_START:
			main.look_dir = Vector2(sign(start_x - main.global_position.x), 0.0)
			main.global_position.x = move_toward(main.global_position.x, start_x, sweep_speed * delta)
			main.global_position.y = hover_height
			if main.is_at_x(start_x):
				main.global_position.x = start_x
				begin_sweep_telegraph()
		SweepPhase.SWEEPING:
			sweep_progress = minf(sweep_progress + sweep_speed * delta / abs(sweep_end_x - start_x), 1.0)
			main.look_dir = Vector2(sweep_direction, 0.0)
			main.global_position.x = lerpf(start_x, sweep_end_x, sweep_progress)

			var approach_rate = maxf(ground_approach_rate, 0.001)
			var ground_progress = (1.0 - exp(-approach_rate * sweep_progress)) / (1.0 - exp(-approach_rate))
			main.global_position.y = lerpf(start_y, loop_base_y, ground_progress)

			if sweep_progress >= 1.0:
				sweep_phase = SweepPhase.LOOPING
		SweepPhase.LOOPING:
			loop_progress = minf(loop_progress + delta / maxf(loop_duration, 0.001), 1.0)
			var angle = loop_progress * TAU
			main.global_position.x = sweep_end_x + sweep_direction * loop_radius_x * sin(angle)
			main.global_position.y = loop_base_y - loop_height * (1.0 - cos(angle))
			var horizontal_direction = sweep_direction if cos(angle) >= 0.0 else -sweep_direction
			main.look_dir = Vector2(horizontal_direction, 0.0)

			if loop_progress >= 0.5:
				sweep_phase = SweepPhase.END_LAG
				$EndLag.start()
				flip_elapsed = 0.0
				main.look_dir = Vector2(-sweep_direction, 0.0)
				main.ap.play("fly")
		SweepPhase.END_LAG:
			propeller_sfx.pitch_scale = max(propeller_sfx.pitch_scale * 0.25, 1.5)


func begin_sweep_telegraph():
	start_y = hover_height
	main.global_position.y = start_y
	sweep_phase = SweepPhase.TELEGRAPH_SWEEPING
	propeller_sfx.volume_db = 15.0
	var tween = main.create_tween()
	tween.tween_property(propeller_sfx, "pitch_scale", 2.5, 1.2)
	await tween.finished
	begin_sweep()
	#$Telegraph.start()

func begin_sweep():
	propeller_sfx.volume_db = 10.0
	propeller_sfx.pitch_scale = 2.0
	start_y = hover_height
	main.global_position.y = start_y
	sweep_phase = SweepPhase.SWEEPING


func _on_EndLag_timeout() -> void:
	sm.change_state("landing")
