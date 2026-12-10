extends Node2D

const WATER_MIRAGE_SHADER = preload("res://src/Effect//Mirage/WaterMirage.gdshader")

var water_size: Vector2
@export var surface_pos_y := 0.5
@export_range(1, 16) var segment_width := 4
var segment_count: int #coarse segments

@export var player_splash_multiplier := 0.12
@export_range(0.0, 1000.0) var water_physics_speed := 80.0
@export var water_restoring_force := 0.02
@export var wave_energy_loss := 0.04
@export var wave_strength := 0.25
@export_range(1,64) var wave_spread_updates := 8
@export var splash_band_height := 12.0
@export var rest_threshold := 0.05

@export_group("Splash Detail")
@export var refine_min_splash := 3.0
@export var refine_radius := 32.0
@export var refine_hold := 0.3
@export var refine_detail_threshold := 0.5
@export var max_refined_width := 256.0
@export_group("")

@export var surface_line_thickness := 1.0
@export var surface_color := Color.AQUA
@export var water_fill_color := Color.STEEL_BLUE

@export var distortion_enabled := true
@export var distortion_activity_scale := 0.35 #counts as active past this threshold

var xs := PackedFloat32Array()
var heights := PackedFloat32Array()
var velocities := PackedFloat32Array()
var masses := PackedFloat32Array()
var link_a := PackedFloat32Array() #per link: 1 / (length * mass of left point)
var link_b := PackedFloat32Array() #per link: 1 / (length * mass of right point)
var spread_passes: int
var pass_strength: float #wave_strength * wave_spread_updates / spread_passes
var pinned_left: int
var pinned_right: int

var x_step: float #coarse spacing
var fine_per_cell: int #fine points per coarse cell
var cell_refined := PackedByteArray()
var cell_hold := PackedFloat32Array()
var refined_cells := 0
var max_refined_cells: int
var coarse_index := PackedInt32Array() #where each coarse point sits in xs

var recently_splashed := false

var surface_line: Line2D
var fill: Node2D #drawn as an explicit triangle strip, see _draw_fill()
var fill_points := PackedVector2Array()
var fill_indices := PackedInt32Array()
var fill_colors := PackedColorArray() #r = surface activity above that point, for the distortion
var fill_uvs := PackedVector2Array() #y = px below the surface, for the distortion
var bg_fill: Node2D

func _ready():
	_initiate_water()

func _initiate_water():
	water_size.x += 2 #to hide jump-rope effect
	position.x -= 1
	segment_count = maxi(int(ceil(water_size.x / segment_width)) + 1, 4)
	x_step = water_size.x / (segment_count - 1)
	fine_per_cell = maxi(1, roundi(x_step))
	cell_refined.resize(segment_count - 1)
	cell_hold.resize(segment_count - 1)
	cell_refined.fill(0)
	cell_hold.fill(0.0)
	max_refined_cells = int(ceil(max_refined_width / x_step))
	_rebuild_points()

	var line = Line2D.new()
	line.width = surface_line_thickness
	line.default_color = surface_color
	add_child(line)
	surface_line = line

	fill = Node2D.new()
	fill.show_behind_parent = true
	fill.draw.connect(_draw_fill)
	surface_line.add_child(fill)
	if distortion_enabled:
		_setup_distortion()

	#area: a band around the surface, so bodies moving around underwater (or between overlapping waters) don't splash
	%SplashDetector/CollisionShape2D.shape.size = Vector2(water_size.x, splash_band_height)
	%SplashDetector/CollisionShape2D.position = Vector2(water_size.x / 2.0, surface_pos_y)

	update_visuals()
	set_process(false)

