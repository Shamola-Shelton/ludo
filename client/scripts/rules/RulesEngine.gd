class_name RulesEngine
extends RefCounted

## Deterministic, server-mirrorable rules engine for Ludo: Heist -- Battle Royale (49-tile v2).
## Covers: 1v1 & 4P rooms, Treasure economy, Vault Gate auto-banking, all 4 launch gadgets
## (Blaster, Dynamite, Smoke Bomb with capture+target immunity, Shield), Grand Heist,
## anti-turtling upkeep, banked-coin instant win, survival win, and round-cap tie-breakers.

## Master Heist, for override_rules(). Before a thief can bank it must go through the middle and
## pass two hatches of other crews, counted since it came out or last banked. Its own lane and the
## one opposite are closed to it. The token's `tour` holds what it has done: bits 0-3 the hatches
## by seat, bit 4 the middle.
const MASTER := {"rules": {"master_tour": true, "extra_rounds": 8}}
const TOUR_MIDDLE := 16
const TOUR_HATCHES := 2

var graph: BoardGraph
var ruleset: Dictionary = {}
var _rng := RandomNumberGenerator.new()

static var _cached_graph: BoardGraph = null
static var _cached_ruleset: Dictionary = {}


static func create_default(rng_seed: int = 0) -> RulesEngine:
	if _cached_graph == null:
		_cached_graph = BoardGraph.load_from_file("res://data/board.json")
	if _cached_ruleset.is_empty():
		var file := FileAccess.open("res://data/ruleset_v1.json", FileAccess.READ)
		assert(file != null, "Failed to open ruleset_v1.json")
		_cached_ruleset = JSON.parse_string(file.get_as_text()) as Dictionary
	var engine := RulesEngine.new()
	engine.graph = _cached_graph
	engine.ruleset = _cached_ruleset
	if rng_seed != 0:
		engine._rng.seed = rng_seed
	else:
		engine._rng.randomize()
	return engine


## Copies the ruleset and changes parts of it (weekly heists, tutorial).
## {"rules": {top-level keys}, "room": {keys of every room config}}
func override_rules(overrides: Dictionary) -> void:
	if overrides.is_empty():
		return
	ruleset = ruleset.duplicate(true)
	_barred_lanes.clear()
	_homes.clear()
	ruleset.merge(overrides.get("rules", {}), true)
	for size in ruleset["room_configs"].keys():
		(ruleset["room_configs"][size] as Dictionary).merge(overrides.get("room", {}), true)


func create_match(room_size: int, human_seats: Array[int]) -> MatchState:
	assert(room_size == 2 or room_size == 4, "Only 2-player (1v1) and 4-player rooms are supported")
	var room_cfg: Dictionary = ruleset["room_configs"][str(room_size)]
	var state := MatchState.new()
	state.ruleset_version = String(ruleset.get("ruleset_version", "1.6.0"))
	state.mode_id = String(room_cfg.get("mode_id", "heist_battle_royale_4p"))
	state.room_size = room_size
	state.max_rounds = int(room_cfg.get("max_rounds", 18)) + int(ruleset.get("extra_rounds", 0))
	state.banked_coin_win_target = int(room_cfg.get("banked_coin_win_target", 140))

	for s in room_cfg["active_seats"]:
		state.active_seats.append(int(s))

	var tokens_per_player := int(ruleset.get("tokens_per_player", 4))
	var starting_deployed := int(ruleset.get("starting_deployed_tokens", 1))
	var next_token_id := 0

	for seat in state.active_seats:
		var seat_meta := graph.get_seat(seat)
		var deploy_tile := int(seat_meta["deploy_tile"])
		var token_list: Array[Dictionary] = []
		for slot in range(tokens_per_player):
			var space_id := deploy_tile if slot < starting_deployed else BoardGraph.HOME_BASE_SPACE
			var tok := {
				"id": next_token_id,
				"seat": seat,
				"slot": slot,
				"space_id": space_id,
				"spoke_dir": "none",
				"carried_loot": [],
				"shielded": false,
				"smoked_until_owner_turn": false,
			}
			if is_master():
				tok["tour"] = 0
			next_token_id += 1
			token_list.append(tok)
			state.tokens_by_id[int(tok["id"])] = tok

		state.players[seat] = {
			"seat": seat,
			"key": String(seat_meta["key"]),
			"name": String(seat_meta["name"]),
			"color_hex": String(seat_meta["color_hex"]),
			"alive": true,
			"is_bot": not human_seats.has(seat),
			"secured_loot": 0,
			"total_collected": 0,
			"gadgets": [],
			"tokens": token_list,
		}

	state.current_seat_index = 0
	state.round_number = 1
	state.match_version = 1
	state.phase = MatchState.TurnPhase.AWAITING_ROLL
	var pool: Array = ruleset.get("gadget_pool", [])
	for seat in state.active_seats:
		for _i in range(int(ruleset.get("starting_gadgets", 0))):
			(state.players[seat]["gadgets"] as Array).append(String(pool[_rng.randi_range(0, pool.size() - 1)]))
	_spawn_board_pickups(state)
	return state


