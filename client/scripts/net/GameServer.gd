class_name GameServer
extends Node

## Authoritative game server over WebSocket (JSON text frames). It runs the same RulesEngine as
## the game, so server and phones cannot disagree about a rule. Used in two ways:
## - standalone: server/server_main.gd (internet play, room codes, ranked quick match)
## - inside the app with `lan = true`: one phone hosts friends on the same Wi-Fi
##
## Phones only send intentions ("roll", "move 2"). Dice are rolled here and every action is
## checked against the legal moves. Message formats are described in docs/ONLINE.md.

const PROTOCOL := 1
const DEFAULT_PORT := 8910
const ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"   # no 0/O or 1/I

const MAX_PEERS := 2000
const ROOM_CHECK := 0.1                     # seconds between looks at the room clocks
const MAX_MESSAGE := 8192
const MAX_FAILED_JOINS := 12                # per connection, then it is closed
const HELLO_TIMEOUT := 10.0
const MAX_DIAG_BYTES := 50_000_000
const FORGET_AFTER_DAYS := 365               # players not seen for this long are erased

var lan := false
var data_dir := "user://server"
var max_messages_per_sec := 25
var send_checksums := false                 # the online test compares them; they cost a lot to make
var max_rooms := 300                        # new rooms are refused politely above this
var turn_seconds := 25.0
var offline_grace := 8.0                    # a dropped player's thieves wait this long for them
var bot_roll_delay := 1.0
var bot_move_delay := 1.9                   # leaves phones time to play the roll animation
var quick_wait := 20.0                      # quick match fills up with bots after this
var empty_room_ttl := 120.0

var _tcp := TCPServer.new()
var _peers: Dictionary = {}                 # peer no. -> {ws, since, player, count, window, fails}
var _next_peer := 1
var _players: Dictionary = {}               # player id -> {hash, rating, season, games, name}
var _rooms: Dictionary = {}                 # code -> room
var _player_room: Dictionary = {}           # player id -> code
var _crypto := Crypto.new()
var _bot_rng := RandomNumberGenerator.new()
var _now := 0.0
var _players_dirty := false
var _save_at := 0.0
var _rooms_at := 0.0


func start(port: int = DEFAULT_PORT) -> Error:
	_bot_rng.randomize()
	DirAccess.make_dir_recursive_absolute(data_dir)
	_players = _read_file()
	for id in _players.keys():
		if _today() - int(_players[id].get("seen", _today())) > FORGET_AFTER_DAYS:
			_players.erase(id)
			_touch_players()
	return _tcp.listen(port)


func stop() -> void:
	for no in _peers.keys():
		(_peers[no]["ws"] as WebSocketPeer).close()
	_peers.clear()
	_tcp.stop()
	_save_players()


func room_count() -> int:
	return _rooms.size()


func _process(delta: float) -> void:
	if not _tcp.is_listening():
		return
	_now += delta
	while _tcp.is_connection_available():
		var stream := _tcp.take_connection()
		if _peers.size() >= MAX_PEERS:
			stream.disconnect_from_host()
			continue
		stream.set_no_delay(true)
		var ws := WebSocketPeer.new()
		ws.inbound_buffer_size = 65536
		ws.outbound_buffer_size = 1 << 20
		if ws.accept_stream(stream) == OK:
			_peers[_next_peer] = {"ws": ws, "since": _now, "player": "", "count": 0, "window": _now, "fails": 0}
			_next_peer += 1
	for no in _peers.keys():
		_poll_peer(no)
	if _now >= _rooms_at or bot_move_delay <= 0.0:
		_rooms_at = _now + ROOM_CHECK
		for code in _rooms.keys():
			_step_room(_rooms[code])
	if _players_dirty and _now >= _save_at:
		_save_players()


# ------------------------------------------------------------------------------
# Connections
# ------------------------------------------------------------------------------

func _poll_peer(no: int) -> void:
	var p: Dictionary = _peers[no]
	var ws: WebSocketPeer = p["ws"]
	ws.poll()
	match ws.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			while ws.get_available_packet_count() > 0 and _peers.has(no):
				var raw := ws.get_packet()
				if _now - float(p["window"]) >= 1.0:
					p["window"] = _now
					p["count"] = 0
				p["count"] += 1
				if raw.size() > MAX_MESSAGE or int(p["count"]) > max_messages_per_sec:
					ws.close(1008, "limit")
					return
				var json := JSON.new()
				if json.parse(raw.get_string_from_utf8()) == OK and json.data is Dictionary:
					_handle(no, json.data)
		WebSocketPeer.STATE_CLOSED:
			_drop_peer(no)
			return
	if String(p["player"]).is_empty() and _now - float(p["since"]) > HELLO_TIMEOUT:
		ws.close(1008, "no hello")
		if _now - float(p["since"]) > HELLO_TIMEOUT + 5.0:
			_drop_peer(no)


