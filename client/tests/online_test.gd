extends SceneTree

## Online soak test: one real GameServer and four real NetClients over local WebSockets play
## whole matches while connections are cut at random. After every update each client rebuilds
## the state and compares its checksum with the server's. Also sends junk and cheating attempts.
## Usage: godot --headless --path client -s res://tests/online_test.gd -- [matches]

const PORT := 18911

var _server: GameServer
var _clients: Array = []
var _updates := 0
var _mismatches := 0
var _drops := 0
var _played := 0
var _failures: Array[String] = []
var _rng := RandomNumberGenerator.new()
var _room_code := ""


func _init() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures.append(what)
		printerr("[FAIL] " + what)


func _run() -> void:
	_rng.seed = 4
	var matches := int(OS.get_cmdline_user_args()[0]) if OS.get_cmdline_user_args().size() > 0 else 50
	_server = GameServer.new()
	_server.data_dir = "user://server_test"
	_server.send_checksums = true
	_server.bot_roll_delay = 0.0
	_server.bot_move_delay = 0.0
	_server.offline_grace = 0.15
	_server.turn_seconds = 3.0
	root.add_child(_server)
	_check(_server.start(PORT) == OK, "server starts")

	for i in range(4):
		var c: Node = load("res://autoload/NetClient.gd").new()
		c.player_id = ("%d" % (i + 1)).repeat(24)
		c.player_secret = ("%dabc" % i).repeat(12)
		c.player_name = "Bot%d" % i
		root.add_child(c)
		_clients.append(c)
		c.match_updated.connect(_on_update.bind(i))
		c.connect_to("ws://127.0.0.1:%d" % PORT)
	await _until(func() -> bool: return _clients.all(func(c: Node) -> bool: return c.online), 5.0, "all clients greeted")

	await _test_codes()
	await _test_cheating()

	# Private room of four
	_clients[0].create_room(4)
	await _until(func() -> bool: return not _clients[0].room.is_empty(), 3.0, "room created")
	_room_code = String(_clients[0].room["code"])
	for i in range(1, 4):
		_clients[i].join_room(_room_code)
	await _until(func() -> bool: return _clients[0].room["members"].size() == 4, 3.0, "everyone joined")

	for m in range(matches):
		await _until(func() -> bool: return _clients.any(func(c: Node) -> bool: return bool(c.room.get("host", false))), 5.0, "there is a host")
		for c in _clients:
			if bool(c.room.get("host", false)):
				c.start_match()
		var t := 0.0
		await _until(_server_playing, 5.0, "match %d starts" % m)
		while _server_playing() and t < 90.0:
			await process_frame
			t += root.get_process_delta_time()
			for i in range(4):
				_play(_clients[i])
			if _rng.randf() < 0.004:
				_drops += 1
				var c: Node = _clients[_rng.randi_range(0, 3)]
				if c._ws != null and _rng.randf() < 0.5:
					c._ws.close(4000, "test drop")
				elif c._ws != null:
					_cut(c)
			_rejoin_missing()
		if t >= 90.0:
			_check(false, "match %d finishes" % m)
			break
		_played += 1
		# Whoever was offline at the final whistle joins the room again for the next match.
		await _until(func() -> bool:
			_rejoin_missing()
			return _clients.all(func(c: Node) -> bool: return not c.room.is_empty() and c.room["members"].size() == 4), 8.0, "room is full again after match %d" % m)
	for c in _clients:
		c.leave_room()

	await _test_ranked()
	await _test_restart()
	print("online: %d matches, %d state updates compared, %d mismatches, %d dropped connections" % [_played, _updates, _mismatches, _drops])
	_check(_mismatches == 0, "server and clients agree on every state")
	_server.stop()
	print("[OK] online" if _failures.is_empty() else "[FAIL] online: %s" % [_failures])
	quit(0 if _failures.is_empty() else 1)


func _server_playing() -> bool:
	return _server._rooms.has(_room_code) and _server._rooms[_room_code]["engine"] != null


func _cut(c: Node) -> void:
	c._ws = null   # vanishes without a goodbye, like a phone losing signal
	c._down_since = c._clock
	c._schedule_retry()


