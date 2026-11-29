class_name CounterSniper
extends Enemy

# A stationary marksman that duels the player at long range (story bible: the
# Saltmarsh Station counter-sniper). It keeps the Enemy hit zones, health,
# death, body, saves and AlertCoordinator membership and replaces the guard
# brain with readable phases, so no hit is unavoidable:
#
#   SCANNING    sweeps its scope across scan_arc_degrees; no glint. A player
#               inside the narrow scope cone and visible enough to lock starts
#   ACQUIRING   the scope glints at the player for acquire_seconds() (3 s on
#               Normal, 5 s on Easy, 2 s on Hard) while it settles, then
#   AIMING      a one-second aim hold with the glint at full strength, then the
#               shot: one high-damage round through the return-fire path.
#   RELOCATING  after firing, a near miss or a wound it drops out of sight and
#               reappears at its next nest, scanning toward the last contact.
#
# The lock breaks when the player breaks line of sight, is too faint to hold
# (prone behind cover, prone at long range) or moves more than
# LOCK_BREAK_DISTANCE from where it locked on: back to scanning with the glint
# out, and no relock for REACQUIRE_DELAY. The glint sits in front of its eye on
# the line to the player, so a round aimed through it is a headshot.
#
# It hears like a guard: a loud shot turns its scan toward the sound, as does a
# contact shared by the squad. It still has to find and acquire the player.

enum Phase { SCANNING, ACQUIRING, AIMING, RELOCATING }

const FlareShader = preload("res://scenes/enemies/flare.gdshader")

const SCOPE_RANGE := 450.0 # metres; a guard sees 120
const SCOPE_FOV_DEGREES := 8.0 # a guard's cone is 110
const SCOPE_FALLOFF := 0.5 # half the visibility is left at the edge of its reach
const LOCK_VISIBILITY := 0.25 # fainter than this cannot be locked or held
const ACQUIRE_SECONDS := 3.0 # on Normal; divided by the difficulty's perception multiplier
const AIM_HOLD_SECONDS := 1.0
const LOCK_BREAK_DISTANCE := 4.0 # metres the player may move from where it locked on
const REACQUIRE_DELAY := 1.0 # after losing a lock
const CYCLE_SECONDS := 2.5 # working the bolt after a shot when it stays put
const RELOCATE_SECONDS := 4.0
const SETTLE_SECONDS := 0.5 # at a new nest before it can lock
const SHOT_DAMAGE := 70.0 # on Normal; times the accuracy multiplier: 35 Easy, 105 Hard
const SHOT_SUPPRESSION := 0.6
const NEAR_MISS_RADIUS := 2.5 # metres from its eye
const SCOPE_OFFSET := Vector3(0, 0.85, -0.1) # head height, just ahead of the face
const GLINT_OFFSET := 0.35 # metres ahead of the eye along the scope

# Body origins it can shoot from. With fewer than two it never relocates.
@export var nests: PackedVector3Array = PackedVector3Array()
@export var scan_arc_degrees := 50.0
@export var scan_speed_degrees := 10.0
@export var scan_pitch_degrees := 0.0 # until something gives it a point to look at

var phase: int = Phase.SCANNING
var phase_time := 0.0
var cooldown := 0.0
var lock_anchor := Vector3.ZERO
var nest_index := -1
var shots_fired := 0
var scan_centre_yaw := 0.0
var scan_pitch := 0.0
var sweep_offset := 0.0 # degrees either side of the scan centre
var sweep_direction := 1.0
var clock := 0.0
var body_layer := 1
var scope: Node3D
var glint: Node3D
var glint_material: ShaderMaterial
var glint_light: OmniLight3D

func _ready() -> void:
	super._ready()
	body_layer = collision_layer
	scope = Node3D.new()
	scope.name = "Scope"
	scope.position = SCOPE_OFFSET
	add_child(scope)
	_build_glint()
	perception.sensor = scope
	perception.fov_degrees = SCOPE_FOV_DEGREES
	perception.view_distance = SCOPE_RANGE
	perception.falloff = SCOPE_FALLOFF
	scan_centre_yaw = rotation.y
	scan_pitch = deg_to_rad(scan_pitch_degrees)
	nest_index = closest_nest()
	apply_scan_pose()

# A billboard flare at the scope's objective that keeps its size in pixels at any
# range, with a small light for the figure around it. Hidden until it acquires.
func _build_glint() -> void:
	glint = Node3D.new()
	glint.name = "Glint"
	glint.position = Vector3(0, 0, -GLINT_OFFSET)
	glint.visible = false
	scope.add_child(glint)
	var flare := MeshInstance3D.new()
	flare.name = "Flare"
	flare.mesh = QuadMesh.new()
	glint_material = ShaderMaterial.new()
	glint_material.shader = FlareShader
	glint_material.set_shader_parameter("color", Color(1.0, 0.96, 0.82))
	glint_material.set_shader_parameter("pixel_size", 30.0)
	glint_material.set_shader_parameter("rays", 1.0)
	flare.material_override = glint_material
	flare.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glint.add_child(flare)
	glint_light = OmniLight3D.new()
	glint_light.name = "Light"
	glint_light.light_color = Color(1.0, 0.95, 0.8)
	glint_light.omni_range = 2.0
	glint.add_child(glint_light)

