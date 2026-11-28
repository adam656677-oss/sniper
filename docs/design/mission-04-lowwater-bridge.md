# Mission 4: Lowwater Bridge

Status: design for checklist item 5.2 (Mission 4). The playable blockout is `lowwater_mission.tscn` with the level script `scenes/levels/lowwater_bridge.gd`. It uses primitive geometry like the other missions; terrain, the environment kit, vehicle models, rain particles and audio replace it later. Covered headlessly by `tests/lowwater_mission.gd`; it still needs a human playtest.

## Fantasy

Rain on a river road at dusk. A three-vehicle convoy is driving for the only bridge out of the valley, and a woman who can testify against Asterion is locked in the back of it. The marksman has one good position, one clock and one moving target: the truck's engine block. Lead it, stop the column, then go down into the rain and bring her out.

The new mechanic is the moving vehicle target. The convoy follows a fixed route on a timer, the rifle round is the same simulated projectile as everywhere else, and nothing helps the aim: the player reads the range and the speed and leads the shot.

## Setting

The Lowwater valley, a fictional river crossing in the Meridian Corridor, autumn, late afternoon going to dusk, steady rain. A single-lane road runs down the east bank to an old steel-and-concrete bridge over a steep-sided river gap. A Varn Accord checkpoint stands on the far (west) bank. No real places, units, vehicles or brands.

## Story context

This is the chapter after **The Compound**, where Elias identified Commander Rusk. Imani Rook has decoded enough of the ledger's routing marks to know that the Accord is moving two things out of the valley tonight:

- **Nadia Senn**, a contracted Asterion compliance auditor who flagged the same payments Lena found. She was detained after Lena's death and is being moved to a "continuity facility". She knew Lena and can say who signed the NIGHTGLASS payments.
- **A mobile command server**: a NIGHTGLASS field node in the back of a box truck, carrying the Accord's dispatch orders for the valley.

Once the convoy crosses Lowwater Bridge and passes the far-bank checkpoint, both are gone. Mara Quill runs the radio. Rusk is not in the convoy; this mission is about evidence and a living witness, not revenge. Silas Vey is foreshadowed through the server's director-level routing key, not named.

Nadia is a civilian and is never a target. The player is never required to kill anyone: the convoy is stopped by shooting an engine, and the rescue can be done without taking a life.

## Narrative beats

1. **Briefing (radio, once):** Mara lays out the convoy (escort car, server truck, armoured transport with Nadia) and the rule: stop the truck before it clears the far end of the bridge, and lead the shot because it will not stop for you.
2. **The column:** The convoy leaves its holding point after 20 seconds and appears around the north-east bend. It drives at a steady cruise, closed up on the single-lane road.
3. **The shot:** A round in the truck's engine block kills it on the road. The single-lane causeway means the transport behind cannot pass and the escort car will not leave the server, so the whole column halts. Mara: the escorts are out and hunting the shooter; the transport's guard stayed with the van.
4. **The rescue:** Elias reaches the transport's rear door. Nadia recognises him as Lena's husband (one line, no exposition dump) and follows him.
5. **The evidence (optional):** The server drive in the truck's cargo box is recovered. Imani identifies it as a NIGHTGLASS field node whose orders route through a director-level key. It is filed in the Black Ledger dossier as File 04.
6. **Extraction:** Elias brings Nadia down the bank to the boat landing south of the bridge, where Imani's boat waits under the span.

## Map (blockout, about 1 km by 0.7 km)

World axes: -Z is north, +X is east. The river gap runs north to south through x = 0.

| Area | Position | Purpose |
|---|---|---|
| Overwatch bluff | Centre (200, 10, 255), top 10 m above the road | Spawn and primary firing position. The road is 245 m away at the perpendicular and 300 to 330 m at the bridge |
| Bluff ramp | West side of the bluff, down to the field at x = 150 | The quiet way down to the road and the riverbank |
| East river road | From the north-east bend (420, 0, -40) west along z = 0 to the bridge | The convoy's kill zone: a long straight crossing the bluff's line of fire |
| North-east cutting | Rock walls either side of the first 100 m of road from (560, 0, -150) | Hides the convoy's holding point, so it appears around the bend |
| Pumphouse | (52, 0, 34), 34 m south of the road near the bridge | Close firing position: little lead, but inside the escorts' reach |
| Riverbank rocks | Along x = 25 to 60, south of the road | Cover from the pumphouse down to the landing |
| Lowwater Bridge | Deck from x = 22 to x = -22 over the river gap, 8 m wide, low rails | The timed line: the convoy is lost once the truck clears the far (west) end |
| River gap | x = -20 to 20, water 5 m below the banks | Not traversable; falling in returns you to the bluff |
| Far-bank checkpoint | Hut and barrier around (-70, 0, -10) | Two Accord guards; the convoy's destination |
| Boat landing | Jetty at (14, 0, 62), south of the bridge on the east bank | Extraction: Imani's boat waits beneath it |

