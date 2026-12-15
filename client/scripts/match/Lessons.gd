class_name Lessons
extends RefCounted

## The Thief School lessons. Each one sets up a small scene on the real board and plays it with
## the real rules; only the dice and the rival's plans are fixed. TutorialDirector runs them.
##
## Scene: `blue` and `rival` are the tiles of the four thieves (HOME = hideout, OUT = eliminated),
## `carry` what blue thieves hold by slot, `rival_carry` the same for the rival, `loot` and
## `crates` what lies on the board. The rival's first thief takes all its turns, one step each.
## Steps: `do` is roll, move, gadget or next (read and tap NEXT). `roll` is the die, `dest` the
## only tile allowed, `target` where the gadget goes, `give` puts gadgets in the player's hand,
## `point` lights up tiles, `rival` makes the rival fire a gadget in the turn after this step.

const HOME := BoardGraph.HOME_BASE_SPACE
const OUT := BoardGraph.ELIMINATED_SPACE
const REWARD := 50

## What makes Master Heist different (menu and rule book).
const MASTER_LINES := [
	"Before banking, a thief must cross the middle and pass two other hatches.",
	"The lanes with a red sign are closed to your crew: your own, and the one opposite.",
	"Three dots on a thief show how far it is. All green: it may bank at your hatch. Then it starts again.",
]

