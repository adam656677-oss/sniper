extends LevelBase

# Mission 4, Lowwater Bridge (docs/design/mission-04-lowwater-bridge.md). Rain at
# dusk on a river road: a three-vehicle convoy drives for the bridge on a timer.
# A led rifle round in the server truck's engine block stops the column; the
# escorts dismount and hunt the shooter while the transport's guard stays with
# the van; the witness is freed from the transport and brought to the boat
# landing. If the truck clears the far end of the bridge first, the convoy is
# lost. Primitive blockout geometry, like the other missions.

const ESCORT_CAR := 0
const SERVER_TRUCK := 1
const TRANSPORT := 2
# Who rides in which vehicle (convoy index), in seating order.
const RIDERS := {
	"LeadEscort1": ESCORT_CAR, "LeadEscort2": ESCORT_CAR,
	"TruckGuard1": SERVER_TRUCK, "TruckGuard2": SERVER_TRUCK,
	"TransportGuard": TRANSPORT,
}
const GUARDIAN := "TransportGuard" # stays with the van after the halt
const CHECKPOINT_GUARDS := ["CheckpointGuard1", "CheckpointGuard2"]
const RIDE_HEIGHT := 2.5 # riders sit high inside their vehicle, out of reach
const DISMOUNT_SIDE := 2.4 # metres off a vehicle's centre line
const RESCUE_DOOR := Vector3(0, 1.0, 3.3) # behind the transport's rear doors
const CARGO_DOOR := Vector3(0, 1.0, 5.0) # behind the truck's cargo doors
const ROAD_WIDTH := 6.0

@export var bridge_east := Vector3(22, 0, 0)
@export var bridge_west := Vector3(-22, 0, 0)
@export var landing_point := Vector3(18, 1, 62)

@onready var convoy: Convoy = $Convoy
@onready var witness: Witness = $Witness

var bridge_start_offset := 0.0
var bridge_end_offset := 0.0
var mounts := {} # rider name -> the vehicle they ride (kept after they dismount)
var riding := {} # rider name -> true while inside
var last_threat := Vector3.ZERO
var exfil_zone: TriggerZone

func _ready() -> void:
	bridge_start_offset = convoy.curve.get_closest_offset(convoy.to_local(bridge_east))
	bridge_end_offset = convoy.curve.get_closest_offset(convoy.to_local(bridge_west))
	convoy.finish_offset = bridge_end_offset
	_build_environment()
	super._ready()
	_build_navigation()
	convoy.vehicle_hit.connect(_on_vehicle_hit)
	convoy.vehicle_disabled.connect(_on_convoy_stopped)
	convoy.halted.connect(_on_convoy_halted)
	convoy.crossed.connect(_on_convoy_crossed)
	witness.died.connect(_on_witness_died)
	for rider in RIDERS:
		var enemy = find_enemy(rider)
		if enemy:
			mount(enemy, convoy.vehicles[RIDERS[rider]])
	witness.ride(convoy.vehicles[TRANSPORT])

func setup_objectives() -> void:
	mission_log.add("convoy", "Stop the convoy before it crosses Lowwater Bridge")
	mission_log.add("witness", "Free the witness from the transport", MissionLog.Kind.PRIMARY, 1, true)
	mission_log.add("exfil", "Bring the witness to the boat landing", MissionLog.Kind.PRIMARY, 1, true)
	mission_log.add("server", "Recover the command server's drive", MissionLog.Kind.SECONDARY)
	mission_log.add("before_bridge", "Stop the convoy before it reaches the bridge", MissionLog.Kind.SECONDARY)
	mission_log.add("first_shot", "Stop the convoy with your first round", MissionLog.Kind.OPTIONAL)
	mission_log.add("nonlethal", "Take no lives", MissionLog.Kind.OPTIONAL)
	exfil_zone = add_trigger("BoatLandingExfil", landing_point, Vector3(16, 6, 12))
	exfil_zone.enabled = false