func _rebuild_points():
	var new_xs := PackedFloat32Array()
	coarse_index.resize(segment_count)
	var fine := x_step / fine_per_cell
	for i in segment_count:
		coarse_index[i] = new_xs.size()
		new_xs.append(i * x_step)
		if i < segment_count - 1 and cell_refined[i]:
			for s in range(1, fine_per_cell):
				new_xs.append(i * x_step + s * fine)
	var n := new_xs.size()

	var new_h := PackedFloat32Array()
	var new_v := PackedFloat32Array()
	new_h.resize(n)
	new_v.resize(n)
	if xs.size() < 2:
		new_h.fill(surface_pos_y)
		new_v.fill(0.0)
	else: #both lists are sorted, so walk them together
		var j := 0
		var last := xs.size() - 2
		for i in n:
			var x := new_xs[i]
			while j < last and xs[j + 1] <= x:
				j += 1
			var t := clampf((x - xs[j]) / (xs[j + 1] - xs[j]), 0.0, 1.0)
			new_h[i] = lerpf(heights[j], heights[j + 1], t)
			new_v[i] = lerpf(velocities[j], velocities[j + 1], t)
	xs = new_xs
	heights = new_h
	velocities = new_v

	masses.resize(n)
	for i in n:
		var dl := xs[i] - xs[i - 1] if i > 0 else xs[1] - xs[0]
		var dr := xs[i + 1] - xs[i] if i < n - 1 else xs[n - 1] - xs[n - 2]
		masses[i] = (dl + dr) / 2.0
	link_a.resize(n - 1)
	link_b.resize(n - 1)
	for j in n - 1:
		var d := xs[j + 1] - xs[j]
		link_a[j] = 1.0 / (d * masses[j])
		link_b[j] = 1.0 / (d * masses[j + 1])

	#the shortest link sets how many passes are needed to stay stable (8 at 1px, 1 when everything is coarse)
	var min_spacing := fine if refined_cells > 0 else x_step
	spread_passes = maxi(1, int(ceil(float(wave_spread_updates) / (min_spacing * min_spacing) - 0.1))) #-0.1: a ~0.997px spacing still counts as 1px (adds ~1% per-pass strength, well inside stability)
	pass_strength = wave_strength * wave_spread_updates / spread_passes

	#the edges are held still (2px, like the old per-pixel version)
	pinned_left = 1
	while pinned_left < n and xs[pinned_left] < 2.0:
		pinned_left += 1
	pinned_right = 1
	while pinned_right < n and xs[n - 1 - pinned_right] > water_size.x - 2.0:
		pinned_right += 1

func _reset_surface():
	if refined_cells > 0:
		cell_refined.fill(0)
		cell_hold.fill(0.0)
		refined_cells = 0
		_rebuild_points()
	heights.fill(surface_pos_y)
	velocities.fill(0.0)

func _process(delta: float):
	if !is_on_screen():
		_reset_surface()
		update_visuals()
		set_process(false)
		return
	var step := minf(delta, 1/60.0)
	var still := update_physics(step)
	if still and !recently_splashed:
		_reset_surface()
		update_visuals()
		set_process(false)
		return
	recently_splashed = false
	if refined_cells > 0:
		_update_refinement(step)
	update_visuals()


func update_physics(delta) -> bool:
	var n := xs.size()
	var c: float = delta * water_physics_speed
	var restoring := water_restoring_force
	var loss := wave_energy_loss
	var rest := surface_pos_y
	var max_motion := 0.0

	for i in n:
		var v := velocities[i]
		var disp := heights[i] - rest
		v += (-restoring * disp - v * loss) * c
		velocities[i] = v
		heights[i] += v * c
		max_motion = maxf(max_motion, maxf(absf(disp), absf(v)))

	var k: float = pass_strength * c
	for p in spread_passes:
		var prev := heights[0]
		for j in n - 1:
			var next := heights[j + 1]
			var d := (next - prev) * k
			var a := d * link_a[j]
			var b := d * link_b[j]
			velocities[j] += a
			velocities[j + 1] -= b
			heights[j] += a
			heights[j + 1] -= b
			prev = next

	for i in pinned_left:
		heights[i] = rest
		velocities[i] = 0.0
	for i in pinned_right:
		heights[n - 1 - i] = rest
		velocities[n - 1 - i] = 0.0

	return max_motion < rest_threshold

#turns refined cells into coarse
func _update_refinement(delta: float):
	var changed := false
	for i in segment_count - 1:
		if !cell_refined[i]: continue
		if cell_hold[i] > 0.0:
			cell_hold[i] -= delta
			continue
		if _cell_detail(i) < refine_detail_threshold:
			cell_refined[i] = 0
			refined_cells -= 1
			changed = true
	if changed:
		_rebuild_points()

func _cell_detail(cell: int) -> float:
	var a := coarse_index[cell]
	var b := coarse_index[cell + 1]
	var worst := 0.0
	for k in range(a + 1, b):
		var t := (xs[k] - xs[a]) / (xs[b] - xs[a])
		worst = maxf(worst, absf(heights[k] - lerpf(heights[a], heights[b], t)))
	return worst

func _refine_around(local_x: float):
	var first := clampi(int(floor((local_x - refine_radius) / x_step)), 0, segment_count - 2)
	var last := clampi(int(floor((local_x + refine_radius) / x_step)), 0, segment_count - 2)
	var added := 0
	for i in range(first, last + 1):
		if !cell_refined[i]: added += 1
	if refined_cells + added > max_refined_cells:
		return #over the cap: this splash stays coarse
	for i in range(first, last + 1):
		cell_hold[i] = refine_hold
		if !cell_refined[i]:
			cell_refined[i] = 1
	if added > 0:
		refined_cells += added
		_rebuild_points()

