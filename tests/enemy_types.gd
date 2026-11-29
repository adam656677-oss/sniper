extends SceneTree

# Enemy variety (checklist 5.4): the counter-sniper and the recon drone in the
# test arena, scenes/levels/enemy_arena.tscn. Every perception type is driven
# through tick() with explicit deltas, as tests/enemies.gd does for guards.

const ARENA := "res://scenes/levels/enemy_arena.tscn"
const SNIPER_SCENE := "res://scenes/enemies/counter_sniper.tscn"
const DRONE_SCENE := "res://scenes/enemies/drone.tscn"
const PLAYER_SCENE := "res://scenes/player/player.tscn"
# Scripts that use autoloads are loaded at run time: a SceneTree script compiles
# before the autoloads exist, so naming their classes here would not compile.
const ENEMY_SCRIPT := "res://scenes/enemies/enemy.gd"
const WEAPON_RIG_SCRIPT := "res://scenes/weapons/weapon_rig.gd"
const HitZones = preload("res://scenes/targets/hit_zones.gd")

var failures := 0
var state: Node
var level: Node
var player: Node
var rig: Node
var coordinator: Node
var sniper: Node
var drone: Node
var guard: Node
var heard: Array = []
var hits: Array = []
var drone_shots := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: " + label)
	else:
		failures += 1
		push_error("FAIL: " + label)

func _initialize() -> void:
	call_deferred("run_tests")

func place(enemy: Node, position: Vector3, facing: Vector3) -> void:
	enemy.global_position = position
	enemy.look_at(Vector3(facing.x, position.y, facing.z), Vector3.UP)

func shape_index(body: CollisionObject3D, node_name: String) -> int:
	var node: CollisionShape3D = body.get_node(node_name)
	for owner_id in body.get_shape_owners():
		if body.shape_owner_get_owner(owner_id) == node:
			return body.shape_owner_get_shape_index(owner_id, 0)
	return -1

func head() -> Vector3:
	return player.camera.global_position

# Ticks one enemy for a span of time in 0.1 s steps.
func run(enemy: Node, seconds: float, step: float = 0.1) -> void:
	for i in range(int(round(seconds / step))):
		enemy.tick(step)

func on_hit(_enemy: Node, shape: int, _damage: float) -> void:
	hits.append(shape)

func on_drone_fired(_enemy: Node, _hit: bool) -> void:
	drone_shots += 1

func on_event(event_name: String, position: Vector3) -> void:
	heard.append([event_name, position])

func reset_player(position: Vector3 = Vector3(0, 1, 0)) -> void:
	player.set_stance(player.Stance.STAND)
	player.global_position = position
	player.health = player.MAX_HEALTH
	player.suppression = 0.0

# A fresh arena, player and rifle for each section, so alert levels and bodies
# from one section never leak into the next.
func open_arena() -> bool:
	for node in [level, player, rig]:
		if node != null and is_instance_valid(node):
			node.queue_free()
	await process_frame
	state.reset()
	state.difficulty = state.Difficulty.NORMAL
	var packed: PackedScene = load(ARENA)
	if packed == null:
		return false
	level = packed.instantiate()
	root.add_child(level)
	# Ready has registered the hostiles; stop them before any physics frame runs.
	for enemy in level.enemies:
		enemy.set_physics_process(false)
	player = load(PLAYER_SCENE).instantiate()
	root.add_child(player)
	player.set_physics_process(false)
	level.player = player
	reset_player()
	rig = load(WEAPON_RIG_SCRIPT).new()
	root.add_child(rig)
	rig.camera = player.camera
	var excluded: Array[RID] = [player.get_rid()]
	rig.excluded = excluded
	rig.wind = Vector3.ZERO
	rig.body_hit.connect(level.on_body_hit)
	if level.has_method("report_impact"):
		rig.impact.connect(func(position, _normal, body): level.report_impact(position, body))
	await physics_frame
	await physics_frame
	for enemy in level.enemies:
		enemy.set_physics_process(false)
	coordinator = level.coordinator
	sniper = level.find_enemy("CounterSniper")
	drone = level.find_enemy("Drone")
	guard = level.find_enemy("Guard")
	return sniper != null and drone != null and guard != null

