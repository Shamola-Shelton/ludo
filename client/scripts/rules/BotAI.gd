class_name BotAI
extends RefCounted

## Tactical Heist Bot AI for 1v1 Duel & 4P Battle Royale Practice and simulations.
## Evaluates both gadget plays and movement choices (banking, Royal Treasure, captures, pickups).


## Habits: how much each kind of play is worth to a bot, relative to the balanced bot that the
## simulations use (persona "").
const PERSONAS := {
	"sid": {"name": "Sneaky Sid", "habit": "Plays safe and banks early", "risk": 2.2, "capture": 0.7, "loot": 0.9, "bank": 1.5, "crown": 0.6, "stalk": 0.0, "gadget": 0.0},
	"greta": {"name": "Greedy Greta", "habit": "Grabs everything that shines", "risk": 0.5, "capture": 0.8, "loot": 1.8, "bank": 0.9, "crown": 1.6, "stalk": 0.0, "gadget": 0.0},
	"hank": {"name": "Hunter Hank", "habit": "Comes after your thieves", "risk": 0.7, "capture": 1.8, "loot": 0.8, "bank": 0.9, "crown": 0.8, "stalk": 14.0, "gadget": -12.0},
}
## Easy bots misjudge moves and sometimes play at random; hard bots play their best move.
const SKILLS := {
	"easy": {"noise": 75.0, "blunder": 0.22},
	"normal": {"noise": 24.0, "blunder": 0.04},
	"hard": {"noise": 3.0, "blunder": 0.0},
}


static func choose_gadget_action(state: MatchState, engine: RulesEngine, persona: String = "", skill: String = "hard", rng: RandomNumberGenerator = null) -> Dictionary:
	if skill == "easy" and rng != null and rng.randf() < 0.6:
		return {}  # easy bots often forget they hold a gadget
	var habit: Dictionary = PERSONAS.get(persona, {})
	var actions := engine.get_legal_gadget_actions(state)
	if actions.is_empty():
		return {}

	var best_action: Dictionary = {}
	var best_score := 25.0 + float(habit.get("gadget", 0.0)) # Minimum threshold so bots don't waste gadgets pointlessly
	var seat := state.get_current_seat()

	for act in actions:
		var gtype := String(act["gadget"])
		var score := 0.0
		match gtype:
			"blaster":
				var target: Dictionary = state.tokens_by_id[int(act["target_token_id"])]
				score = 70.0 if not bool(target["shielded"]) else 35.0
				for item in target["carried_loot"]:
					score += float(engine.get_treasure_value(String(item))) * 0.8
			"smoke_bomb":
				var tok: Dictionary = state.tokens_by_id[int(act["target_token_id"])]
				var carried: Array = tok["carried_loot"]
				if not carried.is_empty():
					var val := 0.0
					for item in carried:
						val += float(engine.get_treasure_value(String(item)))
					if _enemy_within_steps(state, engine.graph, seat, int(tok["space_id"]), 5):
						score = 45.0 + val * 0.6
			"shield":
				var tok: Dictionary = state.tokens_by_id[int(act["target_token_id"])]
				var carried: Array = tok["carried_loot"]
				if not carried.is_empty():
					score = 48.0 + float(carried.size()) * 15.0
			"dynamite":
				var sid := int(act["target_space_id"])
				# High value if an enemy is already standing on that tile or 1-3 tiles ahead
				var enemies_on := 0
				for t in state.get_tokens_at_space(sid):
					if int(t["seat"]) != seat:
						enemies_on += 1
				if enemies_on > 0:
					score = 62.0 * float(enemies_on)
				elif sid == engine.graph.center_space_id and state.grand_heist_state == "active":
					score = 40.0

		if score > best_score:
			best_score = score
			best_action = act

	return best_action


## Crown-aware play: aims for an exact landing on the Royal Vault by covering as many die
## faces as possible, and keeps loaded thieves out of rivals' reach. Off = the 1.1.0 bot
## (kept only so the tuning tool can compare the two).
static var smart_play := true


