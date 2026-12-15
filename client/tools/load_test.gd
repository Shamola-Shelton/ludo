extends SceneTree

## Many players at once: opens real WebSocket connections to a running server, plays ranked 4P
## matches at human speed and reports how long the server takes to answer.
## Start the server first, then:
## godot --headless --path client -s res://tools/load_test.gd -- <ws_url> <players> <seconds> [seed]
## A few connections drop without a goodbye every minute and come back, as phones do.

const THINK_MIN := 1.5
const THINK_MAX := 4.0

var _rng := RandomNumberGenerator.new()
var _players: Array[Dictionary] = []
var _clock := 0.0
var _waits: Array[float] = []
var _updates := 0
var _bytes := 0
var _matches := 0
var _refused := 0
var _errors := {}
var _closed := {}
var _cuts := 0
var _back := 0
var _longest_frame := 0.0


func _init() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var url := args[0]
	var count := int(args[1])
	var seconds := float(args[2])
	_rng.seed = int(args[3]) if args.size() > 3 else 1
	Engine.max_fps = 120
	var rules := String(RulesEngine.create_default(1).ruleset["ruleset_version"])
	for i in range(count):
		var id := ""
		for _c in range(24):
			id += "0123456789abcdef"[_rng.randi_range(0, 15)]
		_players.append({"id": id, "ws": null, "hello": false, "seat": -1, "state": {}, "act_at": -1.0, "sent_at": -1.0,
			"version": -1, "open_at": i * 0.01, "playing": false, "cut": false})
	var started := Time.get_ticks_usec()
	var last := started
	var settle := count * 0.01 + 5.0
	var measured_from := 0.0
	while _clock < settle + seconds:
		await process_frame
		var now := Time.get_ticks_usec()
		_clock = (now - started) / 1e6
		_longest_frame = maxf(_longest_frame, (now - last) / 1e3) if _clock > settle else 0.0
		last = now
		if measured_from == 0.0 and _clock >= settle:
			measured_from = _clock
			_waits.clear()
			_updates = 0
			_bytes = 0
		for p in _players:
			_step(p, url, rules)
		if _rng.randf() < count * 0.01 / 60.0 * root.get_process_delta_time():
			var p := _players[_rng.randi_range(0, count - 1)]
			if p["playing"] and p["ws"] != null:
				p["ws"] = null
				p["cut"] = true
				p["open_at"] = _clock + _rng.randf_range(1.0, 6.0)
				_cuts += 1
	var online := _players.filter(func(p: Dictionary) -> bool: return p["hello"] and p["ws"] != null).size()
	var playing := _players.filter(func(p: Dictionary) -> bool: return p["playing"]).size()
	_waits.sort()
	var at := func(q: float) -> float: return _waits[mini(_waits.size() - 1, int(_waits.size() * q))] * 1000.0 if not _waits.is_empty() else -1.0
	print("%d players: %d online, %d in a match at the end, %d matches finished" % [count, online, playing, _matches / 4])
	print("  answer time ms: half under %.0f, 95%% under %.0f, 99%% under %.0f, worst %.0f (%d actions)" % [at.call(0.5), at.call(0.95), at.call(0.99), at.call(1.0), _waits.size()])
	print("  %.0f updates/s, %.0f KB/s received, refused %d, dropped %d, came back %d" % [_updates / seconds, _bytes / seconds / 1024.0, _refused, _cuts, _back])
	print("  errors %s, closed by server %s, longest client frame %.0f ms" % [_errors, _closed, _longest_frame])
	quit(0)


func _step(p: Dictionary, url: String, rules: String) -> void:
	var ws: WebSocketPeer = p["ws"]
	if ws == null:
		if _clock >= float(p["open_at"]):
			ws = WebSocketPeer.new()
			ws.inbound_buffer_size = 1 << 18
			ws.connect_to_url(url)
			p["ws"] = ws
			p["hello"] = false
		return
	ws.poll()
	match ws.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not p["hello"]:
				p["hello"] = true
				_send(ws, {"t": "hello", "v": GameServer.PROTOCOL, "ruleset": rules, "id": p["id"], "secret": String(p["id"]).repeat(2), "name": "Load", "looks": {}})
			while ws.get_available_packet_count() > 0:
				var raw := ws.get_packet()
				_bytes += raw.size()
				_read(p, ws, JSON.parse_string(raw.get_string_from_utf8()))
			if float(p["act_at"]) >= 0.0 and _clock >= float(p["act_at"]):
				p["act_at"] = -1.0
				p["sent_at"] = _clock
				var roll := int(p["state"]["phase"]) == MatchState.TurnPhase.AWAITING_ROLL
				_send(ws, {"t": "act", "version": p["version"], "action": {"a": "roll"} if roll else {"a": "move", "index": 0}})
		WebSocketPeer.STATE_CLOSED:
			var why := "%d %s" % [ws.get_close_code(), ws.get_close_reason()]
			_closed[why] = int(_closed.get(why, 0)) + 1
			p["ws"] = null
			p["cut"] = true
			p["open_at"] = _clock + 2.0


func _read(p: Dictionary, ws: WebSocketPeer, msg: Variant) -> void:
	if not msg is Dictionary:
		return
	match String(msg["t"]):
		"welcome":
			if not p["playing"]:
				_send(ws, {"t": "quick", "size": 4})
		"match_start":
			if p["cut"] and p["playing"]:
				_back += 1
			p["cut"] = false
			p["playing"] = true
			p["seat"] = int(msg["seat"])
			p["sent_at"] = -1.0
			_plan(p, msg["state"], 2.5)
		"update":
			_updates += 1
			if float(p["sent_at"]) >= 0.0:
				_waits.append(_clock - float(p["sent_at"]))
				p["sent_at"] = -1.0
			_plan(p, msg["state"], 0.0)
			if int(msg["state"]["phase"]) == MatchState.TurnPhase.MATCH_OVER:
				_matches += 1
				p["playing"] = false
				_send(ws, {"t": "quick", "size": 4})
		"sync":
			_refused += 1
			p["sent_at"] = -1.0
			_plan(p, msg["state"], 0.0)
		"error":
			_errors[msg["code"]] = int(_errors.get(msg["code"], 0)) + 1


func _plan(p: Dictionary, state: Dictionary, lead: float) -> void:
	p["state"] = state
	p["version"] = int(state["match_version"])
	var mine := int(state["active_seats"][int(state["current_seat_index"])]) == int(p["seat"])
	p["act_at"] = _clock + lead + _rng.randf_range(THINK_MIN, THINK_MAX) if mine and int(state["phase"]) != MatchState.TurnPhase.MATCH_OVER else -1.0


func _send(ws: WebSocketPeer, msg: Dictionary) -> void:
	ws.send_text(JSON.stringify(msg))