# ------------------------------------------------------------------------------
# Master Heist
# ------------------------------------------------------------------------------

var _barred_lanes: Dictionary = {}   # seat -> lane tiles closed to it
var _homes: Dictionary = {}          # steps_to_bank() answers


func is_master() -> bool:
	return bool(ruleset.get("master_tour", false))


## Hatches whose lanes this crew can't use.
func get_closed_gates(seat: int) -> Array[int]:
	var gates: Array[int] = []
	if is_master():
		for s in [seat, (seat + 2) % 4]:
			gates.append(int(graph.get_seat(s)["vault_gate_tile"]))
	return gates


func _barred_for(seat: int) -> Dictionary:
	if not _barred_lanes.has(seat):
		var tiles := {}
		for gate in get_closed_gates(seat):
			for tile in graph.get_lane_ends(gate):
				tiles[tile] = true
		_barred_lanes[seat] = tiles
	return _barred_lanes[seat]


## Where a thief of this crew can go with this many steps.
func get_paths(seat: int, space_id: int, steps: int, spoke_dir: String) -> Array[Dictionary]:
	return graph.compute_legal_paths(space_id, steps, spoke_dir, _barred_for(seat))


func _tour_after(tour: int, path: Array) -> int:
	for sid in path:
		if int(sid) == graph.center_space_id:
			tour |= TOUR_MIDDLE
		for s in range(4):
			if int(graph.get_seat(s)["vault_gate_tile"]) == int(sid):
				tour |= 1 << s
	return tour


func _tour_done(seat: int, tour: int) -> bool:
	return not is_master() or (tour & TOUR_MIDDLE != 0 and _hatches_passed(seat, tour) >= TOUR_HATCHES)


static func _hatches_passed(seat: int, tour: int) -> int:
	var n := 0
	for s in range(4):
		if s != seat and tour & (1 << s) != 0:
			n += 1
	return n


## What a thief still has to do before it can bank: {"middle": bool, "hatches": int}
func get_tour_left(token: Dictionary) -> Dictionary:
	if not is_master():
		return {"middle": false, "hatches": 0}
	var tour := int(token.get("tour", 0))
	return {"middle": tour & TOUR_MIDDLE == 0, "hatches": maxi(0, TOUR_HATCHES - _hatches_passed(int(token["seat"]), tour))}


func can_bank(token: Dictionary) -> bool:
	return _tour_done(int(token["seat"]), int(token.get("tour", 0)))


func _banks_on(token: Dictionary, path: Array) -> bool:
	var at := path.find(int(graph.get_seat(int(token["seat"]))["vault_gate_tile"]))
	return at != -1 and _tour_done(int(token["seat"]), _tour_after(int(token.get("tour", 0)), path.slice(0, at)))


## Fewest steps until a thief here could bank. For the bots, in Master Heist only.
func steps_to_bank(seat: int, space_id: int, spoke_dir: String, tour: int) -> int:
	var start := [space_id, spoke_dir, tour]
	var key := "%d/%d/%s/%d" % [seat, space_id, spoke_dir, tour]
	if _homes.has(key):
		return _homes[key]
	var gate := int(graph.get_seat(seat)["vault_gate_tile"])
	var seen := {start: true}
	var edge := [start]
	var n := 0
	while not edge.is_empty() and n < 59:
		n += 1
		var next := []
		for at in edge:
			for p in get_paths(seat, at[0], 1, at[1]):
				if int(p["destination"]) == gate and _tour_done(seat, at[2]):
					_homes[key] = n
					return n
				var to := [int(p["destination"]), String(p["end_spoke_dir"]), _tour_after(at[2], p["path"])]
				if not seen.has(to):
					seen[to] = true
					next.append(to)
		edge = next
	_homes[key] = 60
	return 60


func get_treasure_value(kind: String) -> int:
	var vals: Dictionary = ruleset.get("treasure_values", {})
	return int(vals.get(kind, 10))


## Double Loot: from `double_loot_round` on, everything banked is worth `double_loot_multiplier`
## times its value. It ends matches on a bank instead of on the round cap. 0 switches it off.
func get_bank_multiplier(state: MatchState) -> int:
	var from_round := int(ruleset["room_configs"][str(state.room_size)].get("double_loot_round", 0))
	if from_round <= 0 or state.round_number < from_round:
		return 1
	return int(ruleset.get("double_loot_multiplier", 2))


