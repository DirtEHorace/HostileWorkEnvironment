# Office Rumble: Implemented Game Spec

This document describes the current `res://remake/Rumble.tscn` implementation, not a production wishlist. The project targets Godot 4.7.1 with Forward+ and Jolt. See [README.md](README.md) for launch commands, controls, settings, and validation; [LEGACY_GAME.md](LEGACY_GAME.md) preserves the earlier game's design.

## Core Loop

1. Spawn with 100 health and a five-component Executive Chair.
2. Force-walk, sprint, jump, and brace around the two-floor office.
3. Grab a highlighted physical furnishing or recover disarmed debris with `E`.
4. Tap attack to throw the next visible component, or hold and release to boost that same piece, reaching maximum charge at 0.9 seconds.
5. Counter an incoming projectile or shove at close range, then score KOs and rearm.
6. Respawn after a KO, review the standings, and continue into the next round automatically.

The 23 catalog kinds are authored component assemblies. Each successful throw removes exactly the next component in recipe order from the physical assembly. A component may contain several meshes, such as a chair arm plus its support. Remaining component IDs, not an independent ammo counter, define inventory, geometry, collision, and replicated state. The actor/pickup `ammo` name is a getter-only alias for `remaining_parts.size()`. Fired pieces remain physical debris and can be recovered once disarmed.

## Physical Players

`RumbleActor` is a `Node3D`, not a `CharacterBody3D` controller. Its always-physical rig has eleven `RigidBody3D` limbs connected by ten limited `ConeTwistJoint3D` joints. Ground-support springs, inertia-scaled angular PD torque, and a force-driven walking motor balance and move it; jumps apply impulses. Limbs exclude each other from collision but collide with the office, furniture, projectiles, and other actors. Art follows those bodies.

`Ctrl` / controller B now means **BRACE**: movement target speed falls to 45%, while angular balance and stagger recovery strength increase. It is not the timed projectile counter. The old `slide` input action and saved rebinding identity remain. KO sets `motor_enabled = false`; the same collidable bodies fall for three seconds, then reset with motors enabled. There is no separately spawned corpse or corpse weapon.

## Match Rules

| Rule | Implemented Value |
| --- | --- |
| Mode | Timed free-for-all, up to eight humans/bots combined |
| Warmup | 5 seconds; movement allowed, combat actions disabled |
| Regulation | 240 seconds |
| Score | 1 point per KO; deaths tracked separately |
| Overtime | Up to 30 seconds when the top score is tied and positive |
| Overtime finish | After a KO produces an outright lead, or time expires |
| Draw | Top scores still tied at final expiry; a 0-0 regulation tie skips overtime |
| Recap | 12 seconds, then automatic reset and warmup |
| Health | 100 |
| Respawn delay | 3 seconds; same rig, motors disabled during KO |
| Protection | 2 seconds on spawn/respawn; 6 seconds from round reset |

Firing, countering, or shoving ends the actor's protection. Damage does not hurt its current attacker. Spawns use capsule clearance and prefer separation from living opponents, penalizing nearby exposed positions. Round reset clears projectiles, drops, scores, deaths, counters, cooldowns, and pending supply returns, then restores supplies, health, and chair loadouts.

Live standings and recap show names, scores, deaths, and successful counters. The recap includes employee/counter awards and Leave/Settings controls; the host or solo player can restart early. Display ordering uses score, then fewer deaths and name, but tied top scores still count as a draw, not a death-count tiebreak victory.

## Killstreaks And Minimap

Kills are counted per actor, are awarded only through authoritative damage, and reset when that actor is KO'd. Rewards are banked at exactly 3, 6, 9, and 12 kills; later KOs do not re-grant them. A banked reward lights its icon in the bottom-right ability bar and waits for activation. The server replicates the ordered bank, active reward state, and active plane poses in snapshots. Bots can earn streaks but do not spend them.

| Kills | Reward | Details |
| --- | --- | --- |
| 3 | Paperwork Airstrike | `F` launches a controllable paper airplane carrying one grenade. `F` or left mouse detonates it early; otherwise it detonates after 20 seconds. The blast has a 5 m radius, requires line of sight, and excludes its owner. No announcement. |
| 6 | Security Camera Access | `F` starts 36 seconds of static enemy pings every 4 seconds. Announces **The walls have ears** when earned. |
| 9 | Human Resource Firing | `F` grants three marks, then each `F` while aiming marks one living enemy. Each marked employee loses 50 of 100 base health as ten 5-damage ticks over 10 seconds, credited to the attacker, with zero impulse. Announces **You're fired!** when earned. |
| 12 | Active Shooter | `F` grants a semi-automatic M16 with 60 rounds, and each later `F` fires one. Each hit deals 50 damage, so two shots KO a 100-health employee; misses still spend ammo. Announces **There's an active shooter in the buildling.** when earned. |

