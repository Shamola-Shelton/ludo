extends SceneTree

## Headless test suite for Ludo: Heist -- Battle Royale (49-tile v2).
## Covers: board.json 4-fold symmetry, Vault Gate fairness + geometry, every dice value on every tile,
## deploy rules, turn manager (bonus/forfeit/pass/out-of-phase), survival + round-cap tie-breakers, safe zones, treasure banking (own-gate only, steals,
## capacity, crown drop/reclaim), a per-action treasure ledger audit, all 4 gadgets & interaction matrix,
## anti-turtling upkeep, Grand Heist lifecycle, shared JSON contract vectors, double loot, weekly heists, state round trips, the profile and
## shop, translations, and 2,000 bot matches.

var _passed: int = 0
var _failed: int = 0


func _init() -> void:
	print("=== Ludo: Heist -- 49-Tile Heist + Gadgets + Grand Heist Test Suite ===")
	_test_board_symmetry_and_safe_zones()
	_test_board_rotational_symmetry_and_vault_fairness()
	_test_movement_all_dice_values_property()
	_test_deploy_roll_values()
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
	_test_gadget_attack_defence_matrix()
	_test_gadget_edge_cases()
	_test_anti_turtling_upkeep_and_emergency_deploy()
	_test_grand_heist_lifecycle()
	_test_shared_json_contract_vectors()
	_test_double_loot()
	_test_crown_return()
	_test_state_round_trip()
	_test_weekly_heists()
	_test_master_heist()
	_test_profile_and_shop()
	_test_translations()
	_test_baked_meshes()
	_test_lessons()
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
			# The centre dais is tall, so its N/S neighbours sit further away than its E/W ones.
			# North/south lanes cover the long axis with 3 tiles, so those tiles are 1.6 long.
			var limit := 1.4
			if int(sid) == g.center_space_id or int(l) == g.center_space_id:
				limit = 2.8
			elif int(sid) >= 36 and int(l) >= 36:
				limit = 1.65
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


func _empty_board(st: MatchState, seat: int) -> void:
	for t in st.players[seat]["tokens"]:
		if int(t["space_id"]) != BoardGraph.ELIMINATED_SPACE:
			t["space_id"] = BoardGraph.HOME_BASE_SPACE


func _test_deploy_roll_values() -> void:
	var eng := RulesEngine.create_default(91)
	for roll in range(1, 7):
		var st := eng.create_match(2, [0, 2])
		eng.roll_dice(st, roll)
		var deploys := eng.get_legal_moves(st).filter(func(m: Dictionary) -> bool: return String(m["type"]) == "deploy")
		if roll >= 5:
			_expect(deploys.size() == 2, "Roll %d lets each of the 2 base tokens deploy" % roll)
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
	_empty_board(st, 0)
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

	# The middle follows the same rule as any other space: everyone standing there is caught.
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
	_expect(to_center.size() == 1 and (to_center[0]["would_capture"] as Array).size() == 3, "Landing on a crowded Royal Vault is one move that catches everybody")
	var evs := eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 48))
	var dead := 0
	for vid in victims:
		if int(st.tokens_by_id[vid]["space_id"]) == BoardGraph.ELIMINATED_SPACE:
			dead += 1
	_expect(dead == 3, "Royal Vault capture eliminates every rival there")
	_expect((b0["carried_loot"] as Array).has("diamond_chest"), "Attacker collects the dropped loot")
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
	var delivered := 0  # the same loot at face value; double rounds pay more than this
	var upkeep := 0
	for e in events:
		match String(e["type"]):
			"TREASURE_SPAWNED":
				spawned += eng.get_treasure_value(String(e["item"]))
			"LOOT_BANKED":
				banked += int(e["coins"])
				for item in e["items"]:
					delivered += eng.get_treasure_value(String(item))
			"UPKEEP_PENALTY":
				upkeep += int(e["coins_lost"])
	var ok := int(after["loose"]) == int(before["loose"]) + spawned - delivered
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