func closest_nest() -> int:
	var best := -1
	var best_distance := 1.0
	for index in range(nests.size()):
		var distance := global_position.distance_to(nests[index])
		if distance < best_distance:
			best = index
			best_distance = distance
	return best

func can_relocate() -> bool:
	return nests.size() > 1

func acquire_seconds() -> float:
	return ACQUIRE_SECONDS / GameState.perception_multiplier()

func shot_damage() -> float:
	return SHOT_DAMAGE * GameState.accuracy_multiplier()

func is_glinting() -> bool:
	return is_alive() and (phase == Phase.ACQUIRING or phase == Phase.AIMING)

# 0 while hidden; rises from about 0.55 to 0.9 with a shimmer while it acquires
# and is a steady 1 on the aim hold.
func glint_intensity() -> float:
	if not is_glinting():
		return 0.0
	if phase == Phase.AIMING:
		return 1.0
	var progress := clampf(phase_time / acquire_seconds(), 0.0, 1.0)
	return clampf(0.55 + 0.35 * progress + 0.08 * sin(clock * 21.0), 0.0, 0.95)

func threat_cue() -> String:
	if not is_alive():
		return ""
	match phase:
		Phase.ACQUIRING:
			return tr("SCOPE GLINT")
		Phase.AIMING:
			return tr("SNIPER AIMING")
	return ""

# Turn the scan toward a point (a heard shot, a shared contact, where it last saw
# the player): the sweep restarts centred on it, pitched to look at it.
func focus_on(point: Vector3) -> void:
	var flat := Vector2(point.x - global_position.x, point.z - global_position.z)
	if flat.length() > 0.01:
		scan_centre_yaw = atan2(-flat.x, -flat.y)
	scan_pitch = atan2(point.y - (global_position.y + SCOPE_OFFSET.y), maxf(flat.length(), 0.01))
	sweep_offset = 0.0
	sweep_direction = 1.0
	if phase == Phase.SCANNING:
		apply_scan_pose()

func apply_scan_pose() -> void:
	rotation.y = scan_centre_yaw + deg_to_rad(sweep_offset)
	if scope:
		scope.rotation = Vector3(scan_pitch, 0.0, 0.0)

func target_head(target: Node) -> Vector3:
	return target.camera.global_position if target.get("camera") else target.global_position

# Body turned toward the player and the scope on their head.
func track(target: Node) -> void:
	var aim := target_head(target)
	face(aim)
	var offset := aim - scope.global_position
	if offset.length() > 0.01 and absf(offset.normalized().y) < 0.999:
		scope.look_at(aim, Vector3.UP)

func tick(delta: float) -> void:
	if not is_alive() or not GameState.simulation_active():
		return
	var dt := maxf(delta, 0.0)
	clock += dt
	state_time += dt
	phase_time += dt
	cooldown = maxf(0.0, cooldown - dt)
	match phase:
		Phase.SCANNING:
			scan(dt)
		Phase.ACQUIRING, Phase.AIMING:
			hold_lock()
		Phase.RELOCATING:
			if phase_time >= RELOCATE_SECONDS:
				arrive_at_next_nest()
	update_glint()

func scan(dt: float) -> void:
	var half := scan_arc_degrees * 0.5
	sweep_offset += sweep_direction * scan_speed_degrees * dt
	if sweep_offset > half:
		sweep_offset = half
		sweep_direction = -1.0
	elif sweep_offset < -half:
		sweep_offset = -half
		sweep_direction = 1.0
	apply_scan_pose()
	if cooldown > 0.0:
		return
	var target := player()
	if target and perception.visibility_of_player(target) >= LOCK_VISIBILITY:
		begin_acquire(target)

func begin_acquire(target: Node) -> void:
	phase = Phase.ACQUIRING
	phase_time = 0.0
	lock_anchor = target.global_position
	last_known = target.global_position
	has_last_known = true
	since_seen = 0.0
	perception.awareness = 0.0
	change_state(State.SUSPICIOUS)
	track(target)