The `F` / right-shoulder binding is contextual. It first drives an active plane, M16, or HR marking; otherwise it activates the highest banked reward. Rewards are consumed last-earned first, so banking the 3-kill airstrike and then the 6-kill cameras requires spending the cameras before the airstrike becomes activatable. With nothing banked or active, `F` shoves. The HUD prompt shows the current action; the ability bar lights earned icons, marks the next reward, and shows active rewards separately. The circular top-right minimap is world-aligned with north at the top, fits the full arena inside its circle, draws floor-specific authored obstacles and large furnishings, places the player arrow at their actual position, and uses the same floor threshold as room names for pings.

## Weapons

`remake/weapon_catalog.gd` defines each piece's ID, geometry/bounds, material, mass, damage, launch speed, knockback, recovery, physical-heavy flag, throw scale, and optional special behavior. Combat values derive from authored mass/material, not simulated impact energy. Larger/heavier parts generally hit harder, launch more slowly, and recover more slowly; fabric reduces damage. An object's role changes as pieces are removed.

| Furnishings | Example Roles And Pieces |
| --- | --- |
| Chair, keyboard, monitor, phone | Chair arms before back/base/seat; quick key rows and spacebar before keyboard case; CRT stand, glass, bezel, tube housing |
| Desk, table, cabinet, copier, server rack | Removable furniture panels, drawers, and substantial chassis pieces; broad/heavy throws need clearance |
| Cushion, couch, plant, bin, lamp, whiteboard | Soft upholstery, small fittings, and larger frames/panels provide varied cadence and displacement |
| Extinguisher, water cooler, coffee machine, microwave, fridge | Appliance fittings and bodies; only the extinguisher's final pressurized tank has the rocket special |
| Toilet, sink, dispenser | Sanitary fixtures are weapons too: toilet tank lid, seat lid, seat ring, flush lever, cistern, then bowl/pedestal |

Every successful throw, including a fully charged one, consumes exactly one next component. Charge is continuous: `clamp(held_seconds / 0.9, 0, 1)` scales damage from 1.0 to 1.5 times base, speed from 1.0 to 1.45, and knockback from 1.0 to 1.4. Holding longer adds no power or extra consumption. Recovery uses that piece's catalog value. Empty-handed attack shoves. The server measures charge, enforces recovery and a 64-piece flying/debris cap, and checks the physical source is within 4.5 metres and visible through architecture. A rejected release spends no piece; this is not a guaranteed swept muzzle-clearance test. The HUD names the next piece and remaining count.