func _drop_peer(no: int) -> void:
	if not _peers.has(no):
		return
	var id := String(_peers[no]["player"])
	_peers.erase(no)
	if id.is_empty():
		return
	var room := _room_of(id)
	if room.is_empty() or int(room["members"][id]["peer"]) != no:
		return
	var m: Dictionary = room["members"][id]
	m["peer"] = 0
	m["left_at"] = _now
	if room["engine"] == null and not lan:
		_leave(id)
	else:
		_send_room(room)


func _send(no: int, msg: Dictionary) -> void:
	_send_text(no, JSON.stringify(msg))


func _send_text(no: int, text: String) -> void:
	if _peers.has(no):
		var ws: WebSocketPeer = _peers[no]["ws"]
		if ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
			ws.send_text(text)


func _broadcast(room: Dictionary, msg: Dictionary) -> void:
	var text := JSON.stringify(msg)   # once for everybody: this is the server's biggest job
	for id in room["members"]:
		_send_text(int(room["members"][id]["peer"]), text)


func _error(no: int, code: String) -> void:
	_send(no, {"t": "error", "code": code})


## Strings and numbers from the network are never trusted to have the right type.
static func _text(msg: Dictionary, key: String, limit: int = 64) -> String:
	var v: Variant = msg.get(key, "")
	return (v as String).left(limit) if v is String else ""


static func _number(msg: Dictionary, key: String, fallback: int = 0) -> int:
	var v: Variant = msg.get(key, fallback)
	return int(v) if (v is float and is_finite(v) and absf(v) < 1e9) or v is int else fallback


func _handle(no: int, msg: Dictionary) -> void:
	var kind := _text(msg, "t")
	var id := String(_peers[no]["player"])
	if kind == "hello":
		_on_hello(no, msg)
		return
	if id.is_empty():
		return
	match kind:
		"create":
			_on_create(no, id, 2 if _number(msg, "size", 4) == 2 else 4, false)
		"quick":
			if not lan:
				_on_quick(no, id, 2 if _number(msg, "size", 4) == 2 else 4)
		"join":
			_on_join(no, id, _text(msg, "code", 8).to_upper())
		"start":
			var room := _room_of(id)
			if not room.is_empty() and room["host"] == id and not bool(room["quick"]):
				_start_match(room)
		"leave":
			_leave(id)
		"act":
			_on_act(no, id, msg)
		"back":
			_mark_present(id)
		"emote":
			var room := _room_of(id)
			if not room.is_empty() and room["engine"] != null:
				var m: Dictionary = room["members"][id]
				var emote := _number(msg, "id", -1)
				if emote >= 0 and emote < 6 and _now - float(m.get("emote_at", -9.0)) > 2.0:
					m["emote_at"] = _now
					_broadcast(room, {"t": "emote", "seat": m["seat"], "id": emote})
		"diag":
			_on_diag(msg)
		"forget":
			_leave(id)
			_players.erase(id)
			_touch_players()
			_peers[no]["player"] = ""
			_send(no, {"t": "forgotten"})


