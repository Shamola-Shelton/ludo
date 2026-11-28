class_name MatchState
extends RefCounted

## Pure data representation of a Ludo: Heist -- Battle Royale match (49-tile v2).
## Serializable to Dictionary for server sync, SSE updates, replay, and JSON contract tests.

enum TurnPhase {
	AWAITING_ROLL,
	AWAITING_MOVE,
	MATCH_OVER,
}

var ruleset_version: String = "1.2.0"
var mode_id: String = "heist_battle_royale_4p"
var room_size: int = 4
var active_seats: Array[int] = []
var current_seat_index: int = 0
var round_number: int = 1
var max_rounds: int = 18
var banked_coin_win_target: int = 140
var match_version: int = 0
var phase: TurnPhase = TurnPhase.AWAITING_ROLL

var last_dice_roll: int = 0
var consecutive_sixes: int = 0
var gadget_used_this_turn: bool = false
var winner_seat: int = -1
var is_draw: bool = false
var end_reason: String = ""           # "banked_coins" | "survival" | "round_cap"

# Per-seat state keyed by seat_index (int)
var players: Dictionary = {}

# Token Dictionary schema:
# { id, seat, slot, space_id (-1=base, -2=eliminated, 0..48=board),
#   carried_loot: Array[String], shielded: bool, smoked_until_owner_turn: bool }
var tokens_by_id: Dictionary = {}

# Board items & hazards
var board_treasures: Dictionary = {}  # space_id (int) -> Array[String]
var board_gadgets: Dictionary = {}    # space_id (int) -> String
var dynamites: Array[Dictionary] = [] # { id, owner_seat, space_id, turns_remaining }
var next_dynamite_id: int = 1

var grand_heist_state: String = "inactive" # "inactive" | "countdown" | "active" | "claimed" | "secured"


func get_current_seat() -> int:
	if active_seats.is_empty():
		return -1
	return active_seats[current_seat_index]


func get_living_seats() -> Array[int]:
	var living: Array[int] = []
	for s in active_seats:
		if bool(players[s]["alive"]):
			living.append(s)
	return living


func get_active_token_count(seat: int) -> int:
	var count := 0
	var p: Dictionary = players.get(seat, {})
	for t in p.get("tokens", []):
		if int(t["space_id"]) != BoardGraph.ELIMINATED_SPACE:
			count += 1
	return count


func get_on_board_token_count(seat: int) -> int:
	var count := 0
	var p: Dictionary = players.get(seat, {})
	for t in p.get("tokens", []):
		if int(t["space_id"]) >= 0:
			count += 1
	return count


func get_tokens_at_space(space_id: int) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for tid in tokens_by_id.keys():
		var t: Dictionary = tokens_by_id[tid]
		if int(t["space_id"]) == space_id:
			found.append(t)
	return found


func has_dynamite_at(space_id: int) -> bool:
	for d in dynamites:
		if int(d["space_id"]) == space_id:
			return true
	return false


func to_dict() -> Dictionary:
	return {
		"ruleset_version": ruleset_version,
		"mode_id": mode_id,
		"room_size": room_size,
		"active_seats": active_seats.duplicate(),
		"current_seat_index": current_seat_index,
		"round_number": round_number,
		"max_rounds": max_rounds,
		"banked_coin_win_target": banked_coin_win_target,
		"match_version": match_version,
		"phase": phase,
		"last_dice_roll": last_dice_roll,
		"consecutive_sixes": consecutive_sixes,
		"gadget_used_this_turn": gadget_used_this_turn,
		"winner_seat": winner_seat,
		"is_draw": is_draw,
		"end_reason": end_reason,
		"players": players.duplicate(true),
		"board_treasures": board_treasures.duplicate(true),
		"board_gadgets": board_gadgets.duplicate(true),
		"dynamites": dynamites.duplicate(true),
		"grand_heist_state": grand_heist_state,
	}