# A second counter-sniper with a single nest (it never relocates).
func spawn_lone_sniper(position: Vector3) -> Node:
	var lone: Node = load(SNIPER_SCENE).instantiate()
	lone.name = "LoneSniper"
	level.get_node("Enemies").add_child(lone)
	level.register_enemy(lone)
	lone.set_physics_process(false)
	place(lone, position, Vector3(0, position.y, 0))
	lone.focus_on(head())
	return lone

func fire_rifle_at(point: Vector3) -> bool:
	player.camera.look_at(point, Vector3.UP)
	rig.select_weapon(0)
	rig.shot_remaining = 0.0
	rig.reload_remaining = 0.0
	if not rig.fire_weapon():
		return false
	for i in range(10):
		rig.advance_projectiles(0.05)
	return true

func run_tests() -> void:
	state = root.get_node("GameState")
	var director: Node = root.get_node("AudioDirector")
	director.event_played.connect(on_event)
	check(ResourceLoader.exists(ARENA), "The enemy-types test arena scene exists")
	if not await open_arena():
		check(false, "The arena holds a counter-sniper, a recon drone and a guard")
		quit(1)
		return
	await sniper_perception()
	await sniper_phases()
	await sniper_counterplay()
	await drone_patrol_and_sensor()
	await drone_shot_down()
	await hearing_difference()
	await unchanged_guards()
	for node in [level, player, rig]:
		if is_instance_valid(node):
			node.queue_free()
	# Buzz and impact cues still playing would outlive the run.
	for voice in director._voices:
		if is_instance_valid(voice):
			voice.stop()
			voice.queue_free()
	director._voices.clear()
	for i in range(10):
		await process_frame
	if failures == 0:
		print("ENEMY TYPES TESTS PASSED")
	quit(0 if failures == 0 else 1)

func sniper_perception() -> void:
	var enemy_script: Script = load(ENEMY_SCRIPT)
	check(sniper.get_script().get_base_script() == enemy_script and drone.get_script().get_base_script() == enemy_script, "Both new types are Enemy subclasses with its hit zones, health and death")
	check(sniper in coordinator.enemies and drone in coordinator.enemies and sniper.coordinator == coordinator and drone.coordinator == coordinator, "Both join the level's AlertCoordinator")
	var scope = sniper.perception
	var eyes = guard.perception
	check(scope.view_distance >= eyes.view_distance * 3.0 and scope.fov_degrees <= eyes.fov_degrees / 10.0, "The scope reaches over three times a guard's view through a cone under a tenth as wide")
	check(scope.sensor != null and scope.eye_position().distance_to(sniper.scope.global_position) < 0.001, "The counter-sniper looks through its scope")
	# Long range inside the cone, nothing outside it.
	place(sniper, Vector3(0, 1, -300), Vector3(0, 1, 0))
	sniper.focus_on(head())
	await physics_frame
	var long_view: float = scope.visibility_of_player(player)
	check(long_view >= sniper.LOCK_VISIBILITY and long_view > 0.6, "A standing player 300 m away inside the scope cone is clearly visible (%.2f)" % long_view)
	place(guard, Vector3(4, 1, -300), Vector3(4, 1, 0))
	check(eyes.visibility_of_player(player) == 0.0, "A guard beside it cannot see that far")
	sniper.focus_on(Vector3(40, 1.65, 0))
	check(scope.visibility_of_player(player) == 0.0, "Seven degrees off the scope axis the same player is unseen")
	place(sniper, Vector3(20, 1, -20), Vector3(20, 1, 0))
	sniper.focus_on(Vector3(20, 1.65, 0))
	place(guard, Vector3(22, 1, -20), Vector3(22, 1, 0))
	await physics_frame
	check(scope.visibility_of_player(player) == 0.0 and eyes.visibility_of_player(player) > 0.0, "Close by but outside its narrow cone it misses a player a guard would see")
	place(guard, Vector3(60, 1, -60), Vector3(60, 1, -80))
	# Stance and distance.
	place(sniper, Vector3(0, 1, -300), Vector3(0, 1, 0))
	sniper.focus_on(head())
	player.set_stance(player.Stance.CROUCH)
	sniper.focus_on(head())
	check(scope.visibility_of_player(player) >= sniper.LOCK_VISIBILITY, "Crouched at 300 m the player can still be locked")
	player.set_stance(player.Stance.PRONE)
	sniper.focus_on(head())
	var prone_300: float = scope.visibility_of_player(player)
	check(prone_300 >= sniper.LOCK_VISIBILITY and prone_300 < long_view * 0.5, "Prone at 300 m is much fainter but still lockable in the open")
	place(sniper, Vector3(0, 1, -400), Vector3(0, 1, 0))
	sniper.focus_on(head())
	await physics_frame
	check(scope.visibility_of_player(player) < sniper.LOCK_VISIBILITY, "Prone at 400 m is too faint for the scope to lock")
	player.set_stance(player.Stance.STAND)
	sniper.focus_on(head())
	check(scope.visibility_of_player(player) >= sniper.LOCK_VISIBILITY, "Standing at 400 m it can lock")
	# Cover and occlusion.
	place(sniper, Vector3(0, 1, -300), Vector3(0, 1, 0))
	var low_wall: StaticBody3D = level.spawn_box(Vector3(0, 0.6, -3), Vector3(4, 1.2, 0.5), Color.GRAY)
	await physics_frame
	await physics_frame
	sniper.focus_on(head())
	check(scope.visibility_of_player(player) >= sniper.LOCK_VISIBILITY, "Standing behind low cover the scope still sees the head")
	player.set_stance(player.Stance.PRONE)
	sniper.focus_on(head())
	check(scope.visibility_of_player(player) == 0.0, "Prone behind low cover the player is hidden from the scope")
	player.set_stance(player.Stance.STAND)
	low_wall.queue_free()
	var wall: StaticBody3D = level.spawn_box(Vector3(0, 2, -150), Vector3(6, 4, 1), Color.GRAY)
	await physics_frame
	await physics_frame
	sniper.focus_on(head())
	check(scope.visibility_of_player(player) == 0.0, "A wall between them blocks the scope")
	wall.queue_free()
	await physics_frame
	await physics_frame
	# Conditions shrink its reach the way they shrink a guard's.
	level.time_of_day = 3
	check(scope.visibility_of_player(player) == 0.0, "At night 300 m is beyond the scope's reach")
	level.time_of_day = 2
	var dusk: float = scope.visibility_of_player(player)
	check(dusk > 0.0 and dusk < long_view, "At dusk the scope sees the player, but less well than at noon")
	level.time_of_day = 1

