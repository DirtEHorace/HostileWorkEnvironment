# Hostile Work Environment

A Godot 4.6 first-person office destruction game where every prop becomes a ranged weapon whose component parts act as ammunition. Fire chairs, desks, bathroom fixtures, electronics, and other office equipment piece by piece in an eight-player timed free-for-all across two fully enclosed office floors.

Eliminated players leave persistent six-part bodies that can also be picked up and fired piece by piece. Body parts use the same reusable projectile and damage system as office debris and include visible gore effects.

See [GAME.md](GAME.md) for the full game concept and technical architecture.

## Run

Open the repository in Godot 4.6 and run `Main.tscn`, or use:

```bash
godot --path .
```

The main menu supports hosting and joining by direct IP. Hosting immediately starts a real ENet listen-server match, even before another player joins. The host must allow UDP port `7777` through the local firewall/router.

Useful development launch options:

```bash
godot --path . -- --host
godot --path . -- --join=127.0.0.1
```

## Controls

- `WASD`: move
- `Shift`: sprint
- `Space`: jump
- `E`: grab/drop
- Hold/release left mouse: charge and fire the next component
- `Esc`: release mouse capture

## Validation

Parse and import the project without opening the editor UI:

```bash
godot --headless --editor --path . --quit
```

Run the static map and audio checks:

```bash
timeout 10s godot --headless --path . -- --smoke-spawns
timeout 10s godot --headless --path . -- --smoke-map-layout
timeout 10s godot --headless --path . -- --smoke-audio
```

Run the online gameplay regressions with a host and client process. This covers peer-authoritative jumping, join-in-progress state, held previews, pickup/fire/drop, repeat pickup, damage feedback, corpse weapons, rigid timelines, clock synchronization, and automatic round reset:

```bash
godot --headless --path . -- --host-network-smoke
godot --headless --path . -- --join-network-smoke=127.0.0.1
```