func _rejoin_missing() -> void:
	for i in range(4):
		var c: Node = _clients[i]
		if c.online and c.room.is_empty() and not c.has_meta("joining"):
			c.set_meta("joining", true)
			if _server._rooms.has(_room_code):
				c.join_room(_room_code)
			create_timer(0.3).timeout.connect(func() -> void: c.remove_meta("joining"))


func _on_update(msg: Dictionary, i: int) -> void:
	_updates += 1
	var st := MatchState.from_dict(msg["state"])
	if st.checksum() != int(msg["sum"]):
		_mismatches += 1
	_clients[i].set_meta("acted", -1)


## Plays like a fast human: gadget, roll or move as soon as it is this client's turn.
func _play(c: Node) -> void:
	if not c.online or c.match_info.is_empty() or not bool(c.match_info.get("live", false)):
		# A client that was away for the final update still counts as finished.
		return
	var st := MatchState.from_dict(c.match_info["state"])
	if st.phase == MatchState.TurnPhase.MATCH_OVER or st.get_current_seat() != c.my_seat or c.get_meta("acted", -1) == st.match_version:
		return
	c.set_meta("acted", st.match_version)
	var eng := RulesEngine.create_default(1)
	var g := BotAI.choose_gadget_action(st, eng)
	if not g.is_empty():
		c.send_action({"a": "gadget", "gadget": g}, st.match_version)
	elif st.phase == MatchState.TurnPhase.AWAITING_ROLL:
		c.send_action({"a": "roll"}, st.match_version)
	else:
		c.send_action({"a": "move", "index": BotAI.choose_move_index(st, eng, _rng)}, st.match_version)


func _test_codes() -> void:
	for ip in ["192.168.1.7", "10.0.200.255", "172.16.0.1"]:
		_check(_clients[0].decode_lan_code(_clients[0].encode_lan_code(ip)) == ip, "LAN code round trip " + ip)
	_check(_clients[0].decode_lan_code(_clients[0].encode_lan_code("8.8.8.8")) == "", "LAN codes never lead to the internet")
	_check(GameServer.clean_name("  <b>Al\n\u0007ice</b>!  ") == "bAliceb", "names are cleaned")
	await process_frame


func _test_cheating() -> void:
	var a: Node = _clients[0]
	var b: Node = _clients[1]
	a.create_room(2)
	await _until(func() -> bool: return not a.room.is_empty(), 3.0, "duel room")
	b.join_room(String(a.room["code"]))
	await _until(func() -> bool: return a.room["members"].size() == 2, 3.0, "duel joined")
	b.start_match()   # not the host
	await create_timer(0.2).timeout
	_check(a.my_seat == -1, "only the host can start")
	a.start_match()
	await _until(func() -> bool: return a.my_seat >= 0 and b.my_seat >= 0, 3.0, "duel started")
	var room: Dictionary = _server._room_of(a.player_id)
	var st: MatchState = room["state"]
	var cur: Node = a if st.get_current_seat() == a.my_seat else b
	var other: Node = b if cur == a else a
	var v := st.match_version
	var junk := [
		{"t": "act", "version": v, "action": {"a": "roll"}},                        # not your turn
		{"t": "act", "version": "x", "action": 5}, {"t": "act"}, {"t": 7}, {"t": "emote", "id": 99},
		{"t": "join", "code": ["a"]}, {"t": "create", "size": {}}.merged({"t": "nonsense"}, true),
	]
	for j in junk:
		other._raw(j)
	cur._raw({"t": "act", "version": v, "action": {"a": "move", "index": 0}})       # has not rolled
	cur._raw({"t": "act", "version": v + 5, "action": {"a": "roll"}})               # wrong version
	cur._raw({"t": "act", "version": v, "action": {"a": "gadget", "gadget": {"gadget": "blaster", "target_token_id": 5}}})
	await create_timer(0.3).timeout
	_check(st.match_version == v, "illegal actions change nothing")
	cur._raw({"t": "act", "version": v, "action": {"a": "roll", "value": 6, "force": 6}})
	await create_timer(0.3).timeout
	_check(st.match_version > v, "a legal roll is accepted")
	# Someone else's id with the wrong secret
	var thief: Node = load("res://autoload/NetClient.gd").new()
	thief.player_id = a.player_id
	thief.player_secret = "wrong".repeat(10)
	root.add_child(thief)
	var refused := [false]
	thief.failed.connect(func(_t: String) -> void: refused[0] = true)
	thief.connect_to("ws://127.0.0.1:%d" % PORT)
	await _until(func() -> bool: return refused[0], 3.0, "a stolen id is refused")
	_check(a.online, "the real player stays connected")
	thief.queue_free()
	a.leave_room()
	b.leave_room()
	await create_timer(0.2).timeout
	_check(_server.room_count() == 0, "empty rooms are removed")