func restore_triggers() -> void:
	exfil_zone.enabled = mission_log.status("exfil") == MissionLog.Status.ACTIVE

func truck() -> ConvoyVehicle:
	return convoy.vehicles[SERVER_TRUCK]

func transport() -> ConvoyVehicle:
	return convoy.vehicles[TRANSPORT]

func rescue_point() -> Vector3:
	return transport().global_transform * RESCUE_DOOR

func server_point() -> Vector3:
	return truck().global_transform * CARGO_DOOR

# Rounds fired so far this mission, from the mission root's statistics.
func shots_fired() -> int:
	var stats = mission.get("stats") if mission else null
	return int(stats.get("shots", 0)) if stats is Dictionary else 0

func _physics_process(delta: float) -> void:
	super._physics_process(delta)
	if GameState.simulation_active():
		advance_mission(delta)

# One step of the convoy, the riders, the witness and the extraction check.
func advance_mission(delta: float) -> void:
	convoy.advance(delta)
	for rider in riding:
		var enemy = find_enemy(rider)
		if enemy:
			_carry(enemy, mounts[rider])
	witness.advance(delta)
	if convoy.is_moving() and not convoy.stopping and convoy.offset_of(SERVER_TRUCK) >= bridge_start_offset:
		mission_log.fail("before_bridge")
	if not convoy.stopping and shots_fired() > 1:
		mission_log.fail("first_shot")
	if mission_log.status("exfil") == MissionLog.Status.ACTIVE and player and witness.is_alive() \
			and exfil_zone.contains(player.global_position) and exfil_zone.contains(witness.global_position):
		mission_log.complete("exfil")

# --- Riders -------------------------------------------------------------------

func is_mounted(enemy: Node) -> bool:
	return enemy != null and bool(riding.get(String(enemy.name), false))

# Inside the vehicle: hidden, without collision, not thinking. Still registered
# with the coordinator, so shared contacts and noise reach them.
func mount(enemy, vehicle: Node3D) -> void:
	var rider := String(enemy.name)
	mounts[rider] = vehicle
	riding[rider] = true
	enemy.set_physics_process(false)
	enemy.visible = false
	enemy.collision_layer = 0
	enemy.collision_mask = 0
	enemy.velocity = Vector3.ZERO
	_carry(enemy, vehicle)

func _carry(enemy: Node3D, vehicle: Node3D) -> void:
	enemy.global_position = vehicle.global_position + Vector3(0, RIDE_HEIGHT, 0)
	enemy.rotation.y = vehicle.global_rotation.y

# Out of the vehicle where they stand now (after a restore) or beside it.
func _release(enemy) -> void:
	riding.erase(String(enemy.name))
	enemy.collision_layer = 1
	enemy.collision_mask = 1
	enemy.visible = true
	enemy.set_physics_process(true)

# Riders step out on the side of the vehicle away from the threat, spread along it.
func dismount(enemy: Node3D, threat: Vector3) -> void:
	var vehicle: Node3D = mounts[String(enemy.name)]
	var across: Vector3 = vehicle.global_basis.x
	var forward: Vector3 = -vehicle.global_basis.z
	var side := -DISMOUNT_SIDE if across.dot(threat - vehicle.global_position) > 0.0 else DISMOUNT_SIDE
	var seat := 0
	for rider in RIDERS:
		if rider == String(enemy.name):
			break
		if mounts.get(rider) == vehicle:
			seat += 1
	var along := 1.0 - 2.0 * float(seat)
	_release(enemy)
	enemy.global_position = vehicle.global_position + across * side + forward * along + Vector3(0, 1.0, 0)
	enemy.look_at(enemy.global_position + forward, Vector3.UP)
	enemy.force_update_transform()
	if String(enemy.name) == GUARDIAN:
		_guard_van(enemy, vehicle, side)

