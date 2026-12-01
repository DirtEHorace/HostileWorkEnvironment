extends RefCounted
## Local authority for physics tests and staged captures. Never binds a port.

static func stage(game: Node) -> void:
	game.phase = "waiting"
	game._add_human(1, "Test Employee")
	game._enter_match()
