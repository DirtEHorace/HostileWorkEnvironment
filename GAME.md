# Office Rumble: Implemented Game Spec

This document describes the current `res://remake/Rumble.tscn` implementation, not a production wishlist. The project targets Godot 4.7.1 with Forward+ and Jolt. See [README.md](README.md) for launch commands, controls, settings, and validation; [LEGACY_GAME.md](LEGACY_GAME.md) preserves the earlier game's design.

## Core Loop

1. Spawn with 100 health and a five-component Executive Chair.
2. Walk, sprint, and jump around the two-floor office.
3. Grab a highlighted physical furnishing or recover disarmed debris with `E`.
4. Left-click to throw the next visible component immediately, or hold right mouse and release to boost that same piece, reaching maximum charge at 0.5 seconds.
5. Shove at close range, then score KOs and rearm.
6. Respawn after a KO, review the standings, and continue into the next round automatically.

The 33 catalog kinds are authored component assemblies. Each successful throw removes exactly the next component in recipe order from the physical assembly. A component may contain several meshes, such as a chair arm plus its support. Remaining component IDs, not an independent ammo counter, define inventory, geometry, collision, and replicated state. The actor/pickup `ammo` name is a getter-only alias for `remaining_parts.size()`. Ordinary fired pieces remain physical debris and can be recovered once disarmed.

The **Groundskeeping Chainsaw** lies on the path by the fountain outside the lobby. Pick it up and hold attack to saw an employee at close range, or aim at one of the four trunks on the west lawn to fell it. Grab the fallen **Branch Manager** and throw the whole tree as a heavy weapon. Cut trees leave stumps until the next round.

Beside the saw is a **Leaf Blower: Forced Relocation**. Each round’s blower has three gusts, shared by everyone who picks it up. A miss still uses one. Hold attack to launch exposed opponents, loose furniture, and detached parts in a cone up to 9 metres away. Light objects fly faster than heavy furniture. The air itself does no damage: blow someone into a wall, or send a chair or loose drawer into them. Moving objects can hit opponents beyond the wind’s reach, and the blower operator gets the KO. [View both grounds tools](docs/office-art/grounds-tools.jpg).

One **RPG (Rapid Performance Grader)** appears at a random indoor arena spawn each round. Pick it up normally and tap attack to deliver its single Urgent Memo: a smoke-trailing rocket that crosses 12 metres in a quarter second. The handheld shot flies straight for the first 10 metres, then veers slightly. The gunship fires at the same speed and flies its shots straight. On impact the rocket scatters loose furniture and deals 110 splash damage to every exposed opponent within 2 metres. Damage and knockback fall off smoothly to zero at 8 metres. Walls block the blast. A lethal rocket blast scatters the employee’s eleven body pieces and sprays blood across nearby surfaces. The pieces reassemble at respawn. The next attack throws the empty **Issue Resolved** tube.

## Physical Players

`RumbleActor` is a `Node3D`, not a `CharacterBody3D` controller. Its always-physical rig has eleven `RigidBody3D` limbs connected by ten limited `ConeTwistJoint3D` joints. Ground-support springs, inertia-scaled angular PD torque, and a force-driven walking motor balance and move it; jumps apply impulses. Limbs exclude each other from collision but collide with the office, furniture, projectiles, and other actors. Art follows those bodies.

KO sets `motor_enabled = false`; the same collidable bodies fall for three seconds, then reset with motors enabled. There is no separately spawned corpse or corpse weapon.

## Match Rules

Empty-handed employees can hold Interact while aiming at another employee within 1.5 metres to grapple. A spring pulls the grabbing forearm toward the defender’s chest. Attack delivers a 10-damage punch every 0.4 seconds while held. Release Interact to let go; defenders can hold Break free for one second to escape. Bots automatically struggle. Both players’ grapple roles and physical limb poses replicate from the server.

| Rule | Implemented Value |
| --- | --- |
| Mode | Timed free-for-all, up to 12 humans/bots combined |
| Morning Brief | 45 seconds seated at assigned cubicle computers, with a physical countdown clock |
| Regulation | 240 seconds starting when employees stand up beside their chairs |
| Score | 1 point per KO; deaths tracked separately |
| Overtime | Up to 30 seconds when the top score is tied and positive |
| Overtime finish | After a KO produces an outright lead, or time expires |
| Draw | Top scores still tied at final expiry; a 0-0 regulation tie skips overtime |
| Recap | 12 seconds, then automatic reset and setup |
| Health | 100 |
| Respawn delay | 3 seconds; same rig, motors disabled during KO |
| Protection | 2 seconds on spawn/respawn; 6 seconds from round reset |

