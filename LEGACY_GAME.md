# Hostile Work Environment

## High Concept

Hostile Work Environment is a fast, comedic first-person office brawler for up to eight players. The office itself is the arsenal: grab furniture and equipment, then fire its component parts as projectiles.

The tone is mundane corporate life colliding with exaggerated physical chaos. A chair is not one weapon; it is a seat, backrest, two arms, and four high-velocity chair legs waiting to happen.

## Core Loop

1. Sprint through the office looking for useful objects or vulnerable players.
2. Grab any highlighted physical office prop.
3. Charge and fire one of its component parts.
4. Keep holding the stripped assembly and fire its remaining parts as ammunition.
5. Reuse detached debris as another single-use projectile.
6. Use eliminated players' bodies as six-shot component weapons.
7. Score eliminations during a five-minute free-for-all match.
8. Respawn and continue until the timer expires.

## Controls

| Input | Action |
| --- | --- |
| `WASD` or arrow keys | Move |
| `Shift` | Sprint |
| `Space` | Jump |
| Mouse | Look |
| `E` | Grab or drop |
| Hold and release left mouse | Charge and fire the next component |
| Right mouse | Deflect moving debris under the crosshair |
| `Esc` | Release the mouse cursor |

Every intact prop has ammunition equal to its visible component count. Components fire in a consistent order defined by that prop. Pickupable objects under the local crosshair receive an amber emissive tint without changing their replicated state or source materials. The collisionless assembly is carried above the player's head and rotates to a clear full-size pose when overhead space is constrained. It remains there as parts disappear. A rotating bottom-right HUD preview shows its identity and remaining pieces. The final shot consumes the empty parent. Loose components can be picked up and thrown once more. Heavy parts fly more slowly but carry more impact energy.

Shots use an authoritative ray through the center crosshair. Because components originate at different points on a held object, each projectile converges from its server-approved clear spawn position toward the raycast target instead of traveling on a parallel offset path.

Eliminated players leave a persistent six-part body at their authoritative death position while the live player respawns. Bodies retain a small capped impact kick but cannot be relocated to a distant spawn by clearance fallback. Bodies use both legs, both arms, the head, and the torso as ammunition. Fired body parts belong to the current thrower for damage and elimination credit, regardless of whose body supplied them.

## Office Building

The current level is a fully enclosed two-story, 50 by 36 meter office designed for an eight-player match. Two staircases connect the floors so neither route becomes the only vertical choke point.

The first floor contains:

- Reception desk and waiting area
- Eight-workstation central cubicle farm
- Two conference rooms
- Four private offices
- Break room and kitchenette
- Large accessible restroom with four stalls, toilets, sink counter, mirrors, and dispensers
- Copy/supply room
- Server room

The second floor contains:

- A central hallway connecting both stair landings
- Four private offices
- An open-plan workstation area
- Two meeting rooms
- A lounge, copy area, and additional storage props

Eight spawn locations are split evenly between the floors. The inter-floor slab has dedicated stair openings, allowing players and projectiles to move between levels. A solid roof encloses the building.

Wide room entrances, looping hallways, and two independent stair routes reduce dead ends. Furniture provides temporary cover without allowing players to destroy the permanent outer shell, floors, stairs, or roof.

## Prop Families

Props are procedural low-poly assemblies built from individually named physical parts. Each part is one round of ammunition and visibly disappears from the held assembly when fired. Current families include chairs, desks, reception desks, conference tables, monitors, keyboards, staplers, cabinets, cubicle walls, couches, plants, lamps, water coolers, coffee machines, microwaves, fridges, copy machines, server racks, bins, whiteboards, toilets, sinks, stall doors, mirrors, dispensers, fire extinguishers, and fluorescent ceiling fixtures.

The 32 fluorescent fixtures are three-piece weapons made from two emissive glass tubes and a metal housing. Grabbing, stripping, or knocking a fixture loose permanently deenergizes its local light until the office resets for the next round. The four stairwell fill lights remain fixed to keep traversal readable.

`DestructibleProp` owns the component queue and ammunition behavior. `OfficeProp` defines each recipe and therefore its firing order. `ProjectilePiece` represents fired reusable debris. New prop families should normally be added as another `OfficeProp.Kind` recipe rather than as a separate interaction implementation.

## Multiplayer Model

Matches use Godot ENet over UDP port `7777`.

godot --headless --path . -- --dedicated-server --bind=0.0.0.0 --port=7777

- A player can host a listen server for up to seven remote players, or a headless dedicated server can host up to eight remote players without reserving a local roster slot.
- Dedicated servers wait for the first player registration before starting round one.
- The authoritative server validates player movement, prop distance, exclusive held-object ownership, component-fire/drop/throw requests, projectile contacts, damage, scores, eliminations, and respawns.
- Local movement is client-predicted and sent through bounded snapshots for responsiveness.
- Prop actions are reliable events performed in the same deterministic map on every peer.
- Only the server simulates gameplay rigid bodies. Ordered snapshot frames, midpoint clock synchronization, monotonic buffered playback, and per-body motion epochs prevent client replay across spawn, throw, sleep, and elimination transitions.