# The transport's guard paces the van's sheltered side and its rear door.
func _guard_van(enemy, vehicle: Node3D, side: float) -> void:
	var basis_x: Vector3 = vehicle.global_basis.x
	var basis_z: Vector3 = vehicle.global_basis.z
	var origin := vehicle.global_position + Vector3(0, 1.0, 0)
	enemy.patrol_points = PackedVector3Array([
		origin + basis_x * side - basis_z * 2.0,
		origin + basis_x * side + basis_z * 2.6,
		origin + basis_z * 3.8,
	])
	enemy.patrol_index = 0
	enemy.perception.awareness = 0.0
	enemy.change_state(enemy.State.PATROL)

# --- Convoy events -----------------------------------------------------------

# Any round into a vehicle: the car and truck escorts know they are under fire
# from the shooter's direction. A round into the transport's rear compartment
# kills the witness riding there.
func _on_vehicle_hit(vehicle: ConvoyVehicle, zone: String, _damage: float) -> void:
	last_threat = player.global_position if player else vehicle.global_position
	for rider in RIDERS:
		if rider == GUARDIAN:
			continue
		var enemy = find_enemy(rider)
		if enemy and enemy.is_alive():
			enemy.on_noise(last_threat, 1.0)
	if zone == "passenger" and witness.state == Witness.State.RIDING and witness.vehicle == vehicle:
		witness.die()

func _on_convoy_stopped(_vehicle: ConvoyVehicle) -> void:
	if mission_log.status("convoy") != MissionLog.Status.ACTIVE:
		return
	mission_log.complete("convoy")
	if convoy.offset_of(SERVER_TRUCK) < bridge_start_offset:
		mission_log.complete("before_bridge")
	if shots_fired() <= 1:
		mission_log.complete("first_shot")
	else:
		mission_log.fail("first_shot")

func _on_convoy_halted() -> void:
	for rider in RIDERS:
		var enemy = find_enemy(rider)
		if enemy and is_mounted(enemy):
			dismount(enemy, last_threat if last_threat != Vector3.ZERO else spawn_point)
	if witness.is_alive():
		mission_log.activate("witness")

func _on_convoy_crossed() -> void:
	for id in ["convoy", "before_bridge", "witness", "server"]:
		mission_log.fail(id)

func _on_witness_died(_witness: Witness) -> void:
	if mission_log.status("witness") == MissionLog.Status.COMPLETE:
		mission_log.fail("exfil")
	else:
		mission_log.fail("witness")
	mission_log.fail("nonlethal")

func on_enemy_died(enemy: Node) -> void:
	super.on_enemy_died(enemy)
	riding.erase(String(enemy.name))
	mission_log.fail("nonlethal")

# Lockdown brings the far-bank checkpoint guards across the bridge.
func spawn_reinforcements(position: Vector3) -> void:
	for guard_name in CHECKPOINT_GUARDS:
		var guard = find_enemy(guard_name)
		if guard and guard.is_alive():
			guard.receive_contact(position)

func interact(point: Vector3) -> void:
	if convoy.phase != Convoy.Phase.HALTED:
		return
	if mission_log.status("witness") == MissionLog.Status.ACTIVE and point.distance_to(rescue_point()) <= INTERACT_DISTANCE:
		witness.free_at(rescue_point(), player)
		mission_log.complete("witness")
		mission_log.activate("exfil")
		exfil_zone.enabled = true
		return
	if mission_log.status("server") == MissionLog.Status.ACTIVE and point.distance_to(server_point()) <= INTERACT_DISTANCE:
		mission_log.complete("server")

# --- HUD ---------------------------------------------------------------------

func conditions_text() -> String:
	return super.conditions_text() + "  |  " + convoy_status()

func convoy_status() -> String:
	if convoy.phase == Convoy.Phase.CROSSED:
		return tr("Convoy across the bridge")
	if convoy.stopping or convoy.phase == Convoy.Phase.HALTED:
		return tr("Convoy stopped")
	if convoy.phase == Convoy.Phase.WAITING:
		return tr("Convoy departs in %d s") % int(ceil(convoy.depart_delay - convoy.clock))
	return tr("Convoy reaches the far bank in %d s") % int(ceil(convoy.seconds_until(SERVER_TRUCK, bridge_end_offset)))

