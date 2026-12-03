class_name Loadouts
extends RefCounted
## Office Supply upgrades replace a kind's default throw for one round.

const Catalog = preload("res://remake/weapon_catalog.gd")

## Kinds with an alt ability. Anything else only has its default throw.
const ALTS := {
	"chair": {"name": "Hot Seat", "summary": "Deals 30% less throw damage. A hit pins the target in a chair for half a second."},
	"monitor": {"name": "Mini Computers", "summary": "Each part deploys a walking CRT bot that hunts enemies."},
	"desk": {"name": "Riot Shield", "summary": "Carried upright as a shield. Blocks hits from the front; each block knocks off a piece."},
	"table": {"name": "Riot Shield", "summary": "Carried upright as a shield. Blocks hits from the front; each block knocks off a piece."},
}
const DEFAULT_NAME := "Throw"
const DESK_CREDITS := 2
const SEAT_SECONDS := 0.5
const HOT_SEAT_DAMAGE_SCALE := 0.70
## Riot Shield: tables and desks carried upright. Front-facing hits within this cone
## are blocked, each block knocks off one piece, and walking is slowed.
const SHIELD_KINDS := ["desk", "table"]
const SHIELD_FACING := 0.25
const SHIELD_MOVE_SCALE := 0.7
## NPC employees roll these alts on spawn; the shield needs blocking AI they lack.
const NPC_ALTS := ["chair", "monitor"]


## Kinds shown in the locker, in catalog order: only those with an alt to pick.
static func locker_kinds() -> PackedStringArray:
	var result := PackedStringArray()
	for kind: String in Catalog.KINDS:
		if kind not in Catalog.OBJECTIVE_ITEMS and ALTS.has(kind):
			result.append(kind)
	return result


static func has_alt(kind: String) -> bool:
	return ALTS.has(kind)


static func alt_name(kind: String) -> String:
	return str(ALTS[kind].name) if ALTS.has(kind) else ""


static func summary(kind: String) -> String:
	return str(ALTS[kind].summary) if ALTS.has(kind) else ""


## Keeps only known alt kinds, once each, so client payloads cannot grow state.
static func sanitize(kinds: Variant) -> PackedStringArray:
	var result := PackedStringArray()
	if not (kinds is PackedStringArray or kinds is Array):
		return result
	for kind: Variant in kinds:
		if kind is String and ALTS.has(kind) and kind not in result:
			result.append(kind)
	return result


static func random_npc() -> PackedStringArray:
	var result := PackedStringArray()
	for kind: String in NPC_ALTS:
		if randf() < 0.5:
			result.append(kind)
	return result