func _on_hello(no: int, msg: Dictionary) -> void:
	if not String(_peers[no]["player"]).is_empty():
		return
	if _number(msg, "v") != PROTOCOL or _text(msg, "ruleset") != String(RulesEngine.create_default(1).ruleset["ruleset_version"]):
		_error(no, "update_needed")
		return
	var id := _text(msg, "id")
	var secret := _text(msg, "secret", 128)
	if id.length() < 16 or secret.length() < 32 or not id.is_valid_hex_number():
		_error(no, "bad_identity")
		return
	var digest := secret.sha256_text()
	if _players.has(id) and _players[id]["hash"] != digest:
		_error(no, "bad_identity")
		return
	if not _players.has(id):
		_players[id] = {"hash": digest, "rating": 1000, "season": season(), "games": 0}
	var rec: Dictionary = _players[id]
	rec["seen"] = _today()
	_roll_season(rec)
	rec["name"] = clean_name(_text(msg, "name", 40))
	var looks: Dictionary = msg.get("looks", {}) if msg.get("looks") is Dictionary else {}
	rec["looks"] = {"outfit": _text(looks, "outfit", 24), "dice": _text(looks, "dice", 24)}
	_touch_players()

	# One connection per player: a newer one replaces the old one.
	for other in _peers.keys():
		if other != no and _peers[other]["player"] == id:
			_peers[other]["player"] = ""
			(_peers[other]["ws"] as WebSocketPeer).close(1000, "replaced")
	_peers[no]["player"] = id
	var room := _room_of(id)
	_send(no, {"t": "welcome", "rating": int(rec["rating"]), "season": rec["season"], "lan": lan,
		"in_room": not room.is_empty(), "playing": not room.is_empty() and room["engine"] != null})
	if not room.is_empty():
		var m: Dictionary = room["members"][id]
		m["peer"] = no
		m["name"] = rec["name"]
		m["looks"] = rec["looks"]
		_mark_present(id)
		_send_room(room)
		if room["engine"] != null:
			_send(no, _match_start_msg(room, id))


## In quick matches strangers meet, so nobody sees a typed name: everyone gets a nickname made
## from their id. Typed names only show in private rooms, to friends who were given the code.
func _shown_name(room: Dictionary, id: String) -> String:
	return "Thief " + id.sha256_text().left(4).to_upper() if bool(room["quick"]) else String(room["members"][id]["name"])


static func clean_name(raw: String) -> String:
	var out := ""
	for c in raw.strip_edges():
		# Letters and digits of any script, plus a few separators. Control characters never pass.
		if c.to_upper() != c.to_lower() or c.is_valid_int() or c in [" ", "-", "_", ".", "'"]:
			out += c
	out = out.left(14).strip_edges()
	return out if not out.is_empty() else "Thief"


# ------------------------------------------------------------------------------
# Rooms
# ------------------------------------------------------------------------------

func _room_of(id: String) -> Dictionary:
	return _rooms.get(_player_room.get(id, ""), {})


func _new_code() -> String:
	if lan:
		return "LAN"
	while true:
		var code := ""
		for b in _crypto.generate_random_bytes(5):
			code += ALPHABET[b % 32]
		if not _rooms.has(code):
			return code
	return ""


func _on_create(no: int, id: String, size: int, quick: bool) -> void:
	_leave(id)
	if _rooms.size() >= max_rooms or (lan and not _rooms.is_empty()):
		_error(no, "server_full")
		return
	var code := _new_code()
	_rooms[code] = {
		"code": code, "size": size, "quick": quick, "host": id, "members": {}, "quitters": {}, "engine": null, "state": null,
		"next_at": 0.0, "deadline": 0.0, "auto_turn": false, "personas": {}, "opened": _now, "empty_since": -1.0,
	}
	_add_member(no, id, _rooms[code])


func _on_quick(no: int, id: String, size: int) -> void:
	_leave(id)
	for code in _rooms:
		var room: Dictionary = _rooms[code]
		if bool(room["quick"]) and room["engine"] == null and int(room["size"]) == size and room["members"].size() < size:
			_add_member(no, id, room)
			return
	_on_create(no, id, size, true)


func _on_join(no: int, id: String, code: String) -> void:
	if not _rooms.has(code) or bool(_rooms[code]["quick"]):
		_peers[no]["fails"] += 1
		_error(no, "no_such_room")
		if int(_peers[no]["fails"]) >= MAX_FAILED_JOINS:
			(_peers[no]["ws"] as WebSocketPeer).close(1008, "too many tries")
		return
	var room: Dictionary = _rooms[code]
	if room["members"].has(id):
		return
	if room["engine"] != null:
		_error(no, "already_started")
	elif room["members"].size() >= int(room["size"]):
		_error(no, "room_full")
	else:
		_leave(id)
		_add_member(no, id, room)


func _add_member(no: int, id: String, room: Dictionary) -> void:
	room["members"][id] = {"peer": no, "name": _players[id]["name"], "looks": _players[id]["looks"], "seat": -1,
		"missed": 0, "away": false, "left_at": 0.0}
	_player_room[id] = room["code"]
	_send_room(room)


