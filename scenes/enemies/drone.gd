class_name ReconDrone
extends Enemy

# A recon drone. It flies patrol_points as a loop at altitude with a camera that
# looks down and ahead, and reports what it sees through the AlertCoordinator.
# It never attacks. Its Perception is sight only (no hearing): gunshots, stones
# and footsteps do not reach it. It telegraphs itself with a rotor buzz played
# through AudioDirector and a blinking beacon that blinks faster once it has
# spotted someone.
#
#   PATROL      flies its loop.
#   SUSPICIOUS  awareness past 0.3: it hovers and turns to look; the squad's
#               alert level follows it to suspicious.
#   ALERT       awareness 1: it reports the contact (last known position, alert
#               escalation, guards in range investigate) and refreshes it every
#               CONTACT_INTERVAL while the player stays in view.
#   SEARCH      lost the player for LOSE_SIGHT_SECONDS: back on its loop, alert
#               again on a fresh sighting, patrol after SEARCH_SECONDS.
#   INVESTIGATE a squad contact: it flies over to look, then returns to its loop.
#
# Any hit shoots it down: one small hull zone and no armour. It falls and
# crashes. Losing it turns the squad suspicious and sends guards in range to the
# crash site, and the wreck is a body: a guard who finds it escalates to alert.

const FlareShader = preload("res://scenes/enemies/flare.gdshader")

const SPEED := 6.0
const SENSOR_RANGE := 60.0 # metres; a guard sees 120, the counter-sniper's scope 450
const SENSOR_FOV_DEGREES := 90.0
const SENSOR_PITCH_DEGREES := 60.0 # below the horizon, ahead
const SENSOR_OFFSET := Vector3(0, -0.12, -0.15) # the camera under its nose
const CONTACT_INTERVAL := 2.0
const ARRIVE_RADIUS := 0.25
const LOOK_STANDOFF := 12.0 # metres short of a squad contact it looks from
const BUZZ_INTERVAL := 0.5
const BUZZ_VOLUME_DB := -2.0
const BLINK_PERIOD := 1.0
const ALERT_BLINK_PERIOD := 0.35
const BLINK_ON_SECONDS := 0.15
const CUE_RANGE := 60.0 # HUD names it within this distance of the player
const HULL_HALF_HEIGHT := 0.09
const CRASH_FLOOR := -50.0

var sensor: Node3D
var beacon: Node3D
var frame: Node3D
var rotors: Array[Node3D] = []
var crashed := false
var contact_timer := 0.0
var buzz_timer := 0.0
var blink_clock := 0.0
var look_point := Vector3.ZERO

func _ready() -> void:
	super._ready()
	sensor = Node3D.new()
	sensor.name = "Sensor"
	sensor.position = SENSOR_OFFSET
	sensor.rotation.x = deg_to_rad(-SENSOR_PITCH_DEGREES)
	add_child(sensor)
	perception.sensor = sensor
	perception.fov_degrees = SENSOR_FOV_DEGREES
	perception.view_distance = SENSOR_RANGE
	perception.hears = false
	_build_visual()

func blink_period() -> float:
	return ALERT_BLINK_PERIOD if threat_level() >= 2 else BLINK_PERIOD

func threat_cue() -> String:
	var target := player()
	if not is_alive() or target == null:
		return ""
	return tr("DRONE NEARBY") if global_position.distance_to(target.global_position) <= CUE_RANGE else ""