Firing or shoving ends the actor's protection. Damage does not hurt its current attacker. Spawns use capsule clearance and prefer separation from living opponents, penalizing nearby exposed positions. Round reset clears projectiles, drops, scores, deaths, cooldowns, and pending supply returns, then restores supplies, health, and chair loadouts.

Live standings and recap show names, scores, and deaths. The recap includes the employee award and Leave/Settings controls. The next round starts automatically. Display ordering uses score, then fewer deaths and name, but tied top scores still count as a draw, not a death-count tiebreak victory.

## Killstreaks And Minimap

Kills are counted per actor, are awarded only through authoritative damage, and reset when that actor is KO'd. Rewards are banked at exactly 3, 6, 9, and 12 kills; later KOs do not re-grant them. A banked reward lights its icon in the bottom-right ability bar and waits for activation. The server replicates the ordered bank, active reward state, and active plane poses in snapshots. Bots can earn streaks but do not spend them.

| Kills | Reward | Details |
| --- | --- | --- |
| 3 | Paperwork Airstrike | `F` launches a controllable paper airplane carrying one grenade. It detonates on impact, after 20 seconds, or when triggered early with `F` or left mouse. A direct hit deals 100 damage; splash falls linearly from 100 at the blast center to zero at 5 m, requires line of sight, and excludes its owner. No announcement. |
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

Every successful throw consumes exactly one next component. Charge is continuous: `clamp(held_seconds / 0.5, 0, 1)` scales damage from 1.0 to 1.5 times base, speed from 1.0 to 1.45, and knockback from 1.0 to 1.4. Holding longer adds no power or extra consumption. Quick throws fire once per press without waiting for recovery. Charged throws use the piece’s catalog recovery; a right press in the last 100 ms begins building power when recovery ends. The server measures charge, enforces recovery and a 64-piece flying/debris cap, and checks the physical source is within 4.5 metres and visible through architecture. A rejected release spends no piece; this is not a guaranteed swept muzzle-clearance test. The HUD names the next piece and remaining count.

