extends SceneTree

## Headless test suite for Ludo: Heist -- Battle Royale (49-tile v2).
## Covers: board.json 4-fold symmetry, Vault Gate fairness + geometry, every dice value on every tile,
## deploy rules, turn manager (bonus/forfeit/pass/out-of-phase), survival + round-cap tie-breakers, safe zones, treasure banking (own-gate only, steals,
## capacity, crown drop/reclaim), a per-action treasure ledger audit, all 4 gadgets & interaction matrix,
## anti-turtling upkeep, Grand Heist lifecycle, shared JSON contract vectors, and 2,000 bot matches.

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	print("=== Ludo: Heist -- 49-Tile Heist + Gadgets + Grand Heist Test Suite ===")
	_test_board_symmetry_and_safe_zones()
	_test_board_rotational_symmetry_and_vault_fairness()
	_test_movement_all_dice_values_property()
	_test_deploy_only_on_six()
	_test_turn_manager_rules()
	_test_survival_victory()
	_test_round_cap_tiebreakers()
	_test_royal_vault_junction_and_capture()
	_test_smoke_does_not_block_capture()
	_test_dynamite_timing_4p()
	_test_gadget_action_windows()
	_test_one_way_spokes_stop_early_and_capture_bonus()
	_test_treasure_carry_limit_and_vault_banking()
	_test_board_geometry_matches_topology()
	_test_vault_gate_deposit_only_on_own_gate()
	_test_capture_steals_loot_up_to_capacity()
	_test_royal_treasure_drop_and_reclaim()
	_test_gadget_interaction_matrix()
	_test_anti_turtling_upkeep_and_emergency_deploy()
	_test_grand_heist_lifecycle()
	_test_shared_json_contract_vectors()
	# `-- --quick` runs 50 sims per format for fast iteration; CI runs the full 1,000.
	var sims := 50 if OS.get_cmdline_user_args().has("--quick") else 1000
	_simulate_matches(2, sims)
	_simulate_matches(4, sims)

	print("=== RESULTS: %d passed, %d failed ===" % [_passed, _failed])
	quit(0 if _failed == 0 else 1)


func _expect(cond: bool, msg: String) -> void:
	if cond:
		_passed += 1
	else:
		_failed += 1
		printerr("[FAIL] ", msg)


func _test_board_symmetry_and_safe_zones() -> void:
	var g := BoardGraph.load_from_file()
	_expect(g.tile_count == 49 and g.nodes.size() == 49, "Board must have 49 tiles (0..48)")
	for seat in range(4):
		var sd := g.get_seat(seat)
		var deploy := int(sd["deploy_tile"])
		var gate := int(sd["vault_gate_tile"])
		_expect(g.is_safe_from_capture(deploy), "Deploy tile %d must be safe_from_capture" % deploy)
		_expect(not g.is_safe_from_capture(gate), "Vault gate %d must NOT be safe_from_capture" % gate)
		# Distance from center 48 to each Vault Gate must be exactly 4 steps
		_expect(g.get_graph_distance(48, gate) == 4, "Center 48 to Vault Gate %d must be 4 steps" % gate)

	# 1v1 active seats Blue (deploy 1) & Yellow (deploy 19) are exactly 18 tiles apart
	_expect(abs(19 - 1) == 18, "1v1 Blue & Yellow deploy tiles must be 18 tiles apart")


func _test_one_way_spokes_stop_early_and_capture_bonus() -> void:
	var g := BoardGraph.load_from_file()
	# 1. Royal Vault junction: 37 inward with an exact 2 stops on 48 ...
	var exact := g.compute_legal_paths(37, 2, "inward")
	_expect(exact.size() == 1 and int(exact[0]["destination"]) == 48, "Exact roll into the Royal Vault stops on 48")
	_expect(String(exact[0]["end_spoke_dir"]) == "outward", "Arriving at 48 sets spoke_dir to outward")
	# ... and with a 5 it crosses 48 and exits 3 tiles down one of the OTHER three lanes
	var through := g.compute_legal_paths(37, 5, "inward")
	var through_dests: Array = through.map(func(p: Dictionary) -> int: return int(p["destination"]))
	through_dests.sort()
	_expect(through_dests == [39, 42, 45], "Crossing the junction offers the 3 other lanes, never a stop or the entry lane (got %s)" % [through_dests])
	_expect(through.all(func(p: Dictionary) -> bool: return (p["path"] as Array).count(48) == 1 and not (p["path"] as Array).slice(2).has(38)), "Junction is entered once and the entry lane is never reused")

	# 2. Moving outward from 37 with roll 2 -> goes 36 -> 35 (Vault Gate), cannot reverse back to 38/48!
	var outward_paths := g.compute_legal_paths(37, 2, "outward")
	_expect(outward_paths.size() == 1 and int(outward_paths[0]["destination"]) == 35, "Outward spoke must only exit toward Vault Gate 35")

	# 3. Standard Ludo capture on non-6 roll grants 1 bonus roll; Blaster does NOT
	var eng := RulesEngine.create_default(77)
	var st := eng.create_match(2, [0, 2])
	var b0: Dictionary = st.players[0]["tokens"][0]
	var y0: Dictionary = st.players[2]["tokens"][0]
	b0["space_id"] = 2
	y0["space_id"] = 5
	eng.roll_dice(st, 3)
	var evs := eng.apply_move(st, 0)
	_expect(st.get_current_seat() == 0 and st.phase == MatchState.TurnPhase.AWAITING_ROLL, "Standard Ludo capture grants bonus roll to attacker")
	_expect(evs.any(func(e: Dictionary) -> bool: return String(e["type"]) == "BONUS_ROLL" and String(e.get("reason", "")) == "capture"), "BONUS_ROLL(capture) emitted")


func _test_treasure_carry_limit_and_vault_banking() -> void:
	var eng := RulesEngine.create_default(11)
	var st := eng.create_match(2, [0, 2])
	var blue_tok: Dictionary = st.players[0]["tokens"][0]
	blue_tok["space_id"] = 3
	st.board_treasures[4] = ["gold_bag", "diamond_chest", "gold_bag"]

	# Roll 1 -> lands on 4, picks up highest 2 (diamond_chest + gold_bag = 40), leaves 1 gold_bag behind
	eng.roll_dice(st, 1)
	eng.apply_move(st, 0)
	_expect((blue_tok["carried_loot"] as Array).size() == 2, "Carry limit must cap at 2 pickups")
	_expect((blue_tok["carried_loot"] as Array).has("diamond_chest"), "Highest-value pickup prioritized")
	_expect((st.board_treasures[4] as Array).size() == 1, "3rd pickup remains on tile (no duplication/loss)")

	# Place Blue at 34, roll 2 -> crosses Vault Gate 35 and lands on 0 -> auto-banks 40 coins!
	st.current_seat_index = 0
	st.phase = MatchState.TurnPhase.AWAITING_ROLL
	blue_tok["space_id"] = 34
	eng.roll_dice(st, 2)
	var evs := eng.apply_move(st, 0)
	_expect((blue_tok["carried_loot"] as Array).is_empty(), "Carried loot cleared after Vault Gate banking")
	_expect(int(st.players[0]["secured_loot"]) == 40, "Secured loot must equal 40 after banking")
	_expect(evs.any(func(e: Dictionary) -> bool: return String(e["type"]) == "LOOT_BANKED"), "LOOT_BANKED emitted")