func update_visuals() -> void:
	var n := xs.size()
	var line := PackedVector2Array()
	line.resize(n + 2)
	line[0] = Vector2(0, surface_pos_y)
	for i in n:
		line[i + 1] = Vector2(xs[i], heights[i])
	line[n + 1] = Vector2(water_size.x, surface_pos_y)
	surface_line.points = line

	var bottom_y: float = surface_pos_y + water_size.y
	fill_points.resize(n * 2)
	for i in n:
		fill_points[i] = Vector2(xs[i], heights[i])
		fill_points[n + i] = Vector2(xs[i], bottom_y)
	if fill_indices.size() != (n - 1) * 6:
		fill_indices.resize((n - 1) * 6)
		for i in n - 1:
			var k := i * 6
			fill_indices[k] = i
			fill_indices[k + 1] = i + 1
			fill_indices[k + 2] = n + i
			fill_indices[k + 3] = i + 1
			fill_indices[k + 4] = n + i + 1
			fill_indices[k + 5] = n + i
	if distortion_enabled:
		fill_colors.resize(n * 2)
		fill_uvs.resize(n * 2)
		for i in n:
			var activity := clampf((absf(heights[i] - surface_pos_y) + absf(velocities[i])) * distortion_activity_scale, 0.0, 1.0)
			var c := Color(activity, 0.0, 0.0, 1.0)
			fill_colors[i] = c
			fill_colors[n + i] = c
			fill_uvs[i] = Vector2(0.0, 0.0)
			fill_uvs[n + i] = Vector2(0.0, bottom_y - heights[i])
		if is_instance_valid(bg_fill):
			bg_fill.global_position = global_position
			bg_fill.queue_redraw()
	fill.queue_redraw()

func _draw_fill():
	if fill_indices.is_empty(): return
	if distortion_enabled:
		RenderingServer.canvas_item_add_triangle_array(fill.get_canvas_item(), fill_indices, fill_points, fill_colors, fill_uvs)
	else:
		RenderingServer.canvas_item_add_triangle_array(fill.get_canvas_item(), fill_indices, fill_points, PackedColorArray([water_fill_color]))

func _draw_bg_fill():
	if fill_indices.is_empty(): return
	RenderingServer.canvas_item_add_triangle_array(bg_fill.get_canvas_item(), fill_indices, fill_points, fill_colors, fill_uvs)


func _setup_distortion():
	#fresh screen copy right before the fill
	var bbc := BackBufferCopy.new()
	bbc.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(bbc)
	move_child(bbc, surface_line.get_index()) #before the surface line (and its fill)

	var m := ShaderMaterial.new()
	m.shader = WATER_MIRAGE_SHADER
	m.set_shader_parameter(&"skip_empty", true)
	m.set_shader_parameter(&"apply_tint", true)
	m.set_shader_parameter(&"tint", water_fill_color)
	fill.material = m

	bg_fill = Node2D.new()
	bg_fill.name = "PhysWaterBackground"
	bg_fill.visibility_layer = 1
	var bm := ShaderMaterial.new()
	bm.shader = WATER_MIRAGE_SHADER
	bg_fill.material = bm
	bg_fill.draw.connect(_draw_bg_fill)
	get_tree().root.add_child.call_deferred(bg_fill)

func _exit_tree():
	if is_instance_valid(bg_fill):
		bg_fill.queue_free()

func splash(splash_pos: Vector2, splash_velocity: float):
	if absf(splash_velocity) < rest_threshold: return
	if !is_on_screen(): return
	var local_x := to_local(splash_pos).x
	if absf(splash_velocity) >= refine_min_splash:
		_refine_around(local_x)
	_impulse_at(local_x, splash_velocity)


func _impulse_at(local_x: float, splash_velocity: float):
	var lo := 0
	var hi := xs.size() - 1
	while hi - lo > 1:
		var mid := int((lo + hi) / 2.0)
		if xs[mid] <= local_x: lo = mid
		else: hi = mid
	var i := hi if absf(xs[hi] - local_x) < absf(xs[lo] - local_x) else lo
	velocities[i] = splash_velocity / masses[i]
	recently_splashed = true
	set_process(true)

func is_on_screen() -> bool:
	var vp := get_viewport()
	if vp == null: return false
	var view: Rect2 = vp.get_canvas_transform().affine_inverse() * vp.get_visible_rect()
	var margin := 16.0
	var surface := Rect2(global_position + Vector2(0, surface_pos_y - margin), Vector2(water_size.x, margin * 2.0))
	return view.intersects(surface)

func _get_body_velocity_y(body: Node) -> float:
	if body is CharacterBody2D:
		return body.velocity.y
	elif body is RigidBody2D:
		return body.linear_velocity.y
	return 0.0

### SIGNALS ###

#Entering the surface band from either side is one crossing: from above it's an entry, from below an exit.
func _on_SplashDetector_body_entered(body: Node2D): #always a PhysicsLayerBody
	if body.just_spawned:
		return
	var target = body.get_parent()
	var vy := _get_body_velocity_y(target)
	splash(target.global_position, -absf(vy) * player_splash_multiplier)
