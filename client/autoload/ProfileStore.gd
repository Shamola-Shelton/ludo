extends Node

## Player profile: level, results, missions, looks, coins and the online identity.
##
## The server keeps the real balance, because coins can be bought. `coins` and `owned` here are its
## last answer plus `ops`: what happened on this phone since then. NetClient.sync() sends those.
## So everything works offline, and the server only refuses what can't be true. docs/SHOP.md

signal changed

var path := "user://profile.cfg"   # tests point this elsewhere
const XP_PER_MATCH := 40
const XP_PER_WIN := 60
const WEEKLY_REWARD := 250
const TUTORIAL_REWARD := 150
const RANKS := [[0, "PICKPOCKET"], [1050, "BURGLAR"], [1150, "SAFECRACKER"], [1300, "MASTERMIND"], [1500, "LEGEND"]]

var coins: int = 300
var ops: Array = []               # not yet confirmed: {"n": 1, "earn": 40} or {"n": 2, "buy": "dice/ruby"}
var op_no: int = 0                # number of the last one
var op_sent: int = 0              # up to here they may already be on the server, so they can't change
var earn_day: int = 0
var earned_today: int = 0
var premium: bool = false
var no_ads: bool = false
var account: bool = false         # signed in with Google
var starter_bought: bool = false
var gift_day: int = 0             # day (UTC) of the last daily gift
var payment_open: bool = false    # bought something that the server hasn't confirmed yet
var xp: int = 0
var matches: int = 0
var wins: int = 0
var streak: int = 0
var best_bank: int = 0

var tutorial_done: bool = false
var lessons_done: Array = []      # ids from Lessons.gd
var player_name: String = ""
var owned: Array = []             # "kind/id"
var equipped: Dictionary = {}     # kind -> id
var mission_day: int = 0
var mission_progress: Dictionary = {}   # mission id -> progress
var mission_paid: Array = []
var weekly_won: int = -1          # last week number in which the weekly heist was won
var ads_day: int = 0
var ads_watched: Dictionary = {}  # rewarded ads today: kind -> count
var rating: int = 1000            # last rating the online server reported
var rating_season: String = ""
var player_id: String = ""        # random, made on this device; identifies the player to the server
var player_secret: String = ""


func _ready() -> void:
	load_from(path)
	if player_id.is_empty():
		var crypto := Crypto.new()
		player_id = crypto.generate_random_bytes(12).hex_encode()
		player_secret = crypto.generate_random_bytes(24).hex_encode()
		save()


func load_from(file: String) -> void:
	var cfg := ConfigFile.new()
	if cfg.load(file) != OK:
		return
	for key in _fields():
		var value: Variant = cfg.get_value("profile", key, get(key))
		if typeof(value) == typeof(get(key)):
			set(key, value)


func _fields() -> Array[String]:
	return ["coins", "ops", "op_no", "op_sent", "earn_day", "earned_today", "premium", "no_ads", "account", "starter_bought", "gift_day", "payment_open",
		"xp", "matches", "wins", "streak", "best_bank", "tutorial_done", "lessons_done", "player_name", "owned",
		"equipped", "mission_day", "mission_progress", "mission_paid", "weekly_won", "ads_day", "ads_watched", "rating", "rating_season",
		"player_id", "player_secret"]


func save() -> void:
	var cfg := ConfigFile.new()
	for key in _fields():
		cfg.set_value("profile", key, get(key))
	if not is_inside_tree() or get_tree().get_script() == null:   # not from tests and tools (godot -s)
		cfg.save(path)
	changed.emit()


func display_name() -> String:
	return player_name if not player_name.is_empty() else "THIEF %s" % player_id.left(4).to_upper()


## Adds a finished match. `stats`: won, banked, captures, crowns, gadgets, pickups.
## At a table (`for_prize`) the server pays a prize, so the loot itself isn't paid.
## Returns what was earned, for the results screen.
func record_match(stats: Dictionary, weekly: bool = false, for_prize: bool = false) -> Dictionary:
	var won := int(stats.get("won", 0)) > 0
	var banked := int(stats.get("banked", 0))
	var level_before := level()
	var gained_xp := XP_PER_MATCH + (XP_PER_WIN if won else 0)
	var gained := 0 if for_prize else banked * (2 if premium else 1)
	matches += 1
	wins += 1 if won else 0
	streak = streak + 1 if won else 0
	best_bank = maxi(best_bank, banked)
	xp += gained_xp

	var finished: Array[String] = []
	var counted := stats.duplicate()
	counted["played"] = 1
	for m in todays_missions():
		var id := String(m["id"])
		if mission_paid.has(id):
			continue
		mission_progress[id] = mini(int(m["goal"]), int(mission_progress.get(id, 0)) + int(counted.get(m["stat"], 0)))
		if int(mission_progress[id]) >= int(m["goal"]):
			mission_paid.append(id)
			gained += int(m["reward"])
			finished.append(mission_text(m))
	var weekly_bonus := weekly and won and weekly_won != WeeklyHeist.week_number()
	if weekly_bonus:
		weekly_won = WeeklyHeist.week_number()
		gained += WEEKLY_REWARD
	gained = add_coins(gained)
	return {"coins": gained, "xp": gained_xp, "level_up": level() > level_before, "missions": finished, "weekly": weekly_bonus}