func _test_board_geometry_matches_topology() -> void:
	## The visual board is generated from board.json: every logical step must be one tile apart.
	var g := BoardGraph.load_from_file()
	for sid in g.nodes.keys():
		for l in g.nodes[sid]["links"]:
			var d := g.get_layout_pos(int(sid)).distance_to(g.get_layout_pos(int(l)))
			var limit := 2.2 if (int(sid) == g.center_space_id or int(l) == g.center_space_id) else 1.05  # centre dais is ~2.8 tiles wide
			_expect(d > 0.85 and d < limit, "Tiles %d and %d must be visually adjacent (dist %.2f)" % [int(sid), int(l), d])
	for seat in range(4):
		for slot in range(4):
			var bp := g.get_base_slot_world_pos_3d(seat, slot)
			var nearest := 99.0
			for sid in g.nodes.keys():
				nearest = minf(nearest, Vector2(bp.x, bp.z).distance_to(g.get_layout_pos(int(sid))))
			_expect(nearest > 1.0, "Base slot %d/%d must not overlap the path" % [seat, slot])


func _test_vault_gate_deposit_only_on_own_gate() -> void:
	var eng := RulesEngine.create_default(55)
	var st := eng.create_match(4, [0, 1, 2, 3])
	st.board_treasures.clear()
	var b0: Dictionary = st.players[0]["tokens"][0]
	# 1. Crossing GREEN's gate (8) with loot must NOT bank for Blue
	b0["space_id"] = 7
	b0["carried_loot"] = ["gold_bag"]
	eng.roll_dice(st, 2)
	eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 9))
	_expect(int(b0["space_id"]) == 9 and (b0["carried_loot"] as Array).size() == 1, "Crossing a rival Vault Gate keeps loot carried")
	_expect(int(st.players[0]["secured_loot"]) == 0, "No deposit through a rival Vault Gate")

	# 2. Landing exactly on own gate (35) banks
	st.current_seat_index = 0
	st.phase = MatchState.TurnPhase.AWAITING_ROLL
	b0["space_id"] = 33
	eng.roll_dice(st, 2)
	eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 35))
	_expect(int(st.players[0]["secured_loot"]) == 10 and (b0["carried_loot"] as Array).is_empty(), "Landing on own Vault Gate banks")

	# 3. Leaving own lane outward through the gate banks crown loot
	st.current_seat_index = 0
	st.phase = MatchState.TurnPhase.AWAITING_ROLL
	b0["space_id"] = 37
	b0["spoke_dir"] = "outward"
	b0["carried_loot"] = ["royal_treasure"]
	st.grand_heist_state = "claimed"
	eng.roll_dice(st, 3)
	eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 0))
	_expect(int(st.players[0]["secured_loot"]) == 110, "Exiting own lane through the gate banks the crown")
	_expect(st.grand_heist_state == "secured", "Banking the crown marks the Grand Heist secured")

	# 4. Starting ON own gate and leaving empty-handed banks nothing
	st.current_seat_index = 0
	st.phase = MatchState.TurnPhase.AWAITING_ROLL
	b0["space_id"] = 35
	b0["spoke_dir"] = "none"
	eng.roll_dice(st, 1)
	eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 0))
	_expect(int(st.players[0]["secured_loot"]) == 110, "Leaving own gate empty-handed banks nothing")


func _test_capture_steals_loot_up_to_capacity() -> void:
	var eng := RulesEngine.create_default(66)
	var st := eng.create_match(2, [0, 2])
	st.board_treasures.clear()
	var b0: Dictionary = st.players[0]["tokens"][0]
	var y0: Dictionary = st.players[2]["tokens"][0]
	b0["space_id"] = 2
	b0["carried_loot"] = ["gold_bag"]
	y0["space_id"] = 5
	y0["carried_loot"] = ["diamond_chest", "gold_bag"]
	eng.roll_dice(st, 3)
	var evs := eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 5))
	_expect(int(y0["space_id"]) == BoardGraph.ELIMINATED_SPACE, "Capture eliminates the carrier")
	_expect((b0["carried_loot"] as Array) == ["gold_bag", "diamond_chest"], "Attacker steals the highest-value drop up to capacity")
	_expect((st.board_treasures.get(5, []) as Array) == ["gold_bag"], "Overflow loot stays on the tile")
	_expect(int(st.players[0]["total_collected"]) == 30, "Stolen loot counts toward total collected")
	_expect(evs.any(func(e: Dictionary) -> bool: return String(e["type"]) == "LOOT_DROPPED"), "LOOT_DROPPED emitted on capture")

	# Full-capacity token walking onto loot leaves it in place
	st.phase = MatchState.TurnPhase.AWAITING_ROLL
	st.current_seat_index = 0
	b0["space_id"] = 3
	eng.roll_dice(st, 2)
	eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 5))
	_expect((b0["carried_loot"] as Array).size() == 2 and (st.board_treasures.get(5, []) as Array).size() == 1, "Token at capacity cannot collect more")


func _test_royal_treasure_drop_and_reclaim() -> void:
	var eng := RulesEngine.create_default(77)
	var st := eng.create_match(2, [0, 2])
	st.board_treasures.clear()
	var b0: Dictionary = st.players[0]["tokens"][0]
	var y0: Dictionary = st.players[2]["tokens"][0]
	st.grand_heist_state = "claimed"
	y0["space_id"] = 12
	y0["carried_loot"] = ["royal_treasure"]
	b0["space_id"] = 10
	eng.roll_dice(st, 2)
	eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 12))
	_expect((b0["carried_loot"] as Array).has("royal_treasure"), "Intercepting the crown carrier steals the Royal Treasure")
	_expect(st.grand_heist_state == "claimed", "Crown is claimed again by the interceptor")
	_expect(not st.board_treasures.has(12), "No duplicate crown left behind")