# --- Checkpoints -------------------------------------------------------------

# Saved beside the mission state by SaveSystem: the convoy, who is still riding
# and the witness.
func capture_state() -> Dictionary:
	var at := witness.global_position
	return {"convoy": convoy.capture(), "riding": riding.keys(),
		"witness": {"state": witness.state, "position": [at.x, at.y, at.z]}}

# Runs after the hostiles are restored to their saved positions.
func restore_state(data: Dictionary) -> void:
	if data.is_empty():
		return
	convoy.restore(data.get("convoy", {}))
	var still_riding: Array = data.get("riding", [])
	for rider in RIDERS:
		var enemy = find_enemy(rider)
		if enemy == null:
			riding.erase(rider)
		elif still_riding.has(rider):
			mount(enemy, convoy.vehicles[RIDERS[rider]])
		elif is_mounted(enemy):
			_release(enemy)
	var saved: Dictionary = data.get("witness", {})
	var p = saved.get("position", [0, 0, 0])
	match int(saved.get("state", Witness.State.RIDING)):
		Witness.State.FOLLOWING:
			witness.free_at(Vector3(float(p[0]), float(p[1]), float(p[2])), player)
		Witness.State.RIDING:
			witness.ride(transport())

# --- Blockout ----------------------------------------------------------------

const GRASS := Color(0.2, 0.24, 0.17)
const MUD := Color(0.17, 0.15, 0.12)
const ROCK := Color(0.3, 0.3, 0.28)
const CONCRETE := Color(0.42, 0.42, 0.4)
const STEEL := Color(0.24, 0.26, 0.27)
const ROAD := Color(0.11, 0.11, 0.115)
const WATER := Color(0.08, 0.13, 0.15)
const TIMBER := Color(0.3, 0.22, 0.15)