Physical heavy is independent of charge: a piece is heavy at mass >= 5 kg or authored longest extent >= 0.85 m. A charged small piece remains light; an uncharged heavy piece remains heavy. Throws create full-size compound `RigidBody3D` components at the exact source position/orientation, with inherited point velocity (including the source's angular contribution) plus launch velocity and authored launch spin. They use gravity, CCD, contact reporting, rotation, impact bounce, and a 25-second lifetime, not manually advanced box-sweep projectiles. Sleep or at least 0.5 seconds below 2 m/s disarms them; waking does not automatically rearm them.

Unlike the RPG, the extinguisher tank needs charge >= 0.8 (0.4 seconds held) for powered flight and a one-time impact burst. Thrust applies below 24 m/s. The burst affects other actors within 3.5 metres with line-of-sight checks and damage falling from 28 toward zero at the edge; it excludes that contact's direct victim. Ordinary thrown components arc under gravity without a burst. Direct hits deduplicate by actor ID across all limbs for each arming. Ordinary physical collisions do not imply health damage: armed projectile contacts/bursts and explicit shoves drive authoritative combat damage.

### Workstations And Alt Abilities

During setup players can look around while seated and hold Jump to peek over the divider. Interact picks up a pen, stapler, keyboard, striped straw, smoke grenade, or explosive grenade from your desk. Each desk gets a random straw color. With the straw equipped, Attack shoots harmless spitballs and Interact puts the straw back. Spitballs stick to what they hit for five seconds or until setup ends. Other players see you hold the straw to your mouth as you look around. The straw disappears at the buzzer. Each grenade restocks five seconds after it goes off during setup. Ready grenades carry over as pickups when combat starts and become single-use until the next round; grenades still on cooldown at the buzzer do not carry over.

Smoke grenades fill the workstation room for five seconds. Explosive grenades cover both office floors with smoke and visible flames for five seconds, temporarily destroy the nearest eligible workstation desk within 2.4 metres, and scatter its supplies. The desk and supplies return after five seconds, waiting for a clear desk footprint if combat has started. These grenade effects do not damage employees.

Face the CRT and press Interact to use its screen; Esc or controller B returns to looking around. **Slacquer** opens to a shared `#general` channel with timestamped messages, including history for arrivals partway through setup. Messages reset each round. **Powerups** sells one-round upgrades for chairs, monitors, desks and tables. Everyone starts with two company credits; each upgrade costs one and can be refunded until regulation. Unpurchased items use their default throw.

**Personnel File** offers **Dress Code** and **Desk Décor** during Morning Brief. Players can also edit their outfit from **Appearance** on the main menu. The game saves cosmetic selections locally and shows them to other players. All prototype choices are available; cosmetics do not change collision, damage, or pickup positions.

**Map Vote** shows live counts for the other arena, **Stay Here** (another round on this arena), and **Random**. Select a tile to vote, select a different tile to switch, or select the same tile again to retract. With no votes, the server chooses a random map; ties are resolved randomly among the leading choices. The winner takes effect at the next Morning Brief. Protocol 31 requires matching client and server builds.

**The Atrium** is an 8–12-player arena with a furnished, glass-roofed lobby surrounded by cube farms, executive offices, meeting rooms, and a boardroom. Two L-shaped mezzanines overlook it from opposite corners. Each has a straight staircase at both ends, tucked against the office walls. Jump over the continuous half-walls to drop into the lobby. Walls are fixed; loose office equipment still breaks into throwable parts. Roof objectives are specific to Hostile HQ.

### Office food

Press Interact to pick up food, then `F` to eat it or Attack to throw it. Healing caps at 100 HP. Respawn timers start when a serving is picked up; thrown food expires on its own timer starting at release.

| Food | Location | When eaten | Respawn | Throw damage | Throw lifetime |
| --- | --- | --- | --- | --- | --- |
| Sandwich | Reception counter | +75 HP | 45 s | 10 | 10 s |
| Apple | Varying positions on office desks | +20 HP | 20 s | 20 | 30 s |
| Rotten banana | Ground-floor bathroom | −20 HP over 5 s, with a green health bar | 15 s | 10 | 15 s |

| Item | Alt | Effect |
| --- | --- | --- |
| Chair | Hot Seat | Deals 30% less throw damage. A damaging chair hit pins the target in a conjured chair for half a second: no walking or jumping, aiming still works |
| Monitor | Mini Computers | Each part deploys a CRT bot (below) instead of a projectile |
| Table, Desk | Riot Shield | Carried upright as a shield the whole time it is held; attack does nothing and it is never thrown. Hits, shoves, and CRT-bot punches from the front are blocked, and each block knocks off one piece, so a table blocks 2 hits and a desk 5 before it breaks. Hits from behind get through. Walking is slowed to 70% and sprint is off. Place Shield (R, or right-stick click on a controller) leaves it standing exactly where it was held, as cover; a placed shield stays put, loses a piece per hit, and anyone can pick it back up. Respawning removes your placed shields and CRT bots |

Every other item currently has only its default throw.

### CRT Bots

The monitor's Mini Computers alt: each throw consumes its next component as usual but deploys a small walking CRT bot (`remake/rumble_minion.gd`), not a projectile. The bot is the monitor's screen, bezel, and tube on little legs and arms. It hops out along the aim, then follows the arena graph to the nearest enemy, which can be an employee or another employee's CRT bot. In range it punches for 7 damage every 0.85 seconds, and those KOs score for its owner. It never targets its owner or protected employees. It takes two hits to remove: an armed piece, a shove, or a rival CRT bot's punch each count as one. After the first hit it walks tilted with a flickering screen. NPC employees aim true at CRT bots, but only 50% of their throws and shoves land on them (`NPC_MINION_HIT_CHANCE`); human hits always land. Bots last 30 seconds, at most 6 exist at once across all employees (a monitor throw beyond the cap fires normally), and they are cleared on round end/reset or when their owner leaves. NPC employees pick CRT bots as targets by the same nearest-enemy rule. They replicate as server-owned `minions` in snapshots (protocol 18), use collision layer 32, and `tests/crt_bots.gd` covers the behavior.

### Punch and Shove

Empty-handed Attack punches for 10 damage when the fully extended arm overlaps an opponent’s hitbox. Tap or hold Attack for consecutive swings without a pause between swings. Each swing can hit one opponent.

Shove has a 0.65-second recovery and deals 18 damage to eligible opponents within 2.1 metres in front, subject to line of sight.

## Pickups And Drops

A shared Segway starts beside the ground-floor reception counter each round. Aim at the handlebars and press Interact to board, steer with your usual movement controls, and press Interact again to park. Slow contact shoves another employee; a fast ram slows the rider, deals speed-based damage (up to 42), and credits any knockout to the rider. Separate before hitting the same employee again. Respawn protection still applies.

`E` grabs an available, unheld pickup within 3.4 metres of a reachable point, with server distance and architecture/furniture line-of-sight checks. The full-size assembly and its articulated parts follow the grip without collisions while held. Walls and other props cannot snag it or trigger a drop. The holder previews the grip locally; releasing the item restores normal collisions and free physics.

The held object rides low and to the right of the aim ray, with wide items turned end-on and tall items leaned forward, so the reticle stays clear. The right hand follows the visible grip as the object moves. Heavier assemblies slow the carrier (`clamp(1 - mass / 70, 0.45, 1)`) and anything at 25 kg or more cannot sprint. A charging throw raises the object into the lower-right view before it settles back.

Held objects also shield. Their bodies move to collision layer 64 with a projectiles-only mask, so they stop incoming pieces, rockets, bullets, and blast fragments without snagging the world. A blocked piece chips parts based on its mass relative to the held assembly; light debris is absorbed for free. Rifle rounds are stopped by anything at least 2 kg. A rocket destroys the blocking item, except a really large hold (35 kg or a 1.8-metre axis: cabinet, fridge, couch, server rack, felled tree) which is left at one part; the holder always takes penetration damage through the item. Explosions are similarly reduced by the carried mass.

Dropping releases the body in place with its pose, motion, and remaining components intact; there is no floor-placement transaction. A validated swap releases the old body and holds the target. `E` can also recover an unarmed projectile within 3.4 metres with architecture line of sight, converting it to a one-component physical pickup at the same geometry pose with linear/angular velocity retained. Launch collision exceptions cover the thrower's limbs and remaining assembly, and expire after both 0.3 seconds and sufficient separation.

Original office and grounds pickups begin under gravity except for wall and ceiling fixtures, which stay mounted until grabbed. Pickups have compound shapes and authored mass distribution/materials, with assembly mass capped at 80 kg. Constructed articulation is one child per eligible assembly: limited hinges for toilet `seat_lid`, copier `scanner_lid`, and fridge/cabinet `door_0`; a 0-0.20-metre `SliderJoint3D` for desk `drawer_0` with rotation locked; and a free vertical-axis hinge swivel for chair `base`. Other doors/drawers remain compound root geometry, not independently jointed parts. Removing support wakes linked contents to fall physically, rather than teleporting them to a lower support.

The 32-runtime-pickup budget includes held starters and recovered pieces, not just dropped items. Unheld runtime pickups expire once sleeping and past a 60-second deadline; release refreshes that deadline. Capacity reclamation can remove an unheld sleeper at least five metres from every actor. A full budget can block debris recovery or a new starter, not an ordinary in-place drop. Explicit `dynamic_drop` state separates runtime pickups from originals in `drops` and `supplies` snapshots.

Empty originals become unavailable and schedule a return after eighteen seconds. Restoration checks the full home collision footprint; an occupied home retries after two seconds. The global restock starts after forty-two seconds of regulation, then every forty-five seconds, with a five-second warning. It skips available/held assemblies: it neither duplicates active originals nor repairs partial furniture. Round reset explicitly restores original home assemblies and clears runtime pickups/debris. Armed projectile impacts can detach authored furniture components as disarmed debris within the 64-piece budget. Interior architecture and installed cover remain fixed.

## Arena And Bots

The procedural office has two floors separated by 3.6 metres, two interior staircase routes, and eight spawn points. There are 438 authored assemblies across the office and grounds. Each of the ten archive cases contains 32 individually selectable books. Grab a spine to remove that book; grab the frame to throw the loaded case as a single body.

Both restroom areas have throwable toilets, sinks, dispensers, bins, mirrors, stall doors and partitions. Mirrors do not render live reflections. Counters, cubicle dividers, shelves and light fixtures can also leave their original footprints; floors, stairs and the structural shell stay in place.

`office_arena.gd` builds a clearance-tested AStar3D navigation graph around authored furnishing envelopes. Bots select enemies, route between floors, seek objects when empty, aim with error using the next component's speed, throw quick/charged pieces, shove, and recover from stuck navigation. Each bot randomizes its skill between 0.55 and 0.85.

The dedicated server starts the desk countdown with the first registered human. Further joins and departures preserve the countdown or match while anyone remains. The last human leaving ends the round and returns the server to idle. Bots fill an occupied roster to five and yield slots as humans join. Players stage empty-handed. During regulation, new arrivals and respawns go to the main floor. After the recap all connected players return to their workstations.

### Roof Access

After 60 seconds of active play, a shared HUD announcement reveals the emissive white door and oversized matching key indoors. The door can surface on floors, ceilings, stairs, cubicle panels, interior hallways, or shell walls. It does not reuse the previous round's surface type, and the key does not reuse its previous location. Interacting takes an employee to a three-flight stairwell with a return door and roof landing. The office key blocks other pickups and can be thrown for 50 damage once per throw, then recovered. It drops on KO or disconnect; a lost key returns indoors.

The key unlocks the gunship for the round. Movement smoothly adjusts cruise speed and bank; Sprint + lateral input turns, and Jump / Descend changes altitude independently. Releasing input brakes into a level hover. Gentle landings allow dismounting, while a hard impact kills the pilot. The gunship fires the handheld RPG’s powered memo on a 3.2-second reload. Both launchers can remove individual 5 × 6 metre roof sections or facade panels, break furniture apart, and throw exposed loose objects. The openings last until round reset. Armed throws damage the 150-HP airframe. The glowing Cuck Chair spawns near a random tree when the first employee enters the door; its hit deals 99 damage to players or destroys the helicopter outright. Destroyed helicopters do not return until the next round. An airborne crash scatters a throwable rotor blade, landing skid, and cowling panel.

Players can jump off the roof to fight on bounded grounds and walk back into the building via the main entrance, reception lobby, and stairs. Bots can route between the office and grounds; the helicopter objective is player-operated.

## Authority And Network

ENet direct-IP sessions use UDP 7777 by default. All eight slots are available to remote players; the dedicated server has no player of its own. Registration checks protocol **18** and times out unregistered connections after twelve seconds. A reliable initial baseline includes actor rigs, held-body IDs, component inventories, projectiles, killstreak state, active plane poses, minions, original/runtime furniture, felled trees, Segway position and rider, roof access, gunship flight, and exterior breaches. A server disconnect returns clients to the lobby.

The server owns all rigid-body simulation, bot decisions, charge timing, holds, contacts, damage, scoring, respawns, phases, and restocks. Clients submit bounded movement/aim commands at approximately 30 Hz and reliable action requests. After the reliable join baseline, player and combat snapshots target 20 Hz on unreliable channel 3 (DEFLATE, 262144-byte decoded budget, up to 64 fragments of 960 bytes). Authored furniture travels in independent compressed batches; clients discard stale updates per item. Losing a furniture batch no longer delays player movement.

Clients are frozen physics replicas: they interpolate body transforms including orientation and copy authoritative linear/angular velocity and sleep state, including articulated furniture children. Initial baselines, new bodies, respawns, and resets can snap. Local aim responds immediately. The first-person camera previews up to 0.4 m of unobstructed horizontal movement and settles back to the replicated head when input stops. This affects only the view; the server still determines movement, collisions, and hits.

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
  weapon_catalog.gd            Component recipes, models, and per-piece stats/bounds
  roof_access.gd               Roof objectives, helicopter, missiles, and wreckage
  rumble_pickup.gd              Compound rigid furniture, joints, fixed grips, state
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
tools/run_physics_tests.py      Primary ten-suite physical-contract runner
tools/run_remake_tests.py       Historical retired-kinematic-contract runner
tools/run_remake_dedicated.py   Dedicated multi-client runner
Main.tscn, main.gd, player.gd   Retained legacy entry/controller/player
scenes/, scripts/              Retained legacy content and shared dependencies
```

The remake is a new entry/controller stack, not a removal of the previous game. Run `res://Main.tscn` explicitly for legacy play; plain project launch now starts Office Rumble.

## Scope And Validation

There are no accounts, matchmaking, relay/NAT traversal, replay, persistent progression, fully destructible shell/cover, or bot-difficulty UI. Legacy policies, disasters, and reusable corpse ammunition are not current features. Live office furniture and active ragdolls are implemented, not proof of finished feel or release readiness.

Use [README.md](README.md) for commands. `tools/run_physics_tests.py` covers catalog, actor, furniture, rigid projectiles, integration, navigation, replication, minimap geometry, killstreaks, and roof access in ten isolated suites. The dedicated runner supports `--clients 8` with the new physical state. Older kinematic suites remain historical, not primary acceptance checks. Isolated joint-stress samples and finite local ENet scenarios are not commercial benchmarks or eight-human/WAN validation; no pass result is asserted here.

Known risks include active-ragdoll balance and stair/contact tuning, heavy holds and joint stress, fast rotating or thin-body CCD/contact reporting, query edge cases, and bandwidth/loss behavior of all-or-nothing snapshots. Manual checks remain necessary for server-delayed movement feel, controller mappings, audio, accessibility, visual readability, and complete human matches.