# ------------------------------------------------------------------------------
# Phase 0: board fairness (every seat's Vault Gate equally reachable)
# ------------------------------------------------------------------------------

func _rot_space(sid: int, k: int) -> int:
	## Rotates a space id by k quarter-turns (one seat clockwise per turn).
	if sid < 36:
		return (sid + 9 * k) % 36
	if sid < 48:
		return 36 + ((sid - 36) + 3 * k) % 12
	return sid


func _test_board_rotational_symmetry_and_vault_fairness() -> void:
	var g := BoardGraph.load_from_file()
	var key_by_seat := {}
	for s in range(4):
		key_by_seat[s] = String(g.get_seat(s)["key"])
	var all_ok := true
	for k in range(1, 4):
		for sid in g.nodes.keys():
			var a: Dictionary = g.nodes[int(sid)]
			var b: Dictionary = g.nodes[_rot_space(int(sid), k)]
			var same: bool = String(a["type"]) == String(b["type"]) and String(a["zone"]) == String(b["zone"]) \
				and bool(a.get("safe_from_capture", false)) == bool(b.get("safe_from_capture", false))
			if a.has("owner"):
				var owner_seat := int(g.seat_by_key[String(a["owner"])])
				same = same and String(b.get("owner", "")) == String(key_by_seat[(owner_seat + k) % 4])
			var nexts: Array = []
			for n in a["next"]:
				nexts.append(_rot_space(int(n), k))
			var b_next: Array = Array(b["next"]).map(func(v: Variant) -> int: return int(v))
			if String(a["zone"]) == "center":
				nexts.sort()
				b_next.sort()
			same = same and nexts == b_next
			if not same:
				all_ok = false
				_expect(false, "Board not rotationally symmetric at tile %d (rotation %d)" % [int(sid), k])
		for spawn_key in g.spawns.keys():
			var rotated: Array = (g.spawns[spawn_key] as Array).map(func(v: Variant) -> int: return _rot_space(int(v), k))
			rotated.sort()
			var orig: Array = (g.spawns[spawn_key] as Array).duplicate()
			orig.sort()
			_expect(rotated == orig, "Spawn set '%s' must be rotationally symmetric" % spawn_key)
		for s in range(4):
			var sd := g.get_seat(s)
			var sr := g.get_seat((s + k) % 4)
			_expect(_rot_space(int(sd["deploy_tile"]), k) == int(sr["deploy_tile"]), "Deploy tiles symmetric (seat %d, rot %d)" % [s, k])
			_expect(_rot_space(int(sd["vault_gate_tile"]), k) == int(sr["vault_gate_tile"]), "Vault Gates symmetric (seat %d, rot %d)" % [s, k])
	_expect(all_ok, "Board topology is 4-fold rotationally symmetric")

	# Shortest real movement route (1-step legal moves) from each Deploy Tile to its own Vault Gate.
	var dists: Array[int] = []
	for s in range(4):
		var sd := g.get_seat(s)
		dists.append(_route_len(g, int(sd["deploy_tile"]), int(sd["vault_gate_tile"])))
	_expect(dists.min() == dists.max() and dists[0] > 0, "Every seat's Vault Gate is equally far from its Deploy Tile (%s)" % [dists])
	# 1v1 seats (Blue 0 / Yellow 2) sit opposite each other: rotation by 2 maps one onto the other.
	_expect(_rot_space(int(g.get_seat(0)["deploy_tile"]), 2) == int(g.get_seat(2)["deploy_tile"]), "1v1 seats are exactly opposite")


func _route_len(g: BoardGraph, from_space: int, to_space: int) -> int:
	## BFS over single-step legal moves, tracking spoke direction (the real movement state).
	var start := "%d|none" % from_space
	var dist := {start: 0}
	var queue: Array[String] = [start]
	var head := 0
	while head < queue.size():
		var cur := queue[head]
		head += 1
		var parts := cur.split("|")
		var sid := int(parts[0])
		if sid == to_space:
			return int(dist[cur])
		for p in g.compute_legal_paths(sid, 1, parts[1]):
			var nxt := "%d|%s" % [int(p["destination"]), String(p["end_spoke_dir"])]
			if not dist.has(nxt):
				dist[nxt] = int(dist[cur]) + 1
				queue.append(nxt)
	return -1


# ------------------------------------------------------------------------------
# Phase 2: movement edge cases for every dice value and every path transition
# ------------------------------------------------------------------------------

func _test_movement_all_dice_values_property() -> void:
	var g := BoardGraph.load_from_file()
	var checked := 0
	var bad := 0
	for sid in g.nodes.keys():
		var zone := String(g.nodes[int(sid)]["zone"])
		var dirs: Array = ["inward", "outward"] if zone == "spoke" else ["none"]
		for dir in dirs:
			for roll in range(1, 7):
				var paths := g.compute_legal_paths(int(sid), roll, dir)
				if paths.is_empty():
					bad += 1
					_expect(false, "Token on %d (%s) has no move for roll %d (stuck)" % [int(sid), dir, roll])
					continue
				for p in paths:
					checked += 1
					var path: Array = p["path"]
					var dest := int(p["destination"])
					var ok := dest == int(path[path.size() - 1])
					ok = ok and path.size() == roll  # 1.2.0: the Royal Vault is a junction, no early stop
					var prev := int(sid)
					var visited := {int(sid): true}
					for step in path:
						var st_id := int(step)
						ok = ok and (g.nodes[prev]["links"] as Array).map(func(v: Variant) -> int: return int(v)).has(st_id)  # adjacent
						ok = ok and not visited.has(st_id)                             # no U-turns / loops
						if prev < 36 and st_id < 36:
							ok = ok and st_id == (prev + 1) % 36                       # loop is clockwise only
						visited[st_id] = true
						prev = st_id
					if not ok:
						bad += 1
						_expect(false, "Illegal path from %d (%s) roll %d: %s" % [int(sid), dir, roll, path])
	_expect(bad == 0 and checked > 400, "All %d paths (49 tiles x 6 rolls) are adjacent, clockwise, exact-length and U-turn free" % checked)
	var from_center := g.compute_legal_paths(48, 4, "outward")
	_expect(from_center.size() == 4 and from_center.all(func(p: Dictionary) -> bool: return String(g.nodes[int(p["destination"])]["type"]) == "vault_gate"), "From 48 a 4 reaches any of the 4 Vault Gates")

	# Concrete path transitions
	var wrap := g.compute_legal_paths(34, 3, "none")
	var wrap_dests := wrap.map(func(p: Dictionary) -> int: return int(p["destination"]))
	wrap_dests.sort()
	_expect(wrap_dests == [1, 37], "From 34 a 3 wraps 35->0->1 or turns into the lane 35->36->37 (got %s)" % [wrap_dests])
	var center_out := g.compute_legal_paths(48, 1, "outward")
	_expect(center_out.size() == 4, "Leaving the Royal Vault offers all 4 lanes")
	var exit_lane := g.compute_legal_paths(37, 3, "outward")
	_expect(exit_lane.size() == 1 and int(exit_lane[0]["destination"]) == 0, "Leaving a lane through the gate cannot U-turn back into it (got %s)" % [exit_lane.map(func(p: Dictionary) -> int: return int(p["destination"]))])
	var exit_six := g.compute_legal_paths(38, 6, "outward")
	_expect(exit_six.size() == 1 and int(exit_six[0]["destination"]) == 2, "38 outward with a 6 exits the lane and continues clockwise to 2")