func _build_environment() -> void:
	# Two banks either side of the river gap. The gap has no floor: falling in
	# drops below the player's reset height and returns him to the bluff.
	_solid("EastBank", Vector3(310, -0.5, 0), Vector3(580, 1, 700), GRASS)
	_solid("WestBank", Vector3(-210, -0.5, 0), Vector3(380, 1, 700), GRASS)
	var water := _visual("RiverWater", Vector3(0, -5, 0), Vector3(40, 0.1, 700), WATER)
	water.material_override.roughness = 0.08
	water.material_override.metallic = 0.2
	_visual("RiverBed", Vector3(0, -9, 0), Vector3(40, 0.5, 700), MUD)

	# Lowwater Bridge: a concrete deck on two piers with low steel rails.
	_solid("LowwaterBridge", Vector3(0, -0.33, 0), Vector3(44, 0.7, 8), CONCRETE)
	_solid("BridgeRailNorth", Vector3(0, 0.47, -3.85), Vector3(44, 0.9, 0.3), STEEL).set_meta("impact_surface", "metal")
	_solid("BridgeRailSouth", Vector3(0, 0.47, 3.85), Vector3(44, 0.9, 0.3), STEEL).set_meta("impact_surface", "metal")
	_solid("BridgePierEast", Vector3(9, -5, 0), Vector3(2.5, 9.4, 6), CONCRETE)
	_solid("BridgePierWest", Vector3(-9, -5, 0), Vector3(2.5, 9.4, 6), CONCRETE)
	_visual("BridgeGirderNorth", Vector3(0, -1.0, -3.2), Vector3(44, 0.7, 0.4), STEEL)
	_visual("BridgeGirderSouth", Vector3(0, -1.0, 3.2), Vector3(44, 0.7, 0.4), STEEL)

	# The overwatch bluff (spawn), its west ramp and low rocks along its north lip
	# with a firing gap at the spawn.
	_solid("OverwatchBluff", Vector3(200, 5, 255), Vector3(36, 10, 28), ROCK)
	var ramp := _solid("BluffRamp", Vector3(166.15, 4.52, 262), Vector3(34, 1, 8), ROCK)
	ramp.rotation.z = atan2(10.0, 32.0)
	for x in [186.0, 191.0, 209.0, 214.0]:
		_solid("BluffLipRock", Vector3(x, 10.25, 242.2), Vector3(3.2, 0.5, 1.4), ROCK)

	# Close positions: the pumphouse by the bridge and rocks down the riverbank.
	_solid("Pumphouse", Vector3(52, 2, 34), Vector3(8, 4, 6), Color(0.36, 0.3, 0.26))
	for at in [Vector3(30, 0.7, 14), Vector3(38, 0.6, 24), Vector3(27, 0.8, 38), Vector3(44, 0.6, 48), Vector3(30, 0.7, 52)]:
		_solid("RiverbankRock", at, Vector3(3.0, at.y * 2.0, 2.2), ROCK)

	# The boat landing south of the bridge, where Imani's boat waits below.
	_solid("BoatLanding", Vector3(15, -0.15, 62), Vector3(12, 0.3, 4), TIMBER)
	for z in [60.3, 63.7]:
		_visual("LandingPost", Vector3(9.5, -2.4, z), Vector3(0.3, 4.6, 0.3), TIMBER)
	_visual("ImanisBoat", Vector3(7, -4.6, 62), Vector3(2.4, 0.8, 6.5), Color(0.18, 0.2, 0.21))

	# Far-bank checkpoint: a hut and a barrier arm the convoy drives through.
	_solid("CheckpointHut", Vector3(-70, 2, -12), Vector3(6, 4, 5), Color(0.33, 0.33, 0.31))
	_visual("CheckpointBarrier", Vector3(-62, 1.0, 0), Vector3(0.2, 0.2, 7), Color(0.75, 0.62, 0.2))

	_build_road()
	_build_cutting()
	_add_pines()

# Road strips sampled from the convoy's own curve, so the vehicles drive on it.
# The bridge deck is the road across the gap.
func _build_road() -> void:
	var road := Node3D.new()
	road.name = "RiverRoad"
	add_child(road)
	var step := 8.0
	var offset := 0.0
	while offset < convoy.length():
		var frame: Transform3D = convoy.global_transform * convoy.curve.sample_baked_with_rotation(offset + step * 0.5)
		if absf(frame.origin.x) > bridge_east.x:
			var strip := MeshInstance3D.new()
			var mesh := BoxMesh.new()
			mesh.size = Vector3(ROAD_WIDTH, 0.04, step + 0.4)
			strip.mesh = mesh
			strip.material_override = _material(ROAD, 0.3)
			strip.transform = Transform3D(frame.basis.orthonormalized(), frame.origin + Vector3(0, 0.02, 0))
			road.add_child(strip)
		offset += step

# Rock walls either side of the first stretch of road, so the convoy's holding
# point is out of sight and it appears around the bend.
func _build_cutting() -> void:
	var cutting := Node3D.new()
	cutting.name = "NorthEastCutting"
	add_child(cutting)
	var offset := 0.0
	while offset < 100.0:
		var frame: Transform3D = convoy.global_transform * convoy.curve.sample_baked_with_rotation(offset + 6.0)
		for side in [-1.0, 1.0]:
			var wall := StaticBody3D.new()
			wall.name = "CuttingWall"
			cutting.add_child(wall)
			var at: Vector3 = frame.origin + frame.basis.x.normalized() * side * 7.0 + Vector3(0, 3.0, 0)
			wall.transform = Transform3D(frame.basis.orthonormalized(), at)
			_add_box(wall, Vector3(4, 6, 12.5), ROCK, true)
		offset += 12.0