func _leave(id: String) -> void:
	var room := _room_of(id)
	_player_room.erase(id)
	if room.is_empty():
		return
	var m: Dictionary = room["members"][id]
	_send(int(m["peer"]), {"t": "left"})
	if room["engine"] != null:
		# The crew stays in the match and a bot plays it.
		room["state"].players[int(m["seat"])]["is_bot"] = true
		room["quitters"][id] = int(m["seat"])
	room["members"].erase(id)
	if room["members"].is_empty():
		_rooms.erase(room["code"])
		return
	if room["host"] == id:
		room["host"] = room["members"].keys()[0]
	_send_room(room)


func _send_room(room: Dictionary) -> void:
	var list := []
	for id in room["members"]:
		var m: Dictionary = room["members"][id]
		list.append({"name": _shown_name(room, id), "host": room["host"] == id, "online": int(m["peer"]) != 0, "outfit": m["looks"]["outfit"]})
	for id in room["members"]:
		_send(int(room["members"][id]["peer"]), {
			"t": "room", "code": room["code"], "size": room["size"], "quick": room["quick"], "members": list,
			"host": room["host"] == id, "playing": room["engine"] != null,
			"starts_in": maxf(0.0, quick_wait - (_now - float(room["opened"]))) if bool(room["quick"]) else 0.0,
		})


# ------------------------------------------------------------------------------
# Matches
# ------------------------------------------------------------------------------

func _start_match(room: Dictionary) -> void:
	if room["engine"] != null:
		return
	var rng_seed := absi(_crypto.generate_random_bytes(8).decode_s64(0)) | 1
	var engine := RulesEngine.create_default(rng_seed)
	var seats: Array = (engine.ruleset["room_configs"][str(int(room["size"]))]["active_seats"] as Array).duplicate()
	# Random seats: going first is worth a little, so nobody gets it by default.
	for i in range(seats.size() - 1, 0, -1):
		var j := _bot_rng.randi_range(0, i)
		var keep: Variant = seats[i]
		seats[i] = seats[j]
		seats[j] = keep
	var humans: Array[int] = []
	room["quitters"] = {}
	for id in room["members"]:
		var m: Dictionary = room["members"][id]
		m["seat"] = int(seats.pop_back())
		m["missed"] = 0
		m["away"] = false
		humans.append(int(m["seat"]))
	var habits := BotAI.PERSONAS.keys()
	habits.shuffle()
	room["personas"] = {}
	for seat in seats:
		room["personas"][int(seat)] = habits.pop_back()
	room["engine"] = engine
	room["state"] = engine.create_match(int(room["size"]), humans)
	room["standings_names"] = _names(room)
	_arm_turn(room, 2.5)
	for id in room["members"]:
		_send(int(room["members"][id]["peer"]), _match_start_msg(room, id))


func _names(room: Dictionary) -> Dictionary:
	var out := {}
	for seat in room["personas"]:
		out[str(seat)] = {"name": String(BotAI.PERSONAS[room["personas"][seat]]["name"]).get_slice(" ", 1).to_upper(), "looks": {"outfit": "", "dice": "ivory"}}
	for id in room["members"]:
		var m: Dictionary = room["members"][id]
		out[str(int(m["seat"]))] = {"name": _shown_name(room, id), "looks": m["looks"]}
	return out


func _match_start_msg(room: Dictionary, id: String) -> Dictionary:
	return {"t": "match_start", "seat": room["members"][id]["seat"], "state": room["state"].to_dict(),
		"players": room["standings_names"], "turn_seconds": _seconds_left(room)}


func _seconds_left(room: Dictionary) -> float:
	return maxf(0.0, float(room["deadline"]) - _now)


## Sets the clock for whoever acts next. `lead` is extra time for the animation on the phones.
func _arm_turn(room: Dictionary, lead: float) -> void:
	var st: MatchState = room["state"]
	room["next_at"] = _now + lead + (bot_roll_delay if st.phase == MatchState.TurnPhase.AWAITING_ROLL else bot_move_delay)
	room["deadline"] = _now + lead + turn_seconds


func _member_at(room: Dictionary, seat: int) -> Dictionary:
	for id in room["members"]:
		if int(room["members"][id]["seat"]) == seat:
			return room["members"][id]
	return {}


