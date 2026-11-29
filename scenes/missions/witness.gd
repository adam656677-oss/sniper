class_name Witness
extends CharacterBody3D

# A civilian the player must keep alive. She rides hidden in a vehicle until she
# is freed, then follows her leader on foot. She is never a target: any hit is
# fatal, and the level fails the rescue when she dies. The level calls advance()
# each physics step. She moves kinematically (no physics delta, so tests can step
# her), stands on whatever floor is under her, and stops at walls and edges
# rather than stepping off them. A leader who gets far ahead is caught up with
# directly: a blockout stand-in for pathfinding.

signal died(witness: Witness)
signal freed(witness: Witness)

enum State { RIDING, FOLLOWING, DEAD }

const FOLLOW_DISTANCE := 2.5
const WALK_SPEED := 3.5
const RUN_SPEED := 6.0
const RUN_DISTANCE := 8.0
const CATCH_UP_DISTANCE := 40.0
const STAND_HEIGHT := 1.0 # origin above the floor, as for hostiles
const STEP_HEIGHT := 0.6 # tallest step she climbs
const DROP_LIMIT := 1.5 # deepest step down she takes
const SEAT := Vector3(0, 1.0, 1.0) # inside the vehicle

var state: int = State.RIDING
var vehicle: Node3D = null
var leader: Node3D = null

func _ready() -> void:
	set_meta("impact_surface", "flesh")
	_build_figure()

func _build_figure() -> void:
	var collision := CollisionShape3D.new()
	collision.name = "Body"
	var box := BoxShape3D.new()
	box.size = Vector3(0.5, 1.8, 0.32)
	collision.shape = box
	collision.position = Vector3(0, -0.1, 0)
	add_child(collision)
	# Placeholder figure: dark trousers, a pale grey coat, a hood. Not hostile red.
	_part(Vector3(0.42, 0.85, 0.26), Vector3(0, -0.57, 0), Color(0.12, 0.12, 0.14))
	_part(Vector3(0.52, 0.8, 0.3), Vector3(0, 0.25, 0), Color(0.62, 0.62, 0.58))
	_part(Vector3(0.26, 0.28, 0.26), Vector3(0, 0.82, 0), Color(0.55, 0.42, 0.33))
	_part(Vector3(0.32, 0.12, 0.3), Vector3(0, 0.98, 0), Color(0.5, 0.5, 0.47))

func _part(size: Vector3, at: Vector3, color: Color) -> void:
	var mesh := MeshInstance3D.new()
	var cube := BoxMesh.new()
	cube.size = size
	mesh.mesh = cube
	mesh.position = at
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.8
	mesh.material_override = material
	add_child(mesh)

func is_alive() -> bool:
	return state != State.DEAD

func take_hit(_shape_index: int, damage: float) -> float:
	if not is_alive() or damage <= 0.0:
		return 0.0
	die()
	return damage

func die() -> void:
	if state == State.DEAD:
		return
	state = State.DEAD
	leader = null
	if visible:
		rotation.x = -PI * 0.5 # down
		global_position.y -= 0.75
	died.emit(self)

# Hidden inside a vehicle: no collision, carried with it.
func ride(on_vehicle: Node3D) -> void:
	vehicle = on_vehicle
	leader = null
	if is_alive():
		state = State.RIDING
	visible = false
	collision_layer = 0
	collision_mask = 0
	_sit()

func _sit() -> void:
	if vehicle:
		global_transform = vehicle.global_transform.translated_local(SEAT)
		force_update_transform()

# Out of the vehicle at a point, following the leader from now on.
func free_at(point: Vector3, to_follow: Node3D) -> void:
	if not is_alive():
		return
	vehicle = null
	leader = to_follow
	state = State.FOLLOWING
	visible = true
	collision_layer = 1
	collision_mask = 1
	rotation = Vector3.ZERO
	global_position = point
	force_update_transform()
	freed.emit(self)

func advance(delta: float) -> void:
	match state:
		State.RIDING:
			_sit()
		State.FOLLOWING:
			_follow(maxf(delta, 0.0))

func _follow(delta: float) -> void:
	if leader == null or not is_instance_valid(leader):
		return
	var to_leader := leader.global_position - global_position
	to_leader.y = 0.0
	var gap := to_leader.length()
	if gap > CATCH_UP_DISTANCE:
		_catch_up()
		return
	if gap <= FOLLOW_DISTANCE:
		return
	var direction := to_leader / gap
	var speed := RUN_SPEED if gap > RUN_DISTANCE else WALK_SPEED
	var next := global_position + direction * minf(speed * delta, gap - FOLLOW_DISTANCE)
	var floor_y = floor_at(next)
	if floor_y == null or _blocked(next):
		return
	next.y = float(floor_y) + STAND_HEIGHT
	global_position = next
	look_at(global_position + direction, Vector3.UP)
	force_update_transform()

func _catch_up() -> void:
	var behind: Vector3 = leader.global_position + leader.global_basis.z * FOLLOW_DISTANCE
	var floor_y = floor_at(behind)
	if floor_y == null:
		floor_y = leader.global_position.y - STAND_HEIGHT
	global_position = Vector3(behind.x, float(floor_y) + STAND_HEIGHT, behind.z)
	force_update_transform()

func _excluded() -> Array[RID]:
	var excluded: Array[RID] = [get_rid()]
	if leader is CollisionObject3D:
		excluded.append((leader as CollisionObject3D).get_rid())
	return excluded

# Height of the floor under a point within a step up or down of her feet, or null.
func floor_at(point: Vector3) -> Variant:
	var feet := global_position.y - STAND_HEIGHT
	var from := Vector3(point.x, feet + STEP_HEIGHT, point.z)
	var to := Vector3(point.x, feet - DROP_LIMIT, point.z)
	var query := PhysicsRayQueryParameters3D.create(from, to, 1, _excluded())
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return null if hit.is_empty() else hit.position.y

# Something solid between her chest and the next step.
func _blocked(next: Vector3) -> bool:
	var chest := Vector3(0, 0.3, 0)
	var ahead := (next - global_position).normalized() * 0.35
	var query := PhysicsRayQueryParameters3D.create(global_position + chest, next + chest + ahead, 1, _excluded())
	return not get_world_3d().direct_space_state.intersect_ray(query).is_empty()