static func choose_move_index(state: MatchState, engine: RulesEngine, rng: RandomNumberGenerator = null, persona: String = "", skill: String = "hard") -> int:
	var legal := engine.get_legal_moves(state)
	if legal.is_empty():
		return -1
	if legal.size() == 1:
		return 0

	var habit: Dictionary = PERSONAS.get(persona, {})
	var sk: Dictionary = SKILLS.get(skill, SKILLS["hard"])
	if rng != null and float(sk["blunder"]) > 0.0 and rng.randf() < float(sk["blunder"]):
		return rng.randi_range(0, legal.size() - 1)
	var w_risk := float(habit.get("risk", 1.0))
	var w_capture := float(habit.get("capture", 1.0))
	var w_loot := float(habit.get("loot", 1.0))
	var w_bank := float(habit.get("bank", 1.0))
	var w_crown := float(habit.get("crown", 1.0))
	var stalk := float(habit.get("stalk", 0.0))

	var best_idx := 0
	var best_score := -100000.0
	var seat := state.get_current_seat()
	var vault_gate := int(engine.graph.get_seat(seat)["vault_gate_tile"])
	var center := engine.graph.center_space_id
	var crown_on_vault := smart_play and state.grand_heist_state == "active" \
		and state.board_treasures.has(center) \
		and (state.board_treasures[center] as Array).has("royal_treasure")
	var threatened: Dictionary = _threatened_spaces(state, engine, seat) if smart_play else {}

	for i in range(legal.size()):
		var mv: Dictionary = legal[i]
		var tid := int(mv["token_id"])
		var tok: Dictionary = state.tokens_by_id[tid]
		var carried: Array = tok["carried_loot"]
		var dest := int(mv["destination"])
		var score := 0.0

		# 1. Banking carried loot at Vault Gate is huge
		if bool(mv.get("crosses_vault_gate", false)) and not carried.is_empty():
			var loot_val := 0.0
			for item in carried:
				loot_val += float(engine.get_treasure_value(String(item)))
			score += (90.0 + loot_val * 2.0) * w_bank

		# 2. Capturing an opponent token (especially one carrying loot!)
		for v_id in mv.get("would_capture", []):
			var vtok: Dictionary = state.tokens_by_id[int(v_id)]
			score += 95.0 * w_capture
			for item in vtok["carried_loot"]:
				score += float(engine.get_treasure_value(String(item))) * 0.9

		# 3. Picking up Treasure on destination
		if carried.size() < 2 and state.board_treasures.has(dest):
			for item in state.board_treasures[dest]:
				score += float(engine.get_treasure_value(String(item))) * 1.4 * w_loot

		# 4. Picking up a Gadget Crate on destination
		if (state.players[seat]["gadgets"] as Array).size() < 2 and state.board_gadgets.has(dest):
			score += 48.0

		# 5. Deploy fresh token
		if String(mv["type"]) == "deploy":
			score += 55.0 if state.get_on_board_token_count(seat) < 2 else 30.0

		# 6. Avoid landing on active Dynamite!
		if state.has_dynamite_at(dest) and not bool(tok["shielded"]):
			score -= 120.0

		# 7. Move closer to Vault Gate if carrying loot, else closer to Grand Heist / treasure
		if smart_play and not carried.is_empty() and threatened.has(dest) \
				and not bool(mv.get("crosses_vault_gate", false)):
			var at_risk := 0.0
			for item in carried:
				at_risk += float(engine.get_treasure_value(String(item)))
			score -= (20.0 + at_risk * 0.5) * w_risk
		if crown_on_vault and dest != center:
			# How many die faces would put one of my free-handed thieves exactly on the crown next turn?
			score += float(_crown_coverage(state, engine, seat, tid, dest, String(mv.get("end_spoke_dir", "none")))) * 14.0 * w_crown
		if stalk > 0.0 and carried.is_empty() and _enemy_within_steps(state, engine.graph, seat, dest, 5):
			score += stalk

		if engine.is_master():
			# The way home is long and differs per thief, so it is worked out step by step.
			if String(mv["type"]) == "move":
				var tour := int(tok["tour"])
				var before := engine.steps_to_bank(seat, int(tok["space_id"]), String(tok["spoke_dir"]), tour)
				var after := 0 if bool(mv["crosses_vault_gate"]) else engine.steps_to_bank(seat, dest, String(mv["end_spoke_dir"]), engine._tour_after(tour, mv["path"]))
				score += float(before - after) * (1.0 if carried.is_empty() else 2.5)
		if not carried.is_empty() and engine.is_master():
			pass
		elif not carried.is_empty():
			var d_gate := engine.graph.get_graph_distance(dest, vault_gate)
			score += maxf(0.0, 30.0 - float(d_gate) * 2.5)
		elif state.grand_heist_state == "active" and not crown_on_vault:
			var d_center := engine.graph.get_graph_distance(dest, engine.graph.center_space_id)
			score += maxf(0.0, 24.0 - float(d_center) * 2.5)

		if rng != null:
			score += rng.randf_range(0.0, float(sk["noise"]))

		if score > best_score:
			best_score = score
			best_idx = i

	return best_idx


## Number of die faces (0-6) with which some thief of `seat` that can still carry the crown
## would end exactly on the Royal Vault, after token `moved_id` goes to `moved_dest`.
static func _crown_coverage(state: MatchState, engine: RulesEngine, seat: int, moved_id: int, moved_dest: int, moved_dir: String) -> int:
	var mask := 0
	var center := engine.graph.center_space_id
	for tid in state.tokens_by_id.keys():
		var t: Dictionary = state.tokens_by_id[tid]
		if int(t["seat"]) != seat or (t["carried_loot"] as Array).size() >= 2:
			continue
		var sid := moved_dest if int(tid) == moved_id else int(t["space_id"])
		var sdir := moved_dir if int(tid) == moved_id else String(t.get("spoke_dir", "none"))
		if sid < 0 or sid == center:
			continue
		for r in range(1, 7):
			if mask & (1 << r):
				continue
			for p in engine.get_paths(seat, sid, r, sdir):
				if int(p["destination"]) == center:
					mask |= 1 << r
					break
	var n := 0
	for r in range(1, 7):
		if mask & (1 << r):
			n += 1
	return n


## Spaces a rival thief could capture on with its next roll (Deploy Tiles are safe).
static func _threatened_spaces(state: MatchState, engine: RulesEngine, seat: int) -> Dictionary:
	var out := {}
	for tid in state.tokens_by_id.keys():
		var t: Dictionary = state.tokens_by_id[tid]
		var sid := int(t["space_id"])
		if int(t["seat"]) == seat or sid < 0:
			continue
		for r in range(1, 7):
			for p in engine.get_paths(int(t["seat"]), sid, r, String(t.get("spoke_dir", "none"))):
				var d := int(p["destination"])
				if not engine.graph.is_safe_from_capture(d):
					out[d] = true
	return out


static func _enemy_within_steps(state: MatchState, graph: BoardGraph, my_seat: int, space_id: int, max_steps: int) -> bool:
	var near := graph.get_spaces_within_distance(space_id, max_steps)
	for sid in near:
		for t in state.get_tokens_at_space(sid):
			if int(t["seat"]) != my_seat:
				return true
	return false
