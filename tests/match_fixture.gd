extends RefCounted
## Local authority for physics tests and staged captures. Never binds a port.

static func stage(game: Node) -> void:
	game._add_human(1, "Test Employee")
	game._begin_round()
	game._enter_match()