func sniper_phases() -> void:
	reset_player()
	place(sniper, Vector3(0, 1, -300), Vector3(0, 1, 0))
	sniper.focus_on(head())
	await physics_frame
	check(sniper.phase == sniper.Phase.SCANNING and not sniper.glint.visible and sniper.state == sniper.State.PATROL, "A scanning counter-sniper shows no glint")
	check(not level.threat_cues().has(tr("SCOPE GLINT")) and not level.threat_cues().has(tr("SNIPER AIMING")), "No glint cue while it scans")
	sniper.tick(0.1)
	check(sniper.phase == sniper.Phase.ACQUIRING and sniper.glint.visible and sniper.state == sniper.State.SUSPICIOUS, "Seeing the player in its scope starts acquiring and shows the scope glint")
	check(level.threat_cues().has(tr("SCOPE GLINT")), "The HUD cue names the glint while it acquires")
	var early_glint: float = sniper.glint_intensity()
	run(sniper, 2.6)
	check(sniper.phase == sniper.Phase.ACQUIRING and player.health == player.MAX_HEALTH, "Still acquiring after 2.6 s, and no shot yet")
	check(is_equal_approx(sniper.acquire_seconds(), 3.0), "Acquiring takes 3 s on Normal")
	run(sniper, 0.6)
	check(sniper.phase == sniper.Phase.AIMING and sniper.glint.visible and sniper.state == sniper.State.ALERT, "After acquiring it holds its aim, glint still showing")
	check(sniper.glint_intensity() > early_glint, "The glint is brighter on the aim hold than when acquiring began")
	check(level.threat_cues().has(tr("SNIPER AIMING")), "The HUD cue warns of the aim hold")
	run(sniper, 0.6)
	check(sniper.phase == sniper.Phase.AIMING and player.health == player.MAX_HEALTH, "No shot during the first part of the one-second aim hold")
	var shots_before: int = sniper.shots_fired
	run(sniper, 0.5)
	check(sniper.shots_fired == shots_before + 1 and is_equal_approx(player.health, player.MAX_HEALTH - 70.0), "The shot lands for 70 on Normal: survivable at full health")
	check(player.suppression > 0.3, "The shot suppresses the player like return fire")
	check(coordinator.level >= coordinator.Level.ALERT and coordinator.last_contact.distance_to(player.global_position) < 0.01, "The shot reports the contact to the squad")
	check(not sniper.glint.visible and not sniper.phase in [sniper.Phase.ACQUIRING, sniper.Phase.AIMING], "The glint goes out after the shot")
	# Relocation to the next nest after firing.
	var from_nest: int = sniper.nest_index
	check(sniper.nests.size() == 2 and sniper.phase == sniper.Phase.RELOCATING and not sniper.visible and sniper.collision_layer == 0, "After firing it drops out of sight to relocate")
	var hidden_ticks := 0
	while sniper.phase == sniper.Phase.RELOCATING and hidden_ticks < 60:
		sniper.tick(0.1)
		hidden_ticks += 1
	check(hidden_ticks <= int(sniper.RELOCATE_SECONDS * 10.0) + 1, "It is out of sight for at most %.0f s" % sniper.RELOCATE_SECONDS)
	check(sniper.nest_index != from_nest and sniper.global_position.distance_to(sniper.nests[sniper.nest_index]) < 0.01, "It reappears at another nest from its list")
	check(sniper.visible and sniper.collision_layer != 0 and sniper.phase == sniper.Phase.SCANNING, "...visible, hittable and scanning again")
	var toward: Vector3 = (head() - sniper.perception.eye_position()).normalized()
	check(sniper.perception.forward().dot(toward) > cos(deg_to_rad(1.0)), "It resumes scanning where it last saw the player")
	sniper.tick(0.1)
	check(sniper.phase == sniper.Phase.SCANNING, "It settles at the new nest before it can lock again")
	# Difficulty tunes the acquire time and the damage.
	state.difficulty = state.Difficulty.EASY
	var easy_time: float = sniper.acquire_seconds()
	var easy_damage: float = sniper.shot_damage()
	state.difficulty = state.Difficulty.HARD
	var hard_time: float = sniper.acquire_seconds()
	var hard_damage: float = sniper.shot_damage()
	state.difficulty = state.Difficulty.NORMAL
	check(is_equal_approx(easy_time, 5.0) and is_equal_approx(hard_time, 2.0), "Acquiring takes 5 s on Easy and 2 s on Hard")
	check(is_equal_approx(easy_damage, 35.0) and is_equal_approx(hard_damage, 105.0) and easy_damage < player.MAX_HEALTH and sniper.shot_damage() < player.MAX_HEALTH, "The round deals 35 on Easy, 70 on Normal and 105 on Hard")
	check(hard_time + sniper.AIM_HOLD_SECONDS >= 3.0, "Even on Hard the glint shows for at least 3 s before the shot")
	# A live shot on Easy from a single-nest sniper, which stays put.
	reset_player()
	var lone: Node = spawn_lone_sniper(Vector3(0, 1, -300))
	await physics_frame
	state.difficulty = state.Difficulty.EASY
	lone.tick(0.1)
	run(lone, 4.8)
	check(lone.phase == lone.Phase.ACQUIRING, "On Easy it is still acquiring after 4.8 s")
	run(lone, 1.5)
	check(lone.shots_fired == 1 and is_equal_approx(player.health, player.MAX_HEALTH - 35.0), "On Easy the shot lands for 35")
	check(lone.phase == lone.Phase.SCANNING and lone.visible and lone.global_position.distance_to(Vector3(0, 1, -300)) < 0.01, "A sniper with one nest stays put and scans again")
	state.difficulty = state.Difficulty.NORMAL
	level.remove_enemy_silently(lone)
	await process_frame

