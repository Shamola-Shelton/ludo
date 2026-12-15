class_name Wallet
extends RefCounted

## The numbers of the coin economy (data/shop.json). The server reads the same file.

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = JSON.parse_string(FileAccess.get_file_as_string("res://data/shop.json"))
	return _data


## Coins a day that this phone can earn by itself. Prizes, gifts and bought coins don't count.
static func earn_limit(premium: bool) -> int:
	return int(data()["earn_per_day"]) * (2 if premium else 1)


## The only table that is open. docs/SHOP.md says when to open the others.
static func table() -> Dictionary:
	return data()["tables"]["alley"]


static func entry() -> int:
	return int(table()["entry"])


static func prizes(size: int) -> Array:
	return table()["prizes"][str(size)]


static func utc_day() -> int:
	return int(Time.get_unix_time_from_system() / 86400.0)