## Phase 4: every attack against every defence. 4P so the target's Smoke is still active when
## Dynamite detonates (Blue places, Green's turn passes, the charge goes off before Yellow moves).
func _test_gadget_attack_defence_matrix() -> void:
	var expected := {
		"capture":  {"none": "eliminated", "shield": "eliminated", "smoke": "eliminated", "shield+smoke": "eliminated"},
		"blaster":  {"none": "eliminated", "shield": "shield_broken", "smoke": "untargetable", "shield+smoke": "untargetable"},
		"dynamite": {"none": "eliminated", "shield": "shield_broken", "smoke": "eliminated", "shield+smoke": "shield_broken"},
	}
	for attack in expected.keys():
		for defence in ["none", "shield", "smoke", "shield+smoke"]:
			var got := _run_attack(String(attack), defence)
			_expect(got == String(expected[attack][defence]),
				"Gadget matrix: %s vs %s should be %s, got %s" % [attack, defence, expected[attack][defence], got])


func _run_attack(attack: String, defence: String) -> String:
	var eng := RulesEngine.create_default(300)
	var st := eng.create_match(4, [0, 1, 2, 3])
	st.board_treasures.clear()
	st.board_gadgets.clear()
	var b0: Dictionary = st.players[0]["tokens"][0]
	var y0: Dictionary = st.players[2]["tokens"][0]
	b0["space_id"] = 2
	y0["space_id"] = 5
	y0["carried_loot"] = ["diamond_chest"]
	y0["shielded"] = defence.contains("shield")
	y0["smoked_until_owner_turn"] = defence.contains("smoke")
	match attack:
		"capture":
			eng.roll_dice(st, 3)
			eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 5))
		"blaster":
			st.players[0]["gadgets"] = ["blaster"]
			var acts := eng.get_legal_gadget_actions(st).filter(
				func(a: Dictionary) -> bool: return int(a["target_token_id"]) == int(y0["id"]))
			if acts.is_empty():
				return "untargetable"
			eng.apply_gadget(st, acts[0])
		"dynamite":
			st.players[0]["gadgets"] = ["dynamite"]
			eng.apply_gadget(st, {"gadget": "dynamite", "target_space_id": 5})
			eng.roll_dice(st, 1)
			eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 3))
			eng.roll_dice(st, 1)
			eng.apply_move(st, 0)  # Green's whole turn -> detonation
			if st.get_current_seat() != 2 or st.has_dynamite_at(5):
				return "dynamite_did_not_fire_before_yellow"
	if int(y0["space_id"]) == BoardGraph.ELIMINATED_SPACE:
		# Loot must never vanish: dropped on 5 or picked up by the capturing thief.
		var on_tile := (st.board_treasures.get(5, []) as Array).has("diamond_chest")
		if not on_tile and not (b0["carried_loot"] as Array).has("diamond_chest"):
			return "eliminated_but_loot_lost"
		return "eliminated"
	if defence.contains("shield") and not bool(y0["shielded"]):
		return "shield_broken"
	return "unharmed"