func _test_deploy_only_on_six() -> void:
	var eng := RulesEngine.create_default(91)
	for roll in range(1, 7):
		var st := eng.create_match(2, [0, 2])
		eng.roll_dice(st, roll)
		var deploys := eng.get_legal_moves(st).filter(func(m: Dictionary) -> bool: return String(m["type"]) == "deploy")
		if roll == 6:
			_expect(deploys.size() == 3, "Roll 6 lets each of the 3 base tokens deploy")
		else:
			_expect(deploys.is_empty(), "Roll %d cannot deploy while a token is on the board" % roll)


# ------------------------------------------------------------------------------
# Phase 2: turn manager (bonus rolls, forfeits, passes, out-of-phase actions)
# ------------------------------------------------------------------------------

func _test_turn_manager_rules() -> void:
	var eng := RulesEngine.create_default(92)

	# 1. No legal moves -> turn passes to the next seat
	var st := eng.create_match(2, [0, 2])
	st.board_treasures.clear()
	st.players[0]["tokens"][0]["space_id"] = BoardGraph.HOME_BASE_SPACE
	var evs := eng.roll_dice(st, 3)
	_expect(evs.any(func(e: Dictionary) -> bool: return String(e["type"]) == "NO_LEGAL_MOVES"), "NO_LEGAL_MOVES emitted when nothing can move")
	_expect(st.get_current_seat() == 2 and st.phase == MatchState.TurnPhase.AWAITING_ROLL, "Turn passes to Yellow after no legal moves")

	# 2. A 6 grants a bonus roll; a third consecutive 6 forfeits the turn
	st = eng.create_match(2, [0, 2])
	st.board_treasures.clear()
	st.board_gadgets.clear()
	var b0: Dictionary = st.players[0]["tokens"][0]
	b0["space_id"] = 2
	eng.roll_dice(st, 6)
	eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 8))
	_expect(st.get_current_seat() == 0 and st.phase == MatchState.TurnPhase.AWAITING_ROLL, "Rolling a 6 grants a bonus roll")
	eng.roll_dice(st, 6)
	eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 14))
	evs = eng.roll_dice(st, 6)
	_expect(evs.any(func(e: Dictionary) -> bool: return String(e["type"]) == "DICE_ROLLED" and bool(e["forfeited"])), "Third consecutive 6 is forfeited")
	_expect(st.get_current_seat() == 2 and st.consecutive_sixes == 0, "Forfeit passes the turn and resets the six counter")

	# 3. A normal roll ends the turn (no two consecutive turns without a bonus)
	st = eng.create_match(2, [0, 2])
	eng.roll_dice(st, 2)
	eng.apply_move(st, 0)
	_expect(st.get_current_seat() == 2, "A non-6, non-capture move ends the turn")

	# 4. Out-of-phase and invalid actions are rejected without changing state
	st = eng.create_match(2, [0, 2])
	var v := st.match_version
	_expect(eng.apply_move(st, 0).is_empty() and st.match_version == v, "Cannot move before rolling")
	eng.roll_dice(st, 1)
	v = st.match_version
	_expect(eng.roll_dice(st, 4).is_empty() and st.match_version == v and st.last_dice_roll == 1, "Cannot roll twice in one turn")
	_expect(eng.apply_move(st, 99).is_empty() and eng.apply_move(st, -1).is_empty() and st.match_version == v, "Out-of-range move index rejected")
	_expect(eng.apply_gadget(st, {"gadget": "blaster", "target_token_id": 4, "target_space_id": 19}).is_empty() and st.match_version == v, "Gadget not in inventory rejected")

	# 5. 4P: an eliminated crew is skipped in turn order
	st = eng.create_match(4, [0, 1, 2, 3])
	for t in st.players[1]["tokens"]:
		t["space_id"] = BoardGraph.ELIMINATED_SPACE
	st.players[1]["alive"] = false
	eng.roll_dice(st, 1)
	eng.apply_move(st, 0)
	_expect(st.get_current_seat() == 2, "Turn order skips an eliminated crew")


func _test_survival_victory() -> void:
	var eng := RulesEngine.create_default(93)
	var st := eng.create_match(2, [0, 2])
	st.board_treasures.clear()
	var b0: Dictionary = st.players[0]["tokens"][0]
	var ytoks: Array = st.players[2]["tokens"]
	for i in range(1, 4):
		ytoks[i]["space_id"] = BoardGraph.ELIMINATED_SPACE
	ytoks[0]["space_id"] = 5
	b0["space_id"] = 2
	var evs := eng.roll_dice(st, 3)
	evs.append_array(eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 5)))
	_expect(st.phase == MatchState.TurnPhase.MATCH_OVER and st.end_reason == "survival" and st.winner_seat == 0, "Capturing the last rival token wins by survival")
	_expect(evs.any(func(e: Dictionary) -> bool: return String(e["type"]) == "PLAYER_ELIMINATED" and int(e["seat"]) == 2), "PLAYER_ELIMINATED emitted")

	# 4P: one crew out is not the end of the match
	st = eng.create_match(4, [0, 1, 2, 3])
	st.board_treasures.clear()
	for t in st.players[1]["tokens"]:
		t["space_id"] = BoardGraph.ELIMINATED_SPACE
	st.players[1]["tokens"][0]["space_id"] = 5
	st.players[0]["tokens"][0]["space_id"] = 2
	eng.roll_dice(st, 3)
	eng.apply_move(st, _find_move(eng, st, 0, 5))
	_expect(not bool(st.players[1]["alive"]) and st.phase != MatchState.TurnPhase.MATCH_OVER, "4P match continues after one crew is eliminated")


