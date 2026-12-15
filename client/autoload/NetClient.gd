extends Node

## Connection to a GameServer: a public one, or a friend's phone on the same Wi-Fi. Keeps the
## connection alive, reconnects by itself, and turns messages into signals.

signal status_changed(online: bool)
signal room_changed(room: Dictionary)      # empty when not in a room
signal match_started
signal match_updated(msg: Dictionary)      # {"events", "state", "turn_seconds"}
signal match_synced(msg: Dictionary)
signal emote_received(seat: int, id: int)
signal match_lost                          # the running match can't be continued
signal wallet_changed(msg: Dictionary)     # the server's balance; "got" + "amount" when it just grew
signal account_found(msg: Dictionary)      # {"coins", "name"}: this Google account already has a player
signal failed(text: String)

const RETRY_SECONDS := [0.5, 1.0, 2.0, 4.0, 8.0]
const GIVE_UP_AFTER := 60.0
const ERRORS := {
	"update_needed": "Please update the game to play online.",
	"bad_identity": "This profile could not be verified.",
	"server_full": "The server is full. Try again soon.",
	"no_such_room": "No room with that code.",
	"already_started": "That match has already started.",
	"room_full": "That room is full.",
	"no_coins": "You don't have enough coins for this match.",
	"google_failed": "Signing in with Google didn't work. Please try again.",
	"other_account": "This player already belongs to another Google account.",
}

var online := false                # connected and greeted
var room: Dictionary = {}
var match_info: Dictionary = {}    # last match_start or newer state
var my_seat := -1
var away := false
var last_rating_change := 0
var last_prize: Dictionary = {}    # {"place", "coins", "entry", "draw"} of a match for coins
var wallet: Dictionary = {}        # the last "wallet" message
var lan := false                   # connected to a phone on the same Wi-Fi, not to the public server
var local_server: GameServer = null

# Identity. Filled from ProfileStore unless a test sets it first.
var player_id := ""
var player_secret := ""
var player_name := ""

var _ws: WebSocketPeer = null
var _url := ""
var _greeted := false
var _retry := 0
var _retry_at := 0.0
var _down_since := 0.0
var _clock := 0.0
var _after_hello: Array[Dictionary] = []
var _sent_progress := ""


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	ProfileStore.changed.connect(_sync_if_needed)


## Address of the public server, or "" when none has been set up yet.
static func public_url() -> String:
	if not SettingsStore.server_url.is_empty():
		return SettingsStore.server_url
	if not LiveConfig.server_url().is_empty():
		return LiveConfig.server_url()
	var cfg: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://data/net_config.json"))
	return String(cfg.get("server_url", "")) if cfg is Dictionary else ""


func connect_to(url: String) -> void:
	if _ws != null and _url == url:
		return
	disconnect_now()
	_url = url
	_retry = 0
	_down_since = _clock
	_open()


func disconnect_now() -> void:
	if _ws != null:
		_ws.close()
		_ws = null
	_url = ""
	_greeted = false
	_after_hello.clear()
	_set_online(false)
	room = {}
	my_seat = -1


func _open() -> void:
	_ws = WebSocketPeer.new()
	_ws.inbound_buffer_size = 1 << 20
	_ws.heartbeat_interval = 10.0
	_greeted = false
	if _ws.connect_to_url(_url) != OK:
		_ws = null
		_schedule_retry()


## The server restarted, or the match finished while this phone was away.
func _lose_match() -> void:
	if bool(match_info.get("live", false)):
		match_info["live"] = false
		match_lost.emit()


func _schedule_retry() -> void:
	_set_online(false)
	if _url.is_empty():
		return
	if _clock - _down_since > GIVE_UP_AFTER:
		_url = ""
		room = {}
		_lose_match()
		failed.emit(tr("Could not reach the server."))
		room_changed.emit(room)
		return
	_retry_at = _clock + float(RETRY_SECONDS[mini(_retry, RETRY_SECONDS.size() - 1)])
	_retry += 1


func _process(delta: float) -> void:
	_clock += delta / maxf(0.01, Engine.time_scale)
	if _url.is_empty():
		return
	if _ws == null:
		if _clock >= _retry_at:
			_open()
		return
	_ws.poll()
	match _ws.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not _greeted:
				_greeted = true
				_say_hello()
			while _ws != null and _ws.get_available_packet_count() > 0:
				var msg: Variant = JSON.parse_string(_ws.get_packet().get_string_from_utf8())
				if msg is Dictionary:
					_handle(msg)
		WebSocketPeer.STATE_CLOSING, WebSocketPeer.STATE_CLOSED:
			if online:
				_down_since = _clock
			_ws = null
			_schedule_retry()