## What these items pay when banked now. The crown is never doubled: at 200 it would win the
## match by itself.
func get_bank_value(state: MatchState, items: Array) -> int:
	var doubled: Array = ruleset.get("double_loot_items", ["gold_bag", "diamond_chest"])
	var total := 0
	for item in items:
		total += get_treasure_value(String(item)) * (get_bank_multiplier(state) if doubled.has(String(item)) else 1)
	return total


func roll_dice(state: MatchState, forced_roll: int = 0) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if state.phase != MatchState.TurnPhase.AWAITING_ROLL:
		return events

	var seat := state.get_current_seat()
	var roll := forced_roll if (forced_roll >= 1 and forced_roll <= 6) else _rng.randi_range(1, 6)
	state.last_dice_roll = roll
	state.match_version += 1

	var max_sixes := int(ruleset.get("max_consecutive_sixes", 2))
	var forfeited_six := false
	if roll == 6:
		state.consecutive_sixes += 1
		if state.consecutive_sixes > max_sixes:
			forfeited_six = true
	else:
		state.consecutive_sixes = 0

	events.append({
		"type": "DICE_ROLLED",
		"seat": seat,
		"value": roll,
		"forfeited": forfeited_six,
	})

	if forfeited_six:
		state.consecutive_sixes = 0
		events.append_array(_end_turn_and_advance(state))
		return events

	state.phase = MatchState.TurnPhase.AWAITING_MOVE
	var legal := get_legal_moves(state)
	if legal.is_empty():
		events.append({
			"type": "NO_LEGAL_MOVES",
			"seat": seat,
			"roll": roll,
		})
		state.consecutive_sixes = 0
		events.append_array(_end_turn_and_advance(state))
	return events


## The three things a player can do, as plain data: {"a": "roll"}, {"a": "move", "index": n}
## or {"a": "gadget", "gadget": {...}}. Illegal actions return no events and change nothing.
func apply_action(state: MatchState, action: Dictionary) -> Array[Dictionary]:
	match String(action.get("a", "")):
		"roll":
			return roll_dice(state)
		"move":
			return apply_move(state, int(action.get("index", -1)))
		"gadget":
			return apply_gadget(state, action.get("gadget", {}))
	return []


func get_legal_moves(state: MatchState) -> Array[Dictionary]:
	var moves: Array[Dictionary] = []
	if state.phase != MatchState.TurnPhase.AWAITING_MOVE:
		return moves

	var seat := state.get_current_seat()
	var roll := state.last_dice_roll
	var deploy_vals: Array = ruleset.get("deploy_roll_values", [6])
	var emergency_vals: Array = ruleset.get("emergency_deploy_values", [5, 6])
	var on_board_count := state.get_on_board_token_count(seat)
	var can_deploy := _rolls_include(deploy_vals, roll) or (on_board_count == 0 and _rolls_include(emergency_vals, roll))

	var seat_meta := graph.get_seat(seat)
	var deploy_tile := int(seat_meta["deploy_tile"])

	var p: Dictionary = state.players[seat]
	for t in p["tokens"]:
		var tid := int(t["id"])
		var space_id := int(t["space_id"])
		if space_id == BoardGraph.ELIMINATED_SPACE:
			continue

		if space_id == BoardGraph.HOME_BASE_SPACE:
			if can_deploy:
				var captures := _find_capturable_tokens(state, seat, deploy_tile)
				moves.append({
					"type": "deploy",
					"token_id": tid,
					"path": [deploy_tile],
					"destination": deploy_tile,
					"branch_label": "deploy",
					"end_spoke_dir": "none",
					"would_capture": captures,
					"crosses_vault_gate": false,
				})
		else:
			var sdir := String(t.get("spoke_dir", "none"))
			var paths := get_paths(seat, space_id, roll, sdir)
			for pinfo in paths:
				var path_arr: Array = pinfo["path"]
				var dest := int(pinfo["destination"])
				var captures := _find_capturable_tokens(state, seat, dest)
				moves.append({
					"type": "move",
					"token_id": tid,
					"path": path_arr,
					"destination": dest,
					"branch_label": String(pinfo["branch_label"]),
					"end_spoke_dir": String(pinfo.get("end_spoke_dir", "none")),
					"would_capture": captures,
					"crosses_vault_gate": _banks_on(t, path_arr),
				})
	return moves


static func _rolls_include(values: Array, roll: int) -> bool:
	## JSON numbers load as floats, so compare as ints instead of using Array.has().
	for v in values:
		if int(v) == roll:
			return true
	return false