func tick(delta: float) -> void:
	if not GameState.simulation_active():
		return
	var dt := maxf(delta, 0.0)
	if not is_alive():
		fall(dt)
		return
	state_time += dt
	contact_timer = maxf(0.0, contact_timer - dt)
	advance_telegraph(dt)
	var target := player()
	var visibility := perception.visibility_of_player(target)
	perception.accumulate(visibility, dt)
	if visibility > 0.0 and target:
		last_known = target.global_position
		has_last_known = true
		since_seen = 0.0
	else:
		since_seen += dt
	check_bodies()
	match state:
		State.PATROL:
			fly_loop(dt)
			if perception.awareness >= SUSPICIOUS_THRESHOLD:
				change_state(State.SUSPICIOUS)
		State.SUSPICIOUS:
			hover()
			if perception.awareness >= 1.0:
				spot()
			elif perception.awareness <= 0.0:
				change_state(State.PATROL)
		State.ALERT:
			hover()
			if visibility > 0.0 and contact_timer <= 0.0:
				share_contact()
			if since_seen >= LOSE_SIGHT_SECONDS:
				change_state(State.SEARCH)
		State.INVESTIGATE:
			if perception.awareness >= 1.0:
				spot()
			elif fly_toward(look_point, SPEED, dt):
				hover()
				if arrived_time < 0.0:
					arrived_time = state_time
				elif state_time - arrived_time >= INVESTIGATE_LINGER:
					change_state(State.PATROL)
		State.SEARCH:
			if visibility > 0.0:
				spot()
				return
			fly_loop(dt)
			if state_time >= SEARCH_SECONDS:
				perception.awareness = 0.0
				change_state(State.PATROL)
		_:
			change_state(State.PATROL)

func spot() -> void:
	change_state(State.ALERT)
	share_contact()

func share_contact() -> void:
	contact_timer = CONTACT_INTERVAL
	if coordinator and has_last_known:
		coordinator.report_contact(self, last_known)

# A guard's contact: fly over and look, from a standoff that puts it in the cone.
func receive_contact(position: Vector3) -> void:
	if not is_alive():
		return
	last_known = position
	has_last_known = true
	if state == State.PATROL or state == State.SUSPICIOUS or state == State.SEARCH:
		look_point = observation_point(position)
		change_state(State.INVESTIGATE)

func observation_point(target: Vector3) -> Vector3:
	var flat := Vector3(target.x - global_position.x, 0.0, target.z - global_position.z)
	if flat.length() <= LOOK_STANDOFF:
		return global_position
	return Vector3(target.x, global_position.y, target.z) - flat.normalized() * LOOK_STANDOFF

func fly_loop(dt: float) -> void:
	if patrol_points.is_empty():
		hover()
		return
	patrol_index = patrol_index % patrol_points.size()
	if fly_toward(patrol_points[patrol_index], SPEED, dt):
		patrol_index = (patrol_index + 1) % patrol_points.size()

# Straight flight, no navigation mesh: it flies above the obstacles. True on arrival.
func fly_toward(point: Vector3, speed: float, dt: float) -> bool:
	var offset := point - global_position
	if offset.length() <= maxf(speed * dt, ARRIVE_RADIUS):
		global_position = point
		velocity = Vector3.ZERO
		return true
	velocity = offset.normalized() * speed
	global_position += velocity * dt
	face(point)
	return false

func hover() -> void:
	velocity = Vector3.ZERO
	if has_last_known:
		face(last_known)

func advance_telegraph(dt: float) -> void:
	buzz_timer -= dt
	if buzz_timer <= 0.0001:
		buzz_timer = BUZZ_INTERVAL
		AudioDirector.play_event("drone_buzz", global_position, BUZZ_VOLUME_DB, rng.randf_range(0.97, 1.03))
	blink_clock += dt
	if beacon:
		beacon.visible = fmod(blink_clock, blink_period()) < BLINK_ON_SECONDS

# One small hull and no armour: any hit that lands brings it down.
func take_hit(shape_index: int, damage: float) -> float:
	if not is_alive() or damage <= 0.0:
		return 0.0
	var dealt := health
	health = 0.0
	hit_received.emit(self, shape_index, dealt)
	die()
	return dealt

func die() -> void:
	if state == State.DEAD:
		return
	var drift := Vector3(velocity.x, 0.0, velocity.z) * 0.5
	super.die()
	velocity = drift
	if beacon:
		beacon.visible = false
	if coordinator:
		coordinator.report_sensor_lost(crash_site(), self)

func trace(from: Vector3, to: Vector3) -> Dictionary:
	var world := get_world_3d()
	if world == null:
		return {}
	var query := PhysicsRayQueryParameters3D.create(from, to, 1, [get_rid()])
	return world.direct_space_state.intersect_ray(query)

# Where it will come down: the ground straight below.
func crash_site() -> Vector3:
	var hit := trace(global_position, global_position + Vector3(0, CRASH_FLOOR - global_position.y, 0))
	return hit.position if not hit.is_empty() else Vector3(global_position.x, 0.0, global_position.z)