func sniper_counterplay() -> void:
	reset_player()
	var lone: Node = spawn_lone_sniper(Vector3(0, 1, -300))
	await physics_frame
	# Breaking line of sight.
	lone.tick(0.1)
	run(lone, 1.5)
	check(lone.phase == lone.Phase.ACQUIRING and lone.perception.awareness > 0.4, "Half way through acquiring")
	var wall: StaticBody3D = level.spawn_box(Vector3(0, 2, -150), Vector3(6, 4, 1), Color.GRAY)
	await physics_frame
	await physics_frame
	lone.tick(0.1)
	check(lone.phase == lone.Phase.SCANNING and not lone.glint.visible and lone.perception.awareness == 0.0, "Breaking line of sight loses the lock, puts the glint out and resets it")
	wall.queue_free()
	await physics_frame
	await physics_frame
	lone.focus_on(head())
	lone.tick(0.1)
	check(lone.phase == lone.Phase.SCANNING, "It does not relock during the short reacquire delay")
	run(lone, lone.REACQUIRE_DELAY)
	lone.focus_on(head())
	lone.tick(0.1)
	check(lone.phase == lone.Phase.ACQUIRING and lone.phase_time < 0.2 and lone.perception.awareness < 0.1, "Found again, it starts acquiring from zero")
	# Moving during the acquire.
	player.global_position = Vector3(2, 1, 0)
	lone.tick(0.1)
	check(lone.phase == lone.Phase.ACQUIRING, "Shifting 2 m keeps the lock")
	player.global_position = Vector3(5, 1, 0)
	lone.tick(0.1)
	check(lone.phase == lone.Phase.SCANNING and not lone.glint.visible, "Moving more than 4 m from where it locked on breaks the lock")
	# Prone at long range.
	reset_player()
	place(lone, Vector3(0, 1, -400), Vector3(0, 1, 0))
	run(lone, lone.REACQUIRE_DELAY + 0.1)
	lone.focus_on(head())
	lone.tick(0.1)
	check(lone.phase == lone.Phase.ACQUIRING, "Standing at 400 m it acquires")
	player.set_stance(player.Stance.PRONE)
	lone.tick(0.1)
	check(lone.phase == lone.Phase.SCANNING, "Going prone at 400 m loses the lock")
	# Prone behind cover during the aim hold: no shot.
	reset_player()
	place(lone, Vector3(0, 1, -300), Vector3(0, 1, 0))
	var low_wall: StaticBody3D = level.spawn_box(Vector3(0, 0.6, -3), Vector3(4, 1.2, 0.5), Color.GRAY)
	await physics_frame
	await physics_frame
	run(lone, lone.REACQUIRE_DELAY + 0.1)
	lone.focus_on(head())
	lone.tick(0.1)
	run(lone, 3.2)
	check(lone.phase == lone.Phase.AIMING, "Standing behind low cover it gets to the aim hold")
	player.set_stance(player.Stance.PRONE)
	lone.tick(0.1)
	run(lone, 1.5)
	check(lone.shots_fired == 0 and player.health == player.MAX_HEALTH and lone.phase == lone.Phase.SCANNING, "Going prone behind cover during the aim hold breaks the lock: no shot")
	low_wall.queue_free()
	await physics_frame
	await physics_frame
	# Near misses and hits make the relocating sniper move.
	reset_player()
	var arena_sniper: Node = sniper
	run(arena_sniper, 2.0)
	var at_nest: int = arena_sniper.nest_index
	level.report_impact(arena_sniper.perception.eye_position() + Vector3(18, 0, 0))
	check(arena_sniper.phase != arena_sniper.Phase.RELOCATING, "A round striking 18 m away is not a near miss")
	level.report_impact(arena_sniper.perception.eye_position() + Vector3(1.5, -0.5, 0))
	check(arena_sniper.phase == arena_sniper.Phase.RELOCATING and not arena_sniper.visible, "A round striking 1.5 m from its head sends it to relocate")
	run(arena_sniper, arena_sniper.RELOCATE_SECONDS + 0.2)
	check(arena_sniper.nest_index != at_nest and arena_sniper.visible, "...to its other nest")
	run(arena_sniper, 1.0)
	var torso := shape_index(arena_sniper, "Torso")
	var head_shape := shape_index(arena_sniper, "Head")
	arena_sniper.take_hit(torso, 90.0)
	check(arena_sniper.is_alive() and is_equal_approx(arena_sniper.health, 10.0) and arena_sniper.phase == arena_sniper.Phase.RELOCATING, "A torso hit wounds it and it relocates")
	run(arena_sniper, arena_sniper.RELOCATE_SECONDS + 0.2)
	arena_sniper.take_hit(head_shape, 9.0)
	check(not arena_sniper.is_alive() and arena_sniper.visible and coordinator.bodies.has(String(arena_sniper.name)), "A headshot kills it and leaves a body")
	check(arena_sniper not in level.enemies and arena_sniper not in coordinator.enemies, "A dead counter-sniper leaves the squad")
	# A rifle round through the glint is a headshot.
	reset_player()
	place(lone, Vector3(0, 1, -100), Vector3(0, 1, 0))
	await physics_frame
	run(lone, lone.CYCLE_SECONDS + 0.1)
	lone.focus_on(head())
	lone.tick(0.1)
	check(lone.glint.visible, "At 100 m its glint is showing")
	hits.clear()
	lone.hit_received.connect(on_hit)
	check(fire_rifle_at(lone.glint.global_position), "The rifle fires at the glint")
	check(hits.size() == 1 and HitZones.zone_for_shape(lone, hits[0]) == "head", "A round aimed through the glint strikes the head zone")
	check(not lone.is_alive() and not lone.glint.visible, "The headshot kills it and its glint goes out")
	# Saves keep the type's state sensible.
	var data: Dictionary = lone.capture()
	check(int(data.get("state", -1)) == lone.State.DEAD and data.has("nest_index"), "A capture records it as dead, with its nest")