The direct-IP prototype has no matchmaking, NAT traversal, accounts, or reconnect support. Dedicated deployment uses the same deterministic map and RPC paths as listen hosting while suppressing local UI, input, preview rendering, and audio playback. Clients keep frozen collision proxies and render rigid bodies from a server-snapshot buffer. Join-in-progress peers receive consumed prop counts, detached debris, current body states, and held ownership before incremental snapshots begin.

## Match Rules

- Mode: timed free-for-all
- Duration: five minutes
- Players: one to eight
- Health: 100
- Score: one point per elimination
- Respawn: immediate at a distributed spawn point
- Jump height: 1.25 meters with coyote time and input buffering
- Results recap: 12 seconds with a ranked score leaderboard
- Next-round countdown: 5 seconds
- Round reset: full office, debris, corpse, player-health, and score restoration

## Chaos System

- Every round has a synchronized policy modifier: lightweight, heavyweight, bouncy, fragile, turbo, corpse cannon, or standard rules.
- A server-authoritative hostility meter rises with throws, impacts, damage, and eliminations. Higher hostility makes workplace disasters arrive faster.
- Disasters include earthquakes, blackouts, sprinkler failures, low gravity, and mandatory downsizing that launches office assets.
- The final minute increases throw force. The final ten seconds unfreeze and launch a large portion of the office.
- Monitors and server racks discharge electricity, microwaves explode, water coolers trigger sprinklers, copiers burst, chairs roll, and fire extinguishers become rockets after hard impacts.
- Moving debris can be caught with `E` or redirected with right mouse. Charging beyond 100% produces a much stronger throw and recoil.
- All gameplay-affecting event selection, prop reactions, impulses, and damage are decided by the server. Event state is included when a player joins an active match.

The server owns the match clock and periodically corrects every client. Only the server can end a round or start the next one. The results screen shows one uninterrupted 17-second next-match countdown: 12 seconds of leaderboard recap followed by the five-second reset countdown. All connected players remain in the session while the office is rebuilt, and the next match starts automatically at zero.

Every armed object moving at impact speed against an enemy causes at least the configured minimum damage. Resting objects disarm and cannot hurt players who run into or push them. Damage is applied once per victim per throw; picking up and throwing the same debris again resets that hit record. There is no post-spawn damage immunity.

Projectile damage uses mass, speed, and a per-piece multiplier. Thin metal parts and compact office equipment are intentionally more dangerous than soft cushions and plant leaves.

Players use a non-blocking damage hurtbox that is moderately wider than the movement capsule, making visible shoulders and limbs valid targets without affecting navigation. Confirmed hits produce a center hit marker for the attacker and a red screen flash, health-loss message, and directional camera kick for the victim.

## Player Bodies

Player bodies remain until the match ends unless all six parts are fired. They inherit the victim's color, movement, and death transform, then settle as server-synchronized rigid bodies. Severed attachment points and fired body parts expose dark red surfaces and produce a short blood-particle burst. Bodies and detached parts participate in normal pickup, collision, spawn-clearance, and projectile-damage rules.

## Architecture

- `Main.tscn` and `main.gd`: lobby, peer lifecycle, authoritative match state, spawning, replication events, and HUD
- `scenes/Player.tscn` and `player.gd`: first-person movement, interaction, component firing, charge throws, health, and remote interpolation
- `scenes/maps/OfficeMap.tscn`: map entry scene
- `scripts/maps/office_map.gd`: deterministic room construction and prop population
- `scripts/objects/destructible_prop.gd`: component ammunition and intact assembly behavior
- `scripts/objects/office_prop.gd`: office prop recipes
- `scripts/objects/projectile_piece.gd`: detached debris physics and impact damage
- `scripts/objects/player_corpse.gd`: persistent six-part body ammunition and gore effects
- `scripts/audio/game_audio.gd`: pooled spatial effects, UI feedback, movement audio, charge loops, and office ambience

## Visual Direction

The current art is intentionally procedural and low-poly: dark blue-gray office equipment, color-coded block player models, visible gore on severed body parts, warm-neutral fluorescent fixtures on both floors, muted corporate walls, and bright amber UI accents. The inter-floor ceiling and upper roof prevent the environment background from showing through normal playable spaces. Future authored assets should preserve clear silhouettes and readable detachable components rather than hiding gameplay seams.

## Next Production Steps

- Tune the material-specific audio mix, then add particles, decals, hit stop, and stronger camera shake.
- Add server-side lag compensation for high-latency projectile interactions.
- Add a synchronized scoreboard and richer end-of-match results screen.
- Add player model variation, animation, and clearer spawn protection feedback.
- Profile network and physics load with eight real remote players.
- Add matchmaking or relay/NAT traversal if internet play must work without port forwarding.