func _test_gadget_edge_cases() -> void:
	var eng := RulesEngine.create_default(301)

	# A Shield lasts across turns until it is hit, and absorbs exactly one hit.
	var st := eng.create_match(2, [0, 2])
	st.board_treasures.clear()
	st.board_gadgets.clear()
	var b0: Dictionary = st.players[0]["tokens"][0]
	var y0: Dictionary = st.players[2]["tokens"][0]
	b0["space_id"] = 2
	y0["space_id"] = 5
	y0["shielded"] = true
	var movers := {0: st.players[0]["tokens"][1], 2: st.players[2]["tokens"][1]}
	movers[0]["space_id"] = 20
	movers[2]["space_id"] = 30
	for i in range(4):  # two full rounds; each side moves its other thief one step
		var mover: Dictionary = movers[st.get_current_seat()]
		eng.roll_dice(st, 1)
		eng.apply_move(st, _find_move(eng, st, int(mover["id"]), int(mover["space_id"]) + 1))
	_expect(bool(y0["shielded"]) and st.get_current_seat() == 0, "Shield persists across turns until it is hit")
	st.players[0]["gadgets"] = ["blaster"]
	eng.apply_gadget(st, {"gadget": "blaster", "target_token_id": int(y0["id"]), "target_space_id": 5})
	_expect(not bool(y0["shielded"]) and int(y0["space_id"]) == 5, "First Blaster hit breaks the shield")
	st.gadget_used_this_turn = false
	st.players[0]["gadgets"] = ["blaster"]
	eng.apply_gadget(st, {"gadget": "blaster", "target_token_id": int(y0["id"]), "target_space_id": 5})
	_expect(int(y0["space_id"]) == BoardGraph.ELIMINATED_SPACE, "A broken shield does not absorb a second hit")

	# Smoke lasts through rivals' turns and expires at the start of its owner's next turn.
	st = eng.create_match(2, [0, 2])
	st.board_treasures.clear()
	st.board_gadgets.clear()
	y0 = st.players[2]["tokens"][0]
	y0["smoked_until_owner_turn"] = true
	eng.roll_dice(st, 1)
	eng.apply_move(st, 0)
	_expect(st.get_current_seat() == 2 and not bool(y0["smoked_until_owner_turn"]), "Smoke expires when its owner's next turn starts")

	# Blaster never targets your own thieves, but works on a Deploy Tile.
	st = eng.create_match(2, [0, 2])
	st.board_treasures.clear()
	st.board_gadgets.clear()
	b0 = st.players[0]["tokens"][0]
	var b1: Dictionary = st.players[0]["tokens"][1]
	y0 = st.players[2]["tokens"][0]
	b0["space_id"] = 16
	b1["space_id"] = 17
	st.players[0]["gadgets"] = ["blaster"]
	var targets := eng.get_legal_gadget_actions(st).map(func(a: Dictionary) -> int: return int(a["target_token_id"]))
	_expect(not targets.has(int(b1["id"])), "Blaster cannot target your own thief")
	_expect(targets.has(int(y0["id"])), "Blaster can target a rival on its Deploy Tile (gadgets work there)")

	# Only one Dynamite charge per space.
	st.players[0]["gadgets"] = ["dynamite"]
	st.dynamites.append({"id": 99, "owner_seat": 2, "space_id": 18, "turns_remaining": 1, "armed": true})
	var dyn_spaces := eng.get_legal_gadget_actions(st).map(func(a: Dictionary) -> int: return int(a["target_space_id"]))
	_expect(not dyn_spaces.has(18) and dyn_spaces.has(19), "Dynamite cannot be placed on a space that already has a charge")

	# No thief on the board = no gadgets.
	st = eng.create_match(2, [0, 2])
	_empty_board(st, 0)
	st.players[0]["gadgets"] = ["shield", "blaster"]
	_expect(eng.get_legal_gadget_actions(st).is_empty(), "No gadget can be used with no thief on the board")

	# Inventory cap: with 2 gadgets held, a crate stays on the board.
	st = eng.create_match(2, [0, 2])
	st.board_treasures.clear()
	st.board_gadgets.clear()
	b0 = st.players[0]["tokens"][0]
	st.board_gadgets[4] = "shield"
	st.players[0]["gadgets"] = ["blaster", "dynamite"]
	eng.roll_dice(st, 3)
	eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 4))
	_expect((st.players[0]["gadgets"] as Array).size() == 2 and st.board_gadgets.get(4, "") == "shield", "Full inventory: crate stays on the board")

	# Blasting the crown carrier drops the crown and reopens the Grand Heist.
	st = eng.create_match(2, [0, 2])
	st.board_treasures.clear()
	st.board_gadgets.clear()
	b0 = st.players[0]["tokens"][0]
	y0 = st.players[2]["tokens"][0]
	b0["space_id"] = 2
	y0["space_id"] = 5
	y0["carried_loot"] = ["royal_treasure"]
	st.grand_heist_state = "claimed"
	st.players[0]["gadgets"] = ["blaster"]
	eng.apply_gadget(st, {"gadget": "blaster", "target_token_id": int(y0["id"]), "target_space_id": 5})
	_expect((st.board_treasures.get(5, []) as Array).has("royal_treasure") and st.grand_heist_state == "active", "Blasted crown carrier drops the crown; heist reopens")

	# A thief that walks onto an armed charge before it fires is caught too; Dynamite also hits
	# its owner's thieves and works on Deploy Tiles. Wiping two crews at once leaves a survivor.
	st = eng.create_match(4, [0, 1, 2, 3])
	st.board_treasures.clear()
	st.board_gadgets.clear()
	for s in [0, 2, 3]:
		for t in st.players[s]["tokens"]:
			t["space_id"] = BoardGraph.ELIMINATED_SPACE
	st.players[3]["alive"] = false
	b0 = st.players[0]["tokens"][0]
	y0 = st.players[2]["tokens"][0]
	b0["space_id"] = 16
	y0["space_id"] = 19  # Yellow's Deploy Tile: no ordinary capture there
	st.players[0]["gadgets"] = ["dynamite"]
	eng.apply_gadget(st, {"gadget": "dynamite", "target_space_id": 19})
	eng.roll_dice(st, 3)
	eng.apply_move(st, _find_move(eng, st, int(b0["id"]), 19))
	_expect(int(y0["space_id"]) == 19, "No ordinary capture on a Deploy Tile")
	var g0: Dictionary = st.players[1]["tokens"][0]
	g0["space_id"] = 18
	eng.roll_dice(st, 1)
	var evs := eng.apply_move(st, _find_move(eng, st, int(g0["id"]), 19))  # Green walks onto the charge
	_expect(int(b0["space_id"]) == BoardGraph.ELIMINATED_SPACE, "Dynamite hits its owner's own thief")
	_expect(int(y0["space_id"]) == BoardGraph.ELIMINATED_SPACE, "Dynamite works on a Deploy Tile")
	_expect(int(g0["space_id"]) == BoardGraph.ELIMINATED_SPACE, "A thief that moved onto the charge is caught too")
	_expect(st.phase == MatchState.TurnPhase.MATCH_OVER and evs.any(func(e: Dictionary) -> bool: return String(e["type"]) == "MATCH_ENDED"),
		"Detonation that leaves at most one crew ends the match")