func _step_room(room: Dictionary) -> void:
	# Forget rooms that everybody has dropped out of.
	var anyone := false
	for id in room["members"]:
		anyone = anyone or int(room["members"][id]["peer"]) != 0
	if anyone:
		room["empty_since"] = -1.0
	elif float(room["empty_since"]) < 0.0:
		room["empty_since"] = _now
	elif _now - float(room["empty_since"]) > empty_room_ttl:
		for id in room["members"]:
			_player_room.erase(id)
		_rooms.erase(room["code"])
		return

	if room["engine"] == null:
		if bool(room["quick"]) and (room["members"].size() >= int(room["size"]) or _now - float(room["opened"]) >= quick_wait):
			_start_match(room)
		return
	if _now < float(room["next_at"]):
		return

	var st: MatchState = room["state"]
	var m := _member_at(room, st.get_current_seat())
	if not m.is_empty() and not bool(m["away"]) and not bool(room["auto_turn"]):
		var gone := int(m["peer"]) == 0 and _now - float(m["left_at"]) > offline_grace
		if not gone and _now < float(room["deadline"]):
			return
		if not gone:
			# Out of time: a bot finishes this turn. Twice in a row and it keeps playing for them.
			room["auto_turn"] = true
			m["missed"] = int(m["missed"]) + 1
			if int(m["missed"]) >= 2:
				m["away"] = true
				_send(int(m["peer"]), {"t": "away"})
	_apply(room, _bot_action(room))


func _bot_action(room: Dictionary) -> Dictionary:
	var st: MatchState = room["state"]
	var engine: RulesEngine = room["engine"]
	var habit := String(room["personas"].get(st.get_current_seat(), ""))
	if not st.gadget_used_this_turn:
		var g := BotAI.choose_gadget_action(st, engine, habit, "normal", _bot_rng)
		if not g.is_empty():
			return {"a": "gadget", "gadget": g}
	if st.phase == MatchState.TurnPhase.AWAITING_ROLL:
		return {"a": "roll"}
	return {"a": "move", "index": BotAI.choose_move_index(st, engine, _bot_rng, habit, "normal")}


func _mark_present(id: String) -> void:
	var room := _room_of(id)
	if not room.is_empty():
		room["members"][id]["away"] = false
		room["members"][id]["missed"] = 0


func _on_act(no: int, id: String, msg: Dictionary) -> void:
	var room := _room_of(id)
	if room.is_empty() or room["engine"] == null:
		return
	var st: MatchState = room["state"]
	var m: Dictionary = room["members"][id]
	var ok := st.get_current_seat() == int(m["seat"]) and _number(msg, "version", -1) == st.match_version
	if ok:
		_mark_present(id)
		ok = _apply(room, _clean_action(msg.get("action")))
	if not ok:
		_send(no, {"t": "sync", "state": st.to_dict(), "turn_seconds": _seconds_left(room)})


## Rebuilds the action from known fields only, so nothing unexpected reaches the engine.
static func _clean_action(raw: Variant) -> Dictionary:
	if not raw is Dictionary:
		return {}
	match _text(raw, "a"):
		"roll":
			return {"a": "roll"}
		"move":
			return {"a": "move", "index": _number(raw, "index", -1)}
		"gadget":
			var g: Variant = raw.get("gadget")
			if not g is Dictionary:
				return {}
			var out := {"gadget": _text(g, "gadget", 20)}
			for key in ["source_token_id", "target_token_id", "target_space_id"]:
				if g.has(key):
					out[key] = _number(g, key, -1)
			return {"a": "gadget", "gadget": out}
	return {}


func _apply(room: Dictionary, action: Dictionary) -> bool:
	var st: MatchState = room["state"]
	var seat := st.get_current_seat()
	var events: Array[Dictionary] = (room["engine"] as RulesEngine).apply_action(st, action)
	if events.is_empty():
		return false
	if st.get_current_seat() != seat:
		room["auto_turn"] = false
	_arm_turn(room, _animation_time(events))
	var msg := {"t": "update", "events": events, "state": st.to_dict(), "turn_seconds": _seconds_left(room)}
	if send_checksums:
		msg["sum"] = st.checksum()
	_broadcast(room, msg)
	if st.phase == MatchState.TurnPhase.MATCH_OVER:
		_finish_match(room)
	return true


## Roughly how long phones need to show these events.
func _animation_time(events: Array[Dictionary]) -> float:
	if bot_move_delay <= 0.0:
		return 0.0
	var t := 0.0
	for ev in events:
		match String(ev["type"]):
			"TOKEN_MOVED":
				t += 0.2 * (ev["path"] as Array).size()
			"LOOT_BANKED", "TOKEN_ELIMINATED", "GRAND_HEIST_OPENED", "GRAND_HEIST_ANNOUNCED", "DOUBLE_LOOT_STARTED", "PLAYER_ELIMINATED":
				t += 0.9
	return t


