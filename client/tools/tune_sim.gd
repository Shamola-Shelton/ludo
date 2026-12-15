extends SceneTree

## Pacing tuner: runs bot-vs-bot matches under ruleset variants and prints how matches end.
## Usage (headless):
##   godot --headless --path client --script res://tools/tune_sim.gd -- [matches_per_format] [variant ...]
## With no variant names, every variant in VARIANTS runs. Same seeds for every variant.

const VARIANTS := {
	"A_old_bot": {"smart": false},
	"B_smart_bot": {"smart": true},
	"C_smart_lower_targets": {"smart": true, "2": {"banked_coin_win_target": 120}, "4": {"banked_coin_win_target": 160}},
	"D_smart_earlier_heist": {"smart": true,
		"2": {"grand_heist_announce_round": 3, "grand_heist_open_round": 4},
		"4": {"grand_heist_announce_round": 4, "grand_heist_open_round": 5}},
	"E_smart_both": {"smart": true,
		"2": {"banked_coin_win_target": 120, "grand_heist_announce_round": 3, "grand_heist_open_round": 4},
		"4": {"banked_coin_win_target": 160, "grand_heist_announce_round": 4, "grand_heist_open_round": 5}},
	"G_smart_targets_low": {"smart": true, "2": {"banked_coin_win_target": 110}, "4": {"banked_coin_win_target": 140}},
	"H_smart_low_early": {"smart": true,
		"2": {"banked_coin_win_target": 110, "grand_heist_announce_round": 3, "grand_heist_open_round": 4},
		"4": {"banked_coin_win_target": 140, "grand_heist_announce_round": 4, "grand_heist_open_round": 5}},
	"P_no_blaster": {"smart": true, "pool": ["dynamite", "smoke_bomb", "shield"]},
	"P_no_dynamite": {"smart": true, "pool": ["blaster", "smoke_bomb", "shield"]},
	"P_no_smoke": {"smart": true, "pool": ["blaster", "dynamite", "shield"]},
	"P_no_shield": {"smart": true, "pool": ["blaster", "dynamite", "smoke_bomb"]},
	"P_no_gadgets": {"smart": true, "pool": []},
	# Deploy-rule candidates compared for 1.3.0. "B_smart_bot" is the shipped ruleset as it is on disk.
	"R_rules_1_2_0": {"smart": true, "rules": {"starting_deployed_tokens": 1, "deploy_roll_values": [6], "emergency_deploy_values": [5, 6]}},
	"R_start2": {"smart": true, "rules": {"starting_deployed_tokens": 2, "deploy_roll_values": [6], "emergency_deploy_values": [5, 6]}},
	"R_deploy56": {"smart": true, "rules": {"starting_deployed_tokens": 1, "deploy_roll_values": [5, 6], "emergency_deploy_values": [5, 6]}},
	"R_deploy16_start2": {"smart": true, "rules": {"starting_deployed_tokens": 2, "deploy_roll_values": [1, 6], "emergency_deploy_values": [5, 6]}},
	"R_deploy56_start2": {"smart": true, "rules": {"starting_deployed_tokens": 2, "deploy_roll_values": [5, 6], "emergency_deploy_values": [5, 6]}},
	# Match-ending candidates compared for 1.4.0.
	"E_old": {"smart": true, "2": {"double_loot_round": 0, "crown_return_rounds": 0}, "4": {"double_loot_round": 0, "crown_return_rounds": 0}},
	"E_dbl12": {"smart": true, "2": {"double_loot_round": 10, "crown_return_rounds": 0}, "4": {"double_loot_round": 12, "crown_return_rounds": 0}},
	"E_dbl13": {"smart": true, "2": {"double_loot_round": 11, "crown_return_rounds": 0}, "4": {"double_loot_round": 13, "crown_return_rounds": 0}},
	"E_crown4": {"smart": true, "2": {"double_loot_round": 0, "crown_return_rounds": 4}, "4": {"double_loot_round": 0, "crown_return_rounds": 4}},
	"E_dbl13_crown3": {"smart": true, "2": {"double_loot_round": 11, "crown_return_rounds": 3}, "4": {"double_loot_round": 13, "crown_return_rounds": 3}},
	"E_dbl14_crown3": {"smart": true, "2": {"double_loot_round": 12, "crown_return_rounds": 3}, "4": {"double_loot_round": 14, "crown_return_rounds": 3}},
	"E_target120": {"smart": true, "2": {"double_loot_round": 0, "crown_return_rounds": 0}, "4": {"double_loot_round": 0, "crown_return_rounds": 0, "banked_coin_win_target": 120}},
	# Double-loot candidates compared for 1.5.0, where the crown is never doubled.
	"N_old": {"smart": true, "2": {"double_loot_round": 11}, "4": {"double_loot_round": 13}, "rules": {"double_loot_items": ["gold_bag", "diamond_chest", "royal_treasure"]}},
	"N_crown100": {"smart": true, "2": {"double_loot_round": 11}, "4": {"double_loot_round": 13}, "rules": {"double_loot_items": ["gold_bag", "diamond_chest"]}},
	"N_crown100_triple": {"smart": true, "rules": {"double_loot_items": ["gold_bag", "diamond_chest"], "double_loot_multiplier": 3}},
	"F_old_bot_both": {"smart": false,
		"2": {"banked_coin_win_target": 120, "grand_heist_announce_round": 3, "grand_heist_open_round": 4},
		"4": {"banked_coin_win_target": 160, "grand_heist_announce_round": 4, "grand_heist_open_round": 5}},
}


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var count := 300
	var names: Array = []
	var sizes: Array = [2, 4]
	for a in args:
		if a == "4p" or a == "2p":
			sizes = [int(a)]
			continue
		if String(a).is_valid_int():
			count = int(a)
		elif VARIANTS.has(a):
			names.append(a)
	if names.is_empty():
		names = VARIANTS.keys()
	if args.has("weekly"):
		for h in WeeklyHeist.all():
			var o: Dictionary = h["overrides"]
			_run_variant("W_" + String(h["id"]), {"smart": true, "rules": o.get("rules", {}), "4": o.get("room", {})}, 4, count)
		names = []
	if args.has("personas"):
		_run_personas(count)
		names = []
	for vname in names:
		for room_size in sizes:
			_run_variant(String(vname), VARIANTS[vname], room_size, count)
	quit(0)


