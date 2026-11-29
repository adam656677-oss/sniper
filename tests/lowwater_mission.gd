extends SceneTree

# Mission 4, Lowwater Bridge: a convoy on a timer, a moving truck stopped by a
# led rifle round, escorts reacting, the witness rescue and the timed failure.
# The simulation is frozen and stepped by hand so rounds and vehicles move in
# lockstep at the weapon's own substep.

const Ballistics = preload("res://ballistics.gd")
const MissionCatalog = preload("res://scenes/ui/mission_catalog.gd")
const Atmosphere = preload("res://scenes/levels/atmosphere.gd")
const SCENE := "res://lowwater_mission.tscn"
const STEP := 1.0 / 120.0
const CAR_ESCORTS := ["LeadEscort1", "LeadEscort2", "TruckGuard1", "TruckGuard2"]

var failures := 0
var state: Node
var story: Node
var dialogue: Node
var progression: Node
var saves: Node

func check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: " + label)
	else:
		failures += 1
		push_error("FAIL: " + label)

func _initialize() -> void:
	call_deferred("run_tests")

func load_mission() -> Node:
	var packed = load(SCENE)
	if not (packed is PackedScene):
		return null
	var game = packed.instantiate()
	root.add_child(game)
	await process_frame
	await physics_frame
	return game

# Stop the engine driving anything; the test steps the convoy, rounds and witness itself.
func freeze(game: Node) -> void:
	game.set_physics_process(false)
	game.level.set_physics_process(false)
	for enemy in game.level.enemies:
		enemy.set_physics_process(false)

func advance(level: Node, seconds: float, step: float = 0.1) -> void:
	for i in range(int(round(seconds / step))):
		level.advance_mission(step)

func distance_to_route(convoy: Node, node: Node3D) -> float:
	var local: Vector3 = convoy.to_local(node.global_position)
	return local.distance_to(convoy.curve.get_closest_point(local))

func offset_at(convoy: Node, point: Vector3) -> float:
	return convoy.curve.get_closest_offset(convoy.to_local(point))

# The overwatch eye: standing on the bluff at the spawn point.
func bluff_eye(level: Node) -> Vector3:
	return level.spawn_point + Vector3(0, 0.65, 0)

# Where a zone of a moving vehicle will be when a round fired now arrives:
# iterate the time of flight to the predicted point.
func lead_point(game: Node, eye: Vector3, vehicle: Node, index: int, zone: String) -> Dictionary:
	var weapon = game.weapon
	var params: Dictionary = weapon.ballistic_params()
	var speed: float = weapon.profile().muzzle_velocity
	var elevation := Ballistics.zero_angle(speed, weapon.zero_range(), params)
	var target: Vector3 = vehicle.zone_point(zone)
	var velocity: Vector3 = game.level.convoy.velocity_of(index)
	var aim := target
	var time := 0.0
	for i in range(4):
		time = float(Ballistics.simulate_flat(speed, elevation, eye.distance_to(aim), params).time)
		aim = target + velocity * time
	return {"point": aim, "time": time, "lead": aim.distance_to(target), "range": eye.distance_to(aim)}

# Fire the rifle from eye at point, raised by the holdover for its range, and
# fly the round while the convoy keeps driving.
func fire_at(game: Node, eye: Vector3, point: Vector3) -> void:
	var weapon = game.weapon
	game.camera.global_position = eye
	var aim := point + Vector3(0, weapon.holdover_at(eye.distance_to(point)), 0)
	game.camera.look_at(aim, Vector3.UP)
	weapon.shot_remaining = 0.0
	weapon.reload_remaining = 0.0
	weapon.ammo = maxi(weapon.ammo, 1)
	weapon.fire_weapon()
	var steps := 0
	while not weapon.projectiles.is_empty() and steps < 600:
		game.level.advance_mission(STEP)
		weapon.advance_projectiles(STEP)
		steps += 1

