extends SceneTree

## Real NetClients play against a server that is already running, such as the Cloudflare one in
## server/cloudflare: private rooms with dropped connections, cheating, ranks, erasing a player.
## Usage: godot --headless --path client -s res://tests/remote_test.gd -- <ws_url> [matches]
## With `npm run dev:test` the matches go fast. Against the public server use 1 match.

var _url := ""
var _clients: Array = []
var _failures: Array[String] = []
var _rng := RandomNumberGenerator.new()
var _updates := 0
var _jumps := 0
var _drops := 0


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	print(("[ok]   " if ok else "[FAIL] ") + what)
	if not ok:
		_failures.append(what)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_url = args[0]
	var matches := int(args[1]) if args.size() > 1 else 5
	for i in range(4):
		var c := _client("Tester%d" % i)
		_clients.append(c)
		c.match_updated.connect(_on_update.bind(c))
		c.connect_to(_url)
	await _until(func() -> bool: return _clients.all(func(c: Node) -> bool: return c.online), 15.0, "four players connect")
	await _test_cheating()
	await _test_matches(matches)
	await _test_ranked()
	for c in _clients:
		c.send({"t": "forget"})
	await _until(func() -> bool: return _clients.all(func(c: Node) -> bool: return not c.online), 10.0, "players are erased when they ask")
	print("%d updates, %d dropped connections" % [_updates, _drops])
	_check(_jumps == 0, "no update was lost or repeated")
	print("[OK] remote" if _failures.is_empty() else "[FAIL] remote: %s" % [_failures])
	quit(0 if _failures.is_empty() else 1)


func _client(player_name: String) -> Node:
	var c: Node = load("res://autoload/NetClient.gd").new()
	c.player_id = Crypto.new().generate_random_bytes(12).hex_encode()
	c.player_secret = Crypto.new().generate_random_bytes(24).hex_encode()
	c.player_name = player_name
	root.add_child(c)
	return c


func _test_cheating() -> void:
	var a: Node = _clients[0]
	var b: Node = _clients[1]
	b.join_room("ZZZZZ")
	a.create_room(2)
	await _until(func() -> bool: return not a.room.is_empty(), 5.0, "a room opens")
	_check(b.room.is_empty(), "a wrong code leads nowhere")
	b.join_room(String(a.room["code"]))
	await _until(func() -> bool: return a.room["members"].size() == 2, 5.0, "a friend joins by code")
	_check(String(a.room["members"][1]["name"]) == "Tester1", "friends see each other's name")
	b.start_match()
	await create_timer(1.0).timeout
	_check(a.my_seat == -1, "only the host can start")
	a.start_match()
	await _until(func() -> bool: return a.my_seat >= 0 and b.my_seat >= 0, 5.0, "the host starts the match")
	var st := MatchState.from_dict(a.match_info["state"])
	var cur: Node = a if st.get_current_seat() == a.my_seat else b
	var other: Node = b if cur == a else a
	var v := st.match_version
	var before := _updates
	for j: Dictionary in [{"t": "act", "version": v, "action": {"a": "roll"}}, {"t": "act", "version": "x", "action": 5}, {"t": "act"},
			{"t": 7}, {"t": "emote", "id": 99}, {"t": "join", "code": ["a"]}, {"t": "nonsense", "size": {}}]:
		other._raw(j)
	cur._raw({"t": "act", "version": v, "action": {"a": "move", "index": 0}})
	cur._raw({"t": "act", "version": v + 5, "action": {"a": "roll"}})
	cur._raw({"t": "act", "version": v, "action": {"a": "gadget", "gadget": {"gadget": "blaster", "target_token_id": 5}}})
	await create_timer(0.8).timeout
	_check(_updates == before, "illegal actions change nothing")
	cur._raw({"t": "act", "version": v, "action": {"a": "roll", "value": 6}})
	await _until(func() -> bool: return _updates > before, 2.0, "a legal roll is accepted")

	var thief := _client("Thief")
	thief.player_id = a.player_id
	var refused := [false]
	thief.failed.connect(func(_t: String) -> void: refused[0] = true)
	thief.connect_to(_url)
	await _until(func() -> bool: return refused[0], 10.0, "a stolen id with the wrong secret is refused")
	_check(a.online, "the real player stays connected")
	thief.queue_free()
	a.leave_room()
	b.leave_room()
	await create_timer(1.0).timeout