func _run_variant(vname: String, cfg: Dictionary, room_size: int, count: int) -> void:
	BotAI.smart_play = bool(cfg.get("smart", true))
	var base := RulesEngine.create_default(1)
	var rs: Dictionary = base.ruleset.duplicate(true)
	var overrides: Dictionary = cfg.get(str(room_size), {})
	for k in overrides.keys():
		rs["room_configs"][str(room_size)][k] = overrides[k]
	var rule_overrides: Dictionary = cfg.get("rules", {})
	for k in rule_overrides.keys():
		rs[k] = rule_overrides[k]
	if cfg.has("pool"):
		rs["gadget_pool"] = cfg["pool"]
		if (cfg["pool"] as Array).is_empty():
			rs["room_configs"][str(room_size)]["max_board_gadgets"] = 0
	var gstats := {}
	for g in GADGETS:
		gstats[g] = {"uses": 0, "rival_kills": 0, "own_kills": 0, "blocked": 0, "user_seats": 0, "user_wins": 0}

	var ends := {"banked_coins": 0, "survival": 0, "round_cap": 0, "draw": 0}
	var rounds := 0
	var rolls := 0
	var choice_rolls := 0   # rolls that left the player two or more legal moves
	var dead_rolls := 0     # rolls with no legal move at all
	var first_bank_rounds := 0
	var banked_matches := 0
	var captures := 0
	var lead_round := int(rs["room_configs"][str(room_size)]["max_rounds"]) - 6
	var lead_games := 0     # matches still running at lead_round with one clear leader
	var seat_wins := {}
	var lead_wins := 0      # ...that this leader went on to win
	var crown_claimed := 0
	var crown_banked := 0
	var top_banked_at_cap := 0
	var cap_games := 0
	var bot_rng := RandomNumberGenerator.new()
	bot_rng.seed = 5000 + room_size
	var t0 := Time.get_ticks_msec()

	for i in range(count):
		var eng := RulesEngine.create_default(2000 + room_size * 10000 + i)
		eng.ruleset = rs
		var st := eng.create_match(room_size, [])
		var claimed := false
		var used_by := {}  # gadget -> {seat: true}
		var steps := 0
		var first_bank := 0
		var leader := -1
		while st.phase != MatchState.TurnPhase.MATCH_OVER and steps < 1500:
			steps += 1
			if leader == -1 and st.round_number == lead_round:
				leader = _sole_leader(st)
			if not st.gadget_used_this_turn:
				var g := BotAI.choose_gadget_action(st, eng)
				if not g.is_empty():
					var gname := String(g["gadget"])
					_tally(gstats, used_by, gname, st.get_current_seat(), eng.apply_gadget(st, g))
					if st.phase == MatchState.TurnPhase.MATCH_OVER:
						break
			if st.phase == MatchState.TurnPhase.AWAITING_ROLL:
				rolls += 1
				eng.roll_dice(st)
				if st.phase == MatchState.TurnPhase.AWAITING_MOVE:
					if eng.get_legal_moves(st).size() >= 2:
						choice_rolls += 1
				else:
					dead_rolls += 1
			elif st.phase == MatchState.TurnPhase.AWAITING_MOVE:
				var evs := eng.apply_move(st, BotAI.choose_move_index(st, eng, bot_rng))
				for e in evs:
					if String(e["type"]) == "LOOT_BANKED" and first_bank == 0:
						first_bank = st.round_number
					elif String(e["type"]) == "TOKEN_ELIMINATED" and String(e["cause"]) == "capture":
						captures += 1
				_tally(gstats, used_by, "", -1, evs)
			if st.grand_heist_state == "claimed":
				claimed = true
		for g in used_by.keys():
			for seat in used_by[g].keys():
				gstats[g]["user_seats"] += 1
				if not st.is_draw and int(seat) == st.winner_seat:
					gstats[g]["user_wins"] += 1
		seat_wins[st.winner_seat] = int(seat_wins.get(st.winner_seat, 0)) + 1
		if leader >= 0:
			lead_games += 1
			if not st.is_draw and st.winner_seat == leader:
				lead_wins += 1
		if claimed or st.grand_heist_state == "secured":
			crown_claimed += 1
		if st.grand_heist_state == "secured":
			crown_banked += 1
		if first_bank > 0:
			first_bank_rounds += first_bank
			banked_matches += 1
		rounds += mini(st.round_number, st.max_rounds)
		if st.is_draw:
			ends["draw"] += 1
		else:
			ends[st.end_reason] += 1
		if st.end_reason == "round_cap":
			cap_games += 1
			var best := 0
			for s in st.active_seats:
				best = maxi(best, int(st.players[s]["secured_loot"]))
			top_banked_at_cap += best

	var pct := func(n: int) -> String: return "%5.1f%%" % (100.0 * n / count)
	print("%-24s %dP n=%d | banked %s | survival %s | cap %s | draw %s | rounds %.1f | crown taken %s banked %s | leader at cap %.0f/%d | %.0fs" % [
		vname, room_size, count, pct.call(ends["banked_coins"]), pct.call(ends["survival"]), pct.call(ends["round_cap"]),
		pct.call(ends["draw"]), float(rounds) / count, pct.call(crown_claimed), pct.call(crown_banked),
		float(top_banked_at_cap) / maxi(1, cap_games), int(rs["room_configs"][str(room_size)]["banked_coin_win_target"]),
		(Time.get_ticks_msec() - t0) / 1000.0])
	print("    agency: choice on %.0f%% of rolls | no move on %.0f%% | first bank in round %.1f | captures %.1f/match" % [
		100.0 * choice_rolls / maxi(1, rolls), 100.0 * dead_rolls / maxi(1, rolls),
		float(first_bank_rounds) / maxi(1, banked_matches), float(captures) / count])
	print("    comeback: the leader in round %d won %.0f%% of %d matches" % [lead_round, 100.0 * lead_wins / maxi(1, lead_games), lead_games])
	print("    wins by seat (0 moves first): %s" % [seat_wins])
	var parts: Array[String] = []
	for g in GADGETS:
		var d: Dictionary = gstats[g]
		if int(d["uses"]) == 0:
			continue
		var line := "%s %.1f/match" % [g, float(d["uses"]) / count]
		match g:
			"blaster": line += " kill %.0f%% blocked %.0f%%" % [100.0 * d["rival_kills"] / d["uses"], 100.0 * d["blocked"] / d["uses"]]
			"dynamite": line += " rival kills %.2f own kills %.2f /use" % [float(d["rival_kills"]) / d["uses"], float(d["own_kills"]) / d["uses"]]
		line += " | user win %.0f%%" % (100.0 * d["user_wins"] / maxi(1, d["user_seats"]))
		parts.append(line)
	print("    gadgets (fair share %.0f%%): %s" % [100.0 / room_size, " ; ".join(parts)])


