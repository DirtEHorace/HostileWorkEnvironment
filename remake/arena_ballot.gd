extends RefCounted

const MAPS := {"office": "Hostile HQ", "annex": "The Atrium"}
const SPECIAL := {"stay": "Stay Here", "random": "Random"}


static func tally(votes: Dictionary) -> Dictionary:
	var counts := {}
	for option in MAPS.keys() + SPECIAL.keys():
		counts[option] = 0
	for option in votes.values():
		if counts.has(option):
			counts[option] += 1
	return counts


static func decide(votes: Dictionary, current: String) -> String:
	var counts := tally(votes)
	var leaders: Array[String] = []
	var high := 0
	for option: String in counts:
		var count: int = counts[option]
		if count > high:
			leaders.clear()
			high = count
		if count > 0 and count == high:
			leaders.append(option)
	var winner: String = "random" if leaders.is_empty() else leaders.pick_random()
	if winner == "stay":
		return current
	if winner == "random":
		return MAPS.keys().pick_random()
	return winner
