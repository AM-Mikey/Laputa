extends State

enum SweepPhase { MOVING_TO_START, SWEEPING }

@export var sweep_horizontal_speed := 150.0
@export var sweep_shot_interval := 0.5

var arena_rect := Rect2()
var arena_center_x := 0.0
var left_end_x := 0.0
var right_end_x := 0.0
var hover_height := 0.0
var start_x := 0.0
var target_x := 0.0
var sweep_phase: SweepPhase = SweepPhase.MOVING_TO_START
var sweep_started := false
var propeller_sfx = null


func state_start(_prev_state: StringName):
	if !propeller_sfx:
		propeller_sfx = main.get_node("PropellerLoop")

	arena_rect = main.get_arena_rect()
	arena_center_x = arena_rect.get_center().x
	left_end_x = arena_rect.position.x + 24.0
	right_end_x = arena_rect.end.x - 24.0
	hover_height = main.get_hover_height()
	start_x = left_end_x if abs(main.global_position.x - left_end_x) < abs(main.global_position.x - right_end_x) else right_end_x
	target_x = start_x
	sweep_phase = SweepPhase.MOVING_TO_START
	sweep_started = false
	main.look_dir = Vector2(sign(start_x - main.global_position.x), 0.0)
	propeller_sfx.play()

	if main.is_at_x(start_x):
		start_sweep()


func state_end(_next_state: StringName):
	$SweepFireTimer.stop()


func state_physics_process(delta: float):
	if sweep_started and sweep_phase == SweepPhase.MOVING_TO_START:
		return

	match sweep_phase:
		SweepPhase.MOVING_TO_START:
			move_straight_toward(target_x, delta)
			if main.is_at_x(target_x):
				main.global_position.x = target_x
				start_sweep()
		SweepPhase.SWEEPING:
			move_straight_toward(target_x, delta)
			if main.is_at_x(target_x):
				main.global_position.x = target_x
				sm.change_state("ground")


func move_straight_toward(next_target_x: float, delta: float):
	var direction = sign(next_target_x - main.global_position.x)
	main.look_dir = Vector2(direction, 0.0)
	main.global_position.x = move_toward(main.global_position.x, next_target_x, sweep_horizontal_speed * delta)
	main.global_position.y = hover_height


func start_sweep():
	if sweep_started:
		return

	sweep_started = true
	main.look_dir = Vector2(sign(arena_center_x - main.global_position.x), 0.0)
	var stationary_pos: Vector2 = main.global_position
	var tween: Tween = main.create_tween()
	tween.set_trans(Tween.TRANS_CUBIC)
	tween.tween_property(main, "global_position", stationary_pos + Vector2(main.look_dir.x * -5.0, -5.0), 0.5)
	tween.tween_property(main, "global_position", stationary_pos + Vector2(0.0, -3.0), 0.3)
	main.look_dir = Vector2(sign(arena_center_x - main.global_position.x), 0.0)

	await tween.finished
	target_x = right_end_x if main.global_position.x <= arena_center_x else left_end_x
	sweep_phase = SweepPhase.SWEEPING
	main.ap.play("fly_shoot_down")
	main.fire(Vector2.DOWN)
	$SweepFireTimer.start(sweep_shot_interval)


func _on_SweepFireTimer_timeout():
	if sweep_phase != SweepPhase.SWEEPING:
		return
	main.ap.play("fly_shoot_down")
	main.fire(Vector2.DOWN)
	$SweepFireTimer.start(sweep_shot_interval)
	await get_tree().create_timer(0.2).timeout
	main.reload(2.0)