const ALL := [
	{
		"id": "first", "title": "FIRST HEIST", "icon": "gold_bag",
		"about": "Grab, bank, catch, and take the crown.",
		"blue": [28, HOME, HOME, HOME], "rival": [20, 5, 7, HOME],
		"loot": {31: ["gold_bag"], 34: ["diamond_chest"], 48: ["royal_treasure"]},
		"tip": "One last tip: in a real match the Royal Vault opens after a few rounds. In the last rounds, bags and chests count double, but the crown stays at 100.",
		"steps": [
			{"do": "roll", "roll": 3, "text": "Welcome to the crew! Tap ROLL."},
			{"do": "move", "dest": 31, "text": "A 3! Tap the glowing tile to grab that gold bag."},
			{"do": "roll", "roll": 3, "text": "Your thief is carrying 10. A diamond chest is close. Roll again!"},
			{"do": "move", "dest": 34, "text": "Chests are worth 30. Each thief can carry two things."},
			{"do": "roll", "roll": 4, "text": "Carried loot can still be stolen. Your vault hatch is the shining blue one. Roll!"},
			{"do": "move", "dest": 2, "text": "Run past your hatch to BANK the loot. First crew to reach the target wins."},
			{"do": "roll", "roll": 3, "text": "40 coins, safe in the bank! Now look: a rival three steps ahead..."},
			{"do": "move", "dest": 5, "text": "Land on a rival to knock them out and take what they carry."},
			{"do": "gadget", "give": ["blaster"], "target": 7, "text": "Catching earns a bonus roll. You also found a BLASTER: tap it, then tap the rival in range."},
			{"do": "roll", "roll": 3, "text": "Now the big one. The Royal Vault in the middle is open, and the crown is worth 100. Roll!"},
			{"do": "move", "dest": 8, "text": "The lanes with arrows are shortcuts. Any crew can use any lane, both ways. Go to this one."},
			{"do": "roll", "roll": 4, "text": "Four steps to the crown. You must land on it exactly. Roll!"},
			{"do": "move", "dest": 48, "text": "Take the crown!"},
			{"do": "roll", "roll": 4, "text": "Everyone can see you now, so get it home fast. Your blue lane leads straight to your hatch. Roll!"},
			{"do": "move", "dest": 35, "text": "Land on your hatch to bank the crown and win."},
		],
	},
	{
		"id": "crew", "title": "YOUR CREW", "icon": "avatar_blue",
		"about": "Bring thieves out, pick who moves, and stay safe.",
		"blue": [12, HOME, HOME, HOME], "rival": [22, 13, HOME, HOME],
		"loot": {16: ["diamond_chest"]},
		"tip": "If you have no thief left on the street, you pay 10 coins, and then a 4, 5 or 6 brings one out.",
		"steps": [
			{"do": "next", "point": [1], "text": "Your crew has four thieves. Those in the hideout need a 5 or a 6 to come out, onto your blue star."},
			{"do": "roll", "roll": 5, "text": "Let's try. Roll!"},
			{"do": "move", "dest": 1, "text": "A 5! You could run with the thief outside, but a bigger crew has more choices. Tap your star."},
			{"do": "roll", "roll": 6, "text": "Two thieves are out. Roll again!"},
			{"do": "move", "dest": 1, "text": "A 6 brings a thief out too, and always gives a bonus roll. Bring out the third."},
			{"do": "roll", "roll": 4, "text": "Here is your bonus roll. But watch out: a third 6 in a row ends your turn."},
			{"do": "move", "dest": 16, "text": "Now you choose who moves. The thief in front can reach a chest. Tap the chest."},
			{"do": "next", "point": [13], "text": "See the rival three tiles behind you? Anyone 1 to 6 tiles behind can land on you. A caught thief is gone for good."},
			{"do": "roll", "roll": 3, "text": "Let's get that chest out of danger. Roll!"},
			{"do": "move", "dest": 19, "text": "Nobody can be caught on a star, not even on a rival's star. Hop onto it."},
			{"do": "next", "point": [1, 19], "text": "Safe! But only from being landed on. Gadgets still work on stars."},
		],
	},
	{
		"id": "loot", "title": "LOOT AND BANKING", "icon": "diamond_chest",
		"about": "Full hands, hatches, and stealing what others carry.",
		"blue": [10, 33, HOME, HOME], "rival": [24, 5, HOME, HOME],
		"carry": {1: ["gold_bag"]}, "rival_carry": {1: ["diamond_chest", "gold_bag"]},
		"loot": {13: ["gold_bag"], 16: ["diamond_chest"], 22: ["gold_bag"]},
		"tip": "Full hands are a target. Bank early when rivals are close behind, and chase rivals who carry a lot.",
		"steps": [
			{"do": "next", "point": [13, 16, 22], "text": "Bags are worth 10 and chests 30. You must stop on loot to pick it up. Running past it is not enough."},
			{"do": "roll", "roll": 3, "text": "Roll!"},
			{"do": "move", "dest": 13, "text": "Pick up the bag."},
			{"do": "roll", "roll": 3, "text": "One hand full, one hand free. Roll!"},
			{"do": "move", "dest": 16, "text": "Now the chest."},
			{"do": "roll", "roll": 6, "text": "Both hands are full: 40 coins. This thief can't pick up any more until it banks. Roll!"},
			{"do": "move", "dest": 22, "text": "Watch two things: the yellow hatch on the way doesn't bank for you, and the next bag stays where it is."},
			{"do": "roll", "roll": 4, "text": "A 6 means a bonus roll. Your other thief is close to home with a bag. Roll!"},
			{"do": "move", "dest": 1, "text": "You don't have to stop on your hatch. Running past it banks everything that thief carries."},
			{"do": "roll", "roll": 4, "text": "Banked coins can't be stolen, but carried loot can. That rival is carrying 40. Roll!"},
			{"do": "move", "dest": 5, "text": "Land on them. They drop everything, and you pick up what your hands can hold."},
		],
	},
	{
		"id": "gadgets", "title": "GADGETS", "icon": "gadget_crate",
		"about": "Blaster, Dynamite, Shield and Smoke, one by one.",
		"blue": [8, HOME, HOME, HOME], "rival": [20, 7, 9, 33],
		"crates": {40: "blaster"},
		"tip": "You can hold two gadgets. Don't save them for too long: you can't pick up a crate with two in hand.",
		"steps": [
			{"do": "roll", "roll": 2, "text": "Crates appear in the middle of the lanes. Each one hides a gadget. Roll!"},
			{"do": "move", "dest": 40, "text": "Stop on the crate to open it."},
			{"do": "next", "text": "A Blaster! You may use one gadget each turn, before you roll, or after you roll and before you move."},
			{"do": "gadget", "target": 7, "text": "BLASTER: knocks out a rival up to 3 tiles away, in any direction. Tap it, then tap the rival with the red ring."},
			{"do": "roll", "roll": 1, "text": "Got them! If they carry loot, it stays on that tile. A gadget gives no bonus roll, so now roll as usual."},
			{"do": "move", "dest": 41, "text": "Move on."},
			{"do": "gadget", "give": ["dynamite"], "target": 9, "text": "DYNAMITE: goes on any tile up to 4 tiles away. Tap it, then tap the glowing tile under the other rival."},
			{"do": "roll", "roll": 1, "text": "It goes off after the next player's turn and hits everyone on that tile, your own thieves too. Roll!"},
			{"do": "move", "dest": 48, "text": "Move on, and watch the tile."},
			{"do": "gadget", "give": ["shield"], "target": 48, "text": "Boom! SHIELD: stops one Blaster shot or one Dynamite. Tap it, then tap your thief."},
			{"do": "roll", "roll": 3, "text": "A Shield doesn't help when someone lands on you. Roll!"},
			{"do": "move", "dest": 36, "rival": {"gadget": "blaster", "target": 36}, "text": "That rival has a Blaster. Walk right past and see what happens."},
			{"do": "gadget", "give": ["smoke_bomb"], "target": 36, "text": "The Shield took the hit and broke. SMOKE: Blasters can't aim at you until your next turn. Tap it, then tap your thief."},
			{"do": "next", "text": "Smoke doesn't stop Dynamite, or a rival who lands on you. Only a star protects you from being landed on."},
		],
	},
	{
		"id": "vault", "title": "THE ROYAL VAULT", "icon": "royal_treasure",
		"about": "Crossing the middle and fighting for the crown.",
		"blue": [8, 43, HOME, HOME], "rival": [22, 48, 48, HOME],
		"loot": {48: ["royal_treasure"]},
		"tip": "There is only one crown. If its carrier is knocked out, it drops on that tile and anyone can take it.",
		"steps": [
			{"do": "next", "point": [35, 8, 17, 26], "text": "Four lanes lead to the middle. They start at the hatches, and you can enter at any of them."},
			{"do": "next", "point": [48], "text": "The Royal Vault opens after a few rounds. A banner tells you when. Two rivals are already there!"},
			{"do": "roll", "roll": 6, "text": "Your thief at the hatch is 4 steps away. Roll!"},
			{"do": "move", "dest": 37, "text": "A 6 is too many. You run straight through the middle and leave by another lane. You choose which. Take the blue one."},
			{"do": "roll", "roll": 2, "text": "Running through catches nobody and takes nothing. But a 6 gives a bonus roll, and your other thief is 2 steps away!"},
			{"do": "move", "dest": 48, "text": "Exactly right. Stopping in the middle catches every rival there, and the crown is yours."},
			{"do": "next", "text": "The crown fills one hand. Its carrier glows gold, so every rival knows who to chase."},
			{"do": "roll", "roll": 4, "text": "From the middle you may leave by any lane. Home is 4 steps away. Use your bonus roll!"},
			{"do": "move", "dest": 35, "text": "Bank the crown: 100 coins at once!"},
		],
	},
	{
		"id": "endgame", "title": "WINNING", "icon": "coin",
		"about": "Double loot and the three ways a match ends.",
		"blue": [33, 9, HOME, HOME], "rival": [11, OUT, OUT, OUT],
		"carry": {0: ["diamond_chest", "gold_bag"]}, "room": {"double_loot_round": 2},
		"tip": "If the rounds run out, the crew with the most banked coins wins. So never end a match with your hands full.",
		"steps": [
			{"do": "next", "text": "You win at once when you bank enough coins. The number after the slash on your card is the target."},
			{"do": "roll", "roll": 1, "text": "This thief carries 40 and the hatch is close. But it's nearly time for double loot. Roll!"},
			{"do": "move", "dest": 34, "text": "One step closer."},
			{"do": "next", "text": "Double loot has started! In the last rounds, bags and chests pay twice as much when you bank them."},
			{"do": "roll", "roll": 2, "text": "Go for it. Roll!"},
			{"do": "move", "dest": 0, "text": "Run past your hatch. Your 40 becomes 80!"},
			{"do": "next", "text": "There is a second way to win: be the last crew with any thieves left. Yellow has only one."},
			{"do": "roll", "roll": 4, "text": "And it's 4 tiles ahead of your other thief. Roll!"},
			{"do": "move", "dest": 13, "text": "Catch the last thief and the match is yours."},
		],
	},
]


