class_name JumpPlanner
#Ground probing and jump waypoint routing shared by NPCs and Juniper's stage moves.
#Bodies are CharacterBody2Ds whose origin is at their feet.

const WALK_STEP = 8.0
const WALK_HALF_WIDTH = 6.0
const FLOOR_RAY_DEPTH = 16.0
const MAX_STEP_DOWN = 12.0
const SAME_FLOOR = 4.0 #max y difference for a waypoint's floor to count as the floor walked to


#Every jump-tagged WaypointGlobal in the level, whoever owns it: index -> [WaypointGlobal]. Same index = connected.
static func get_jump_groups(tree: SceneTree) -> Dictionary:
	var out = {}
	for wp in tree.get_nodes_in_group("WaypointGlobals"):
		if wp.tag_name == "jump":
			if !out.has(wp.index):
				out[wp.index] = []
			out[wp.index].append(wp)
	return out

#The stage-tagged WaypointGlobal with this index, or null.
static func get_stage_mark(tree: SceneTree, index: int) -> Node:
	var found = null
	for wp in tree.get_nodes_in_group("WaypointGlobals"):
		if wp.tag_name == "stage" and wp.index == index:
			if found != null:
				printerr("ERROR: more than one stage waypoint with index %d, using %s" % [index, found.name])
				break
			found = wp
	return found


static func is_too_steep(body: CharacterBody2D, normal: Vector2) -> bool:
	return abs(normal.angle_to(Vector2.UP)) > body.floor_max_angle

#The floor y reached by walking from the body to x, or NAN if a wall, a drop or a steep slope is in the way.
static func get_walk_ground_y(body: CharacterBody2D, x: float) -> float:
	var space = body.get_world_2d().direct_space_state
	var exclude = [body.get_rid()]
	var dir = sign(x - body.global_position.x)
	var cur = body.global_position
	while dir != 0 and abs(x - cur.x) > 0.5:
		var next_x = cur.x + dir * min(WALK_STEP, abs(x - cur.x))
		var wall = space.intersect_ray(PhysicsRayQueryParameters2D.create(
				Vector2(cur.x, cur.y - 7), Vector2(next_x + dir * WALK_HALF_WIDTH, cur.y - 7), body.collision_mask, exclude))
		if !wall.is_empty() and is_too_steep(body, wall["normal"]):
			return NAN
		var ground = space.intersect_ray(PhysicsRayQueryParameters2D.create(
				Vector2(next_x, cur.y - 16), Vector2(next_x, cur.y + FLOOR_RAY_DEPTH), body.collision_mask, exclude))
		if ground.is_empty() or ground["position"].y - cur.y > MAX_STEP_DOWN or is_too_steep(body, ground["normal"]):
			return NAN
		cur = Vector2(next_x, ground["position"].y)
	return cur.y

#The floor under a waypoint (waypoints sit above it), or the waypoint itself with no floor within 2 tiles
static func get_landing_point(body: CharacterBody2D, waypoint_pos: Vector2) -> Vector2:
	var query = PhysicsRayQueryParameters2D.create(waypoint_pos + Vector2(0, -4), waypoint_pos + Vector2(0, 32), body.collision_mask, [body.get_rid()])
	var hit = body.get_world_2d().direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return waypoint_pos
	return Vector2(waypoint_pos.x, hit["position"].y)

#Whether the body can walk to the floor under a waypoint
static func can_walk_to(body: CharacterBody2D, waypoint_pos: Vector2) -> bool:
	var ground_y = get_walk_ground_y(body, waypoint_pos.x)
	return !is_nan(ground_y) and abs(get_landing_point(body, waypoint_pos).y - ground_y) <= SAME_FLOOR

#The best next hop toward goal: [from, to], where from is reachable on foot and to lands closer to goal. [] if none.
#Waypoints outside min_x..max_x are skipped.
static func find_jump_hop(body: CharacterBody2D, goal: Vector2, groups: Dictionary, min_x := -INF, max_x := INF) -> Array:
	var best = []
	var best_distance = INF
	var best_takeoff_distance = INF
	for group in groups.values():
		for from in group:
			var from_x = from.global_position.x
			if from_x < min_x or from_x > max_x:
				continue
			var from_ground = get_landing_point(body, from.global_position)
			var walk_y = get_walk_ground_y(body, from_x)
			if is_nan(walk_y) or abs(walk_y - from_ground.y) > SAME_FLOOR:
				continue
			var from_distance = from_ground.distance_to(goal)
			var takeoff_distance = abs(from_x - body.global_position.x)
			for to in group:
				if to == from or to.global_position.x < min_x or to.global_position.x > max_x:
					continue
				var to_distance = get_landing_point(body, to.global_position).distance_to(goal)
				if to_distance >= from_distance:
					continue
				if to_distance < best_distance or (to_distance == best_distance and takeoff_distance < best_takeoff_distance):
					best_distance = to_distance
					best_takeoff_distance = takeoff_distance
					best = [from, to]
	return best

#Launch velocity for an arc from -> to peaking jump_height above the higher of the two, simulated per physics tick.
static func get_launch_velocity(from: Vector2, to: Vector2, gravity: float, jump_height: float, dt: float) -> Vector2:
	var apex_y = min(from.y, to.y) - jump_height
	var vy = -sqrt(2.0 * gravity * (from.y - apex_y))
	var y = from.y
	var v = vy
	var flight_time = 0.0
	for frame in 600:
		v += gravity * dt
		y += v * dt
		flight_time += dt
		if v > 0.0 and y >= to.y:
			break
	return Vector2((to.x - from.x) / flight_time, vy)
