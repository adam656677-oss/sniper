class_name ConvoyVehicle
extends StaticBody3D

# One vehicle of a convoy, built from boxes: each hit zone is a CollisionShape3D
# child carrying "zone" metadata, the same convention as hostiles and dummies.
# A rifle round in an "engine" zone disables the vehicle; handgun rounds and
# ricochets are too weak. Vehicles take hits but never die, so a hit counts for
# accuracy and never as a kill, and rounds never ricochet off them (WeaponRig
# deflects only off bodies without take_hit). -Z is forward and the origin sits
# on the road under the vehicle's centre. Fictional blockout dimensions.

const HitZones = preload("res://scenes/targets/hit_zones.gd")

enum Kind { ESCORT_CAR, SERVER_TRUCK, TRANSPORT }

signal hit(vehicle: ConvoyVehicle, zone: String, damage: float)

const ENGINE_STOPPING_DAMAGE := 60.0 # rifle rounds stop an engine; handgun rounds do not
const BODY_ZONE := "body" # a hit with no shape index
# Zones per kind: [zone, box size, box centre, colour].
const LAYOUTS := {
	Kind.ESCORT_CAR: [
		["hull", Vector3(2.0, 1.5, 4.6), Vector3(0, 1.05, 0), Color(0.17, 0.19, 0.17)],
	],
	Kind.SERVER_TRUCK: [
		["engine", Vector3(2.1, 1.0, 1.4), Vector3(0, 1.0, -3.0), Color(0.42, 0.25, 0.12)],
		["cab", Vector3(2.3, 1.7, 1.8), Vector3(0, 1.45, -1.4), Color(0.55, 0.56, 0.53)],
		["cargo", Vector3(2.4, 2.5, 4.5), Vector3(0, 1.75, 1.75), Color(0.66, 0.67, 0.64)],
	],
	Kind.TRANSPORT: [
		["cab", Vector3(2.1, 1.9, 1.7), Vector3(0, 1.35, -2.15), Color(0.16, 0.2, 0.25)],
		["passenger", Vector3(2.2, 2.2, 3.6), Vector3(0, 1.5, 0.5), Color(0.2, 0.24, 0.3)],
	],
}
# Wheel stations along the vehicle (local z) and the track half-width.
const WHEELS := {
	Kind.ESCORT_CAR: [-1.5, 1.5],
	Kind.SERVER_TRUCK: [-2.9, 1.2, 2.8],
	Kind.TRANSPORT: [-2.1, 1.5],
}

@export var kind: Kind = Kind.ESCORT_CAR

var disabled := false
var hits := 0
var last_zone := ""

func _ready() -> void:
	set_meta("impact_surface", "metal")
	build()

func build() -> void:
	for entry in LAYOUTS[kind]:
		var zone := String(entry[0])
		var shape := CollisionShape3D.new()
		shape.name = zone.capitalize()
		var box := BoxShape3D.new()
		box.size = entry[1]
		shape.shape = box
		shape.position = entry[2]
		shape.set_meta("zone", zone)
		add_child(shape)
		var mesh := MeshInstance3D.new()
		var cube := BoxMesh.new()
		cube.size = entry[1]
		mesh.mesh = cube
		mesh.material_override = paint(entry[3])
		shape.add_child(mesh)
	_add_windows()
	for z in WHEELS[kind]:
		for side in [-1.0, 1.0]:
			_add_wheel(Vector3(side * 1.05, 0.45, float(z)))
	if kind == Kind.TRANSPORT:
		# A white roof bar marks the prisoner van so a careful shooter can tell it apart.
		_add_trim(Vector3(1.6, 0.06, 2.8), Vector3(0, 2.63, 0.5), Color(0.86, 0.86, 0.82))

static func paint(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = 0.35
	material.roughness = 0.38 # wet paint
	return material

func _add_windows() -> void:
	var glass := Color(0.05, 0.07, 0.09)
	match kind:
		Kind.ESCORT_CAR:
			_add_trim(Vector3(1.7, 0.4, 0.05), Vector3(0, 1.45, -2.31), glass)
			_add_trim(Vector3(0.9, 0.5, 1.2), Vector3(0, 2.05, 0.2), Color(0.14, 0.16, 0.14))
		Kind.SERVER_TRUCK:
			_add_trim(Vector3(1.9, 0.6, 0.05), Vector3(0, 1.85, -2.31), glass)
		Kind.TRANSPORT:
			_add_trim(Vector3(1.8, 0.6, 0.05), Vector3(0, 1.75, -3.01), glass)

func _add_trim(size: Vector3, at: Vector3, color: Color) -> void:
	var mesh := MeshInstance3D.new()
	var cube := BoxMesh.new()
	cube.size = size
	mesh.mesh = cube
	mesh.position = at
	mesh.material_override = paint(color)
	add_child(mesh)

func _add_wheel(at: Vector3) -> void:
	var wheel := MeshInstance3D.new()
	var tyre := CylinderMesh.new()
	tyre.top_radius = 0.45
	tyre.bottom_radius = 0.45
	tyre.height = 0.32
	wheel.mesh = tyre
	wheel.rotation_degrees = Vector3(0, 0, 90)
	wheel.position = at
	wheel.material_override = paint(Color(0.05, 0.05, 0.05))
	add_child(wheel)

func zone_for(shape_index: int) -> String:
	return BODY_ZONE if shape_index < 0 else HitZones.zone_for_shape(self, shape_index)

func has_zone(zone: String) -> bool:
	for entry in LAYOUTS[kind]:
		if String(entry[0]) == zone:
			return true
	return false

# World centre of a zone's box, or the vehicle origin when it has no such zone.
func zone_point(zone: String) -> Vector3:
	for entry in LAYOUTS[kind]:
		if String(entry[0]) == zone:
			return global_transform * Vector3(entry[2])
	return global_position

func take_hit(shape_index: int, damage: float) -> float:
	var zone := zone_for(shape_index)
	hits += 1
	last_zone = zone
	if zone == "engine" and damage >= ENGINE_STOPPING_DAMAGE:
		disabled = true
	hit.emit(self, zone, damage)
	return damage

# Vehicles are never killed: LevelBase counts a kill only when is_alive() turns false.
func is_alive() -> bool:
	return true