func _test_anti_turtling_upkeep_and_emergency_deploy() -> void:
	var eng := RulesEngine.create_default(33)
	var st := eng.create_match(2, [0, 2])
	# Yellow has 0 tokens on board (1 eliminated, 3 in base) and 40 banked coins
	_empty_board(st, 2)
	st.players[2]["tokens"][0]["space_id"] = BoardGraph.ELIMINATED_SPACE
	st.players[2]["secured_loot"] = 40
	# Blue finishes turn -> Yellow starts turn with 0 tokens on board -> loses 10 coins & can deploy on 4!
	eng.roll_dice(st, 2)
	var evs := eng.apply_move(st, 0)
	_expect(int(st.players[2]["secured_loot"]) == 30, "Anti-turtling upkeep deducts 10 banked coins")
	_expect(evs.any(func(e: Dictionary) -> bool: return String(e["type"]) == "UPKEEP_PENALTY"), "UPKEEP_PENALTY emitted")
	eng.roll_dice(st, 4)
	var legal := eng.get_legal_moves(st)
	_expect(not legal.is_empty() and String(legal[0]["type"]) == "deploy", "Emergency deploy unlocks on roll 4 when 0 tokens on board")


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


## Late banking counts double, which is what makes 4-player matches end before the cap.
func _test_double_loot() -> void:
	for size in [2, 4]:
		var eng := RulesEngine.create_default(5)
		var st := eng.create_match(size, [])
		var from_round := int(eng.ruleset["room_configs"][str(size)]["double_loot_round"])
		st.round_number = from_round - 1
		_expect(eng.get_bank_multiplier(st) == 1, "%dP: normal loot before round %d" % [size, from_round])
		st.round_number = from_round
		_expect(eng.get_bank_multiplier(st) == 2, "%dP: double loot from round %d" % [size, from_round])
		var announced: Array[Dictionary] = []
		eng._on_new_round(st, announced)
		_expect(announced.any(func(e: Dictionary) -> bool: return e["type"] == "DOUBLE_LOOT_STARTED"), "%dP: double loot is announced" % size)

		var tok: Dictionary = st.players[0]["tokens"][0]
		tok["space_id"] = 34
		tok["carried_loot"] = ["diamond_chest"]
		st.phase = MatchState.TurnPhase.AWAITING_ROLL
		eng.roll_dice(st, 2)
		var evs := eng.apply_move(st, _find_move(eng, st, int(tok["id"]), 0))
		_expect(int(st.players[0]["secured_loot"]) == 60, "%dP: a chest banks 60 in a double round" % size)
		var banked := evs.filter(func(e: Dictionary) -> bool: return e["type"] == "LOOT_BANKED")
		_expect(banked.size() == 1 and int(banked[0]["coins"]) == 60 and int(banked[0]["multiplier"]) == 2, "%dP: LOOT_BANKED reports the doubled coins" % size)
		_expect(eng.get_bank_value(st, ["royal_treasure"]) == 100 and eng.get_bank_value(st, ["royal_treasure", "gold_bag"]) == 120, "%dP: the crown is never doubled" % size)