static func find(id: String) -> Dictionary:
	for l in ALL:
		if String(l["id"]) == id:
			return l
	return ALL[0]


## The lesson after this one, or "" after the last.
static func next_id(id: String) -> String:
	var i := ALL.find(find(id))
	return String(ALL[i + 1]["id"]) if i + 1 < ALL.size() else ""


static func prepare(lesson: Dictionary, engine: RulesEngine) -> MatchState:
	var room := {"max_rounds": 99, "banked_coin_win_target": 140, "crown_return_rounds": 0, "grand_heist_announce_round": 98,
		"grand_heist_open_round": 99, "double_loot_round": 0, "max_board_gold": 0, "max_board_diamond": 0, "max_board_gadgets": 0}
	room.merge(lesson.get("room", {}), true)
	engine.override_rules({"rules": {"starting_deployed_tokens": 1}, "room": room})
	var humans: Array[int] = [0]
	var st := engine.create_match(2, humans)
	for pair in [[0, "blue", "carry"], [2, "rival", "rival_carry"]]:
		var tokens: Array = st.players[pair[0]]["tokens"]
		for i in range(tokens.size()):
			tokens[i]["space_id"] = int(lesson[pair[1]][i])
			(tokens[i]["carried_loot"] as Array).append_array((lesson.get(pair[2], {}) as Dictionary).get(i, []))
	st.board_treasures = (lesson.get("loot", {}) as Dictionary).duplicate(true)
	st.board_gadgets = (lesson.get("crates", {}) as Dictionary).duplicate()
	if st.board_treasures.has(engine.graph.center_space_id):
		st.grand_heist_state = "active"
	return st


