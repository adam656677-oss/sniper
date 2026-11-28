class_name Convoy
extends Path3D

# A column of vehicles driving this path's curve on a timer. Each ConvoyVehicle
# rides its own PathFollow3D child, `spacing` metres of path behind the one ahead;
# the first follower leads. Nothing moves on its own: the level calls advance()
# each physics step, so tests can step the column in lockstep with a round.
#
# A rifle round that disables any vehicle brakes the whole column to a halt (a
# single-lane road: the rest will not pass it or leave it). Any other hit alarms
# the column and it accelerates to dash speed. The column has crossed once the
# reference vehicle's path offset reaches finish_offset (set by the level).
# After every move the vehicles push their transform to the physics server, so
# a round traced in the same step meets them where they are.

signal departed
signal vehicle_hit(vehicle: ConvoyVehicle, zone: String, damage: float)
signal vehicle_disabled(vehicle: ConvoyVehicle)
signal halted
signal crossed

enum Phase { WAITING, MOVING, HALTED, CROSSED }

@export var depart_delay := 20.0 # seconds at the holding point
@export var cruise_speed := 9.0 # m/s
@export var dash_speed := 14.0 # m/s once alarmed
@export var acceleration := 2.5 # m/s²
@export var braking := 6.0 # m/s²
@export var spacing := 16.0 # metres of path between vehicles
@export var start_progress := 34.0 # lead vehicle's path offset at the holding point
@export var reference_index := 1 # the vehicle that decides when the column has crossed

var finish_offset := INF
var phase: int = Phase.WAITING
var clock := 0.0
var progress := 0.0 # lead vehicle's path offset
var speed := 0.0
var alarmed := false
var stopping := false
var vehicles: Array[ConvoyVehicle] = []
var follows: Array[PathFollow3D] = []

func _ready() -> void:
	for child in get_children():
		if not (child is PathFollow3D):
			continue
		for grandchild in child.get_children():
			if grandchild is ConvoyVehicle:
				var follow := child as PathFollow3D
				follow.loop = false
				follow.rotation_mode = PathFollow3D.ROTATION_ORIENTED
				follows.append(follow)
				vehicles.append(grandchild)
				grandchild.hit.connect(_on_vehicle_hit)
				break
	place(start_progress)

func length() -> float:
	return curve.get_baked_length() if curve else 0.0

func offset_of(index: int) -> float:
	return progress - spacing * float(index)

func vehicle_index(vehicle: Node) -> int:
	return vehicles.find(vehicle)

# Path direction of a vehicle times the column's speed.
func velocity_of(index: int) -> Vector3:
	if index < 0 or index >= follows.size() or phase == Phase.HALTED or phase == Phase.WAITING:
		return Vector3.ZERO
	return -follows[index].global_basis.z * speed

func is_moving() -> bool:
	return phase == Phase.MOVING or phase == Phase.CROSSED

# Put the lead vehicle at a path offset without changing the phase or speed.
func place(lead_progress: float) -> void:
	progress = clampf(lead_progress, 0.0, length())
	_update_vehicles()

# Put the column on the move from a path offset at a speed (tests and restores).
func drive_from(lead_progress: float, at_speed: float) -> void:
	clock = maxf(clock, depart_delay)
	phase = Phase.MOVING
	speed = maxf(at_speed, 0.0)
	place(lead_progress)

func advance(delta: float) -> void:
	var dt := maxf(delta, 0.0)
	if phase == Phase.HALTED:
		return
	clock += dt
	if phase == Phase.WAITING:
		if stopping:
			_halt()
			return
		if clock < depart_delay:
			return
		phase = Phase.MOVING
		departed.emit()
	var target := 0.0 if stopping else (dash_speed if alarmed else cruise_speed)
	if speed < target:
		speed = minf(target, speed + acceleration * dt)
	else:
		speed = maxf(target, speed - braking * dt)
	progress = minf(progress + speed * dt, length())
	if progress >= length():
		speed = 0.0
	_update_vehicles()
	if phase == Phase.MOVING and offset_of(reference_index) >= finish_offset:
		phase = Phase.CROSSED
		crossed.emit()
	if stopping and speed <= 0.0 and phase == Phase.MOVING:
		_halt()

func _halt() -> void:
	phase = Phase.HALTED
	speed = 0.0
	halted.emit()

func _update_vehicles() -> void:
	var limit := length()
	for i in range(follows.size()):
		follows[i].progress = clampf(offset_of(i), 0.0, limit)
		vehicles[i].force_update_transform()

func _on_vehicle_hit(vehicle: ConvoyVehicle, zone: String, damage: float) -> void:
	alarmed = true
	if vehicle.disabled and not stopping and phase != Phase.CROSSED:
		stopping = true
		vehicle_disabled.emit(vehicle)
	vehicle_hit.emit(vehicle, zone, damage)

# Seconds until a vehicle reaches a path offset: the wait still to come plus the
# distance at the current speed (cruise while it is still slower than that).
func seconds_until(index: int, offset: float) -> float:
	var wait := maxf(0.0, depart_delay - clock) if phase == Phase.WAITING else 0.0
	return wait + maxf(0.0, offset - offset_of(index)) / maxf(speed, cruise_speed)

func capture() -> Dictionary:
	var disabled_names: Array = []
	var hit_counts := {}
	for vehicle in vehicles:
		if vehicle.disabled:
			disabled_names.append(String(vehicle.name))
		hit_counts[String(vehicle.name)] = vehicle.hits
	return {"phase": phase, "clock": clock, "progress": progress, "speed": speed, "alarmed": alarmed,
		"stopping": stopping, "disabled": disabled_names, "hits": hit_counts}

func restore(data: Dictionary) -> void:
	phase = clampi(int(data.get("phase", phase)), Phase.WAITING, Phase.CROSSED)
	clock = float(data.get("clock", clock))
	speed = float(data.get("speed", speed))
	alarmed = bool(data.get("alarmed", alarmed))
	stopping = bool(data.get("stopping", stopping))
	var disabled_names: Array = data.get("disabled", [])
	var hit_counts: Dictionary = data.get("hits", {})
	for vehicle in vehicles:
		vehicle.disabled = disabled_names.has(String(vehicle.name))
		vehicle.hits = int(hit_counts.get(String(vehicle.name), vehicle.hits))
	place(float(data.get("progress", progress)))