func _finish_match(room: Dictionary) -> void:
	var st: MatchState = room["state"]
	if bool(room["quick"]):
		_update_ratings(room, st)
	room["engine"] = null
	room["state"] = null
	room["opened"] = _now
	for id in room["members"].keys():
		if int(room["members"][id]["peer"]) == 0 or bool(room["quick"]):
			_player_room.erase(id)
			room["members"].erase(id)
	if room["members"].is_empty():
		_rooms.erase(room["code"])
		return
	if not room["members"].has(room["host"]):
		room["host"] = room["members"].keys()[0]
	_send_room(room)


# ------------------------------------------------------------------------------
# Ranks: Elo against the other people in a quick match. Bots never count.
# ------------------------------------------------------------------------------

static func season() -> String:
	var d := Time.get_date_dict_from_system(true)
	return "%d-S%d" % [d.year, (int(d.month) - 1) / 3 + 1]


static func _roll_season(rec: Dictionary) -> void:
	if rec["season"] != season():
		rec["season"] = season()
		rec["rating"] = 1000 + int((int(rec["rating"]) - 1000) * 0.5)


func _update_ratings(room: Dictionary, st: MatchState) -> void:
	# Walking out of a ranked match counts as losing to everyone who stayed.
	var quitters: Dictionary = room["quitters"]
	var ids: Array = room["members"].keys()
	for id in quitters:
		if _players.has(id) and not ids.has(id):
			ids.append(id)
	if ids.size() < 2:
		return
	var deltas := {}
	for a in ids:
		var total := 0.0
		for b in ids:
			if a == b:
				continue
			var expected := 1.0 / (1.0 + pow(10.0, (int(_players[b]["rating"]) - int(_players[a]["rating"])) / 400.0))
			var score := 0.5
			if quitters.has(a) != quitters.has(b):
				score = 0.0 if quitters.has(a) else 1.0
			elif not quitters.has(a):
				score = _beats(st, int(room["members"][a]["seat"]), int(room["members"][b]["seat"]))
			total += score - expected
		deltas[a] = int(roundf(32.0 * total / (ids.size() - 1)))
	for a in ids:
		var rec: Dictionary = _players[a]
		rec["rating"] = maxi(100, int(rec["rating"]) + int(deltas[a]))
		rec["games"] = int(rec["games"]) + 1
		if room["members"].has(a):
			_send(int(room["members"][a]["peer"]), {"t": "rating", "value": rec["rating"], "delta": deltas[a], "season": rec["season"]})
	_touch_players()


static func _beats(st: MatchState, a: int, b: int) -> float:
	if st.winner_seat == a:
		return 1.0
	if st.winner_seat == b:
		return 0.0
	var ca := int(st.players[a]["secured_loot"])
	var cb := int(st.players[b]["secured_loot"])
	return 0.5 if ca == cb else (1.0 if ca > cb else 0.0)


# ------------------------------------------------------------------------------
# Storage
# ------------------------------------------------------------------------------

static func _today() -> int:
	return int(Time.get_unix_time_from_system() / 86400.0)


func _touch_players() -> void:
	if not _players_dirty:
		_players_dirty = true
		_save_at = _now + 5.0


func _read_file() -> Dictionary:
	var path := data_dir.path_join("players.json")
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
	return data if data is Dictionary else {}


func _save_players() -> void:
	_players_dirty = false
	var path := data_dir.path_join("players.json")
	var f := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if f == null:
		return
	f.store_string(JSON.stringify(_players))
	f.close()
	DirAccess.rename_absolute(path + ".tmp", path)


## Opt-in diagnostics from players (see docs/PRIVACY.md). Stored without the player id.
func _on_diag(msg: Dictionary) -> void:
	if lan or not msg.get("events") is Array:
		return
	var path := data_dir.path_join("diagnostics.jsonl")
	var f := FileAccess.open(path, FileAccess.READ_WRITE if FileAccess.file_exists(path) else FileAccess.WRITE)
	if f == null or f.get_length() > MAX_DIAG_BYTES:
		return
	f.seek_end()
	for ev in (msg["events"] as Array).slice(0, 50):
		if ev is Dictionary:
			f.store_line(JSON.stringify(ev))