func _test_crown_return() -> void:
	var eng := RulesEngine.create_default(6)
	eng.override_rules({"room": {"crown_return_rounds": 2}})
	var st := eng.create_match(4, [])
	st.grand_heist_state = "secured"
	st.crown_banked_round = 9
	st.round_number = 10
	eng._on_new_round(st, [] as Array[Dictionary])
	_expect(st.grand_heist_state == "secured", "The crown stays away for the set number of rounds")
	st.round_number = 11
	eng._on_new_round(st, [] as Array[Dictionary])
	_expect(st.grand_heist_state == "active" and (st.board_treasures.get(48, []) as Array).has("royal_treasure"), "The crown returns to the vault")


## Online play sends the whole state as JSON, so it must survive the trip unchanged.
func _test_state_round_trip() -> void:
	var eng := RulesEngine.create_default(321)
	var st := eng.create_match(4, [])
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	for step in range(160):
		if st.phase == MatchState.TurnPhase.MATCH_OVER:
			break
		if st.phase == MatchState.TurnPhase.AWAITING_ROLL:
			eng.roll_dice(st)
		else:
			eng.apply_move(st, BotAI.choose_move_index(st, eng, rng))
		var copy := MatchState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())))
		if copy.checksum() != st.checksum() or eng.get_legal_moves(copy) != eng.get_legal_moves(st):
			_expect(false, "State changed on its way through JSON at step %d" % step)
			return
	_expect(true, "State survives JSON")


func _test_weekly_heists() -> void:
	var shared := FileAccess.get_file_as_string("res://../shared/ruleset-spec/ruleset_v1.json")
	_expect(shared == FileAccess.get_file_as_string("res://data/ruleset_v1.json"), "Client and shared rulesets must be the same file")
	var monday := 1767571200.0  # 5 January 2026, 00:00 UTC
	_expect(WeeklyHeist.week_number(monday) == WeeklyHeist.week_number(monday - 1.0) + 1, "The weekly heist changes on Monday")
	var before := JSON.stringify(RulesEngine.create_default(1).ruleset)
	for heist in WeeklyHeist.all():
		var eng := RulesEngine.create_default(40)
		eng.override_rules(heist["overrides"])
		var st := eng.create_match(4, [])
		if heist["id"] == "armed_robbery":
			_expect((st.players[0]["gadgets"] as Array).size() == 2, "Armed Robbery hands out two gadgets")
		if heist["id"] == "full_crew":
			_expect(st.get_on_board_token_count(0) == 4, "Full Crew starts with four thieves out")
		var rng := RandomNumberGenerator.new()
		var steps := 0
		while st.phase != MatchState.TurnPhase.MATCH_OVER and steps < 1500:
			steps += 1
			if st.phase == MatchState.TurnPhase.AWAITING_ROLL:
				eng.roll_dice(st)
			else:
				eng.apply_move(st, BotAI.choose_move_index(st, eng, rng))
		_expect(st.phase == MatchState.TurnPhase.MATCH_OVER, "Weekly heist %s must finish" % heist["id"])
	_expect(JSON.stringify(RulesEngine.create_default(1).ruleset) == before, "A weekly heist must not change the normal rules")