func apply_move(state: MatchState, move_index: int) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if state.phase != MatchState.TurnPhase.AWAITING_MOVE:
		return events

	var legal := get_legal_moves(state)
	if move_index < 0 or move_index >= legal.size():
		return events

	var chosen: Dictionary = legal[move_index]
	var seat := state.get_current_seat()
	var tid := int(chosen["token_id"])
	var token: Dictionary = state.tokens_by_id[tid]
	var from_space := int(token["space_id"])
	var path: Array = chosen["path"]
	var dest := int(chosen["destination"])
	var vault_gate := int(graph.get_seat(seat)["vault_gate_tile"])

	assert(graph.is_valid_board_space(dest), "Destination must be a valid board space")
	token["space_id"] = dest
	token["spoke_dir"] = String(chosen.get("end_spoke_dir", "none"))
	state.match_version += 1

	if String(chosen["type"]) == "deploy":
		events.append({
			"type": "TOKEN_DEPLOYED",
			"seat": seat,
			"token_id": tid,
			"slot": int(token["slot"]),
			"destination": dest,
		})
	else:
		events.append({
			"type": "TOKEN_MOVED",
			"seat": seat,
			"token_id": tid,
			"from_space": from_space,
			"path": path.duplicate(),
			"destination": dest,
		})

	# 1. Vault Gate Auto-Banking (when crossing or landing on own Vault Gate)
	var banks := _banks_on(token, path)
	if is_master():
		token["tour"] = 0 if banks or String(chosen["type"]) == "deploy" else _tour_after(int(token["tour"]), path)
	if banks and not (token["carried_loot"] as Array).is_empty():
		var banked_items: Array = (token["carried_loot"] as Array).duplicate()
		var banked_value := get_bank_value(state, banked_items)
		var face_value := 0
		for item in banked_items:
			face_value += get_treasure_value(String(item))
			if String(item) == "royal_treasure":
				state.grand_heist_state = "secured"
				state.crown_banked_round = state.round_number
		token["carried_loot"] = []
		state.players[seat]["secured_loot"] = int(state.players[seat]["secured_loot"]) + banked_value
		events.append({
			"type": "LOOT_BANKED",
			"seat": seat,
			"token_id": tid,
			"space_id": vault_gate,
			"items": banked_items,
			"coins": banked_value,
			"multiplier": get_bank_multiplier(state) if banked_value > face_value else 1,
			"new_secured_total": int(state.players[seat]["secured_loot"]),
		})
		if _check_banked_coin_victory(state, seat, events):
			return events

	# 2. Standard Ludo Capture -> Permanent Elimination (every rival on the space, except on
	#    safe tiles)
	var capturable: Array[int] = []
	for v in chosen.get("would_capture", []):
		capturable.append(int(v))
	for victim_id in capturable:
		_eliminate_token(state, victim_id, seat, "capture", events)

	if _check_survival_victory(state, events):
		return events

	# 3. Treasure Pickup (up to carry limit = 2, prioritizing highest value)
	_try_pickup_treasures(state, token, dest, events)

	# 4. Gadget Crate Pickup (up to player limit = 2)
	_try_pickup_gadget(state, seat, tid, dest, events)

	# 5. Bonus roll on 6 OR standard Ludo capture (gadget eliminations never grant a bonus roll)
	var bonus_on_six := bool(ruleset.get("bonus_roll_on_six", true))
	var bonus_on_capture := bool(ruleset.get("bonus_roll_on_capture", true))
	var got_capture_bonus := bonus_on_capture and not capturable.is_empty()
	if (bonus_on_six and state.last_dice_roll == 6) or got_capture_bonus:
		state.phase = MatchState.TurnPhase.AWAITING_ROLL
		events.append({
			"type": "BONUS_ROLL",
			"seat": seat,
			"reason": "capture" if got_capture_bonus else "rolled_six",
		})
		return events

	state.consecutive_sixes = 0
	events.append_array(_end_turn_and_advance(state))
	return events


# ------------------------------------------------------------------------------
# Launch Gadgets (Blaster, Dynamite, Smoke Bomb, Shield)
# ------------------------------------------------------------------------------

