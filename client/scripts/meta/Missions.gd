class_name Missions
extends RefCounted

## Three missions a day, chosen from the date, so everyone gets the same ones offline.
## `stat` names an entry of the match stats that MatchScene collects.

const POOL := [
	{"id": "bank", "text": "Bank %d coins", "stat": "banked", "goal": 150, "reward": 80},
	{"id": "catch", "text": "Catch %d rivals", "stat": "captures", "goal": 4, "reward": 90},
	{"id": "win", "text": "Win %d match", "stat": "won", "goal": 1, "reward": 100},
	{"id": "crown", "text": "Bank the crown %d time", "stat": "crowns", "goal": 1, "reward": 120},
	{"id": "gadget", "text": "Use %d gadgets", "stat": "gadgets", "goal": 3, "reward": 70},
	{"id": "grab", "text": "Pick up %d pieces of loot", "stat": "pickups", "goal": 10, "reward": 70},
	{"id": "play", "text": "Finish %d matches", "stat": "played", "goal": 3, "reward": 80},
]


static func today() -> int:
	var d := Time.get_date_dict_from_system()
	return int(Time.get_unix_time_from_datetime_dict({"year": d.year, "month": d.month, "day": d.day}) / 86400.0)


static func for_day(day: int) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = day * 7919
	var left := POOL.duplicate()
	var out: Array[Dictionary] = []
	for _i in range(3):
		out.append(left.pop_at(rng.randi_range(0, left.size() - 1)))
	return out