## Seat with the most banked coins, or -2 when the lead is shared.
func _sole_leader(st: MatchState) -> int:
	var best := -1
	var seat := -2
	for s in st.active_seats:
		var coins := int(st.players[s]["secured_loot"])
		if coins > best:
			best = coins
			seat = s
		elif coins == best:
			seat = -2
	return seat


const GADGETS := ["blaster", "dynamite", "smoke_bomb", "shield"]


func _tally(gstats: Dictionary, used_by: Dictionary, gname: String, seat: int, events: Array[Dictionary]) -> void:
	if gname != "" and not events.is_empty():
		gstats[gname]["uses"] += 1
		if not used_by.has(gname):
			used_by[gname] = {}
		used_by[gname][seat] = true
	for e in events:
		match String(e["type"]):
			"TOKEN_ELIMINATED":
				var cause := String(e["cause"])
				if gstats.has(cause):
					if int(e["attacker_seat"]) == int(e["victim_seat"]):
						gstats[cause]["own_kills"] += 1
					else:
						gstats[cause]["rival_kills"] += 1
			"SHIELD_BLOCKED":
				var c := String(e.get("blocked_cause", ""))
				if gstats.has(c):
					gstats[c]["blocked"] += 1


## Four bots with different habits or skills at one table: nobody should run away with it,
## and easy bots should clearly lose to hard ones.
func _run_personas(count: int) -> void:
	for table in [[["sid", "hard"], ["greta", "hard"], ["hank", "hard"], ["", "hard"]],
			[["", "easy"], ["", "normal"], ["", "hard"], ["", "normal"]]]:
		var wins := {}
		var rng := RandomNumberGenerator.new()
		rng.seed = 77
		for i in range(count):
			var eng := RulesEngine.create_default(50000 + i)
			var st := eng.create_match(4, [])
			while st.phase != MatchState.TurnPhase.MATCH_OVER:
				var who: Array = table[(st.get_current_seat() + i) % 4]
				if not st.gadget_used_this_turn:
					var g := BotAI.choose_gadget_action(st, eng, who[0], who[1], rng)
					if not g.is_empty():
						eng.apply_gadget(st, g)
						continue
				if st.phase == MatchState.TurnPhase.AWAITING_ROLL:
					eng.roll_dice(st)
				else:
					eng.apply_move(st, BotAI.choose_move_index(st, eng, rng, who[0], who[1]))
			if st.winner_seat >= 0:
				var w: Array = table[(st.winner_seat + i) % 4]
				var k := "%s/%s" % [w[0] if w[0] != "" else "balanced", w[1]]
				wins[k] = int(wins.get(k, 0)) + 1
		print("TABLE of %d matches, wins: %s" % [count, wins])
