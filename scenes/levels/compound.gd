extends LevelBase

# Stealth test arena: a walled compound patrolled by hostiles. Complete when
# every hostile is down. Lockdown spawns reinforcements at the gate.

const ENEMY_SCENE := preload("res://scenes/enemies/enemy.tscn")
const COUNTER_SNIPER_SCENE := preload("res://scenes/enemies/counter_sniper.tscn")
const DRONE_SCENE := preload("res://scenes/enemies/drone.tscn")
const REINFORCEMENT_COUNT := 2

@export var gate_point := Vector3(0, 1, -95)
# Opt in to a counter-sniper beyond the north wall and a recon drone over the
# yard (scenes/enemies/). Off by default: the mission's balance is the four guards.
@export var enemy_variety := false
var reinforcements_spawned := 0
var exfil_zone: TriggerZone

func _ready() -> void:
	if enemy_variety:
		add_enemy_variety()
	super._ready()
	build_flat_navmesh(Vector3(0, 0, -50), Vector2(220, 220))

# Two 8 m towers north of the wall for the counter-sniper to move between, and a
# drone loop at 22 m over the yard. They join the hostiles before registration,
# so "Eliminate all hostiles" counts them.
func add_enemy_variety() -> void:
	var nests := PackedVector3Array([Vector3(0, 9, -125), Vector3(-45, 9, -120)])
	for nest in nests:
		spawn_box(Vector3(nest.x, 4, nest.z), Vector3(4, 8, 4), Color(0.45, 0.43, 0.4))
	var sniper := COUNTER_SNIPER_SCENE.instantiate()
	sniper.name = "CounterSniper"
	sniper.nests = nests
	sniper.position = nests[0]
	sniper.rotation.y = PI # facing south, over the compound
	$Enemies.add_child(sniper)
	var drone := DRONE_SCENE.instantiate()
	drone.name = "Drone"
	drone.patrol_points = PackedVector3Array([Vector3(-40, 22, -20), Vector3(40, 22, -20), Vector3(40, 22, -80), Vector3(-40, 22, -80)])
	drone.position = drone.patrol_points[0]
	$Enemies.add_child(drone)

func setup_objectives() -> void:
	mission_log.add("eliminate", "Eliminate all hostiles", MissionLog.Kind.PRIMARY, maxi(enemies.size(), 1))
	mission_log.add("exfil", "Reach the north gate", MissionLog.Kind.PRIMARY, 1, true)
	mission_log.add("undetected", "Stay undetected", MissionLog.Kind.SECONDARY)
	mission_log.add("silent", "Fire only suppressed weapons", MissionLog.Kind.OPTIONAL)
	coordinator.level_changed.connect(on_alert_changed)
	exfil_zone = add_trigger("ExfilZone", gate_point, Vector3(8, 4, 6))
	exfil_zone.enabled = false
	exfil_zone.entered.connect(func(_zone): mission_log.complete("exfil"))

func restore_triggers() -> void:
	exfil_zone.enabled = mission_log.status("exfil") == MissionLog.Status.ACTIVE

func on_alert_changed(level: int) -> void:
	if level >= AlertCoordinator.Level.ALERT:
		mission_log.fail("undetected")

func report_noise(position: Vector3, radius: float, loudness: float = 1.0) -> void:
	super.report_noise(position, radius, loudness)
	if loudness >= 1.0 and radius > 100.0:
		mission_log.fail("silent")

func on_enemy_died(enemy: Node) -> void:
	super.on_enemy_died(enemy)
	mission_log.progress("eliminate")
	if mission_log.status("eliminate") == MissionLog.Status.COMPLETE:
		mission_log.activate("exfil")
		exfil_zone.enabled = true

func spawn_reinforcements(position: Vector3) -> void:
	for i in range(REINFORCEMENT_COUNT):
		var enemy := ENEMY_SCENE.instantiate()
		enemy.name = "Reinforcement%d" % (reinforcements_spawned + 1)
		reinforcements_spawned += 1
		enemy.position = gate_point + Vector3(2.0 * i - 1.0, 0, 0)
		enemy.patrol_points = PackedVector3Array([position, gate_point])
		$Enemies.add_child(enemy)
		register_enemy(enemy)
		enemy.receive_contact(position)
	mission_log.set_goal("eliminate", int(mission_log.find("eliminate").goal) + REINFORCEMENT_COUNT)