Physical heavy is independent of charge: a piece is heavy at mass >= 5 kg or authored longest extent >= 0.85 m. A charged small piece remains reflectable; an uncharged heavy piece remains heavy. Throws create full-size compound `RigidBody3D` components at the exact source position/orientation, with inherited point velocity (including the source's angular contribution) plus launch velocity and authored launch spin. They use gravity, CCD, contact reporting, rotation, impact bounce, and a 25-second lifetime, not manually advanced box-sweep projectiles. Sleep or at least 0.5 seconds below 2 m/s disarms them; waking does not automatically rearm them.

Only the recipe's `rocket` piece, currently the extinguisher tank, gains powered flight and a one-time impact burst at charge >= 0.8 (0.72 seconds held). Thrust applies below 24 m/s. The burst affects other actors within 3.5 metres with line-of-sight checks and damage falling from 28 toward zero at the edge; it excludes that contact's direct victim. Other components arc under gravity without a burst. Direct hits deduplicate by actor ID across all limbs for each arming; reflection changes ownership and resets that hit history. Ordinary physical collisions do not imply health damage: armed projectile contacts/bursts and explicit shoves drive authoritative combat damage.

### Counter And Shove

Counter opens a 0.24-second facing-dependent window with a 1.1-second cooldown. Countering a physically light component changes ownership and redirects it along the defender's aim; countering a physically heavy component instead reduces damage to 30% and knockback to 35%. Charge does not select the counter outcome. Both count as successful counters. Shove has a 0.65-second recovery and deals 18 damage to eligible opponents within 2.1 metres in front, subject to line of sight.

## Pickups And Drops

`E` grabs an available, unheld pickup within 3.4 metres of a reachable point, with server distance and architecture/furniture line-of-sight checks. The actual same world body remains collidable and full-size while held: a spring capped at 2400 N and angular PD torque capped at 650 Nm drive it toward the grip. There is no fake scaled held-object substitute. Holder-limb collision exceptions apply to the assembly and articulated children and are removed on release. The grip can be lost when the object gets caught too far away.

Dropping releases the body in place with its pose, motion, and remaining components intact; there is no floor-placement transaction. A validated swap releases the old body and holds the target. `E` can also recover an unarmed projectile within 3.4 metres with architecture line of sight, converting it to a one-component physical pickup at the same geometry pose with linear/angular velocity retained. Launch collision exceptions cover the thrower's limbs and remaining assembly, and expire after both 0.3 seconds and sufficient separation.

All 277 originals begin under live gravity and can sleep, plus one runtime physical starter chair per actor when capacity permits. Pickups have compound shapes and authored mass distribution/materials, with assembly mass capped at 80 kg. Constructed articulation is one child per eligible assembly: limited hinges for toilet `seat_lid`, copier `scanner_lid`, and fridge/cabinet `door_0`; a 0-0.20-metre `SliderJoint3D` for desk `drawer_0` with rotation locked; and a free vertical-axis hinge swivel for chair `base`. Other doors/drawers remain compound root geometry, not independently jointed parts. Removing support wakes linked contents to fall physically, rather than teleporting them to a lower support.

The 32-runtime-pickup budget includes held starters and recovered pieces, not just dropped items. Unheld runtime pickups expire once sleeping and past a 60-second deadline; release refreshes that deadline. Capacity reclamation can remove an unheld sleeper at least five metres from every actor. A full budget can block debris recovery or a new starter, not an ordinary in-place drop. Explicit `dynamic_drop` state separates runtime pickups from originals in `drops` and `supplies` snapshots.

Empty originals become unavailable and schedule a return after eighteen seconds. Restoration checks the full home collision footprint; an occupied home retries after two seconds. The global restock starts after forty-two seconds of regulation, then every forty-five seconds, with a five-second warning. It skips available/held assemblies: it neither duplicates active originals nor repairs partial furniture. Round reset explicitly restores original home assemblies and clears runtime pickups/debris. Armed projectile impacts can detach authored furniture components as disarmed debris within the 64-piece budget; this is not arbitrary fracture. Permanent architecture and installed cover remain fixed.

## Arena And Bots

The procedural office has two floors separated by 3.6 metres, two staircase routes, eight spawn points, and 277 authored pickups spanning all 23 catalog kinds. Furnishings include 24 desks, 25 monitors and 25 keyboards, 13 tables, four copiers, and two server racks. Eight department offices, central workstations, four conference rooms, break/idea rooms, reception, and the upper lounge have distinct furniture and presentation details: charts, posters, acoustic ceiling strips, sockets, appliances, and seating.

Both restroom areas are furnished rooms: six toilets total, four restroom sinks plus two break-room sinks, pickupable dispensers/bins, tiled floors and wall bands, numbered stalls, installed paper outlets, and framed mirror art. Mirrors are decorative geometry, not live reflections. Cream, petrol, mint, and orange geometry and paper-like UI form the presentation, with Forward+ SSAO and batched contact-shadow art. Loose desks and fixtures remain physical when collected; the shell, floors, stairs, installed counters, partitions, and decoration remain fixed.

`office_arena.gd` builds a clearance-tested AStar3D navigation graph around authored furnishing envelopes. Bots select enemies, route between floors, seek objects when empty, aim with error using the next component's speed, throw quick/charged pieces, counter threats, shove, and recover from stuck navigation. Each bot randomizes its skill between 0.55 and 0.85. The UI selects bot count only, not difficulty.

Solo and listen hosting start with one human plus 1-7 requested bots. Dedicated hosting starts immediately with 1-7 bots and no local player. Humans occupy empty slots and replace a bot at capacity, up to eight humans. On disconnect, missing requested bots can return if there is room. This is requested-bot replenishment, not a guarantee of eight actors at all times.

## Authority And Network

ENet direct-IP sessions use UDP 7777 by default. Listen hosting reserves one local slot and accepts seven remotes; dedicated hosting accepts eight. Registration checks remake protocol **6** and times out unregistered connections after twelve seconds. A reliable initial baseline includes actor rigs, held-body IDs, component inventories, projectiles, killstreak state, active plane poses, and original/runtime furniture state. Host departure returns clients to the lobby rather than migrating authority.

The server owns all rigid-body simulation, bot decisions, charge timing, holds, contacts, damage, scoring, respawns, phases, and restocks. Clients submit bounded movement/aim commands at approximately 30 Hz and reliable action requests. Full world snapshots target 20 Hz, DEFLATE-compressed with a 262144-byte decoded budget and at most 64 fragments of 960 bytes each on unreliable channel 3. Oversized frames are rejected; frame ordering and stale incomplete-frame cleanup bound assembly.

Clients are frozen physics replicas: they interpolate body transforms including orientation and copy authoritative linear/angular velocity and sleep state, including articulated furniture children. Initial baselines, new bodies, respawns, and resets can snap. Local aim responds immediately, but even local movement waits for server rig state. There is **no client movement/input prediction, replay, rollback, or lag compensation**. Removing prediction is an explicit responsiveness regression/latency tradeoff for single-authority rigid-body simulation, not a claim of equivalent predicted movement.

Each compressed frame must arrive in full before any of it applies. Fragments are not independently useful entity updates; a lost fragment discards that frame, though later complete frames can proceed. Full-world bandwidth and loss amplification still need realistic WAN latency/jitter/loss tests. Jolt contacts drive projectile hit delivery, with catalog combat values rather than impact-energy health damage. Do not infer the legacy snapshot/clock system from shared dependencies.

## Architecture

```text
project.godot                    Default remake scene; Forward+; Jolt
remake/
  Rumble.tscn                   Current entry scene
  rumble_game.gd                Sessions, authority, rules, replication, orchestration
  office_arena.gd               Procedural arena, supplies/spawns, navigation
  rumble_actor.gd               Movement, actor presentation, held weapon, feedback
  active_ragdoll.gd             Eleven rigid limbs, limited joints, force/PD motors
  rumble_bot.gd                 Bot decisions and navigation/combat behavior
  weapon_catalog.gd            23 component recipes, models, per-piece stats/bounds
  rumble_pickup.gd              Compound rigid furniture, joints, spring holds, state
  rumble_projectile.gd          CCD rigid pieces, contact delivery, disarming, debris
  rumble_paper_plane.gd         Pilotable paper airplane, camera, grenade timer
  rumble_effects.gd             Cosmetic combat effects
  rumble_ui.gd                  Lobby, HUD, circular minimap, ability bar, standings, recap
scripts/ui/session_menu.gd      Shared local menu, settings, rebinding
scripts/audio/game_audio.gd     Shared audio playback
tests/remake_*.gd               Gameplay, network, drops, endurance, capture checks
tests/component_*.gd            Catalog, projectile, arena, integration, capture checks
tests/minimap_geometry.gd       Circular minimap layout and ping checks
tests/killstreaks.gd            Server-authoritative streak award checks
tests/bot_components.gd         Component-aware bot combat checks
tests/room_capture.gd           Furnished-room rendered captures
tools/run_physics_tests.py      Primary nine-suite physical-contract runner
tools/run_remake_tests.py       Historical retired-kinematic-contract runner
tools/run_remake_dedicated.py   Dedicated multi-client runner
Main.tscn, main.gd, player.gd   Retained legacy entry/controller/player
scenes/, scripts/              Retained legacy content and shared dependencies
```

The remake is a new entry/controller stack, not a removal of the previous game. Run `res://Main.tscn` explicitly for legacy play; plain project launch now starts Office Rumble.

## Scope And Validation

There are no accounts, matchmaking, relay/NAT traversal, replay, persistent progression, fully destructible shell/cover, or bot-difficulty UI. Legacy policies, disasters, and reusable corpse ammunition are not current features. Live office furniture and active ragdolls are implemented, not proof of finished feel or release readiness.

Use [README.md](README.md) for commands. `tools/run_physics_tests.py` covers catalog, actor, furniture, rigid projectiles, integration, navigation, replication, minimap geometry, and killstreaks in nine isolated suites. The updated dedicated runner supports `--clients 8` with the new physical state. Older kinematic suites remain historical, not primary acceptance checks. Isolated joint-stress samples and finite local ENet scenarios are not commercial benchmarks or eight-human/WAN validation; no pass result is asserted here.

Known risks include active-ragdoll balance and stair/contact tuning, heavy holds and joint stress, fast rotating or thin-body CCD/contact reporting, query edge cases, and bandwidth/loss behavior of all-or-nothing snapshots. Manual checks remain necessary for server-delayed movement feel, controller mappings, audio, accessibility, visual readability, and complete human matches.