func fall(dt: float) -> void:
	if crashed:
		return
	velocity.y -= GRAVITY * dt
	var next := global_position + velocity * dt
	var hit := trace(global_position, next + Vector3(0, -HULL_HALF_HEIGHT, 0))
	if not hit.is_empty():
		land(hit.position + Vector3(0, HULL_HALF_HEIGHT, 0))
	elif next.y < CRASH_FLOOR:
		land(next)
	else:
		global_position = next
		rotation.y += 5.0 * dt

func land(position: Vector3) -> void:
	crashed = true
	global_position = position
	velocity = Vector3.ZERO
	if coordinator:
		coordinator.move_body(String(name), global_position)
	AudioDirector.play_event("impact", global_position, 0.0, 0.7)

func _mat(color: Color, metallic: float = 0.0, roughness: float = 0.7) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = roughness
	return material

func _box(parent: Node3D, label: String, size: Vector3, at: Vector3, material: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.name = label
	var mesh := BoxMesh.new()
	mesh.size = size
	part.mesh = mesh
	part.material_override = material
	part.position = at
	parent.add_child(part)
	return part

# Placeholder quadcopter from primitive meshes, with a red beacon that keeps its
# size in pixels at any range (the same flare as the scope glint, round).
func _build_visual() -> void:
	frame = Node3D.new()
	frame.name = "Frame"
	add_child(frame)
	var shell := _mat(Color(0.13, 0.14, 0.15), 0.4, 0.5)
	var dark := _mat(Color(0.04, 0.045, 0.05))
	_box(frame, "Body", Vector3(0.3, 0.1, 0.38), Vector3.ZERO, shell)
	for index in range(4):
		var angle := PI * 0.25 + PI * 0.5 * float(index)
		var direction := Vector3(sin(angle), 0.0, cos(angle))
		var arm := _box(frame, "Arm%d" % index, Vector3(0.035, 0.03, 0.4), direction * 0.2, shell)
		arm.rotation.y = angle
		var rotor := Node3D.new()
		rotor.name = "Rotor%d" % index
		rotor.position = direction * 0.38 + Vector3(0, 0.05, 0)
		frame.add_child(rotor)
		_box(rotor, "Blade", Vector3(0.3, 0.008, 0.03), Vector3.ZERO, dark)
		_box(rotor, "Hub", Vector3(0.04, 0.03, 0.04), Vector3(0, -0.015, 0), dark)
		rotors.append(rotor)
	var gimbal := MeshInstance3D.new()
	gimbal.name = "Camera"
	var ball := SphereMesh.new()
	ball.radius = 0.05
	ball.height = 0.1
	gimbal.mesh = ball
	gimbal.material_override = dark
	gimbal.position = Vector3(0, -0.08, -0.14)
	frame.add_child(gimbal)
	beacon = Node3D.new()
	beacon.name = "Beacon"
	beacon.position = Vector3(0, -0.08, 0.12) # under the belly, where the ground sees it
	add_child(beacon)
	var flare := MeshInstance3D.new()
	flare.name = "Flare"
	flare.mesh = QuadMesh.new()
	var flare_material := ShaderMaterial.new()
	flare_material.shader = FlareShader
	flare_material.set_shader_parameter("color", Color(1.0, 0.16, 0.1))
	flare_material.set_shader_parameter("pixel_size", 20.0)
	flare_material.set_shader_parameter("energy", 1.6)
	flare_material.set_shader_parameter("rays", 0.0)
	flare.material_override = flare_material
	flare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beacon.add_child(flare)
	var light := OmniLight3D.new()
	light.name = "Light"
	light.light_color = Color(1.0, 0.2, 0.12)
	light.light_energy = 2.5
	light.omni_range = 6.0
	beacon.add_child(light)

func _process(delta: float) -> void:
	if frame == null:
		return
	if is_alive():
		for rotor in rotors:
			rotor.rotation.y += 70.0 * delta
		var local_velocity := global_basis.inverse() * velocity
		frame.rotation.x = lerpf(frame.rotation.x, clampf(local_velocity.z * 0.03, -0.25, 0.25), minf(1.0, delta * 4.0))
	else:
		frame.rotation.z = lerpf(frame.rotation.z, 0.5, minf(1.0, delta * 3.0))