func get_legal_gadget_actions(state: MatchState) -> Array[Dictionary]:
	var actions: Array[Dictionary] = []
	if state.phase == MatchState.TurnPhase.MATCH_OVER or state.gadget_used_this_turn:
		return actions

	var seat := state.get_current_seat()
	var p: Dictionary = state.players[seat]
	var inv: Array = p["gadgets"]
	if inv.is_empty():
		return actions

	var my_board_tokens: Array[Dictionary] = []
	for t in p["tokens"]:
		if int(t["space_id"]) >= 0:
			my_board_tokens.append(t)
	if my_board_tokens.is_empty():
		return actions

	var g_cfg: Dictionary = ruleset["gadgets"]
	var blaster_range := int(g_cfg["blaster"]["range_steps"])
	var dyn_range := int(g_cfg["dynamite"]["range_steps"])

	var seen_gadgets: Dictionary = {}
	for slot_idx in range(inv.size()):
		var gtype := String(inv[slot_idx])
		if seen_gadgets.has(gtype):
			continue
		seen_gadgets[gtype] = true

		match gtype:
			"blaster":
				var seen_targets: Dictionary = {}
				for mt in my_board_tokens:
					var spaces := graph.get_spaces_within_distance(int(mt["space_id"]), blaster_range)
					for sid in spaces:
						for target in state.get_tokens_at_space(sid):
							var ttid := int(target["id"])
							if int(target["seat"]) == seat:
								continue
							if bool(target["smoked_until_owner_turn"]):
								continue # Smoke Bomb blocks targeted attacks
							if not seen_targets.has(ttid):
								seen_targets[ttid] = true
								actions.append({
									"gadget": "blaster",
									"slot_index": slot_idx,
									"source_token_id": int(mt["id"]),
									"target_token_id": ttid,
									"target_space_id": sid,
								})
			"dynamite":
				var seen_tiles: Dictionary = {}
				for mt in my_board_tokens:
					var spaces := graph.get_spaces_within_distance(int(mt["space_id"]), dyn_range)
					for sid in spaces:
						if not seen_tiles.has(sid) and not state.has_dynamite_at(sid):
							seen_tiles[sid] = true
							actions.append({
								"gadget": "dynamite",
								"slot_index": slot_idx,
								"source_token_id": int(mt["id"]),
								"target_space_id": sid,
							})
			"smoke_bomb":
				for mt in my_board_tokens:
					if not bool(mt["smoked_until_owner_turn"]):
						actions.append({
							"gadget": "smoke_bomb",
							"slot_index": slot_idx,
							"target_token_id": int(mt["id"]),
							"target_space_id": int(mt["space_id"]),
						})
			"shield":
				for mt in my_board_tokens:
					if not bool(mt["shielded"]):
						actions.append({
							"gadget": "shield",
							"slot_index": slot_idx,
							"target_token_id": int(mt["id"]),
							"target_space_id": int(mt["space_id"]),
						})
	return actions


func apply_gadget(state: MatchState, action: Dictionary) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	if state.phase == MatchState.TurnPhase.MATCH_OVER or state.gadget_used_this_turn:
		return events

	var seat := state.get_current_seat()
	var gtype := String(action.get("gadget", ""))
	var inv: Array = state.players[seat]["gadgets"]
	var inv_idx := inv.find(gtype)
	if inv_idx == -1:
		return events

	# Validate against current legal gadget actions
	var legal := get_legal_gadget_actions(state)
	var valid := false
	for la in legal:
		if String(la["gadget"]) == gtype \
			and int(la.get("target_token_id", -1)) == int(action.get("target_token_id", -1)) \
			and int(la.get("target_space_id", -1)) == int(action.get("target_space_id", -1)):
			valid = true
			break
	if not valid:
		return events

	inv.remove_at(inv_idx)
	state.gadget_used_this_turn = true
	state.match_version += 1

	match gtype:
		"blaster":
			var src_id := int(action.get("source_token_id", -1))
			var target_id := int(action["target_token_id"])
			var target: Dictionary = state.tokens_by_id[target_id]
			var target_space := int(target["space_id"])
			events.append({
				"type": "BLASTER_FIRED",
				"seat": seat,
				"source_token_id": src_id,
				"target_token_id": target_id,
				"target_space_id": target_space,
			})
			if bool(target["shielded"]):
				target["shielded"] = false
				events.append({
					"type": "SHIELD_BLOCKED",
					"token_id": target_id,
					"seat": int(target["seat"]),
					"space_id": target_space,
					"blocked_cause": "blaster",
				})
			else:
				_eliminate_token(state, target_id, seat, "blaster", events)
				_check_survival_victory(state, events)
		"dynamite":
			var sid := int(action["target_space_id"])
			var fuse := int(ruleset["gadgets"]["dynamite"]["detonate_after_turns"])
			var dyn := {
				"id": state.next_dynamite_id,
				"owner_seat": seat,
				"space_id": sid,
				"turns_remaining": fuse,
				"armed": false, # arms when the placer's turn ends
			}
			state.next_dynamite_id += 1
			state.dynamites.append(dyn)
			events.append({
				"type": "DYNAMITE_PLACED",
				"seat": seat,
				"dynamite_id": int(dyn["id"]),
				"space_id": sid,
				"turns_remaining": fuse,
			})
		"smoke_bomb":
			var tid := int(action["target_token_id"])
			var tok: Dictionary = state.tokens_by_id[tid]
			tok["smoked_until_owner_turn"] = true
			events.append({
				"type": "SMOKE_ACTIVATED",
				"seat": seat,
				"token_id": tid,
				"space_id": int(tok["space_id"]),
			})
		"shield":
			var tid := int(action["target_token_id"])
			var tok: Dictionary = state.tokens_by_id[tid]
			tok["shielded"] = true
			events.append({
				"type": "SHIELD_ACTIVATED",
				"seat": seat,
				"token_id": tid,
				"space_id": int(tok["space_id"]),
			})

	return events