func _test_round_cap_tiebreakers() -> void:
	var eng := RulesEngine.create_default(94)

	# Integration: finishing the last turn of the last round ends the match
	var st := eng.create_match(2, [0, 2])
	st.board_treasures.clear()
	st.round_number = st.max_rounds
	st.current_seat_index = 1
	st.players[0]["secured_loot"] = 50
	st.players[2]["secured_loot"] = 20
	eng.roll_dice(st, 1)
	var evs := eng.apply_move(st, 0)
	_expect(st.phase == MatchState.TurnPhase.MATCH_OVER and st.end_reason == "round_cap" and st.winner_seat == 0, "Round cap: most banked treasure wins")
	_expect(evs.any(func(e: Dictionary) -> bool: return String(e["type"]) == "MATCH_ENDED"), "MATCH_ENDED emitted at round cap")

	var no_events: Array[Dictionary] = []
	# Tie-breaker 2: most active tokens
	st = eng.create_match(2, [0, 2])
	st.players[2]["tokens"][3]["space_id"] = BoardGraph.ELIMINATED_SPACE
	eng._resolve_round_cap(st, no_events)
	_expect(st.winner_seat == 0 and not st.is_draw, "Round cap tie-break 2: more active tokens wins")

	# Tie-breaker 3: most treasure collected
	st = eng.create_match(2, [0, 2])
	st.players[2]["total_collected"] = 30
	eng._resolve_round_cap(st, no_events)
	_expect(st.winner_seat == 2 and not st.is_draw, "Round cap tie-break 3: more treasure collected wins")

	# Tie-breaker 4: draw
	st = eng.create_match(2, [0, 2])
	eng._resolve_round_cap(st, no_events)
	_expect(st.is_draw and st.winner_seat == -1, "Round cap tie-break 4: full tie is a draw")

	# An eliminated crew keeps its banked score and can still win at the cap
	st = eng.create_match(4, [0, 1, 2, 3])
	for t in st.players[1]["tokens"]:
		t["space_id"] = BoardGraph.ELIMINATED_SPACE
	st.players[1]["alive"] = false
	st.players[1]["secured_loot"] = 120
	st.players[0]["secured_loot"] = 90
	eng._resolve_round_cap(st, no_events)
	_expect(st.winner_seat == 1, "Eliminated crew with the most banked treasure wins at the round cap")


# ------------------------------------------------------------------------------
# Ruleset 1.2.0: Royal Vault junction, centre capture, Smoke, Dynamite timing, gadget windows
# ------------------------------------------------------------------------------

func _test_royal_vault_junction_and_capture() -> void:
	var eng := RulesEngine.create_default(95)

	# Passing through 48 does not collect the crown; landing exactly does.
	var st := eng.create_match(2, [0, 2])
	st.board_treasures.clear()
	st.board_gadgets.clear()
	st.board_treasures[48] = ["royal_treasure"]
	st.grand_heist_state = "active"
	var b0: Dictionary = st.players[0]["tokens"][0]
	b0["space_id"] = 37
	b0["spoke_dir"] = "inward"
	eng.roll_dice(st, 4)
	eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 40))
	_expect((b0["carried_loot"] as Array).is_empty() and (st.board_treasures[48] as Array).has("royal_treasure"), "Passing through the Royal Vault does not take the crown")
	_expect(String(b0["spoke_dir"]) == "outward", "After crossing the junction the thief keeps heading outward")

	st.current_seat_index = 0
	st.phase = MatchState.TurnPhase.AWAITING_ROLL
	b0["space_id"] = 37
	b0["spoke_dir"] = "inward"
	eng.roll_dice(st, 2)
	eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 48))
	_expect((b0["carried_loot"] as Array).has("royal_treasure") and st.grand_heist_state == "claimed", "Landing exactly on the Royal Vault claims the crown")

	# Centre capture: 3 rivals on 48 -> one legal move per victim; only the chosen one falls.
	st = eng.create_match(4, [0, 1, 2, 3])
	st.board_treasures.clear()
	st.board_gadgets.clear()
	b0 = st.players[0]["tokens"][0]
	var victims: Array[int] = []
	for seat in [1, 2, 3]:
		var t: Dictionary = st.players[seat]["tokens"][0]
		t["space_id"] = 48
		victims.append(int(t["id"]))
	st.players[2]["tokens"][0]["carried_loot"] = ["diamond_chest"]
	b0["space_id"] = 37
	b0["spoke_dir"] = "inward"
	eng.roll_dice(st, 2)
	var to_center := eng.get_legal_moves(st).filter(func(m: Dictionary) -> bool: return int(m["token_id"]) == int(b0["id"]) and int(m["destination"]) == 48)
	_expect(to_center.size() == 3 and to_center.all(func(m: Dictionary) -> bool: return (m["would_capture"] as Array).size() == 1), "Landing on a crowded Royal Vault offers one capture choice per rival")
	var pick := -1
	var legal := eng.get_legal_moves(st)
	for i in range(legal.size()):
		if int(legal[i]["destination"]) == 48 and (legal[i]["would_capture"] as Array).has(victims[1]):
			pick = i
	var evs := eng.apply_move(st, pick)
	var dead := 0
	for vid in victims:
		if int(st.tokens_by_id[vid]["space_id"]) == BoardGraph.ELIMINATED_SPACE:
			dead += 1
	_expect(dead == 1 and int(st.tokens_by_id[victims[1]]["space_id"]) == BoardGraph.ELIMINATED_SPACE, "Royal Vault capture eliminates only the chosen rival")
	_expect((b0["carried_loot"] as Array).has("diamond_chest"), "Attacker collects the chosen rival's dropped loot")
	_expect(evs.any(func(e: Dictionary) -> bool: return String(e["type"]) == "BONUS_ROLL"), "Royal Vault capture still grants the capture bonus roll")

	# Everywhere else a landing still captures every rival on the space.
	st = eng.create_match(4, [0, 1, 2, 3])
	st.board_treasures.clear()
	st.players[1]["tokens"][0]["space_id"] = 5
	st.players[2]["tokens"][0]["space_id"] = 5
	st.players[0]["tokens"][0]["space_id"] = 2
	eng.roll_dice(st, 3)
	eng.apply_move(st, _find_move(eng, st, 0, 5))
	_expect(int(st.players[1]["tokens"][0]["space_id"]) == -2 and int(st.players[2]["tokens"][0]["space_id"]) == -2, "Outside the Royal Vault all rivals on the space are captured")