## Objectives

| Kind | Id | Objective | Rule |
|---|---|---|---|
| Primary | `convoy` | Stop the convoy before it crosses Lowwater Bridge | Completes when a round hits the server truck's engine block. Fails if the truck reaches the far end of the bridge still running |
| Primary | `witness` | Free the witness from the transport | Revealed once the column has halted. Interact at the transport's rear door. Fails if Nadia dies or the convoy crosses |
| Primary | `exfil` | Bring the witness to the boat landing | Revealed once Nadia is free. Completes when Elias and Nadia are both on the landing. Fails if Nadia dies after the rescue |
| Secondary | `server` | Recover the command server's drive | Interact at the truck's cargo doors once it has stopped. Adds File 04 to the Black Ledger dossier. Fails if the convoy crosses |
| Secondary | `before_bridge` | Stop the convoy before it reaches the bridge | Fails if the truck reaches the near (east) end of the bridge still running |
| Optional | `first_shot` | Stop the convoy with your first round | Fails if a second round is fired before the truck is stopped |
| Optional | `nonlethal` | Take no lives | Fails on any death. The non-lethal rescue route |

## Convoy route and timing

The convoy is a `Path3D` (`Convoy`, `scenes/vehicles/convoy.gd`) with one `PathFollow3D` per vehicle. The route runs from the holding point at (560, 0, -150), around the bend at (420, 0, -40) and (300, 0, 0), straight along z = 0 to the bridge (22, 0, 0), across it to (-22, 0, 0) and on to the checkpoint at (-130, 0, 0). The road is built from the same curve, so what the player sees is where the vehicles drive.

| Vehicle | Order | Hit zones | Notes |
|---|---|---|---|
| Escort car | Lead | `hull` | Armoured. Two escorts |
| Server truck | Middle, 16 m behind | `engine` (the hood, 2.1 x 1.0 x 1.4 m at the front), `cab`, `cargo` | The only vehicle a rifle round can disable. Two escorts. The server drive is in the cargo box |
| Transport | Rear, 16 m behind the truck | `cab`, `passenger` | Armoured prisoner van. Nadia rides in the rear compartment: a round into `passenger` kills her. One guard |

| Value | Tuning |
|---|---|
| Departure | 20 s after the mission starts, accelerating from rest at 2.5 m/s² |
| Cruise | 9 m/s (about 32 km/h on a wet single-lane road) |
| Dash | 14 m/s, reached at 2.5 m/s² after any round hits a vehicle without disabling it |
| Braking | 6 m/s² once the truck's engine is hit; the column halts as one (about 7 m from cruise) |
| Vehicle spacing | 16 m between path positions |
| Route length | 735 m; the bridge's near end is at 583 m and its far end at 627 m |
| Truck first visible from the bluff, out of the cutting | about 29 s, 450 m away |
| Truck crosses the bluff's perpendicular (x = 200, 246 m) | about 65 s |
| Truck reaches the near end of the bridge (secondary lost) | about 84 s at cruise |
| Truck clears the far end of the bridge (mission lost) | about 89 s at cruise; sooner after a dash |

These are measured from the blockout. The engine shot is only possible while the truck is in view, so the player has about a minute: the first 35 seconds are long, angled shots as the column rounds the bend, the best shot is the perpendicular crossing, and the last 20 seconds are 300 m and more toward the bridge.

The HUD conditions line counts the convoy down: "departs in", then "reaches the far bank in", then "stopped" or "across the bridge".

### Leading the shot

The recon rifle (820 m/s, drag 0.0004, zeroed at 100 m) and the convoy at cruise give:

