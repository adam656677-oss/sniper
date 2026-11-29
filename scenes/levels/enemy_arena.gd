extends LevelBase

# Test arena for the enemy variety types (checklist 5.4, tests/enemy_types.gd):
# a counter-sniper on the first of two towers about 320 m out, behind a parapet
# to its waist, relocating between them; a recon drone flying a loop at 20 m
# over open ground with a shed for cover; and one guard to share contacts with.
# Not a campaign mission and not in the mission list.

func _ready() -> void:
	super._ready()
	build_flat_navmesh(Vector3(0, 0, -150), Vector2(300, 400))