# ------------------------------------------------------------------------------
# Internal Resolution Helpers
# ------------------------------------------------------------------------------

func _find_capturable_tokens(state: MatchState, attacker_seat: int, space_id: int) -> Array[int]:
	var victims: Array[int] = []
	if graph.is_safe_from_capture(space_id):
		return victims
	for t in state.get_tokens_at_space(space_id):
		if int(t["seat"]) == attacker_seat:
			continue
		if bool(t["smoked_until_owner_turn"]) and bool(ruleset["gadgets"]["smoke_bomb"].get("blocks_ordinary_capture", false)):
			continue # Only if a ruleset re-enables it (1.2.0: Smoke does NOT stop ordinary capture)
		victims.append(int(t["id"]))
	return victims


func _eliminate_token(state: MatchState, victim_id: int, attacker_seat: int, cause: String, events: Array[Dictionary]) -> void:
	var victim: Dictionary = state.tokens_by_id[victim_id]
	var victim_seat := int(victim["seat"])
	var drop_space := int(victim["space_id"])
	var dropped: Array = (victim["carried_loot"] as Array).duplicate()

	victim["space_id"] = BoardGraph.ELIMINATED_SPACE
	victim["spoke_dir"] = "none"
	victim["carried_loot"] = []
	victim["shielded"] = false
	victim["smoked_until_owner_turn"] = false

	events.append({
		"type": "TOKEN_ELIMINATED",
		"attacker_seat": attacker_seat,
		"victim_seat": victim_seat,
		"victim_token_id": victim_id,
		"space_id": drop_space,
		"cause": cause,
	})

	if not dropped.is_empty() and graph.is_valid_board_space(drop_space):
		if not state.board_treasures.has(drop_space):
			state.board_treasures[drop_space] = []
		for item in dropped:
			(state.board_treasures[drop_space] as Array).append(String(item))
			if String(item) == "royal_treasure":
				state.grand_heist_state = "active"
		events.append({
			"type": "LOOT_DROPPED",
			"space_id": drop_space,
			"items": dropped,
		})

	if state.get_active_token_count(victim_seat) == 0 and bool(state.players[victim_seat]["alive"]):
		state.players[victim_seat]["alive"] = false
		events.append({
			"type": "PLAYER_ELIMINATED",
			"seat": victim_seat,
		})


func _try_pickup_treasures(state: MatchState, token: Dictionary, space_id: int, events: Array[Dictionary]) -> void:
	if not state.board_treasures.has(space_id):
		return
	var pile: Array = state.board_treasures[space_id]
	if pile.is_empty():
		return
	var carry_limit := int(ruleset.get("token_carry_limit", 2))
	var carried: Array = token["carried_loot"]
	if carried.size() >= carry_limit:
		return

	# Sort pile highest-value first so Royal Treasure / Diamond Chests are picked up first
	pile.sort_custom(func(a: String, b: String) -> bool: return get_treasure_value(a) > get_treasure_value(b))
	var picked: Array[String] = []
	while carried.size() < carry_limit and not pile.is_empty():
		var item := String(pile.pop_front())
		carried.append(item)
		picked.append(item)
		if item == "royal_treasure":
			state.grand_heist_state = "claimed"

	if pile.is_empty():
		state.board_treasures.erase(space_id)

	if not picked.is_empty():
		# Tie-breaker 3 ("most total treasure collected during the match") counts every pickup,
		# including loot stolen from eliminated rivals.
		var picked_value := 0
		for item in picked:
			picked_value += get_treasure_value(item)
		var owner_seat := int(token["seat"])
		state.players[owner_seat]["total_collected"] = int(state.players[owner_seat]["total_collected"]) + picked_value
		events.append({
			"type": "TREASURE_PICKED",
			"seat": int(token["seat"]),
			"token_id": int(token["id"]),
			"space_id": space_id,
			"items": picked,
		})


func _try_pickup_gadget(state: MatchState, seat: int, token_id: int, space_id: int, events: Array[Dictionary]) -> void:
	if not state.board_gadgets.has(space_id):
		return
	var limit := int(ruleset.get("player_gadget_limit", 2))
	var inv: Array = state.players[seat]["gadgets"]
	if inv.size() >= limit:
		return
	var gtype := String(state.board_gadgets[space_id])
	state.board_gadgets.erase(space_id)
	inv.append(gtype)
	events.append({
		"type": "GADGET_PICKED",
		"seat": seat,
		"token_id": token_id,
		"space_id": space_id,
		"gadget": gtype,
	})