func drone_patrol_and_sensor() -> void:
	await open_arena()
	drone.fired_at_player.connect(on_drone_fired)
	var sensor = drone.perception
	check(not sensor.hears and sensor.sensor != null, "The drone has a sensor and no ears")
	check(sensor.view_distance < sniper.perception.view_distance and sensor.fov_degrees > sniper.perception.fov_degrees, "Its sensor is wider and shorter than the scope")
	# The waypoint loop at altitude.
	reset_player(Vector3(0, 1, 150))
	var loop: PackedVector3Array = drone.patrol_points
	check(loop.size() == 4, "The arena drone flies a four-point loop")
	drone.global_position = loop[0]
	drone.patrol_index = 0
	var visited: Array = []
	var lowest := INF
	var highest := -INF
	for i in range(450):
		var before: int = drone.patrol_index
		drone.tick(0.1)
		if drone.patrol_index != before:
			visited.append(drone.patrol_index)
		lowest = minf(lowest, drone.global_position.y)
		highest = maxf(highest, drone.global_position.y)
		if i == 20:
			var heading: Vector3 = -drone.global_basis.z
			check(heading.dot((loop[1] - loop[0]).normalized()) > 0.99, "It faces the way it flies")
	check(visited.size() >= 5 and visited.slice(0, 5) == [1, 2, 3, 0, 1], "It flies its waypoints in order and loops back to the start (%s)" % [visited])
	check(highest - lowest < 0.05 and absf(lowest - loop[0].y) < 0.05, "It keeps its altitude")
	check(drone.state == drone.State.PATROL, "With nobody below it stays on patrol")
	# The downward-forward cone.
	drone.global_position = Vector3(0, 20, -60)
	drone.face(Vector3(0, 20, -100))
	reset_player(Vector3(0, 1, -60))
	await physics_frame
	var beneath: float = sensor.visibility_of_player(player)
	check(beneath > 0.5, "It sees a player directly beneath it (%.2f)" % beneath)
	player.global_position = Vector3(0, 1, -75)
	check(sensor.visibility_of_player(player) > 0.3, "It sees a player ahead and below")
	player.global_position = Vector3(0, 1, -45)
	check(sensor.visibility_of_player(player) == 0.0, "It does not see a player behind it")
	player.global_position = Vector3(0, 26, -63)
	check(sensor.visibility_of_player(player) == 0.0, "It does not see a player above it")
	player.global_position = Vector3(0, 1, -60)
	var roof: StaticBody3D = level.spawn_box(Vector3(0, 4, -60), Vector3(6, 0.3, 6), Color.GRAY)
	await physics_frame
	await physics_frame
	check(sensor.visibility_of_player(player) == 0.0, "A roof hides the player from it")
	roof.queue_free()
	await physics_frame
	await physics_frame
	# Spotting, sharing and escalation: the player stands 15 m ahead on its path.
	guard.change_state(guard.State.PATROL)
	guard.perception.awareness = 0.0
	check(coordinator.level == coordinator.Level.CALM, "The squad starts calm")
	drone.global_position = loop[0]
	drone.patrol_index = 1
	drone.face(loop[1])
	reset_player(Vector3(loop[0].x + 15, 1, loop[0].z))
	await physics_frame
	run(drone, 0.5)
	coordinator.advance(0.1)
	check(drone.state == drone.State.SUSPICIOUS and drone.awareness() >= 0.3 and drone.awareness() < 1.0, "A glimpse from above makes it suspicious")
	check(coordinator.level == coordinator.Level.SUSPICIOUS and guard.state == guard.State.PATROL, "The squad turns suspicious before any contact is shared")
	var hover_at: Vector3 = drone.global_position
	run(drone, 1.2)
	check(drone.global_position.distance_to(hover_at) < 0.01, "It hovers while it looks")
	check(drone.state == drone.State.ALERT and coordinator.level >= coordinator.Level.ALERT, "Confirmed, it escalates the squad to alert")
	check(guard.state == guard.State.INVESTIGATE and guard.last_known.distance_to(player.global_position) < 0.01, "It shares the player's position: the guard goes to investigate")
	check(coordinator.last_contact.distance_to(player.global_position) < 0.01, "The coordinator holds the drone's contact")
	check(level.threat_cues().has(tr("DRONE NEARBY")), "The HUD names a drone nearby")
	player.global_position = player.global_position + Vector3(0, 0, -8)
	run(drone, drone.CONTACT_INTERVAL + 0.2)
	check(guard.last_known.distance_to(player.global_position) < 0.01, "While it keeps the player in view it updates the squad")
	check(drone_shots == 0 and player.health == player.MAX_HEALTH, "It never attacks")
	# Losing the player.
	player.global_position = Vector3(0, 1, 150)
	run(drone, drone.LOSE_SIGHT_SECONDS + 0.2)
	check(drone.state == drone.State.SEARCH, "Losing the player, it searches along its loop")
	run(drone, drone.SEARCH_SECONDS + 0.2)
	check(drone.state == drone.State.PATROL and drone.awareness() == 0.0, "A fruitless search returns it to patrol")
	# A guard's contact brings it over to look.
	drone.global_position = loop[0]
	var call_to := Vector3(20, 1, -100)
	coordinator.report_contact(guard, call_to)
	var start_gap: float = Vector2(drone.global_position.x, drone.global_position.z).distance_to(Vector2(call_to.x, call_to.z))
	run(drone, 3.0)
	var gap: float = Vector2(drone.global_position.x, drone.global_position.z).distance_to(Vector2(call_to.x, call_to.z))
	check(drone.state == drone.State.INVESTIGATE and gap < start_gap - 10.0, "A squad contact brings it over to look")
	# Telegraph: buzz and beacon.
	heard.clear()
	var lit := 0
	var dark := 0
	for i in range(30):
		drone.tick(0.1)
		if drone.beacon.visible:
			lit += 1
		else:
			dark += 1
	var buzzes := heard.filter(func(entry): return entry[0] == "drone_buzz")
	check(buzzes.size() >= 5 and buzzes.all(func(entry): return entry[1].distance_to(drone.global_position) < 25.0), "It buzzes through AudioDirector as it flies (%d cues)" % buzzes.size())
	check(lit > 0 and dark > 0, "Its beacon blinks")
	var calm_period: float = drone.blink_period()
	drone.change_state(drone.State.ALERT)
	check(drone.blink_period() < calm_period, "The beacon blinks faster once it has spotted someone")