func _say_hello() -> void:
	if player_id.is_empty():
		player_id = ProfileStore.player_id
		player_secret = ProfileStore.player_secret
	_raw({"t": "hello", "v": GameServer.PROTOCOL, "ruleset": RulesEngine.create_default(1).ruleset["ruleset_version"],
		"id": player_id, "secret": player_secret, "name": player_name if not player_name.is_empty() else ProfileStore.display_name(),
		"looks": {"outfit": ProfileStore.equipped_id("outfit"), "dice": ProfileStore.equipped_id("dice")}})


func _raw(msg: Dictionary) -> void:
	if _ws != null and _ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		_ws.send_text(JSON.stringify(msg))


## Sends now, or right after the greeting when still connecting.
func send(msg: Dictionary) -> void:
	if online:
		_raw(msg)
	else:
		_after_hello.append(msg)


func _set_online(value: bool) -> void:
	if online != value:
		online = value
		status_changed.emit(value)


func _handle(msg: Dictionary) -> void:
	match String(msg.get("t", "")):
		"welcome":
			_retry = 0
			lan = bool(msg.get("lan", false))
			if _is_me():
				ProfileStore.rating = int(msg["rating"])
				ProfileStore.rating_season = String(msg["season"])
				ProfileStore.save()
			_set_online(true)
			sync()
			if ProfileStore.payment_open and _is_me():
				_raw({"t": "paid"})
			if not bool(msg.get("in_room", true)) and not room.is_empty():
				room = {}   # the match ended, or the room closed, while this phone was away
				room_changed.emit(room)
			for m in _after_hello:
				_raw(m)
			_after_hello.clear()
			Telemetry.flush()
			if not bool(msg.get("playing", true)):
				_lose_match()
		"room":
			room = msg
			room_changed.emit(room)
		"left":
			room = {}
			room_changed.emit(room)
		"match_start":
			var again := my_seat == int(msg["seat"]) and not match_info.is_empty() and bool(match_info.get("live", false))
			match_info = msg
			match_info["live"] = true
			my_seat = int(msg["seat"])
			away = false
			last_rating_change = 0
			last_prize = {}
			if again:
				match_synced.emit(msg)   # reconnected in the middle of the match
			else:
				match_started.emit()
		"update":
			match_info["state"] = msg["state"]
			match_info["turn_seconds"] = msg["turn_seconds"]
			if int((msg["state"] as Dictionary)["phase"]) == MatchState.TurnPhase.MATCH_OVER:
				match_info["live"] = false
			match_updated.emit(msg)
		"sync":
			match_info["state"] = msg["state"]
			match_info["turn_seconds"] = msg["turn_seconds"]
			match_synced.emit(msg)
		"emote":
			emote_received.emit(int(msg["seat"]), int(msg["id"]))
		"forgotten":
			disconnect_now()
			player_id = ""
		"away":
			away = true
		"wallet":
			if _is_me():
				wallet = msg
				ProfileStore.apply_wallet(msg)
				var further: Variant = msg.get("save")
				if further is Dictionary and int(further.get("xp", 0)) > ProfileStore.xp:
					ProfileStore.load_progress(further)
				wallet_changed.emit(msg)
		"prize":
			last_prize = msg
		"account_found":
			account_found.emit(msg)
		"account":
			ProfileStore.join_account(String(msg["id"]))
			player_id = ""
			var url := _url
			disconnect_now()
			connect_to(url)
		"rating":
			last_rating_change = int(msg["delta"])
			if player_id == ProfileStore.player_id:
				ProfileStore.rating = int(msg["value"])
				ProfileStore.rating_season = String(msg["season"])
				ProfileStore.save()
		"error":
			var code := String(msg["code"])
			failed.emit(tr(String(ERRORS.get(code, "Something went wrong."))))
			if code in ["update_needed", "bad_identity"]:
				disconnect_now()


## Connected to the public server as the player of this phone (tests connect as others).
func _is_me() -> bool:
	return not lan and player_id == ProfileStore.player_id


## Tells the server what was earned and bought on this phone. Answered with "wallet".
func sync() -> void:
	if not online or not _is_me():
		return
	var batch := ProfileStore.ops.slice(0, 50)
	_sent_progress = JSON.stringify(ProfileStore.progress())   # before save(), which asks again
	if not batch.is_empty():
		ProfileStore.op_sent = int(batch[-1]["n"])
		ProfileStore.save()
	_raw({"t": "sync", "ops": batch, "save": ProfileStore.progress()})


