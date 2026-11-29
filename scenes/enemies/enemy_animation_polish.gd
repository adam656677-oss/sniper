class_name EnemyAnimationPolish
extends Node

# Second-layer procedural animation pass for the placeholder humanoid rig.
# It keeps gameplay/hit-zone collision independent from visual posing.
const IDLE_BREATH := 0.018
const WALK_RATE := 8.4
const RUN_RATE := 11.5

var rig: Node3D
var enemy: Node3D
var torso: Node3D
var head: Node3D
var left_arm: Node3D
var right_arm: Node3D
var left_forearm: Node3D
var right_forearm: Node3D
var left_leg: Node3D
var right_leg: Node3D
var left_calf: Node3D
var right_calf: Node3D
var weapon: Node3D
var clock := 0.0
var hit_time := 0.0
var hit_duration := 0.42
var hit_side := 1.0
var death_time := 0.0
var death_started := false
var fire_pulse := 0.0
var base: Dictionary = {}

func _ready() -> void:
	rig = get_parent() as Node3D
	call_deferred("_bind_rig")

func _bind_rig() -> void:
	if not is_instance_valid(rig):
		return
	enemy = rig.get_parent() as Node3D
	torso = rig.get_node_or_null("TorsoRig") as Node3D
	head = rig.get_node_or_null("HeadRig") as Node3D
	left_arm = rig.get_node_or_null("LeftUpperArm") as Node3D
	right_arm = rig.get_node_or_null("RightUpperArm") as Node3D
	left_forearm = rig.get_node_or_null("LeftUpperArm/LeftForearm") as Node3D
	right_forearm = rig.get_node_or_null("RightUpperArm/RightForearm") as Node3D
	left_leg = rig.get_node_or_null("LeftThigh") as Node3D
	right_leg = rig.get_node_or_null("RightThigh") as Node3D
	left_calf = rig.get_node_or_null("LeftThigh/LeftCalf") as Node3D
	right_calf = rig.get_node_or_null("RightThigh/RightCalf") as Node3D
	weapon = rig.get_node_or_null("HeldWeapon") as Node3D
	for key in ["torso", "head", "left_arm", "right_arm", "left_forearm", "right_forearm", "left_leg", "right_leg", "left_calf", "right_calf"]:
		var part: Node3D = get(key)
		if part:
			base[key] = {"rotation": part.rotation, "position": part.position}
	if enemy and enemy.has_signal("hit_received"):
		enemy.hit_received.connect(_on_hit_received)
	if enemy and enemy.has_signal("fired_at_player"):
		enemy.fired_at_player.connect(_on_fired)

func _on_hit_received(_source: Node, _shape_index: int, damage: float) -> void:
	hit_time = hit_duration
	hit_side = -1.0 if randf() < 0.5 else 1.0

func _on_fired(_source: Node, _hit: bool) -> void:
	fire_pulse = 1.0

func _pose(part: Node3D, key: String, rotation_offset: Vector3, position_offset := Vector3.ZERO) -> void:
	if not part or not base.has(key):
		return
	var saved: Dictionary = base[key]
	part.rotation = saved.rotation + rotation_offset
	part.position = saved.position + position_offset

func _process(delta: float) -> void:
	if not enemy or not is_instance_valid(enemy) or base.is_empty():
		return
	var dt := minf(maxf(delta, 0.0), 0.05)
	clock += dt
	hit_time = maxf(0.0, hit_time - dt)
	fire_pulse = move_toward(fire_pulse, 0.0, dt * 8.0)
	var state := int(enemy.get("state"))
	var dead := state == 6
	var speed := Vector2(enemy.get("velocity").x, enemy.get("velocity").z).length()
	var moving := speed > 0.22 and not dead
	var running := speed > 3.1
	var rate := RUN_RATE if running else WALK_RATE
	var stride := sin(clock * rate) * (0.58 if moving else 0.025)
	var opposite := sin(clock * rate + PI) * (0.58 if moving else 0.025)
	var blend := clampf(dt * 14.0, 0.0, 1.0)
	var aim := state == 3 or state == 4
	var breathe := sin(clock * 2.1) * IDLE_BREATH
	var hit := clampf(hit_time / hit_duration, 0.0, 1.0)
	hit = hit * hit * (3.0 - 2.0 * hit)
	var hit_kick := hit * (0.22 + fire_pulse * 0.10)

	var arm_target := -0.78 if aim else -stride * 0.48
	var forearm_target := -0.62 if aim else 0.02
	_pose(left_leg, "left_leg", Vector3(stride, 0.0, 0.0))
	_pose(right_leg, "right_leg", Vector3(opposite, 0.0, 0.0))
	_pose(left_calf, "left_calf", Vector3(maxf(0.0, -stride) * 0.72, 0.0, 0.0))
	_pose(right_calf, "right_calf", Vector3(maxf(0.0, -opposite) * 0.72, 0.0, 0.0))
	_pose(left_arm, "left_arm", Vector3(arm_target - hit_kick, 0.0, hit * hit_side * 0.18))
	_pose(right_arm, "right_arm", Vector3(arm_target - hit_kick, 0.0, -hit * hit_side * 0.18))
	_pose(left_forearm, "left_forearm", Vector3(forearm_target, 0.0, 0.0))
	_pose(right_forearm, "right_forearm", Vector3(forearm_target, 0.0, 0.0))
	_pose(torso, "torso", Vector3(breathe + absf(stride) * 0.035 - hit * 0.24, 0.0, hit * hit_side * 0.16),
		Vector3(0.0, absf(sin(clock * rate)) * (0.025 if moving else 0.006), 0.0))
	var scan := sin(clock * 1.25) * (0.16 if state == 1 or state == 2 else 0.025)
	_pose(head, "head", Vector3(-hit * 0.12, scan, hit * hit_side * 0.10))

	if weapon:
		weapon.visible = aim
		weapon.rotation = Vector3(-fire_pulse * 0.10, 0.0, fire_pulse * 0.035)

	if dead:
		death_time += dt
		var fall := clampf(death_time / 0.72, 0.0, 1.0)
		fall = fall * fall * (3.0 - 2.0 * fall)
		_pose(left_arm, "left_arm", Vector3(-1.25 * fall, 0.0, -0.55 * fall))
		_pose(right_arm, "right_arm", Vector3(-0.95 * fall, 0.0, 0.55 * fall))
		_pose(left_leg, "left_leg", Vector3(0.15 * fall, 0.0, -0.20 * fall))
		_pose(right_leg, "right_leg", Vector3(-0.10 * fall, 0.0, 0.20 * fall))
		if weapon:
			weapon.visible = false
