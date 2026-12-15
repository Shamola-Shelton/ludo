class_name WeeklyHeist
extends RefCounted

## One changed rule per week, the same for everybody. The list is data/weekly_heists.json and
## the week number picks the entry, so no server is needed.

static var _heists: Array = []


static func all() -> Array:
	if _heists.is_empty():
		_heists = (JSON.parse_string(FileAccess.get_file_as_string("res://data/weekly_heists.json")) as Dictionary)["heists"]
	return _heists


## Weeks since Monday 5 January 1970 (UTC).
static func week_number(unix_time: float = -1.0) -> int:
	var t := Time.get_unix_time_from_system() if unix_time < 0.0 else unix_time
	return int(floorf((t / 86400.0 - 4.0) / 7.0))


static func current() -> Dictionary:
	return all()[week_number() % all().size()]


static func days_left() -> int:
	var day := int(floorf(Time.get_unix_time_from_system() / 86400.0)) - 4
	return 7 - posmod(day, 7)
