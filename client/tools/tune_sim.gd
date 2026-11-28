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
	"F_old_bot_both": {"smart": false,
		"2": {"banked_coin_win_target": 120, "grand_heist_announce_round": 3, "grand_heist_open_round": 4},
		"4": {"banked_coin_win_target": 160, "grand_heist_announce_round": 4, "grand_heist_open_round": 5}},
}


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var count := 300
	var names: Array = []
	for a in args:
		if String(a).is_valid_int():
			count = int(a)
		elif VARIANTS.has(a):
			names.append(a)
	if names.is_empty():
		names = VARIANTS.keys()
	for vname in names:
		for room_size in [2, 4]:
			_run_variant(String(vname), VARIANTS[vname], room_size, count)
	quit(0)


func _run_variant(vname: String, cfg: Dictionary, room_size: int, count: int) -> void:
	BotAI.smart_play = bool(cfg.get("smart", true))
	var base := RulesEngine.create_default(1)
	var rs: Dictionary = base.ruleset.duplicate(true)
	var overrides: Dictionary = cfg.get(str(room_size), {})
	for k in overrides.keys():
		rs["room_configs"][str(room_size)][k] = overrides[k]

	var ends := {"banked_coins": 0, "survival": 0, "round_cap": 0, "draw": 0}
	var rounds := 0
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
		var steps := 0
		while st.phase != MatchState.TurnPhase.MATCH_OVER and steps < 1500:
			steps += 1
			if not st.gadget_used_this_turn:
				var g := BotAI.choose_gadget_action(st, eng)
				if not g.is_empty():
					eng.apply_gadget(st, g)
					if st.phase == MatchState.TurnPhase.MATCH_OVER:
						break
			if st.phase == MatchState.TurnPhase.AWAITING_ROLL:
				eng.roll_dice(st)
			elif st.phase == MatchState.TurnPhase.AWAITING_MOVE:
				eng.apply_move(st, BotAI.choose_move_index(st, eng, bot_rng))
			if st.grand_heist_state == "claimed":
				claimed = true
		if claimed or st.grand_heist_state == "secured":
			crown_claimed += 1
		if st.grand_heist_state == "secured":
			crown_banked += 1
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