func drone_shot_down() -> void:
	await open_arena()
	reset_player()
	drone.global_position = Vector3(0, 20, -30)
	drone.face(Vector3(0, 20, -60))
	place(guard, Vector3(15, 1, -60), Vector3(15, 1, -80))
	await physics_frame
	heard.clear()
	check(fire_rifle_at(drone.global_position) and not drone.is_alive(), "One rifle round brings the drone down")
	check(drone not in level.enemies and drone not in coordinator.enemies, "A downed drone leaves the squad")
	coordinator.advance(0.1)
	check(coordinator.level == coordinator.Level.SUSPICIOUS, "Losing the drone makes the squad suspicious")
	var crash := Vector2(0, -30)
	check(guard.state == guard.State.INVESTIGATE and Vector2(guard.last_known.x, guard.last_known.z).distance_to(crash) < 1.0, "Nearby guards go to investigate where it fell")
	var start_height: float = drone.global_position.y
	heard.clear()
	run(drone, 1.0)
	check(drone.global_position.y < start_height - 5.0, "It falls")
	run(drone, 2.0)
	check(drone.crashed and drone.global_position.y < 0.5 and drone.global_position.y >= 0.0, "It comes to rest on the ground")
	check(coordinator.bodies.has(String(drone.name)) and coordinator.bodies[String(drone.name)].distance_to(drone.global_position) < 0.01, "Its wreck is registered where it landed")
	check(heard.filter(func(entry): return entry[0] == "drone_buzz").is_empty(), "A downed drone no longer buzzes")
	check(not drone.beacon.visible, "Its beacon goes dark")
	# A guard who finds the wreck escalates as for a body.
	var wreck: Vector3 = drone.global_position
	guard.change_state(guard.State.PATROL)
	place(guard, Vector3(wreck.x + 6, 1, wreck.z + 6), Vector3(wreck.x, 1, wreck.z))
	await physics_frame
	await physics_frame
	guard.check_bodies()
	check(guard.state == guard.State.SEARCH and coordinator.level >= coordinator.Level.ALERT, "A guard who finds the wreck searches and alerts the squad")
	# Any hit at all is enough.
	var second: Node = load(DRONE_SCENE).instantiate()
	second.name = "SecondDrone"
	level.get_node("Enemies").add_child(second)
	level.register_enemy(second)
	second.set_physics_process(false)
	second.global_position = Vector3(30, 20, -40)
	second.take_hit(shape_index(second, "Hull"), 1.0)
	check(not second.is_alive(), "Even a glancing hit brings a drone down")