## What the rival does now. `plan` is a step's `rival` entry, or empty.
static func rival_action(engine: RulesEngine, st: MatchState, plan: Dictionary) -> Dictionary:
	if st.phase == MatchState.TurnPhase.AWAITING_ROLL:
		if not plan.is_empty() and not st.gadget_used_this_turn:
			for act in engine.get_legal_gadget_actions(st):
				if String(act["gadget"]) == String(plan["gadget"]) and int(act["target_space_id"]) == int(plan["target"]):
					return {"a": "gadget", "gadget": act}
		return {"a": "roll"}
	var runner := int(st.players[2]["tokens"][0]["id"])
	var legal: Array = engine.get_legal_moves(st)
	for i in range(legal.size()):
		if int(legal[i]["token_id"]) == runner:
			return {"a": "move", "index": i}
	return {"a": "move", "index": 0}


## Does this action match what the step asks for?
static func step_allows(step: Dictionary, action: Dictionary, engine: RulesEngine, st: MatchState) -> bool:
	if String(action["a"]) != String(step["do"]):
		return false
	match String(step["do"]):
		"move":
			return int(engine.get_legal_moves(st)[int(action["index"])]["destination"]) == int(step["dest"])
		"gadget":
			return int(action["gadget"]["target_space_id"]) == int(step["target"])
	return true


static func start_step(step: Dictionary, st: MatchState) -> void:
	if step.has("give"):
		st.players[0]["gadgets"] = (step["give"] as Array).duplicate()
	if step.has("rival"):
		st.players[2]["gadgets"] = [String(step["rival"]["gadget"])]
