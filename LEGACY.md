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

### Dedicated Server

A headless dedicated server has no local player and accepts up to eight remote players. It waits in the lobby until the first player registers, disconnects connections that do not register within ten seconds, then starts the match and continues cycling rounds even if the server later becomes empty.

```bash
godot --headless --path . -- --dedicated-server --bind=0.0.0.0 --port=7777
```

Allow the selected UDP port through the host firewall and any upstream router. Use `--bind=127.0.0.1` only when clients connect through a local proxy or tunnel. Clients can use a non-default port with:

```bash
godot --path . -- --join=203.0.113.10 --port=7780
```

For systemd, set `WorkingDirectory` to the project directory and use the dedicated command as `ExecStart`. A minimal service section is:

```ini
[Service]
WorkingDirectory=/srv/dark-soles
ExecStart=/usr/bin/godot --headless --path /srv/dark-soles -- --dedicated-server --bind=0.0.0.0 --port=7777
Restart=on-failure
KillSignal=SIGTERM
```

Standard output includes readiness, registration, disconnect, and match-start messages for service or container logs.

## Controls

- `WASD`: move
- `Shift`: sprint
- `Space`: jump
- `E`: grab/drop
- Hold/release left mouse: charge and fire; hold past 100% for unstable overcharge
- Right mouse: deflect moving debris under the crosshair
- `Esc`: release mouse capture

Pickupable objects under the crosshair receive a local amber glow and identify themselves in the grab prompt. Fluorescent ceiling fixtures can be ripped down and used as three-piece weapons: two glowing tubes followed by the metal housing. Removing or knocking one loose turns off its room light until the next round.

Each round rolls a synchronized workplace policy modifier and the hostility meter accelerates server-driven disasters. Earthquakes, blackouts, sprinklers, low gravity, and airborne downsizing alter the office during play. Hard impacts can also turn electronics, microwaves, copiers, water coolers, chairs, and fire extinguishers into chain-reaction hazards.

Eliminated players leave their pickupable body at the authoritative death location. Bodies retain only a small capped impact kick so they remain close enough to recover and use as weapons.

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
timeout 10s godot --headless --path . -- --smoke-chaos
```

Run the online gameplay regressions with a host and client process. This covers peer-authoritative jumping, join-in-progress state, held previews, pickup/fire/drop, repeat pickup, damage feedback, corpse weapons, rigid timelines, clock synchronization, and automatic round reset:

```bash
godot --headless --path . -- --host-network-smoke
godot --headless --path . -- --join-network-smoke=127.0.0.1
```

Run the dedicated lifecycle and pickup-highlight regression pair. These processes use UDP `7779`; stop them after both success messages appear:

```bash
godot --headless --path . -- --dedicated-network-smoke
godot --headless --path . -- --join-dedicated-network-smoke=127.0.0.1
```