# One gunshot heard by everyone in range: the difference between the drone's
# sight-only sensor and the counter-sniper's perception, side by side.
func hearing_difference() -> void:
	await open_arena()
	reset_player(Vector3(0, 1, -62))
	drone.global_position = Vector3(-25, 20, -40)
	drone.face(Vector3(-60, 20, -40))
	# The guard is out of earshot first, so no shared contact muddies the drone.
	place(guard, Vector3(300, 1, 300), Vector3(300, 1, 280))
	sniper.focus_on(Vector3(-20, 1.65, -600))
	await physics_frame
	check(sniper.perception.visibility_of_player(player) == 0.0 and drone.perception.visibility_of_player(player) == 0.0, "Neither the sniper nor the drone can see the player before the shot")
	var drone_known: Vector3 = drone.last_known
	level.report_noise(head(), 400.0)
	check(drone.state == drone.State.PATROL and drone.awareness() == 0.0 and drone.last_known == drone_known, "A rifle shot 40 m from the drone leaves it untouched: it is deaf")
	var toward: Vector3 = (head() - sniper.perception.eye_position()).normalized()
	check(sniper.perception.forward().dot(toward) > cos(deg_to_rad(4.0)), "The counter-sniper hears the same shot 260 m away and turns its scope toward the shooter")
	check(sniper.phase == sniper.Phase.SCANNING and not sniper.glint.visible, "Hearing alone is not a lock: no glint yet")
	sniper.tick(0.1)
	check(sniper.phase == sniper.Phase.ACQUIRING and sniper.glint.visible, "...then it sees and starts acquiring the shooter, glint and all")
	check(sniper.perception.hears and not drone.perception.hears, "Hearing is an explicit perception setting")
	# The same shot beside a guard: the guard hears it, and its alert reaches the
	# drone as a shared contact over the squad, not as sound.
	place(guard, Vector3(15, 1, -60), Vector3(15, 1, -80))
	level.report_noise(head(), 400.0)
	check(guard.threat_level() >= 1, "A guard 15 m from the shot hears it")
	check(drone.state == drone.State.INVESTIGATE, "The guard's shared contact, not the sound, sends the drone to look")

func unchanged_guards() -> void:
	var eyes = guard.perception
	check(eyes.view_distance == eyes.VIEW_DISTANCE and eyes.fov_degrees == eyes.FOV_DEGREES and eyes.falloff == 1.0 and eyes.sensor == null and eyes.hears, "Guards keep the default 120 m, 110 degree eyes and their hearing")
	var compound_level: Node = load("res://scenes/levels/compound.tscn").instantiate()
	check(compound_level.get("enemy_variety") == false, "The compound's enemy-variety flag defaults off")
	compound_level.free()
	var game: Node = load("res://compound_mission.tscn").instantiate()
	game.get_node("Level").enemy_variety = true
	root.add_child(game)
	game.set_physics_process(false)
	await physics_frame
	var compound = game.level
	var types: Array = compound.enemies.map(func(enemy): return enemy.get_script().resource_path.get_file())
	check(compound.enemies.size() == 6 and types.has("counter_sniper.gd") and types.has("drone.gd"), "With the flag on the compound adds one counter-sniper and one drone")
	check(int(compound.mission_log.find("eliminate").goal) == 6, "...and counts them toward eliminating every hostile")
	game.queue_free()
	await process_frame
