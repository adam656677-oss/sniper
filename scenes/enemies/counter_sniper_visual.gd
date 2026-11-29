extends EnemyVisual

# The counter-sniper's figure: the shared humanoid with a long scoped rifle kept
# shouldered at the eye while it lives, pitched with its scope. Hit zones stay
# the Enemy's; the rifle's scope sits where the glint shows.

var scope_tube: MeshInstance3D

func _build_humanoid() -> void:
	super._build_humanoid()
	var metal := _mat(METAL, 0.68, 0.42)
	var dark := _mat(BOOT)
	held_weapon.position = Vector3(0.05, 0.74, -0.22)
	var barrel := held_weapon.get_node_or_null("Barrel") as MeshInstance3D
	if barrel and barrel.mesh is CylinderMesh:
		(barrel.mesh as CylinderMesh).height = 0.8
		barrel.position = Vector3(0, 0.01, -0.82)
	_box(held_weapon, "ScopeMount", Vector3(0.03, 0.05, 0.12), Vector3(0, 0.055, -0.1), metal)
	scope_tube = MeshInstance3D.new()
	scope_tube.name = "ScopeTube"
	var tube := CylinderMesh.new()
	tube.top_radius = 0.034
	tube.bottom_radius = 0.028
	tube.height = 0.36
	scope_tube.mesh = tube
	scope_tube.material_override = dark
	scope_tube.rotation.x = -PI * 0.5
	scope_tube.position = Vector3(0, 0.09, -0.12)
	held_weapon.add_child(scope_tube)

func _process(delta: float) -> void:
	super._process(delta)
	if not enemy or not is_instance_valid(enemy):
		return
	var alive: bool = enemy.is_alive()
	held_weapon.visible = alive
	if not alive:
		return
	# Cheek on the stock: both arms up to the rifle.
	left_arm.rotation.x = -1.3
	right_arm.rotation.x = -1.05
	left_forearm.rotation.x = -0.2
	right_forearm.rotation.x = -1.1
	var scope = enemy.get("scope")
	if scope:
		held_weapon.rotation.x = scope.rotation.x