func _test_matches(matches: int) -> void:
	_clients[0].create_room(4)
	await _until(func() -> bool: return not _clients[0].room.is_empty(), 5.0, "a room for four")
	var code := String(_clients[0].room["code"])
	for m in range(matches):
		await _until(func() -> bool:
			for c in _clients:
				if c.online and c.room.is_empty() and not c.has_meta("joining"):
					c.set_meta("joining", true)
					c.join_room(code)
					create_timer(1.0).timeout.connect(func() -> void: c.remove_meta("joining"))
			return _clients.all(func(c: Node) -> bool: return not c.room.is_empty() and c.room["members"].size() == 4 and not c.room["playing"]), 20.0, "match %d: everyone is in the room" % (m + 1))
		for c in _clients:
			c.match_info = {}
			if bool(c.room["host"]):
				c.start_match()
		await _until(func() -> bool: return _clients.all(func(c: Node) -> bool: return bool(c.match_info.get("live", false))), 10.0, "match %d: starts" % (m + 1))
		var drop_in := [_rng.randf_range(1.0, 3.0)]   # an array, because a lambda can't change a number
		await _until(func() -> bool:
			drop_in[0] -= root.get_process_delta_time()
			if drop_in[0] <= 0.0:
				drop_in[0] = _rng.randf_range(1.0, 5.0)
				_drop(_clients[_rng.randi_range(0, 3)])
			for c in _clients:
				_play(c)
			return not _clients.any(func(c: Node) -> bool: return not c.online or bool(c.match_info.get("live", false))), 900.0, "match %d: finishes for everyone" % (m + 1))
	for c in _clients:
		c.leave_room()
	await create_timer(1.0).timeout


func _drop(c: Node) -> void:
	if c._ws == null or not c.online:
		return
	_drops += 1
	c.remove_meta("seen")
	if _rng.randf() < 0.5:
		c._ws.close(4000, "test drop")
	else:
		c._ws = null   # vanishes without a goodbye, like a phone losing signal
		c._down_since = c._clock
		c._schedule_retry()


func _test_ranked() -> void:
	var a: Node = _clients[0]
	var b: Node = _clients[1]
	for c: Node in [a, b]:
		c.match_info = {}
		c.remove_meta("seen")
		c.last_rating_change = 0
		c.quick_match(2)
	await _until(func() -> bool: return bool(a.match_info.get("live", false)) and bool(b.match_info.get("live", false)), 10.0, "quick match pairs two strangers")
	_check(a.name_of(b.my_seat).begins_with("Thief ") and b.name_of(b.my_seat) != "Tester1", "strangers never see a typed name (%s)" % a.name_of(b.my_seat))
	await _until(func() -> bool:
		_play(a)
		_play(b)
		return a.last_rating_change != 0 and b.last_rating_change != 0, 900.0, "a ranked match finishes")
	_check(a.last_rating_change == -b.last_rating_change, "rating moves from loser to winner (%d / %d)" % [a.last_rating_change, b.last_rating_change])

	# Alone in the queue: bots fill the empty seats
	var c: Node = _clients[2]
	c.match_info = {}
	c.quick_match(4)
	await _until(func() -> bool: return bool(c.match_info.get("live", false)), 30.0, "bots fill a quick match when nobody else comes")
	c.leave_room()


func _on_update(msg: Dictionary, c: Node) -> void:
	_updates += 1
	var version := int(msg["state"]["match_version"])
	if c.has_meta("seen") and version <= int(c.get_meta("seen")) and version > 5:
		_jumps += 1
	c.set_meta("seen", version)


## Plays like a quick human. Sends again when the server has not answered for a while.
func _play(c: Node) -> void:
	if not c.online or not bool(c.match_info.get("live", false)):
		return
	var st := MatchState.from_dict(c.match_info["state"])
	if st.phase == MatchState.TurnPhase.MATCH_OVER or st.get_current_seat() != c.my_seat:
		return
	var now := Time.get_ticks_msec()
	if c.get_meta("acted", -1) == st.match_version and now - int(c.get_meta("acted_at", 0)) < 2000:
		return
	if now - int(c.get_meta("acted_at", 0)) < 60:
		return
	c.set_meta("acted", st.match_version)
	c.set_meta("acted_at", now)
	var eng := RulesEngine.create_default(1)
	var g := BotAI.choose_gadget_action(st, eng)
	if not g.is_empty():
		c.send_action({"a": "gadget", "gadget": g}, st.match_version)
	elif st.phase == MatchState.TurnPhase.AWAITING_ROLL:
		c.send_action({"a": "roll"}, st.match_version)
	else:
		c.send_action({"a": "move", "index": BotAI.choose_move_index(st, eng, _rng)}, st.match_version)


func _until(cond: Callable, seconds: float, what: String) -> void:
	var t := 0.0
	while t < seconds:
		if cond.call():
			_check(true, what)
			return
		await process_frame
		t += root.get_process_delta_time()
	_check(false, "timed out: " + what)
	for c in _clients:
		print("    online %s, live %s, room %s" % [c.online, c.match_info.get("live"), c.room])