func _end_turn_and_advance(state: MatchState) -> Array[Dictionary]:
	var events: Array[Dictionary] = []
	var ending_seat := state.get_current_seat()

	# 1. Dynamite: placed on A's turn -> arms when A's turn ends -> detonates right after the
	#    NEXT complete turn (fuse 1 = the next player's turn, bonus rolls included).
	var remaining_dyns: Array[Dictionary] = []
	for d in state.dynamites:
		if not bool(d.get("armed", true)):
			if int(d["owner_seat"]) == ending_seat:
				d["armed"] = true
			remaining_dyns.append(d)
			continue
		d["turns_remaining"] = int(d["turns_remaining"]) - 1
		if int(d["turns_remaining"]) <= 0:
			var dspace := int(d["space_id"])
			events.append({
				"type": "DYNAMITE_DETONATED",
				"dynamite_id": int(d["id"]),
				"owner_seat": int(d["owner_seat"]),
				"space_id": dspace,
			})
			var victims := state.get_tokens_at_space(dspace)
			for v in victims:
				if bool(v["shielded"]):
					v["shielded"] = false
					events.append({
						"type": "SHIELD_BLOCKED",
						"token_id": int(v["id"]),
						"seat": int(v["seat"]),
						"space_id": dspace,
						"blocked_cause": "dynamite",
					})
				else:
					_eliminate_token(state, int(v["id"]), int(d["owner_seat"]), "dynamite", events)
		else:
			remaining_dyns.append(d)
	state.dynamites = remaining_dyns

	if _check_survival_victory(state, events):
		return events

	# 2. Advance to next living player
	var n := state.active_seats.size()
	var wrapped_round := false
	for step in range(1, n + 1):
		var next_idx := (state.current_seat_index + step) % n
		if next_idx <= state.current_seat_index:
			wrapped_round = true
		var candidate := state.active_seats[next_idx]
		if bool(state.players[candidate]["alive"]):
			state.current_seat_index = next_idx
			break

	if wrapped_round:
		state.round_number += 1
		if state.round_number > state.max_rounds:
			_resolve_round_cap(state, events)
			return events
		_on_new_round(state, events)

	# 3. Start next player's turn: expire their Smoke Bombs & check Anti-Turtling upkeep
	var next_seat := state.get_current_seat()
	state.gadget_used_this_turn = false
	for t in state.players[next_seat]["tokens"]:
		if bool(t["smoked_until_owner_turn"]):
			t["smoked_until_owner_turn"] = false

	var penalty := int(ruleset.get("zero_board_upkeep_penalty", 10))
	if state.get_on_board_token_count(next_seat) == 0 and state.get_active_token_count(next_seat) > 0 and penalty > 0:
		var cur_sec := int(state.players[next_seat]["secured_loot"])
		var lost := mini(cur_sec, penalty)
		if lost > 0:
			state.players[next_seat]["secured_loot"] = cur_sec - lost
			events.append({
				"type": "UPKEEP_PENALTY",
				"seat": next_seat,
				"coins_lost": lost,
			})

	state.phase = MatchState.TurnPhase.AWAITING_ROLL
	events.append({
		"type": "TURN_STARTED",
		"seat": next_seat,
		"round": state.round_number,
	})
	return events


func _on_new_round(state: MatchState, events: Array[Dictionary]) -> void:
	var room_cfg: Dictionary = ruleset["room_configs"][str(state.room_size)]
	var announce_r := int(room_cfg.get("grand_heist_announce_round", 5))
	var open_r := int(room_cfg.get("grand_heist_open_round", 7))

	# A banked crown comes back after a few rounds, so there is always something to fight over.
	var return_after := int(room_cfg.get("crown_return_rounds", 0))
	if state.grand_heist_state == "secured" and return_after > 0 \
			and state.round_number >= state.crown_banked_round + return_after:
		state.grand_heist_state = "countdown"

	if int(room_cfg.get("double_loot_round", 0)) == state.round_number:
		events.append({"type": "DOUBLE_LOOT_STARTED", "multiplier": get_bank_multiplier(state)})

	if state.grand_heist_state == "inactive" and state.round_number >= announce_r:
		state.grand_heist_state = "countdown"
		events.append({
			"type": "GRAND_HEIST_ANNOUNCED",
			"opens_on_round": open_r,
			"rounds_left": maxi(0, open_r - state.round_number),
		})

	if state.grand_heist_state == "countdown" and state.round_number >= open_r:
		state.grand_heist_state = "active"
		var cspace := graph.center_space_id
		if not state.board_treasures.has(cspace):
			state.board_treasures[cspace] = []
		if not (state.board_treasures[cspace] as Array).has("royal_treasure"):
			(state.board_treasures[cspace] as Array).append("royal_treasure")
			events.append({"type": "TREASURE_SPAWNED", "space_id": cspace, "item": "royal_treasure"})
		events.append({
			"type": "GRAND_HEIST_OPENED",
			"space_id": cspace,
		})

	_spawn_board_pickups(state, events)