func _test_ranked() -> void:
	_server.max_messages_per_sec = 1000   # these two play far faster than any person
	await create_timer(0.3).timeout
	for i in range(2):
		_clients[i].quick_match(2)
	var t := 0.0
	while _clients[0].last_rating_change == 0 and t < 60.0:
		await process_frame
		t += root.get_process_delta_time()
		for i in range(2):
			_play(_clients[i])
	await create_timer(0.3).timeout
	var a: int = _clients[0].last_rating_change
	var b: int = _clients[1].last_rating_change
	_check(a != 0 and a == -b, "a ranked duel moves rating from loser to winner (%d / %d)" % [a, b])

	# Walking out halfway loses rating, and strangers never see a typed name.
	var quitter: String = _clients[1].player_id
	var before := int(_server._players[quitter]["rating"])
	for i in range(2):
		_clients[i].leave_room()
		_clients[i].last_rating_change = 0
	await create_timer(0.2).timeout
	for i in range(2):
		_clients[i].quick_match(2)
	await _until(func() -> bool: return bool(_clients[1].match_info.get("live", false)) and bool(_clients[0].match_info.get("live", false)), 5.0, "second duel starts")
	for seat in [0, 2]:
		_check(_clients[0].name_of(seat).begins_with("Thief "), "quick match hides typed names (%s)" % _clients[0].name_of(seat))
	_clients[1].leave_room()
	t = 0.0
	while _clients[0].last_rating_change == 0 and t < 60.0:
		await process_frame
		t += root.get_process_delta_time()
		_play(_clients[0])
	_check(_clients[0].last_rating_change > 0 and int(_server._players[quitter]["rating"]) < before, "quitting a ranked match costs rating (%d after %.0f s, %d -> %d)" % [_clients[0].last_rating_change, t, before, int(_server._players[quitter]["rating"])])

	_clients[1].send({"t": "forget"})
	await _until(func() -> bool: return not _clients[1].online, 3.0, "server answers a delete request")
	_check(not _server._players.has(quitter), "the server erases a player who asks")


## The server restarts in the middle of a match: phones must be told that it is over.
func _test_restart() -> void:
	var c: Node = _clients[0]
	c.leave_room()
	c.create_room(2)
	await _until(func() -> bool: return not c.room.is_empty(), 3.0, "room before the restart")
	c.start_match()
	await _until(func() -> bool: return bool(c.match_info.get("live", false)), 3.0, "match before the restart")
	var lost := [0]
	c.match_lost.connect(func() -> void: lost[0] += 1)
	_cut(c)
	await _until(func() -> bool: return c.online, 5.0, "back after a short drop")
	await create_timer(0.2).timeout
	_check(lost[0] == 0, "a short drop does not end the match")
	_server.stop()
	_server.queue_free()
	_server = GameServer.new()
	_server.data_dir = "user://server_test"
	root.add_child(_server)
	_check(_server.start(PORT) == OK, "server starts again")
	await _until(func() -> bool: return lost[0] > 0, 10.0, "the phone learns that its match is gone")
	_check(lost[0] == 1 and c.online, "told once, and online again")


func _until(cond: Callable, seconds: float, what: String) -> void:
	var t := 0.0
	while t < seconds:
		if cond.call():
			return
		await process_frame
		t += root.get_process_delta_time()
	_check(false, "timed out: " + what)