func floor_below(level: Node, point: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(point, point + Vector3(0, -40, 0))
	return level.get_world_3d().direct_space_state.intersect_ray(query)

func run_tests() -> void:
	state = root.get_node("GameState")
	story = root.get_node("StoryCampaign")
	dialogue = root.get_node("StoryDialogue")
	progression = root.get_node("Progression")
	saves = root.get_node("SaveSystem")
	progression.reset()
	progression.save_progress()

	# Catalog and records.
	var index := MissionCatalog.index_for_scene(SCENE)
	check(index >= 0 and MissionCatalog.get_mission(index).title == "Lowwater Bridge", "Lowwater Bridge is listed in the mission catalog")
	check(index == MissionCatalog.index_for_scene("res://compound_mission.tscn") + 1, "It is listed after The Compound")
	check(progression.mission_id_for(SCENE) == "lowwater_bridge", "Lowwater Bridge has its own Progression mission id")

	# Play it as the active campaign chapter, reached by finishing The Compound.
	story.start_new_campaign()
	story.complete_prologue()
	for scene in ["res://kestrel_mission.tscn", "res://main.tscn", "res://compound_mission.tscn"]:
		story.record_mission_completed(scene)
	check(story.active_chapter == "lowwater_bridge", "Finishing The Compound makes Lowwater Bridge the active chapter")
	dialogue.clear_queue()

	var game = await load_mission()
	check(game != null, "Lowwater Bridge mission scene loads")
	if game == null:
		quit(1)
		return
	var level = game.level
	var convoy = level.convoy
	freeze(game)
	check(dialogue.panel.visible and dialogue.line_label.text.contains("Lowwater Bridge"), "Mara's briefing plays when the chapter starts")
	dialogue.clear_queue()

	# Rain at dusk from the atmosphere presets.
	var dusk: Dictionary = Atmosphere.TIME[Atmosphere.TimeOfDay.DUSK]
	var rain: Dictionary = Atmosphere.WEATHER[Atmosphere.Weather.RAIN]
	check(level.time_of_day == Atmosphere.TimeOfDay.DUSK and level.weather == Atmosphere.Weather.RAIN, "Lowwater Bridge is set at dusk in the rain")
	check(is_equal_approx(level.visibility_factor(), float(dusk.visibility) * float(rain.visibility)) and is_equal_approx(level.hearing_factor(), float(rain.hearing)), "Rain at dusk cuts guard sight and hearing by the presets")
	var world = level.get_node_or_null("WorldEnvironment")
	check(world != null and is_equal_approx(world.environment.fog_density, float(rain.fog)) and is_equal_approx(level.get_node("Sun").light_energy, float(dusk.sun_energy)), "The rain haze and the dusk sun are applied")
	check(level.conditions_text().begins_with("Dusk, rain") and level.conditions_text().contains("Convoy departs in"), "The HUD conditions line reads dusk, rain and the convoy countdown")

	# Blockout layout.
	check(level.get_node_or_null("LowwaterBridge") != null and level.get_node_or_null("OverwatchBluff") != null and level.get_node_or_null("BoatLanding") != null, "The blockout has the bridge, the overwatch bluff and the boat landing")
	var bluff_floor := floor_below(level, level.spawn_point)
	check(not bluff_floor.is_empty() and bluff_floor.position.y >= 9.5 and bluff_floor.collider.name == "OverwatchBluff", "Elias starts on top of the overwatch bluff")
	var deck := floor_below(level, Vector3(0, 5, 0))
	check(not deck.is_empty() and absf(deck.position.y) < 0.1 and deck.collider.name == "LowwaterBridge", "The bridge deck spans the river gap at road level")
	var gap := floor_below(level, Vector3(0, 5, 40))
	check(gap.is_empty() or gap.position.y < -15.0, "The river gap beside the bridge has no floor to stand on")

	# The convoy on its route.
	var names: Array = convoy.vehicles.map(func(v): return String(v.name))
	check(names == ["EscortCar", "ServerTruck", "Transport"], "The convoy is an escort car, the server truck and the transport, in that order")
	var truck = convoy.vehicles[1]
	var transport = convoy.vehicles[2]
	var on_route := true
	for vehicle in convoy.vehicles:
		on_route = on_route and distance_to_route(convoy, vehicle) < 0.1
	check(on_route, "Every vehicle starts on the convoy route")
	check(is_equal_approx(convoy.offset_of(0) - convoy.offset_of(1), convoy.spacing) and convoy.offset_of(2) >= 0.0, "Vehicles keep their spacing along the route")
	check(convoy.phase == convoy.Phase.WAITING and level.mission_log.status("convoy") == MissionLog.Status.ACTIVE, "The convoy waits at its holding point and the timed objective is active")
	check(level.bridge_start_offset > convoy.offset_of(1) and level.bridge_end_offset > level.bridge_start_offset and convoy.curve.get_baked_length() > level.bridge_end_offset + convoy.spacing, "The route runs down the road, across the bridge and beyond")
	check(level.enemies.size() == 7, "Five escorts ride the convoy and two guards hold the far-bank checkpoint")
	var riding := true
	for enemy_name in CAR_ESCORTS + ["TransportGuard"]:
		var escort = level.find_enemy(enemy_name)
		riding = riding and escort != null and level.is_mounted(escort) and not escort.visible and escort.collision_layer == 0
	check(riding, "Riding escorts are inside their vehicles: hidden and without collision")
	check(level.witness.is_alive() and level.witness.state == level.witness.State.RIDING and not level.witness.visible, "The witness rides hidden in the transport")
	check(level.mission_log.status("witness") == MissionLog.Status.HIDDEN and level.mission_log.status("exfil") == MissionLog.Status.HIDDEN, "The rescue and extraction wait until the convoy is stopped")
	check(level.mission_log.find("server").kind == MissionLog.Kind.SECONDARY and level.mission_log.find("first_shot").kind == MissionLog.Kind.OPTIONAL and level.mission_log.find("nonlethal").kind == MissionLog.Kind.OPTIONAL, "The server drive is a secondary, the first round and no lives are optional")

	# Moving along the path over time.
	var start_position: Vector3 = truck.global_position
	var start_offset: float = convoy.offset_of(1)
	advance(level, convoy.depart_delay - 0.5)
	check(convoy.phase == convoy.Phase.WAITING and truck.global_position.is_equal_approx(start_position), "The convoy holds until its departure time")
	advance(level, 1.0)
	check(convoy.phase == convoy.Phase.MOVING, "The convoy departs on its timer")
	advance(level, 4.0)
	var moved: float = convoy.offset_of(1) - start_offset
	check(moved > 10.0 and is_equal_approx(convoy.speed, convoy.cruise_speed), "The convoy accelerates to its cruise speed along the route (%.1f m in 4.5 s)" % moved)
	check(distance_to_route(convoy, truck) < 0.1 and truck.global_position.distance_to(start_position) > 10.0, "The truck stays on the route as it drives")
	check((-truck.global_basis.z).dot(convoy.velocity_of(1).normalized()) > 0.99, "Vehicles face along the road as they drive")
	var escort = level.find_enemy("TruckGuard1")
	check(escort.global_position.distance_to(truck.global_position) < 3.0, "Riding escorts move with their vehicle")
	check(level.conditions_text().contains("reaches the far bank in"), "Once moving, the HUD counts down to the far bank")

	# Lead the moving truck from the bluff.
	var eye := bluff_eye(level)
	game.weapon.wind = Vector3.ZERO
	convoy.drive_from(offset_at(convoy, Vector3(232, 0, 0)) + convoy.spacing, convoy.cruise_speed)
	var lead := lead_point(game, eye, truck, 1, "engine")
	check(lead.range > 230.0 and lead.range < 260.0 and lead.lead > 2.4 and lead.lead < 3.2, "From the bluff the truck at cruise needs %.2f m of lead at %.0f m (%.2f s flight)" % [lead.lead, lead.range, lead.time])
	fire_at(game, eye, lead.point)
	check(truck.disabled and truck.last_zone == "engine" and truck.hits == 1, "A led round from the bluff hits the moving truck's engine block and disables it")
	check(level.mission_log.status("convoy") == MissionLog.Status.COMPLETE and level.mission_log.status("before_bridge") == MissionLog.Status.COMPLETE and level.mission_log.status("first_shot") == MissionLog.Status.COMPLETE, "Stopping the truck with the first round before the bridge completes the convoy, bridge and first-round objectives")
	var alert := true
	for enemy_name in CAR_ESCORTS:
		var hunter = level.find_enemy(enemy_name)
		alert = alert and hunter.state == hunter.State.ALERT
	check(alert and level.coordinator.level >= level.coordinator.Level.ALERT, "The escorts go alert when the convoy is hit")
	check(dialogue.panel.visible and dialogue.line_label.text.contains("Truck's dead"), "Mara calls the truck stopped on the radio")
	dialogue.clear_queue()
	var hit_progress: float = convoy.progress
	advance(level, 4.0)
	check(convoy.phase == convoy.Phase.HALTED and convoy.speed == 0.0 and convoy.progress - hit_progress < 12.0, "The column brakes to a halt behind the dead truck")
	check(level.conditions_text().contains("Convoy stopped"), "The HUD shows the convoy stopped")
	var dismounted := true
	var away := true
	for enemy_name in CAR_ESCORTS + ["TransportGuard"]:
		var enemy = level.find_enemy(enemy_name)
		var vehicle = level.mounts[enemy_name]
		dismounted = dismounted and not level.is_mounted(enemy) and enemy.visible and enemy.collision_layer != 0 and enemy.is_physics_processing()
		dismounted = dismounted and enemy.global_position.distance_to(vehicle.global_position) < 4.0 and absf(enemy.global_position.y - 1.0) < 0.2
		if enemy_name != "TransportGuard":
			away = away and (enemy.global_position - vehicle.global_position).dot(eye - vehicle.global_position) < 0.0
	check(dismounted, "Escorts dismount beside their vehicles once the column halts")
	check(away, "They dismount on the side away from the shot")
	for enemy in level.enemies:
		enemy.set_physics_process(false)
	var guard = level.find_enemy("TransportGuard")
	var near_van: bool = guard.patrol_points.size() >= 3
	for point in guard.patrol_points:
		near_van = near_van and point.distance_to(transport.global_position) < 6.0
	check(near_van and guard.state == guard.State.PATROL, "The transport guard stays with the van, pacing past the rear door")
	check(level.mission_log.status("witness") == MissionLog.Status.ACTIVE, "Freeing the witness is revealed once the column halts")

	# The rescue and the server drive.
	level.interact(level.rescue_point() + Vector3(0, 0, 8))
	check(level.mission_log.status("witness") == MissionLog.Status.ACTIVE, "The transport cannot be opened from a distance")
	level.interact(level.rescue_point())
	check(level.mission_log.status("witness") == MissionLog.Status.COMPLETE and level.witness.state == level.witness.State.FOLLOWING and level.witness.visible, "Opening the transport's rear door frees the witness")
	check(level.mission_log.status("exfil") == MissionLog.Status.ACTIVE and story.seen_dialogue.has("lowwater_witness_freed"), "The landing is revealed and Nadia speaks once she is free")
	level.interact(level.server_point())
	check(level.mission_log.status("server") == MissionLog.Status.COMPLETE and story.has_evidence("black_ledger_fragment_04"), "The server drive is recovered from the truck's cargo doors and filed as evidence")
	check("\n".join(story.evidence_lines()).contains("LOWWATER"), "The dossier describes the Lowwater server")
	dialogue.clear_queue()
	game.player.global_position = level.rescue_point() + Vector3(0, 0, 14)
	var gap_before: float = level.witness.global_position.distance_to(game.player.global_position)
	advance(level, 4.0, 1.0 / 30.0)
	var gap_after: float = level.witness.global_position.distance_to(game.player.global_position)
	check(gap_after < gap_before - 5.0 and gap_after < 5.0, "The witness follows Elias (%.1f m to %.1f m)" % [gap_before, gap_after])

	# A checkpoint keeps the convoy, the escorts and the witness.
	var saved: Dictionary = saves.capture(game)
	var halted_at: float = convoy.progress
	convoy.place(convoy.spacing * 2.0)
	convoy.phase = convoy.Phase.WAITING
	truck.disabled = false
	level.witness.ride(transport)
	level.mount(level.find_enemy("TruckGuard1"), truck)
	saves.apply(game, saved)
	check(convoy.phase == convoy.Phase.HALTED and is_equal_approx(convoy.progress, halted_at) and truck.disabled, "Loading a checkpoint restores the stopped convoy")
	check(not level.is_mounted(level.find_enemy("TruckGuard1")) and level.find_enemy("TruckGuard1").visible and level.witness.state == level.witness.State.FOLLOWING and level.witness.visible, "Loading a checkpoint restores the dismounted escorts and the freed witness")
	for enemy in level.enemies:
		enemy.set_physics_process(false)

	# Extraction needs Elias and the witness on the landing.
	game.player.global_position = level.exfil_zone.global_position
	level.witness.global_position = level.exfil_zone.global_position + Vector3(22, 0, 0)
	level.advance_mission(STEP)
	check(level.mission_log.status("exfil") == MissionLog.Status.ACTIVE, "The landing does not count while the witness lags behind")
	level.witness.global_position = level.exfil_zone.global_position + Vector3(1.5, 0, 0)
	level.advance_mission(STEP)
	check(level.mission_log.status("exfil") == MissionLog.Status.COMPLETE, "Bringing the witness to the boat landing completes the extraction")
	game.check_outcome()
	check(state.finished and not state.failed, "Lowwater Bridge completes with the witness safe")
	check(level.mission_log.status("nonlethal") == MissionLog.Status.COMPLETE, "Nobody died, so Take no lives completes")
	check(progression.records.has("lowwater_bridge") and int(progression.records.lowwater_bridge.completions) == 1, "The finished mission writes a Lowwater Bridge record")
	check(story.is_chapter_complete("lowwater_bridge") and story.active_chapter == "glass_hollow" and not story.can_continue(), "Completing Lowwater Bridge records the chapter; Glass Hollow is still in development")
	check(game.results.visible and game.results.text.text.contains("Glass Hollow"), "The results screen names the next chapter")
	game.queue_free()
	await process_frame
	dialogue.clear_queue()

	# A shot without lead, then the clock runs out.
	story.start_new_campaign()
	game = await load_mission()
	level = game.level
	convoy = level.convoy
	truck = convoy.vehicles[1]
	freeze(game)
	eye = bluff_eye(level)
	game.weapon.wind = Vector3.ZERO
	convoy.drive_from(offset_at(convoy, Vector3(232, 0, 0)) + convoy.spacing, convoy.cruise_speed)
	fire_at(game, eye, truck.zone_point("engine"))
	check(not truck.disabled and truck.hits == 1 and truck.last_zone != "engine", "The same shot without lead strikes behind the engine (%s) and the truck keeps driving" % truck.last_zone)
	check(convoy.alarmed and convoy.phase == convoy.Phase.MOVING and level.mission_log.status("convoy") == MissionLog.Status.ACTIVE, "A hit that misses the engine does not stop the convoy")
	var mounted_alert := true
	for enemy_name in CAR_ESCORTS:
		var enemy = level.find_enemy(enemy_name)
		mounted_alert = mounted_alert and enemy.state == enemy.State.ALERT and level.is_mounted(enemy)
	check(mounted_alert and level.coordinator.level >= level.coordinator.Level.ALERT, "Escorts go alert when a round hits the convoy but stay mounted while it keeps moving")
	advance(level, 1.5)
	check(convoy.speed > convoy.cruise_speed + 2.0, "The alarmed convoy speeds up for the bridge")
	fire_at(game, eye, eye + Vector3(0, -3, -4))
	level.advance_mission(STEP)
	check(level.mission_log.status("first_shot") == MissionLog.Status.FAILED, "A second round before the stop fails the first-round optional")
	level.find_enemy("CheckpointGuard1").die()
	check(level.mission_log.status("nonlethal") == MissionLog.Status.FAILED, "Any death fails Take no lives")
	var steps := 0
	while convoy.phase != convoy.Phase.CROSSED and steps < 2000:
		level.advance_mission(0.1)
		steps += 1
	check(convoy.phase == convoy.Phase.CROSSED and convoy.offset_of(1) >= level.bridge_end_offset, "The convoy reaches the far end of the bridge")
	check(level.mission_log.status("convoy") == MissionLog.Status.FAILED and level.mission_log.status("before_bridge") == MissionLog.Status.FAILED, "The convoy crossing fails the timed objective")
	check(level.mission_log.status("witness") == MissionLog.Status.FAILED and level.mission_log.status("server") == MissionLog.Status.FAILED, "The witness and the server are lost with it")
	check(level.conditions_text().contains("across the bridge"), "The HUD reports the convoy across the bridge")
	game.check_outcome()
	check(state.failed, "Losing the convoy fails the mission")
	game.queue_free()
	await process_frame

	# A careless round into the transport kills the witness.
	game = await load_mission()
	level = game.level
	convoy = level.convoy
	transport = convoy.vehicles[2]
	freeze(game)
	eye = bluff_eye(level)
	game.weapon.wind = Vector3.ZERO
	convoy.drive_from(offset_at(convoy, Vector3(232, 0, 0)) + convoy.spacing * 2.0, convoy.cruise_speed)
	var van_lead := lead_point(game, eye, transport, 2, "passenger")
	fire_at(game, eye, van_lead.point)
	check(transport.last_zone == "passenger" and not level.witness.is_alive(), "A round into the transport's rear compartment kills the witness")
	check(level.mission_log.status("witness") == MissionLog.Status.FAILED and not transport.disabled and convoy.phase == convoy.Phase.MOVING, "Her death fails the rescue; the armoured van keeps driving")
	game.check_outcome()
	check(state.failed, "The mission fails if the witness dies")
	game.queue_free()
	await process_frame

	story.start_new_campaign()
	story.save_campaign()
	dialogue.clear_queue()
	progression.reset()
	progression.save_progress()
	if failures == 0:
		print("LOWWATER MISSION TESTS PASSED")
	quit(0 if failures == 0 else 1)
