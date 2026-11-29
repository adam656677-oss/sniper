# Enemy types: counter-sniper and recon drone

Checklist item 5.4 (enemy variety). Two reusable hostile types sit beside the guard in `scenes/enemies/`. Both extend `Enemy`, so they keep its hit zones, health, death, body, saves and `AlertCoordinator` membership, and register with a level like any guard (children of the level's `Enemies` node). Both use the shared `Perception` component with different per-instance settings. Dogs and vehicles are not built yet.

Neither type is placed in an existing mission. `scenes/levels/enemy_arena.tscn` is the test arena, and the compound has an opt-in flag, `enemy_variety` on `scenes/levels/compound.gd`, which is off by default. It adds one counter-sniper and one drone.

## Perception compared

| | Guard | Counter-sniper | Recon drone |
|---|---|---|---|
| Eye | head, body heading | scope node; pitches and tracks | camera under the nose |
| Reach | 120 m | 450 m | 60 m |
| Cone | 110° | 8° | 90°, centred 60° below the horizon, ahead |
| Distance falloff | full (1.0) | half (0.5) | full (1.0) |
| Hearing | yes | yes: a loud sound turns its scan toward it | none |
| Stance, cover, light and weather | apply | apply | apply; a roof hides the player |
| Squad contacts | investigate | turn the scan toward the contact | fly over to look |

Visibility is `(1 - falloff × distance / reach) × stance exposure`. The reach is scaled by the level's light and weather (`visibility_factor`), and the result is zero outside the cone or when something blocks the ray. The settings are `Perception.view_distance`, `fov_degrees`, `falloff`, `hears` and `sensor`. The defaults are a guard's eyes.

## Counter-sniper (`counter_sniper.tscn`, `counter_sniper.gd`)

A stationary marksman for long-range duels (Saltmarsh Station in the story bible). Following the bible's boss guidance, it telegraphs every shot, so no hit is unavoidable.

| Phase | What it does | What the player sees |
|---|---|---|
| Scanning | Sweeps its scope 50° either way of its centre at 10°/s. It locks on when the player is inside the cone with visibility of at least 0.25 | Nothing; a figure behind a parapet |
| Acquiring | Tracks the player for 3 s on Normal (5 s Easy, 2 s Hard: 3 s divided by the perception multiplier) | Scope glint, brightening; HUD cue `SCOPE GLINT` |
| Aim hold | 1 s, still tracking | Glint at full strength; HUD cue `SNIPER AIMING` |
| Shot | One round through the return-fire path: 70 damage times the accuracy multiplier (35 Easy, 70 Normal, 105 Hard), suppression, the `enemy_report` cue, and the contact goes to the squad | Hit, screen suppression |
| Relocating | After a shot, a near miss (a round striking within 2.5 m of its eye) or a wound, if it has two or more `nests`: out of sight for 4 s, then at the next nest, scanning toward the last contact after 0.5 s to settle | It ducks out and reappears elsewhere |

A sniper with fewer than two nests stays put. After a shot it works the bolt for 2.5 s before it can lock again. A near miss or a wound makes it flinch off its aim.

**Breaking contact.** During the acquire or the aim hold, the lock is lost when the player:

- breaks line of sight;
- becomes too faint to hold (below 0.25 visibility), for example prone behind cover, or prone beyond about 340 m in clear noon light;
- moves more than 4 m from where it locked on.

It then goes back to scanning around the last position, with the glint out, and cannot lock again for 1 s. A new lock starts the acquire timer from zero. On Hard the glint still shows for at least 3 s before the shot.

**Counterplay.**

- Move: a few seconds at a walk breaks the lock.
- Duck behind cover, or go prone behind it.
- Stay quiet: a suppressed shot does not draw its scan the way a rifle shot does.
- Shoot back. The glint is drawn 0.35 m in front of its eye, on its line of sight to the player, so a round aimed through the glint strikes the head zone (10× damage; one rifle round kills). A torso hit wounds it and it relocates. It stands behind a waist-high parapet in the arena.

The glint is a screen-space flare (`flare.gdshader`) with a small light. It keeps a fixed size in pixels at any distance or zoom, so it reads from the hip at 300 m and does not fill a 12× scope. It is drawn only while the sniper acquires or holds its aim.

## Recon drone (`drone.tscn`, `drone.gd`)

A flying sensor that never attacks.

| State | Behaviour |
|---|---|
| Patrol | Flies `patrol_points` as a loop at their altitude, 6 m/s, in straight lines (no navigation mesh) |
| Suspicious | Awareness past 0.3: it hovers and turns to look; the squad's alert level follows it to Suspicious |
| Alert | Awareness 1: it reports the contact (last known position; the squad escalates to Alert; guards within 150 m investigate) and repeats the report every 2 s while the player stays in view |
| Search | Out of sight for 8 s: it returns to its loop, goes alert again on a fresh sighting, and patrols again after 15 s |
| Investigate | A contact shared by the squad: it flies to a point 12 m short of the contact, looks for 4 s, then resumes its loop |

**Telegraph.**

- A rotor buzz (`drone_buzz`, played through `AudioDirector` every 0.5 s).
- A blinking red beacon under its belly: 0.15 s on per second, and every 0.35 s once it has spotted someone.
- The HUD cue `DRONE NEARBY` within 60 m of the player.

**Shooting it down.** It has a single small hull zone (0.55 × 0.18 × 0.55 m), and any hit brings it down. It falls under gravity and crashes where it lands. Its loss turns the squad Suspicious and sends hostiles within 150 m of the crash site to investigate, as a distant shot would. The wreck is a body: a guard who sees it searches and escalates the squad to Alert, as with any body discovery.

**Counterplay.**

- Stay out of its path, or under a roof.
- Let it pass: it cannot see behind or above itself.
- Shoot it down, at the price of suspicion.

Noise never reaches it: gunshots, stones and footsteps are ignored.

## Tests

`tests/enemy_types.gd` drives both types through `tick()` in the arena. It covers each perception type, every phase timing, damage at each difficulty, the counterplay cases, a live rifle round through the glint, a live round downing the drone, and one gunshot heard by the sniper and a guard but not the drone. The `enemies`, `combat` and `stealth` suites still cover guards.