func _test_profile_and_shop() -> void:
	var p: Node = (load("res://autoload/ProfileStore.gd") as GDScript).new()
	p.path = "user://test_profile.cfg"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p.path))
	p._ready()
	var first_id: String = p.player_id
	_expect(first_id.length() == 24, "A new profile gets a random id")
	_expect(p.coins == int(Wallet.data()["start_coins"]), "A new player starts with the same coins as on the server")
	p.coins = 0
	_expect(not p.buy_or_equip("dice", "ruby") and p.equipped_id("dice") == "ivory", "No coins, no purchase")
	p.coins = 250
	_expect(p.buy_or_equip("dice", "ruby") and p.coins == 50, "Buying takes the price")
	_expect(p.buy_or_equip("dice", "ivory") and p.buy_or_equip("dice", "ruby") and p.coins == 50, "Owned items are free to switch")

	var coins: int = p.coins
	var missions: Array = p.todays_missions()
	_expect(missions.size() == 3, "Three missions a day")
	var all := {"won": 1, "banked": 200, "captures": 9, "crowns": 2, "gadgets": 9, "pickups": 20}
	var earned: Dictionary = p.record_match(all, true)
	_expect(bool(earned["weekly"]) and p.coins == coins + int(earned["coins"]), "The first weekly win pays its bonus")
	_expect(not bool(p.record_match(all, true)["weekly"]), "The weekly bonus is paid once")
	p.record_match(all)
	_expect((p.record_match(all)["missions"] as Array).is_empty() and p.mission_paid.size() == 3, "Each mission is paid once")
	_expect(p.finish_lesson("first") > 0 and p.finish_lesson("first") == 0 and p.finish_lesson("loot") > 0 and p.finish_lesson("loot") == 0, "Each lesson pays once")

	var again: Node = (load("res://autoload/ProfileStore.gd") as GDScript).new()
	again.path = p.path
	again._ready()
	_expect(again.coins == p.coins and again.player_id == first_id and again.equipped_id("dice") == "ruby", "The profile is saved and loaded")
	again.reset()
	_expect(again.coins == 300 and again.ops.is_empty() and again.owned.is_empty() and again.player_id != first_id, "Delete my data starts over with a new id")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(p.path))
	_test_wallet(again)
	p.free()
	again.free()


## The server's balance counts, and what it doesn't know yet is added on top.
func _test_wallet(p: Node) -> void:
	var answer := {"op": 0, "coins": 300, "owned": [], "premium": false, "no_ads": false, "account": false, "starter": false, "gift": {"ready": true}}
	p.add_coins(100)
	p.add_coins(50)
	_expect(p.ops.size() == 1 and p.coins == 450, "Earnings that were not sent yet are added up")
	p.op_sent = 1
	p.add_coins(10)
	p.buy_or_equip("dice", "ruby")
	_expect(p.ops.size() == 3 and p.coins == 260, "After sending, a new entry starts")
	p.apply_wallet(answer)
	_expect(p.coins == 260 and p.owns("dice", "ruby"), "An old answer changes nothing")
	answer.merge({"op": 2, "coins": 460}, true)
	p.apply_wallet(answer)
	_expect(p.coins == 260 and p.ops.size() == 1, "What the server has counted is not counted twice")
	answer.merge({"op": 3, "coins": 460}, true)
	p.apply_wallet(answer)
	_expect(p.coins == 460 and not p.owns("dice", "ruby") and p.equipped_id("dice") == "ivory", "A refused purchase is undone")
	_expect(not p.buy_or_equip("outfit", "gold_fedora"), "Premium hats can't be bought with coins")
	answer["premium"] = true
	p.apply_wallet(answer)
	_expect(p.buy_or_equip("outfit", "gold_fedora") and p.coins == 460, "Premium includes them")
	_expect(int(p.record_match({"banked": 30, "won": 0})["coins"]) >= 60, "Premium doubles the loot")
	var before: int = p.coins
	_expect(p.record_match({"banked": 70, "won": 0}, false, true)["coins"] == p.coins - before and p.coins - before < 70 * 2, "At a table the loot itself is not paid")
	p.premium = false
	var room: int = Wallet.earn_limit(false) - int(p.earned_today)
	_expect(p.add_coins(99999) == room, "There is a daily limit")
	_expect(p.add_coins(5) == 0, "Nothing is added after the limit")
	var saved: Variant = JSON.parse_string(JSON.stringify(p.progress()))
	var matches: int = p.matches
	p.matches = 0
	p.load_progress(saved)
	_expect(p.matches == matches and p.equipped["outfit"] == "gold_fedora", "Progress survives the trip to the server")
	for item in Cosmetics.list("outfit"):
		_expect(int(item["price"]) == 0 or Cosmetics.make_hat(String(item["id"])) != null, "The hat %s has a model" % item["id"])


