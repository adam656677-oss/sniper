extends SceneTree

var failures := 0

func check(condition: bool, label: String) -> void:
	if condition:
		print("PASS: " + label)
	else:
		failures += 1
		push_error("FAIL: " + label)

func _initialize() -> void:
	call_deferred("run_tests")

func run_tests() -> void:
	var game = load("res://compound_mission.tscn").instantiate()
	root.add_child(game)
	game.set_physics_process(false)
	await physics_frame
	await physics_frame
	var enemies: Array = game.level.enemies
	check(not enemies.is_empty(), "Compound mission spawns animated hostiles")
	var guard = enemies[0]
	var visual = guard.get_node_or_null("VisualRig/AnimationPolish")
	check(visual is EnemyAnimationPolish, "Enhanced procedural animation layer is attached")
	await process_frame
	check(visual.rig != null and visual.head != null and visual.left_leg != null, "Animation layer binds humanoid joints")
	guard.change_state(guard.State.ALERT)
	guard.velocity = Vector3(0, 0, -4)
	for i in range(8):
		await process_frame
	check(visual.weapon.visible, "Alert pose raises the enemy weapon")
	guard.take_hit(-1, 20.0)
	check(visual.hit_time > 0.0, "Non-lethal hits trigger a directional flinch")
	guard.take_hit(-1, 500.0)
	check(not guard.is_alive(), "Lethal hit enters the death animation state")
	for i in range(10):
		await process_frame
	check(visual.death_time > 0.0, "Death pose advances over time")
	game.queue_free()
	await process_frame
	if failures == 0:
		print("ANIMATION TESTS PASSED")
	quit(0 if failures == 0 else 1)