## Earned on this phone. There is a daily limit, the same one the server believes.
## Returns what was really added.
func add_coins(amount: int) -> int:
	if earn_day != Missions.today():
		earn_day = Missions.today()
		earned_today = 0
	amount = clampi(amount, 0, Wallet.earn_limit(premium) - earned_today)
	earned_today += amount
	coins += amount
	if amount > 0:
		if not ops.is_empty() and ops[-1].has("earn") and int(ops[-1]["n"]) > op_sent:
			ops[-1]["earn"] = int(ops[-1]["earn"]) + amount
		else:
			_add_op({"earn": amount})
	save()
	return amount


func _add_op(op: Dictionary) -> void:
	op_no += 1
	op["n"] = op_no
	ops.append(op)


## The server's answer (message "wallet") counts; what it doesn't know yet is added on top.
func apply_wallet(msg: Dictionary) -> void:
	ops = ops.filter(func(op: Dictionary) -> bool: return int(op["n"]) > int(msg["op"]))
	op_no = maxi(op_no, int(msg["op"]))
	coins = int(msg["coins"])
	owned = (msg["owned"] as Array).duplicate()
	for op: Dictionary in ops:
		if op.has("earn"):
			coins += int(op["earn"])
		else:
			var item := String(op["buy"])
			coins -= int(Cosmetics.find(item.get_slice("/", 0), item.get_slice("/", 1))["price"])
			owned.append(item)
	premium = bool(msg["premium"])
	no_ads = bool(msg["no_ads"])
	account = bool(msg["account"])
	starter_bought = bool(msg["starter"])
	if not bool(msg["gift"]["ready"]):
		gift_day = Wallet.utc_day()
	if String(msg.get("payment", "")) == "checked":
		payment_open = false
	save()


## Progress that the server keeps for signed-in players, so that a new phone can continue.
const PROGRESS: Array[String] = ["xp", "matches", "wins", "streak", "best_bank", "tutorial_done", "lessons_done", "player_name", "equipped",
	"mission_day", "mission_progress", "mission_paid", "weekly_won"]


func progress() -> Dictionary:
	var out := {}
	for key in PROGRESS:
		out[key] = get(key)
	return out


func load_progress(saved: Dictionary) -> void:
	for key in PROGRESS:
		if not saved.has(key):
			continue
		var value: Variant = saved[key]
		if get(key) is int and value is float:
			value = int(value)   # JSON knows only floats
		if typeof(value) == typeof(get(key)):
			set(key, value)
	save()


## This phone now plays as the player that belongs to the Google account.
func join_account(id: String) -> void:
	player_id = id
	ops = []
	op_no = 0
	op_sent = 0
	save()


## Leaves the account on this phone only: a new guest starts here.
func sign_out() -> void:
	reset()


func ads_watched_today(kind: String) -> int:
	return int(ads_watched.get(kind, 0)) if ads_day == Missions.today() else 0


func count_ad(kind: String) -> void:
	var count := ads_watched_today(kind) + 1
	if ads_day != Missions.today():
		ads_day = Missions.today()
		ads_watched = {}
	ads_watched[kind] = count


func todays_missions() -> Array[Dictionary]:
	if mission_day != Missions.today():
		mission_day = Missions.today()
		mission_progress = {}
		mission_paid = []
	return Missions.for_day(mission_day)


func mission_text(m: Dictionary) -> String:
	return tr(String(m["text"])) % int(m["goal"])


## Returns the coins earned: each lesson pays once, the first heist pays more.
func finish_lesson(id: String) -> int:
	var reward := 0 if lessons_done.has(id) else Lessons.REWARD
	if id == "first":
		reward = 0 if tutorial_done else TUTORIAL_REWARD
		tutorial_done = true
	if not lessons_done.has(id):
		lessons_done.append(id)
	return add_coins(reward)


func lesson_done(id: String) -> bool:
	return lessons_done.has(id) or (id == "first" and tutorial_done)


func owns(kind: String, id: String) -> bool:
	var item := Cosmetics.find(kind, id)
	return int(item["price"]) == 0 or owned.has(kind + "/" + id) or (premium and String(item.get("from", "")) == "premium")


func equipped_id(kind: String) -> String:
	var id := String(equipped.get(kind, ""))
	return id if not id.is_empty() and owns(kind, id) else Cosmetics.default_id(kind)


## Buys (if needed) and wears an item. False when there are not enough coins.
func buy_or_equip(kind: String, id: String) -> bool:
	if not owns(kind, id):
		var price := int(Cosmetics.find(kind, id)["price"])
		if price < 0 or coins < price:
			return false
		coins -= price
		owned.append(kind + "/" + id)
		_add_op({"buy": kind + "/" + id})
	equipped[kind] = id
	save()
	return true


func rank_name() -> String:
	var out := String(RANKS[0][1])
	for r in RANKS:
		if rating >= int(r[0]):
			out = String(r[1])
	return out


func reset() -> void:
	## "Delete my data": back to a fresh install, with a new online identity.
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var fresh: Node = (get_script() as GDScript).new()
	for key in _fields():
		set(key, fresh.get(key))
	fresh.free()
	_ready()


## Level N needs 100 * N experience to clear.
func level() -> int:
	return int(_level_and_progress()[0])


func level_progress() -> float:
	return float(_level_and_progress()[1])


func _level_and_progress() -> Array:
	var lv := 1
	var left := xp
	while left >= 100 * lv:
		left -= 100 * lv
		lv += 1
	return [lv, float(left) / float(100 * lv)]