## Master Heist: banking needs the middle and two other hatches, two lanes are closed, and the
## normal rules know nothing about it.
func _test_master_heist() -> void:
	var normal := RulesEngine.create_default(3)
	var humans: Array[int] = [0]
	_expect(not normal.is_master() and not normal.create_match(4, humans).tokens_by_id[0].has("tour"), "Normal matches have no tour")
	var eng := RulesEngine.create_default(3)
	eng.override_rules(RulesEngine.MASTER)
	_expect(not normal.is_master(), "Master Heist leaves the shared rules alone")
	for size in [2, 4]:
		var fresh := eng.create_match(size, humans)
		_expect(fresh.max_rounds == normal.create_match(size, humans).max_rounds + 8, "%dP Master Heist is 8 rounds longer" % size)
	for seat in range(4):
		var deploy := int(eng.graph.get_seat(seat)["deploy_tile"])
		_expect(eng.steps_to_bank(seat, deploy, "none", 0) == 24, "Seat %d has 24 steps from its star to the bank" % seat)
		var exits := eng.get_paths(seat, 48, 1, "none").map(func(p: Dictionary) -> int: return int(p["destination"]))
		_expect(exits.size() == 2 and not exits.has(int(eng.graph.get_lane_ends(int(eng.graph.get_seat(seat)["vault_gate_tile"]))[1])), "Seat %d leaves the middle by two lanes, not its own" % seat)
		var gate := int(eng.graph.get_seat(seat)["vault_gate_tile"])
		var dests := eng.get_paths(seat, gate, 1, "none").map(func(p: Dictionary) -> int: return int(p["destination"]))
		_expect(dests.size() == 1, "Seat %d can't enter its own lane" % seat)

	# Blue walks past its hatch (35) with a bag, first too early and then with everything done
	for case in [[0, false], [16, false], [2 | 8, false], [16 | 2, false], [16 | 2 | 1, false], [16 | 2 | 8, true], [16 | 4 | 8, true]]:
		var st := eng.create_match(2, humans)
		var tok: Dictionary = st.tokens_by_id[0]
		tok["space_id"] = 33
		tok["tour"] = case[0]
		tok["carried_loot"] = ["gold_bag"]
		eng.roll_dice(st, 4)
		var legal := eng.get_legal_moves(st)
		var pick := -1
		for i in range(legal.size()):
			if int(legal[i]["token_id"]) == 0 and int(legal[i]["destination"]) == 1:
				pick = i
		_expect(bool(legal[pick]["crosses_vault_gate"]) == case[1], "Tour %d: the move says whether it banks" % case[0])
		eng.apply_move(st, pick)
		_expect((int(st.players[0]["secured_loot"]) == 10) == case[1], "Tour %d: banks only when the tour is done" % case[0])
		_expect((tok["carried_loot"] as Array).is_empty() == case[1], "Tour %d: otherwise the loot stays in hand" % case[0])
		_expect(int(tok["tour"]) == (0 if case[1] else int(case[0]) | 1), "Tour %d: starts again after banking" % case[0])
		var copy := MatchState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())))
		_expect(copy.tokens_by_id[0]["tour"] is int and copy.checksum() == st.checksum(), "Tour %d: survives saving" % case[0])

	var ends := {}
	var rng := RandomNumberGenerator.new()
	rng.seed = 5
	for i in range(60):
		eng._rng.seed = 100 + i
		var st := eng.create_match(2 if i % 2 == 0 else 4, humans)
		var guard := 0
		while st.phase != MatchState.TurnPhase.MATCH_OVER and guard < 4000:
			guard += 1
			var gadget := BotAI.choose_gadget_action(st, eng, "", "normal", rng)
			if not gadget.is_empty():
				eng.apply_gadget(st, gadget)
			elif st.phase == MatchState.TurnPhase.AWAITING_ROLL:
				eng.roll_dice(st)
			else:
				eng.apply_move(st, BotAI.choose_move_index(st, eng, rng, "", "normal"))
		ends[st.end_reason] = int(ends.get(st.end_reason, 0)) + 1
	_expect(not ends.has("") and int(ends.get("banked_coins", 0)) > 30, "Master Heist matches end, mostly at the bank: %s" % ends)


