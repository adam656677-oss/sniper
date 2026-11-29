extends RefCounted

# The playable missions, in menu order.

const MISSIONS := [
	{"id": "range", "title": "Shooting range", "scene": "res://range_mission.tscn", "brief": "Tutorial. Learn the scope, rangefinder, zeroing, breath and holdover on a 1000 m range."},
	{"id": "kestrel_pass", "title": "Kestrel Pass", "scene": "res://kestrel_mission.tscn", "brief": "Dawn recon at a fictional border depot. Eliminate the commander, recover the ledger and reach the north saddle. Disable the radio mast to prevent lockdown reinforcements."},
	{"id": "echo_ridge", "title": "Echo Ridge recon", "scene": "res://main.tscn", "brief": "Reach the terminal, pull the intel and get back to extraction."},
	{"id": "compound", "title": "The compound", "scene": "res://compound_mission.tscn", "brief": "Four hostiles patrol a walled compound. Clear it quietly and leave by the north gate."},
	{"id": "lowwater_bridge", "title": "Lowwater Bridge", "scene": "res://lowwater_mission.tscn", "brief": "Rain at dusk on a river road. Stop a three-vehicle convoy before it crosses the bridge: lead the moving truck and put a round through its engine block, then free the witness from the transport and bring her to the boat landing."},
]

static func count() -> int:
	return MISSIONS.size()

static func get_mission(index: int) -> Dictionary:
	return MISSIONS[index] if index >= 0 and index < MISSIONS.size() else {}

static func index_for_scene(scene_path: String) -> int:
	for i in range(MISSIONS.size()):
		if MISSIONS[i].scene == scene_path:
			return i
	return -1