func _spawn_board_pickups(state: MatchState, events: Array[Dictionary] = []) -> void:
	var room_cfg: Dictionary = ruleset["room_configs"][str(state.room_size)]
	var max_gold := int(room_cfg.get("max_board_gold", 4))
	var max_diam := int(room_cfg.get("max_board_diamond", 4))
	var max_gadg := int(room_cfg.get("max_board_gadgets", 4))

	# Count current board gold & diamonds
	var cur_gold := 0
	var cur_diam := 0
	for sid in state.board_treasures.keys():
		for item in state.board_treasures[sid]:
			if String(item) == "gold_bag":
				cur_gold += 1
			elif String(item) == "diamond_chest":
				cur_diam += 1

	var gold_pads: Array = graph.spawns.get("gold_bag", [])
	for sid_raw in gold_pads:
		if cur_gold >= max_gold:
			break
		var sid := int(sid_raw)
		if not state.board_treasures.has(sid) and state.get_tokens_at_space(sid).is_empty():
			state.board_treasures[sid] = ["gold_bag"]
			cur_gold += 1
			events.append({"type": "TREASURE_SPAWNED", "space_id": sid, "item": "gold_bag"})

	var diam_pads: Array = graph.spawns.get("diamond_chest", [])
	for sid_raw in diam_pads:
		if cur_diam >= max_diam:
			break
		var sid := int(sid_raw)
		if not state.board_treasures.has(sid) and state.get_tokens_at_space(sid).is_empty():
			state.board_treasures[sid] = ["diamond_chest"]
			cur_diam += 1
			events.append({"type": "TREASURE_SPAWNED", "space_id": sid, "item": "diamond_chest"})

	var gadget_pool: Array = ruleset.get("gadget_pool", ["blaster", "dynamite", "smoke_bomb", "shield"])
	var gadget_pads: Array = graph.spawns.get("gadget_crate", [])
	for sid_raw in gadget_pads:
		if state.board_gadgets.size() >= max_gadg:
			break
		var sid := int(sid_raw)
		if not state.board_gadgets.has(sid) and state.get_tokens_at_space(sid).is_empty():
			var pick := String(gadget_pool[_rng.randi_range(0, gadget_pool.size() - 1)])
			state.board_gadgets[sid] = pick


func _check_banked_coin_victory(state: MatchState, seat: int, events: Array[Dictionary]) -> bool:
	if int(state.players[seat]["secured_loot"]) >= state.banked_coin_win_target:
		state.phase = MatchState.TurnPhase.MATCH_OVER
		state.end_reason = "banked_coins"
		state.winner_seat = seat
		state.is_draw = false
		events.append({
			"type": "MATCH_ENDED",
			"winner_seat": seat,
			"is_draw": false,
			"reason": "banked_coins",
		})
		return true
	return false


func _check_survival_victory(state: MatchState, events: Array[Dictionary]) -> bool:
	var living := state.get_living_seats()
	if living.size() <= 1:
		state.phase = MatchState.TurnPhase.MATCH_OVER
		state.end_reason = "survival"
		if living.size() == 1:
			state.winner_seat = living[0]
			state.is_draw = false
		else:
			state.winner_seat = -1
			state.is_draw = true
		events.append({
			"type": "MATCH_ENDED",
			"winner_seat": state.winner_seat,
			"is_draw": state.is_draw,
			"reason": "survival",
		})
		return true
	return false


func _resolve_round_cap(state: MatchState, events: Array[Dictionary]) -> void:
	state.phase = MatchState.TurnPhase.MATCH_OVER
	state.end_reason = "round_cap"

	var best_seats: Array[int] = []
	var best_key := Vector3i(-1, -1, -1)
	for seat in state.active_seats:
		var p: Dictionary = state.players[seat]
		var key := Vector3i(
			int(p["secured_loot"]),
			state.get_active_token_count(seat),
			int(p["total_collected"])
		)
		if best_seats.is_empty() or _compare_vec3i(key, best_key) > 0:
			best_key = key
			best_seats = [seat]
		elif key == best_key:
			best_seats.append(seat)

	if best_seats.size() == 1:
		state.winner_seat = best_seats[0]
		state.is_draw = false
	else:
		state.winner_seat = -1
		state.is_draw = true

	events.append({
		"type": "MATCH_ENDED",
		"winner_seat": state.winner_seat,
		"is_draw": state.is_draw,
		"reason": "round_cap",
	})


func _compare_vec3i(a: Vector3i, b: Vector3i) -> int:
	if a.x != b.x:
		return 1 if a.x > b.x else -1
	if a.y != b.y:
		return 1 if a.y > b.y else -1
	if a.z != b.z:
		return 1 if a.z > b.z else -1
	return 0