## Every language has the same texts, with the same placeholders in the same order.
## Merged meshes are made in advance. After changing a model, a shop colour or the board builder,
## run tools/bake_meshes.gd.
func _test_baked_meshes() -> void:
	var merger: GDScript = load("res://scripts/board/MeshMerger.gd")
	_expect(FileAccess.get_file_as_string("res://assets/models/baked/source.txt") == merger.source_hash(), "baked meshes are up to date (tools/bake_meshes.gd)")
	var wanted: Array[String] = ["floor_loot", "hero_set"]
	for theme in Cosmetics.list("theme"):
		for seats in ["0123", "02"]:
			wanted.append("board_%s_%s" % [theme["id"], seats])
	for skin in Cosmetics.list("dice"):
		wanted.append("dice_" + String(skin["id"]))
	for key in wanted:
		_expect(ResourceLoader.exists(merger.BAKED % key), "mesh is baked: " + key)


func _test_translations() -> void:
	var spec := RegEx.create_from_string("%\\+?[ds]")
	var found := func(text: String) -> Array: return spec.search_all(text).map(func(m: RegExMatch) -> String: return m.get_string())
	var keys: Array = []
	for code in ["es", "fr", "pt", "sw"]:
		var table: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/i18n/%s.json" % code))
		if keys.is_empty():
			keys = table.keys()
			for m in Missions.POOL:
				_expect(keys.has(m["text"]), "Mission text is translated: %s" % m["text"])
			for h in WeeklyHeist.all():
				_expect(keys.has(h["title"]) and keys.has(h["text"]), "Weekly heist is translated: %s" % h["id"])
			for lesson in Lessons.ALL:
				var texts: Array = [lesson["title"], lesson["about"], lesson["tip"]]
				for step in lesson["steps"]:
					texts.append(step["text"])
				for text in texts:
					_expect(keys.has(text), "Lesson text is translated: %s" % text)
			for text in Lessons.MASTER_LINES:
				_expect(keys.has(text), "Master Heist text is translated: %s" % text)
			for kind in ["outfit", "dice", "theme"]:
				for item in Cosmetics.list(kind):
					_expect(keys.has(item["name"]), "Shop item is translated: %s" % item["name"])
		_expect(table.keys() == keys, "%s has every text" % code)
		for key in table:
			if found.call(key) != found.call(table[key]) or String(table[key]).is_empty():
				_expect(false, "%s: wrong placeholders in '%s'" % [code, table[key]])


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


## Plays each Thief School lesson as written: every step must be possible, the tile it asks for
## must belong to one thief, and it must be the player's turn again when the next step starts.
func _test_lessons() -> void:
	for lesson in Lessons.ALL:
		var eng := RulesEngine.create_default(5)
		var st := Lessons.prepare(lesson, eng)
		var ok := true
		for step in lesson["steps"]:
			ok = ok and st.get_current_seat() == 0 and st.phase != MatchState.TurnPhase.MATCH_OVER
			Lessons.start_step(step, st)
			var action := {}
			match String(step["do"]):
				"next":
					continue
				"roll":
					ok = ok and st.phase == MatchState.TurnPhase.AWAITING_ROLL
					eng.roll_dice(st, int(step["roll"]))
					action = {"a": "done"}
				"move":
					var movers := {}
					var legal := eng.get_legal_moves(st)
					for i in range(legal.size()):
						if int(legal[i]["destination"]) == int(step["dest"]):
							action = {"a": "move", "index": i}
							movers["home" if String(legal[i]["type"]) == "deploy" else str(legal[i]["token_id"])] = true
					ok = ok and movers.size() == 1
				"gadget":
					for act in eng.get_legal_gadget_actions(st):
						if int(act["target_space_id"]) == int(step["target"]):
							action = {"a": "gadget", "gadget": act}
			if action.is_empty():
				ok = false
				break
			if String(action["a"]) != "done":
				ok = ok and Lessons.step_allows(step, action, eng, st)
				eng.apply_action(st, action)
			var guard := 0
			while st.get_current_seat() != 0 and st.phase != MatchState.TurnPhase.MATCH_OVER and guard < 9:
				guard += 1
				var reply := Lessons.rival_action(eng, st, step.get("rival", {}))
				if String(reply["a"]) == "roll":
					eng.roll_dice(st, 1)
				else:
					eng.apply_action(st, reply)
		_expect(ok, "Lesson '%s' can be played as written" % lesson["id"])