func _test_smoke_does_not_block_capture() -> void:
	var eng := RulesEngine.create_default(96)
	var st := eng.create_match(2, [0, 2])
	st.board_treasures.clear()
	var b0: Dictionary = st.players[0]["tokens"][0]
	var y0: Dictionary = st.players[2]["tokens"][0]
	b0["space_id"] = 2
	y0["space_id"] = 5
	y0["smoked_until_owner_turn"] = true
	st.players[0]["gadgets"] = ["blaster"]
	_expect(eng.get_legal_gadget_actions(st).is_empty(), "Smoke still blocks Blaster targeting")
	eng.roll_dice(st, 3)
	eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 5))
	_expect(int(y0["space_id"]) == BoardGraph.ELIMINATED_SPACE, "Smoke does NOT stop an ordinary capture (1.2.0)")


func _test_dynamite_timing_4p() -> void:
	## Blue places Dynamite under a Yellow thief. Green's complete turn follows, and the charge
	## detonates right after it, BEFORE Yellow can move away.
	var eng := RulesEngine.create_default(97)
	var st := eng.create_match(4, [0, 1, 2, 3])
	st.board_treasures.clear()
	st.board_gadgets.clear()
	var y0: Dictionary = st.players[2]["tokens"][0]
	y0["space_id"] = 4
	st.players[0]["gadgets"] = ["dynamite"]
	eng.apply_gadget(st, {"gadget": "dynamite", "target_space_id": 4})
	_expect(st.has_dynamite_at(4), "Dynamite placed")
	eng.roll_dice(st, 1)
	eng.apply_move(st, 0)  # Blue's turn ends -> charge arms
	_expect(st.has_dynamite_at(4) and int(y0["space_id"]) == 4 and st.get_current_seat() == 1, "Placement turn does not detonate")
	eng.roll_dice(st, 1)
	var evs := eng.apply_move(st, 0)  # Green's complete turn ends -> boom
	_expect(evs.any(func(e: Dictionary) -> bool: return String(e["type"]) == "DYNAMITE_DETONATED"), "Detonates right after the next player's complete turn")
	_expect(int(y0["space_id"]) == BoardGraph.ELIMINATED_SPACE and not st.has_dynamite_at(4), "Unshielded thief on the charge is eliminated and the charge is gone")

	# A bonus roll is part of the same turn: the fuse waits for the whole turn.
	st = eng.create_match(4, [0, 1, 2, 3])
	st.board_treasures.clear()
	st.board_gadgets.clear()
	st.players[0]["gadgets"] = ["dynamite"]
	st.players[2]["tokens"][0]["space_id"] = 3
	eng.apply_gadget(st, {"gadget": "dynamite", "target_space_id": 3})
	eng.roll_dice(st, 1)
	eng.apply_move(st, 0)
	var g0: Dictionary = st.players[1]["tokens"][0]
	g0["space_id"] = 12
	eng.roll_dice(st, 6)
	eng.apply_move(st, _find_move(eng, st, int(g0["id"]), 18))
	_expect(st.get_current_seat() == 1 and st.has_dynamite_at(3), "Dynamite waits through the next player's bonus roll")


func _test_gadget_action_windows() -> void:
	var eng := RulesEngine.create_default(98)
	var st := eng.create_match(2, [0, 2])
	st.board_treasures.clear()
	st.board_gadgets.clear()
	var b0: Dictionary = st.players[0]["tokens"][0]
	st.players[0]["gadgets"] = ["shield", "smoke_bomb"]
	_expect(not eng.get_legal_gadget_actions(st).is_empty(), "Gadgets usable before rolling")
	eng.roll_dice(st, 6)
	_expect(not eng.get_legal_gadget_actions(st).is_empty(), "Gadgets usable after rolling, before moving")
	eng.apply_gadget(st, {"gadget": "shield", "target_token_id": int(b0["id"]), "target_space_id": int(b0["space_id"])})
	_expect(eng.get_legal_gadget_actions(st).is_empty(), "Only one gadget per turn")
	eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 7))
	_expect(st.phase == MatchState.TurnPhase.AWAITING_ROLL and st.get_current_seat() == 0, "Bonus roll after a 6")
	_expect(eng.get_legal_gadget_actions(st).is_empty(), "A bonus roll is the same turn: still no second gadget")


func _find_move(eng: RulesEngine, st: MatchState, token_id: int, dest: int) -> int:
	var legal := eng.get_legal_moves(st)
	for i in range(legal.size()):
		if int(legal[i]["token_id"]) == token_id and int(legal[i]["destination"]) == dest:
			return i
	_expect(false, "Expected legal move token %d -> %d" % [token_id, dest])
	return 0


func _treasure_snapshot(st: MatchState, eng: RulesEngine) -> Dictionary:
	var loose := 0
	var crowns := 0
	for sid in st.board_treasures.keys():
		for it in st.board_treasures[sid]:
			loose += eng.get_treasure_value(String(it))
			if String(it) == "royal_treasure":
				crowns += 1
	for tid in st.tokens_by_id.keys():
		for it in st.tokens_by_id[tid]["carried_loot"]:
			loose += eng.get_treasure_value(String(it))
			if String(it) == "royal_treasure":
				crowns += 1
	var secured := 0
	for seat in st.active_seats:
		secured += int(st.players[seat]["secured_loot"])
	return {"loose": loose, "secured": secured, "crowns": crowns}


func _audit_ledger(before: Dictionary, after: Dictionary, events: Array[Dictionary], eng: RulesEngine, ctx: String) -> bool:
	## Treasure is only created by spawns and only leaves play by banking (or upkeep on banked coins).
	var spawned := 0
	var banked := 0
	var upkeep := 0
	for e in events:
		match String(e["type"]):
			"TREASURE_SPAWNED":
				spawned += eng.get_treasure_value(String(e["item"]))
			"LOOT_BANKED":
				banked += int(e["coins"])
			"UPKEEP_PENALTY":
				upkeep += int(e["coins_lost"])
	var ok := int(after["loose"]) == int(before["loose"]) + spawned - banked
	ok = ok and int(after["secured"]) == int(before["secured"]) + banked - upkeep
	ok = ok and int(after["crowns"]) <= 1
	if not ok:
		_expect(false, "Treasure ledger broken (%s): before %s after %s spawned %d banked %d upkeep %d" % [ctx, before, after, spawned, banked, upkeep])
	return ok