## After new coins or purchases, and when level, missions or the worn looks changed.
func _sync_if_needed() -> void:
	if not online:
		return
	if not ProfileStore.ops.is_empty() and int(ProfileStore.ops[-1]["n"]) > ProfileStore.op_sent \
			or JSON.stringify(ProfileStore.progress()) != _sent_progress:
		sync()


## Any touch tells the server the player is back, after it let a bot take over.
func _input(event: InputEvent) -> void:
	if away and event is InputEventMouseButton and event.pressed:
		away = false
		send({"t": "back"})


## "Delete my data": erases this player on the public server too. Called before ProfileStore
## makes a new identity. Without a connection the server forgets them after a year unseen.
func forget_me() -> void:
	stop_hosting()
	disconnect_now()
	player_id = ProfileStore.player_id
	player_secret = ProfileStore.player_secret
	if not public_url().is_empty() and ProfileStore.rating_season != "":
		connect_to(public_url())
		send({"t": "forget"})
	else:
		player_id = ""


func create_room(size: int) -> void:
	send({"t": "create", "size": size})


func quick_match(size: int) -> void:
	send({"t": "quick", "size": size})


func join_room(code: String) -> void:
	send({"t": "join", "code": code})


func start_match() -> void:
	send({"t": "start"})


func leave_room() -> void:
	match_info = {}
	my_seat = -1
	if not room.is_empty():
		_raw({"t": "leave"})
		room = {}
	if local_server != null:
		stop_hosting()


func send_action(action: Dictionary, version: int) -> void:
	_raw({"t": "act", "action": action, "version": version})


func send_emote(id: int) -> void:
	_raw({"t": "emote", "id": id})


func name_of(seat: int) -> String:
	return String(match_info.get("players", {}).get(str(seat), {}).get("name", "?"))


## Premium players have a golden name.
func is_gold(seat: int) -> bool:
	return bool(match_info.get("players", {}).get(str(seat), {}).get("gold", false))


func looks_of(seat: int) -> Dictionary:
	return match_info.get("players", {}).get(str(seat), {}).get("looks", {"outfit": "", "dice": "ivory"})


# ------------------------------------------------------------------------------
# Same Wi-Fi: this device runs the server and the join code is its address
# ------------------------------------------------------------------------------

func host_on_wifi(size: int) -> bool:
	if lan_code().is_empty():
		failed.emit(tr("Connect to Wi-Fi first."))
		return false
	stop_hosting()
	local_server = GameServer.new()
	local_server.lan = true
	local_server.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(local_server)
	if local_server.start() != OK:
		local_server.queue_free()
		local_server = null
		failed.emit(tr("Could not open a room on this device."))
		return false
	connect_to("ws://127.0.0.1:%d" % GameServer.DEFAULT_PORT)
	create_room(size)
	return true


func join_on_wifi(code: String) -> bool:
	var ip := decode_lan_code(code)
	if ip.is_empty():
		return false
	connect_to("ws://%s:%d" % [ip, GameServer.DEFAULT_PORT])
	join_room("LAN")
	return true


func stop_hosting() -> void:
	if local_server == null:
		return
	disconnect_now()
	local_server.stop()
	local_server.queue_free()
	local_server = null


static func lan_address() -> String:
	var best := ""
	for a in IP.get_local_addresses():
		if a.begins_with("192.168.") or (best.is_empty() and (a.begins_with("10.") or _is_172_private(a))):
			best = a
	return best


static func _is_172_private(a: String) -> bool:
	var parts := a.split(".")
	return parts.size() == 4 and parts[0] == "172" and int(parts[1]) >= 16 and int(parts[1]) <= 31


## Seven characters that spell this device's address on the local network.
static func lan_code() -> String:
	return encode_lan_code(lan_address())


static func encode_lan_code(ip: String) -> String:
	var parts := ip.split(".")
	if parts.size() != 4:
		return ""
	var n := 0
	for p in parts:
		n = n * 256 + int(p)
	var out := ""
	for _i in range(7):
		out = GameServer.ALPHABET[n % 32] + out
		n /= 32
	return out


## Only private addresses are accepted, so a code can never point at a machine on the internet.
static func decode_lan_code(code: String) -> String:
	if code.length() != 7:
		return ""
	var n := 0
	for c in code.to_upper():
		var v := GameServer.ALPHABET.find(c)
		if v < 0:
			return ""
		n = n * 32 + v
	var ip := "%d.%d.%d.%d" % [(n >> 24) & 255, (n >> 16) & 255, (n >> 8) & 255, n & 255]
	if n < (1 << 32) and (ip.begins_with("192.168.") or ip.begins_with("10.") or _is_172_private(ip)):
		return ip
	return ""
