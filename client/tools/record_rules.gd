extends SceneTree

## Records whole matches with every state, legal move and bot decision, so that
## server/cloudflare/test/parity.mjs can check the JavaScript copy of the rules against them.
## godot --headless --path client -s res://tools/record_rules.gd -- <out.jsonl> [matches] [master]


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var f := FileAccess.open(args[0], FileAccess.WRITE)
	var matches := int(args[1]) if args.size() > 1 else 200
	var master := args.has("master")
	var pick := RandomNumberGenerator.new()
	for m in range(matches):
		pick.seed = 9000 + m
		var eng := RulesEngine.create_default(m + 1)
		if master:
			eng.override_rules(RulesEngine.MASTER)
		var size := 4 if m % 3 != 0 else 2
		var humans: Array[int] = [0]
		var st := eng.create_match(size, humans)
		f.store_line(JSON.stringify({"match": m, "seed": m + 1, "size": size, "humans": humans, "master": master, "state": st.to_dict()}))
		while st.phase != MatchState.TurnPhase.MATCH_OVER:
			var gadgets := eng.get_legal_gadget_actions(st)
			var legal := eng.get_legal_moves(st)
			var bots := {}
			for persona in ["", "sid", "greta", "hank"]:
				bots[persona] = [BotAI.choose_gadget_action(st, eng, persona), BotAI.choose_move_index(st, eng, null, persona)]
			var action := {"a": "roll"}
			# Half of the play is random, to reach situations a sensible player avoids
			if not gadgets.is_empty() and pick.randf() < 0.5:
				action = {"a": "gadget", "gadget": gadgets[pick.randi_range(0, gadgets.size() - 1)]}
			elif st.phase == MatchState.TurnPhase.AWAITING_MOVE:
				action = {"a": "move", "index": pick.randi_range(0, legal.size() - 1) if m % 2 == 0 else bots[""][1]}
			var events := eng.apply_action(st, action)
			f.store_line(JSON.stringify({"legal": legal, "gadgets": gadgets, "bots": bots, "action": action, "events": events, "state": st.to_dict()}))
	f.close()
	print("recorded %d matches" % matches)
	quit()