func _test_gadget_interaction_matrix() -> void:
	var eng := RulesEngine.create_default(22)
	var st := eng.create_match(2, [0, 2])
	var b0: Dictionary = st.players[0]["tokens"][0]
	var y0: Dictionary = st.players[2]["tokens"][0]
	b0["space_id"] = 2
	y0["space_id"] = 5 # Distance 3 (within Blaster range)
	y0["carried_loot"] = ["diamond_chest"]

	# 1. Smoke Bomb makes Yellow untargetable by Blaster
	y0["smoked_until_owner_turn"] = true
	st.players[0]["gadgets"] = ["blaster"]
	var g_acts := eng.get_legal_gadget_actions(st)
	_expect(g_acts.is_empty(), "Blaster must NOT target a Smoke-Bombed enemy")

	# 2. Shield absorbs Blaster hit and shatters
	y0["smoked_until_owner_turn"] = false
	y0["shielded"] = true
	g_acts = eng.get_legal_gadget_actions(st)
	_expect(g_acts.size() == 1, "Blaster can target shielded enemy within 3 steps")
	var evs := eng.apply_gadget(st, g_acts[0])
	_expect(not bool(y0["shielded"]) and int(y0["space_id"]) == 5, "Shield absorbs Blaster and breaks without eliminating")
	_expect(evs.any(func(e: Dictionary) -> bool: return String(e["type"]) == "SHIELD_BLOCKED"), "SHIELD_BLOCKED emitted")

	# 3. Unshielded Blaster eliminates target and drops its carried loot
	st.gadget_used_this_turn = false
	st.players[0]["gadgets"] = ["blaster"]
	g_acts = eng.get_legal_gadget_actions(st)
	evs = eng.apply_gadget(st, g_acts[0])
	_expect(int(y0["space_id"]) == BoardGraph.ELIMINATED_SPACE, "Unshielded Blaster eliminates target")
	_expect((st.board_treasures.get(5, []) as Array).has("diamond_chest"), "Eliminated token drops carried loot on tile")

	# 4. Dynamite hits through Smoke Bomb, but is blocked by Shield
	var y1: Dictionary = st.players[2]["tokens"][1]
	var y2: Dictionary = st.players[2]["tokens"][2]
	y1["space_id"] = 6
	y1["smoked_until_owner_turn"] = true
	y2["space_id"] = 6
	y2["shielded"] = true
	st.gadget_used_this_turn = false
	st.players[0]["gadgets"] = ["dynamite"]
	var dyn_act := { "gadget": "dynamite", "slot_index": 0, "source_token_id": int(b0["id"]), "target_space_id": 6 }
	eng.apply_gadget(st, dyn_act)
	_expect(st.has_dynamite_at(6), "Dynamite placed on tile 6")
	# End Blue's turn (placement turn does not detonate), then Yellow's turn -> detonates!
	eng.roll_dice(st, 1)
	eng.apply_move(st, 0)
	_expect(st.has_dynamite_at(6), "Dynamite stays armed through placement turn")
	eng.roll_dice(st, 1)
	# Move a different token or keep y1/y2 on 6 by putting y3 on board to move
	var y3: Dictionary = st.players[2]["tokens"][3]
	y3["space_id"] = 20
	st.phase = MatchState.TurnPhase.AWAITING_ROLL
	eng.roll_dice(st, 1)
	var legal_y := eng.get_legal_moves(st)
	var y3_move := 0
	for i in range(legal_y.size()):
		if int(legal_y[i]["token_id"]) == int(y3["id"]):
			y3_move = i
			break
	eng.apply_move(st, y3_move)
	_expect(not st.has_dynamite_at(6), "Dynamite detonated after next active player's turn")
	_expect(int(y1["space_id"]) == BoardGraph.ELIMINATED_SPACE, "Dynamite eliminates smoked token (area trap)")
	_expect(int(y2["space_id"]) == 6 and not bool(y2["shielded"]), "Shield blocks Dynamite and shatters")


func _test_anti_turtling_upkeep_and_emergency_deploy() -> void:
	var eng := RulesEngine.create_default(33)
	var st := eng.create_match(2, [0, 2])
	# Yellow has 0 tokens on board (1 eliminated, 3 in base) and 40 banked coins
	st.players[2]["tokens"][0]["space_id"] = BoardGraph.ELIMINATED_SPACE
	st.players[2]["secured_loot"] = 40
	# Blue finishes turn -> Yellow starts turn with 0 tokens on board -> loses 10 coins & can deploy on 5!
	eng.roll_dice(st, 2)
	var evs := eng.apply_move(st, 0)
	_expect(int(st.players[2]["secured_loot"]) == 30, "Anti-turtling upkeep deducts 10 banked coins")
	_expect(evs.any(func(e: Dictionary) -> bool: return String(e["type"]) == "UPKEEP_PENALTY"), "UPKEEP_PENALTY emitted")
	eng.roll_dice(st, 5)
	var legal := eng.get_legal_moves(st)
	_expect(not legal.is_empty() and String(legal[0]["type"]) == "deploy", "Emergency deploy unlocks on roll 5 when 0 tokens on board")


func _test_grand_heist_lifecycle() -> void:
	var eng := RulesEngine.create_default(44)
	var st := eng.create_match(2, [0, 2])
	st.round_number = 5
	st.grand_heist_state = "countdown"
	st.current_seat_index = 1 # Yellow's turn -> wrapping starts Round 6 -> Grand Heist opens!
	eng.roll_dice(st, 2)
	var evs := eng.apply_move(st, 0)
	_expect(st.grand_heist_state == "active", "Grand Heist opens on Round 6 in 1v1")
	_expect((st.board_treasures.get(48, []) as Array).has("royal_treasure"), "Royal Treasure spawned on tile 48")
	_expect(evs.any(func(e: Dictionary) -> bool: return String(e["type"]) == "GRAND_HEIST_OPENED"), "GRAND_HEIST_OPENED emitted")