func _add_pines() -> void:
	var dressing := Node3D.new()
	dressing.name = "EnvironmentDressing"
	add_child(dressing)
	var spots := [Vector3(120, 0, 90), Vector3(96, 0, 150), Vector3(260, 0, 150), Vector3(300, 0, 210),
		Vector3(140, 0, -60), Vector3(230, 0, -70), Vector3(330, 0, -60), Vector3(60, 0, -40),
		Vector3(-60, 0, 40), Vector3(-110, 0, -50), Vector3(-150, 0, 60), Vector3(80, 0, 110)]
	for i in range(spots.size()):
		var tree := Node3D.new()
		tree.name = "Pine%02d" % i
		tree.position = spots[i]
		tree.scale = Vector3.ONE * (0.9 + float(i % 3) * 0.15)
		dressing.add_child(tree)
		var trunk := MeshInstance3D.new()
		var trunk_mesh := CylinderMesh.new()
		trunk_mesh.top_radius = 0.12
		trunk_mesh.bottom_radius = 0.22
		trunk_mesh.height = 3.0
		trunk.mesh = trunk_mesh
		trunk.position.y = 1.5
		trunk.material_override = _material(Color(0.19, 0.15, 0.11), 0.95)
		tree.add_child(trunk)
		for tier in range(3):
			var foliage := MeshInstance3D.new()
			var cone := CylinderMesh.new()
			cone.top_radius = 0.04
			cone.bottom_radius = 1.5 - float(tier) * 0.3
			cone.height = 2.6
			cone.radial_segments = 9
			foliage.mesh = cone
			foliage.position.y = 2.2 + float(tier) * 1.1
			foliage.material_override = _material(Color(0.06, 0.11, 0.08), 0.9)
			tree.add_child(foliage)

# Flat navigation over both banks and the deck, as rectangles that share edges:
# each bank in three strips so the middle one meets the deck edge exactly.
func _build_navigation() -> void:
	var region := NavigationRegion3D.new()
	region.name = "BankNavigation"
	var mesh := NavigationMesh.new()
	var vertices := PackedVector3Array()
	var index_of := {}
	var lane := 3.5
	var rects := [
		[20.0, 600.0, -350.0, -lane], [20.0, 600.0, -lane, lane], [20.0, 600.0, lane, 350.0],
		[-20.0, 20.0, -lane, lane],
		[-400.0, -20.0, -350.0, -lane], [-400.0, -20.0, -lane, lane], [-400.0, -20.0, lane, 350.0],
	]
	for rect in rects:
		var corners := [Vector3(rect[0], 0, rect[2]), Vector3(rect[1], 0, rect[2]), Vector3(rect[1], 0, rect[3]), Vector3(rect[0], 0, rect[3])]
		var polygon := PackedInt32Array()
		for corner in corners:
			if not index_of.has(corner):
				index_of[corner] = vertices.size()
				vertices.append(corner)
			polygon.append(int(index_of[corner]))
		mesh.add_polygon(polygon)
	mesh.vertices = vertices
	region.navigation_mesh = mesh
	add_child(region)

func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	return material

func _add_box(parent: Node3D, size: Vector3, color: Color, solid: bool) -> void:
	var mesh := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = _material(color, 0.55) # everything is wet
	parent.add_child(mesh)
	if solid:
		var collision := CollisionShape3D.new()
		var shape := BoxShape3D.new()
		shape.size = size
		collision.shape = shape
		parent.add_child(collision)

func _solid(body_name: String, at: Vector3, size: Vector3, color: Color) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.name = body_name
	body.position = at
	add_child(body)
	_add_box(body, size, color, true)
	return body

func _visual(mesh_name: String, at: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := MeshInstance3D.new()
	mesh.name = mesh_name
	var box := BoxMesh.new()
	box.size = size
	mesh.mesh = box
	mesh.material_override = _material(color, 0.55)
	mesh.position = at
	add_child(mesh)
	return mesh