| Range | Flight time | Holdover | Lead at 9 m/s | Lead at 14 m/s |
|---|---|---|---|---|
| 150 m | 0.19 s | 0.06 m | 1.7 m | 2.6 m |
| 245 m (bluff, perpendicular) | 0.31 s | 0.28 m | 2.8 m | 4.4 m |
| 300 m | 0.39 s | 0.49 m | 3.5 m | 5.4 m |
| 330 m (bluff to the bridge) | 0.43 s | 0.62 m | 3.9 m | 6.0 m |

The engine zone is 1.4 m long, so the lead must be right to about plus or minus 0.7 m. A round aimed at the hood with no lead from the bluff arrives when the hood has moved 2.8 m on and strikes the front of the cargo box instead: a hit, but not a stop, and the convoy dashes. At cruise the lead is about 11.5 mils at every range, roughly one and a half hood lengths.

## Enemy placement and reactions

| Group | Count | Placement | Reaction |
|---|---|---|---|
| Car escorts | 2 | Ride in the escort car | Alert the moment any vehicle is hit; on the halt they dismount on the side away from the shot and hunt the shooter's position (the existing Enemy state machine: Alert, flank, Search) |
| Truck escorts | 2 | Ride in the server truck | As above |
| Transport guard | 1 | Drives the transport | Stays with the van after the halt, pacing a short loop past the rear door. Stones and noise draw him the usual way |
| Checkpoint guards | 2 | Patrol the far-bank checkpoint | On lockdown (20 s of alert) they cross the bridge toward the last contact |

Riding escorts are inside their vehicles: hidden, without collision and not perceiving. They are registered with the AlertCoordinator from the start, so squad sharing, noise and lockdown work as in the other missions. Rain at dusk cuts guard sight to 42% (about 50 m) and hearing to 50%, so the bluff is safe once the escorts dismount, and the open field is not.

## Three approaches

1. **Overwatch.** Range the straight from the bluff, wait for the truck to cross the perpendicular, lead 2.8 m and break the engine at 245 m. Then hold the bluff and take the escorts as they cross the field, or move once they commit.
2. **Pumphouse.** Go down early to the pumphouse by the bridge and take the truck at 35 to 60 m, where the lead is under a metre. The shot is easy; the escorts dismount almost on top of you, and waiting that long risks the bridge secondary.
3. **Ghost rescue.** Stop the truck from the bluff with one round, let the four escorts commit to your old position, take the west ramp and the riverbank rocks, throw a stone to pull the transport guard off the rear door, free Nadia and walk her down to the landing without firing again. Completes Take no lives.

## Failure conditions

- The server truck clears the far end of the bridge while still running: the convoy primary fails, and with it the witness and the server.
- Nadia dies: a round into the transport's rear compartment before the rescue, or any hit on her after it. Whichever rescue primary is still open fails.
- Elias dies (existing player health and failure).
- Secondaries fail when the truck reaches the bridge still running (`before_bridge`) or the convoy crosses (`server`).
- Optionals fail on a second round before the stop (`first_shot`) or any death (`nonlethal`).

## Systems it exercises

Simulated projectile ballistics against a moving target, range and holdover, hit zones on a vehicle, the AlertCoordinator and the Enemy state machine reacting to an ambush, stones and stealth in limited visibility, rain and dusk atmosphere presets, checkpoints (the convoy, mounted escorts and the witness are saved with them), story radio beats, Black Ledger evidence, the results screen and Continue Story from The Compound.

## What it needs that does not exist yet

- Terrain and environment kit (3.3, 3.4): the valley, banks, bridge structure and the checkpoint.
- Vehicle models with wheels, lights and a visible engine break-down (steam, a dead stop) instead of boxes.
- Rain particles, wet materials and splash impacts; the rain is currently the fog, visibility and hearing preset only.
- Engine and road audio so the player can hear the convoy coming, and an engine-kill sound.
- A character model and animation for Nadia; she is currently a placeholder figure that follows Elias, stops at walls and edges, and catches up directly if she falls more than 40 m behind (a stand-in for pathfinding).
- Navigation that keeps escorts off obstacles (the navigation mesh covers the banks and the deck only).
- Riders are hidden inside their vehicles rather than seated; a takedown on a rider through the side of a moving vehicle is not prevented yet, and the convoy does not stop for a player standing in the road.

## Acceptance

A playtester new to the game stops the convoy, frees the witness and reaches the landing in three runs, at least one of them with Take no lives, and says the engine shot felt earned by reading the lead rather than by luck.