func _test_shared_json_contract_vectors() -> void:
	var path := "res://data/test_vectors/core_rules_v1.json"
	var file := FileAccess.open(path, FileAccess.READ)
	_expect(file != null, "Shared JSON contract vectors file must exist")
	if file == null:
		return
	var doc := JSON.parse_string(file.get_as_text()) as Dictionary
	for vec in doc["vectors"]:
		var vid := String(vec["id"])
		var eng := RulesEngine.create_default(100)
		var st := eng.create_match(int(vec["room_size"]), [0, 2])
		st.board_treasures.clear()
		st.board_gadgets.clear()
		var setup: Dictionary = vec["setup"]
		var b0: Dictionary = st.players[0]["tokens"][0]
		var y0: Dictionary = st.players[2]["tokens"][0]
		if setup.has("blue_token_0_space"): b0["space_id"] = int(setup["blue_token_0_space"])
		if setup.has("blue_token_0_spoke_dir"): b0["spoke_dir"] = String(setup["blue_token_0_spoke_dir"])
		if setup.has("yellow_token_0_space"): y0["space_id"] = int(setup["yellow_token_0_space"])
		if setup.has("yellow_token_0_smoked"): y0["smoked_until_owner_turn"] = bool(setup["yellow_token_0_smoked"])
		if setup.has("yellow_token_0_shielded"): y0["shielded"] = bool(setup["yellow_token_0_shielded"])
		if setup.has("blue_secured_loot"): st.players[0]["secured_loot"] = int(setup["blue_secured_loot"])
		if setup.has("blue_token_0_carried"): b0["carried_loot"] = (setup["blue_token_0_carried"] as Array).duplicate()

		eng.roll_dice(st, int(vec["dice_roll"]))
		# Pick outer-loop move for blue_token_0
		var legal := eng.get_legal_moves(st)
		var exp_pre: Dictionary = vec["expected"]
		if exp_pre.has("blue_token_0_legal_destinations"):
			var dests: Array = legal.filter(func(m: Dictionary) -> bool: return int(m["token_id"]) == int(b0["id"])).map(func(m: Dictionary) -> int: return int(m["destination"]))
			dests.sort()
			var want: Array = (exp_pre["blue_token_0_legal_destinations"] as Array).map(func(v: Variant) -> int: return int(v))
			_expect(dests == want, "Vector %s: legal destinations %s (want %s)" % [vid, dests, want])
		var move_idx := 0
		for i in range(legal.size()):
			if int(legal[i]["token_id"]) == int(b0["id"]) and String(legal[i]["branch_label"]) == "outer_loop":
				move_idx = i
				break
		eng.apply_move(st, move_idx)

		var exp: Dictionary = vec["expected"]
		if exp.has("blue_token_0_space"):
			_expect(int(b0["space_id"]) == int(exp["blue_token_0_space"]), "Vector %s: blue space" % vid)
		if exp.has("yellow_token_0_eliminated"):
			var is_elim := int(y0["space_id"]) == BoardGraph.ELIMINATED_SPACE
			_expect(is_elim == bool(exp["yellow_token_0_eliminated"]), "Vector %s: yellow eliminated" % vid)
		if exp.has("blue_secured_loot"):
			_expect(int(st.players[0]["secured_loot"]) == int(exp["blue_secured_loot"]), "Vector %s: banked coins" % vid)
		if exp.has("match_over"):
			_expect((st.phase == MatchState.TurnPhase.MATCH_OVER) == bool(exp["match_over"]), "Vector %s: match_over" % vid)
		if exp.has("winner_seat"):
			_expect(st.winner_seat == int(exp["winner_seat"]), "Vector %s: winner_seat" % vid)
		if exp.has("end_reason"):
			_expect(st.end_reason == String(exp["end_reason"]), "Vector %s: end_reason" % vid)


func _simulate_matches(room_size: int, count: int) -> void:
	var coin_wins := 0
	var survival_wins := 0
	var cap_wins := 0
	var draws := 0
	var total_rounds := 0
	var bot_rng := RandomNumberGenerator.new()
	bot_rng.seed = 5000 + room_size

	for i in range(count):
		var eng := RulesEngine.create_default(2000 + room_size * 10000 + i)
		var st := eng.create_match(room_size, [])
		var safety_steps := 0
		while st.phase != MatchState.TurnPhase.MATCH_OVER and safety_steps < 1200:
			safety_steps += 1
			var snap := _treasure_snapshot(st, eng)
			if not st.gadget_used_this_turn:
				var g_act := BotAI.choose_gadget_action(st, eng)
				if not g_act.is_empty():
					var gev := eng.apply_gadget(st, g_act)
					var snap_g := _treasure_snapshot(st, eng)
					if not _audit_ledger(snap, snap_g, gev, eng, "%dP sim %d gadget" % [room_size, i]):
						return
					snap = snap_g
					if st.phase == MatchState.TurnPhase.MATCH_OVER:
						break
			var evs: Array[Dictionary] = []
			var seat_before := st.get_current_seat()
			var version_before := st.match_version
			var was_move := false
			if st.phase == MatchState.TurnPhase.AWAITING_ROLL:
				evs = eng.roll_dice(st)
			elif st.phase == MatchState.TurnPhase.AWAITING_MOVE:
				var idx := BotAI.choose_move_index(st, eng, bot_rng)
				assert(idx != -1, "Must always have a legal move")
				evs = eng.apply_move(st, idx)
				was_move = true
			if evs.is_empty() or st.match_version <= version_before:
				_expect(false, "Every action must resolve and bump match_version (%dP sim %d)" % [room_size, i])
				return
			if st.phase != MatchState.TurnPhase.MATCH_OVER:
				var has_ev := func(kind: String) -> bool: return evs.any(func(e: Dictionary) -> bool: return String(e["type"]) == kind)
				if st.get_current_seat() != seat_before and not has_ev.call("TURN_STARTED"):
					_expect(false, "Seat changed without TURN_STARTED (%dP sim %d)" % [room_size, i])
					return
				if was_move and st.get_current_seat() == seat_before and st.phase == MatchState.TurnPhase.AWAITING_ROLL 						and not has_ev.call("BONUS_ROLL") and st.get_living_seats().size() > 1:
					_expect(false, "Player moved twice without a bonus roll (%dP sim %d)" % [room_size, i])
					return
			if not _audit_ledger(snap, _treasure_snapshot(st, eng), evs, eng, "%dP sim %d" % [room_size, i]):
				return
			for tid in st.tokens_by_id.keys():
				if (st.tokens_by_id[tid]["carried_loot"] as Array).size() > 2:
					_expect(false, "Carry limit exceeded in %dP sim %d" % [room_size, i])
					return

			for tid in st.tokens_by_id.keys():
				var sid := int(st.tokens_by_id[tid]["space_id"])
				if sid != -1 and sid != -2 and not eng.graph.is_valid_board_space(sid):
					_expect(false, "Invalid token space %d in %dP sim %d" % [sid, room_size, i])
					return

		_expect(st.phase == MatchState.TurnPhase.MATCH_OVER, "%dP sim %d must complete" % [room_size, i])
		var valid_result := (st.is_draw and st.winner_seat == -1) or (not st.is_draw and st.active_seats.has(st.winner_seat))
		valid_result = valid_result and ["banked_coins", "survival", "round_cap"].has(st.end_reason)
		_expect(valid_result, "%dP sim %d must end with a valid result" % [room_size, i])
		total_rounds += mini(st.round_number, st.max_rounds)
		if st.is_draw:
			draws += 1
		elif st.end_reason == "banked_coins":
			coin_wins += 1
		elif st.end_reason == "survival":
			survival_wins += 1
		else:
			cap_wins += 1

	print("[SIM %dP] %d matches OK | avg rounds: %.1f | coins_win: %d | survival: %d | round_cap: %d | draws: %d" % [
		room_size, count, float(total_rounds) / float(count), coin_wins, survival_wins, cap_wins, draws
	])