func hold_lock() -> void:
	var target := player()
	if target == null or not is_instance_valid(target):
		lose_lock()
		return
	track(target)
	var visibility := perception.visibility_of_player(target)
	if visibility < LOCK_VISIBILITY or target.global_position.distance_to(lock_anchor) > LOCK_BREAK_DISTANCE:
		lose_lock()
		return
	last_known = target.global_position
	has_last_known = true
	since_seen = 0.0
	if phase == Phase.ACQUIRING:
		perception.awareness = clampf(phase_time / acquire_seconds(), 0.0, 1.0)
		if phase_time >= acquire_seconds():
			phase = Phase.AIMING
			phase_time = 0.0
			perception.awareness = 1.0
			change_state(State.ALERT)
	elif phase_time >= AIM_HOLD_SECONDS:
		fire(target)

# Back to scanning around where it last had the player, with the glint out.
func lose_lock(delay: float = REACQUIRE_DELAY) -> void:
	phase = Phase.SCANNING
	phase_time = 0.0
	perception.awareness = 0.0
	cooldown = maxf(cooldown, delay)
	change_state(State.PATROL)
	if has_last_known:
		focus_on(last_known)
	else:
		apply_scan_pose()

# One round through the same path as a guard's return fire: player damage,
# suppression and the report; the squad gets the contact.
func fire(target: Node) -> void:
	shots_fired += 1
	if target.has_method("take_damage"):
		target.take_damage(shot_damage())
	if target.has_method("suppress"):
		target.suppress(SHOT_SUPPRESSION)
	fired_at_player.emit(self, true)
	if coordinator:
		coordinator.report_contact(self, target.global_position)
	if can_relocate():
		begin_relocation()
	else:
		lose_lock(CYCLE_SECONDS)

func begin_relocation() -> void:
	phase = Phase.RELOCATING
	phase_time = 0.0
	perception.awareness = 0.0
	change_state(State.SEARCH)
	set_hidden(true)

func arrive_at_next_nest() -> void:
	nest_index = (nest_index + 1) % nests.size()
	global_position = nests[nest_index]
	set_hidden(false)
	phase = Phase.SCANNING
	phase_time = 0.0
	cooldown = SETTLE_SECONDS
	change_state(State.PATROL)
	if has_last_known:
		focus_on(last_known)
	else:
		apply_scan_pose()

# Out of sight between nests: not drawn and not hit by rounds or rays.
func set_hidden(hidden: bool) -> void:
	visible = not hidden
	collision_layer = 0 if hidden else body_layer

# A near miss or a wound: it moves if it has somewhere to go, otherwise it
# flinches off its aim.
func threatened() -> void:
	if not is_alive() or phase == Phase.RELOCATING:
		return
	if can_relocate():
		begin_relocation()
	else:
		lose_lock()

func on_near_miss(position: Vector3) -> void:
	if not is_alive() or phase == Phase.RELOCATING:
		return
	if position.distance_to(perception.eye_position()) <= NEAR_MISS_RADIUS:
		threatened()

func take_hit(shape_index: int, damage: float) -> float:
	var dealt := super.take_hit(shape_index, damage)
	if dealt > 0.0 and is_alive():
		threatened()
	return dealt

# A guard's alert state is not this type's: wounded, it only tells the squad
# where the shot came from. take_hit decides whether it relocates.
func become_alert() -> void:
	if coordinator and has_last_known:
		coordinator.report_contact(self, last_known)

func receive_contact(position: Vector3) -> void:
	if not is_alive():
		return
	last_known = position
	has_last_known = true
	focus_on(position)

# Loud sounds (a shot, a ricochet close by) turn its scan toward them. It does
# not go straight to a shot: it still has to see and acquire the player.
func on_noise(position: Vector3, loudness: float) -> void:
	if not is_alive() or not perception.hears or loudness < 0.5:
		return
	last_known = position
	has_last_known = true
	focus_on(position)

func die() -> void:
	if state == State.DEAD:
		return
	set_hidden(false)
	phase = Phase.SCANNING
	super.die()
	update_glint()

func update_glint() -> void:
	if glint == null:
		return
	var showing := is_glinting()
	glint.visible = showing
	if not showing:
		return
	var strength := glint_intensity()
	glint_material.set_shader_parameter("intensity", strength)
	glint.scale = Vector3.ONE * (0.75 + 0.5 * strength)
	glint_light.light_energy = 1.2 * strength

func capture() -> Dictionary:
	var data := super.capture()
	data["nest_index"] = nest_index
	data["scan_yaw"] = scan_centre_yaw
	return data

# A restored counter-sniper is back at its saved spot, scanning.
func restore(data: Dictionary) -> void:
	super.restore(data)
	nest_index = int(data.get("nest_index", nest_index))
	if not is_alive():
		return
	set_hidden(false)
	phase = Phase.SCANNING
	phase_time = 0.0
	cooldown = SETTLE_SECONDS
	state = State.PATROL
	perception.awareness = 0.0
	scan_centre_yaw = float(data.get("scan_yaw", rotation.y))
	sweep_offset = 0.0
	apply_scan_pose()
	update_glint()
