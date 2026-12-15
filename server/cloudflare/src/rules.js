// The match rules and the bots, for the Cloudflare server. A line-by-line translation of
// client/scripts/rules/{BoardGraph,MatchState,RulesEngine,BotAI}.gd: change both together.
// test/parity.mjs replays whole matches recorded from the game and fails on any difference.
// A match state here is the same plain data as MatchState.to_dict().
import board from "../../../client/data/board.json" with { type: "json" };
import ruleset from "../../../client/data/ruleset_v1.json" with { type: "json" };

export { ruleset };
export const AWAITING_ROLL = 0;
export const AWAITING_MOVE = 1;
export const MATCH_OVER = 2;
const HOME_BASE = -1;
const ELIMINATED = -2;

// --- Board -------------------------------------------------------------------------------

const nodes = new Map(Object.entries(board.nodes).map(([id, node]) => [Number(id), node]));
const seats = new Map(Object.values(board.players).map((p) => [p.seat_index, p]));
const CENTER = board.spawns.grand_heist[0];
const zoneOf = (id) => nodes.get(id).zone ?? "outer_loop";
const isSafe = (id) => Boolean(nodes.get(id)?.safe_from_capture);

export function legalPaths(start, steps, spokeDir = "none") {
	const results = [];
	if (steps <= 0 || !nodes.has(start)) return results;
	const seen = new Set();
	const add = (path, label, endDir) => {
		const destination = path[path.length - 1];
		if (seen.has(destination)) return;
		seen.add(destination);
		results.push({ path: [...path], destination, branch_label: label, end_spoke_dir: endDir });
	};
	// `noEnter`: the lane tile just left through this hatch. Going back in would be a U-turn.
	const outer = (cur, rem, path, noEnter = -1) => {
		if (rem === 0) return add(path, "outer_loop", "none");
		for (const next of nodes.get(cur).next ?? []) {
			const zone = zoneOf(next);
			if (zone === "outer_loop") outer(next, rem - 1, [...path, next]);
			else if (zone === "spoke" && next !== noEnter) inward(next, rem - 1, [...path, next]);
		}
	};
	const inward = (cur, rem, path) => {
		if (rem === 0) return add(path, "spoke", "inward");
		const next = nodes.get(cur).next?.[0];
		if (next === undefined) return;
		if (next === CENTER) throughCenter(cur, rem - 1, [...path, next]);
		else inward(next, rem - 1, [...path, next]);
	};
	const throughCenter = (from, rem, path) => {
		if (rem === 0) return add(path, "center", "outward");
		for (const exit of nodes.get(CENTER).next ?? []) {
			if (exit !== from) outward(exit, CENTER, rem - 1, [...path, exit]);
		}
	};
	const outward = (cur, prev, rem, path) => {
		if (rem === 0) {
			const zone = zoneOf(path[path.length - 1]);
			return add(path, zone, zone === "spoke" ? "outward" : "none");
		}
		if (zoneOf(cur) === "spoke") {
			const next = nodes.get(cur).next?.[1];
			if (next === undefined || next === prev) return;
			outward(next, cur, rem - 1, [...path, next]);
		} else {
			outer(cur, rem, path, prev);
		}
	};
	const zone = zoneOf(start);
	if (zone === "center") {
		for (const first of nodes.get(start).next ?? []) outward(first, start, steps - 1, [first]);
	} else if (zone === "spoke") {
		if (spokeDir === "outward") outward(start, -1, steps, []);
		else inward(start, steps, []);
	} else {
		outer(start, steps, []);
	}
	return results;
}

// Distances over `links` in the order they are found. Same order as the game's search.
function distancesFrom(origin, max) {
	const found = new Map();
	if (!nodes.has(origin)) return found;
	found.set(origin, 0);
	for (const [cur, dist] of found) {
		if (dist >= max) continue;
		for (const next of nodes.get(cur).links ?? []) if (!found.has(next)) found.set(next, dist + 1);
	}
	return found;
}
const spacesWithin = (origin, max) => [...distancesFrom(origin, max).keys()].slice(1);
const distance = (a, b) => distancesFrom(a, 999).get(b) ?? 999;

// --- State -------------------------------------------------------------------------------

export const currentSeat = (st) => st.active_seats[st.current_seat_index];
export const allTokens = (st) => st.active_seats.flatMap((seat) => st.players[seat].tokens);
const tokenById = (st, id) => allTokens(st).find((t) => t.id === id);
const tokensAt = (st, space) => allTokens(st).filter((t) => t.space_id === space);
export const aliveCount = (st, seat) => st.players[seat].tokens.filter((t) => t.space_id !== ELIMINATED).length;
const onBoardCount = (st, seat) => st.players[seat].tokens.filter((t) => t.space_id >= 0).length;
const dynamiteAt = (st, space) => st.dynamites.some((d) => d.space_id === space);
const roomConfig = (st) => ruleset.room_configs[st.room_size];
const treasureValue = (kind) => ruleset.treasure_values[kind] ?? 10;

// `rng` needs int(from, to) with both ends included, and float() from 0 to 1.
export function createMatch(size, humanSeats, rng) {
	const cfg = ruleset.room_configs[size];
	const st = {
		ruleset_version: ruleset.ruleset_version,
		mode_id: cfg.mode_id,
		room_size: size,
		active_seats: [...cfg.active_seats],
		current_seat_index: 0,
		round_number: 1,
		max_rounds: cfg.max_rounds,
		banked_coin_win_target: cfg.banked_coin_win_target,
		match_version: 1,
		phase: AWAITING_ROLL,
		last_dice_roll: 0,
		consecutive_sixes: 0,
		gadget_used_this_turn: false,
		winner_seat: -1,
		is_draw: false,
		end_reason: "",
		players: {},
		board_treasures: {},
		board_gadgets: {},
		dynamites: [],
		grand_heist_state: "inactive",
		crown_banked_round: 0,
		next_dynamite_id: 1,
	};
	let nextId = 0;
	for (const seat of st.active_seats) {
		const meta = seats.get(seat);
		const key = Object.keys(board.players).find((k) => board.players[k] === meta);
		const tokens = [];
		for (let slot = 0; slot < ruleset.tokens_per_player; slot++) {
			tokens.push({
				id: nextId++,
				seat,
				slot,
				space_id: slot < ruleset.starting_deployed_tokens ? meta.deploy_tile : HOME_BASE,
				spoke_dir: "none",
				carried_loot: [],
				shielded: false,
				smoked_until_owner_turn: false,
			});
		}
		st.players[seat] = {
			seat,
			key,
			name: key[0].toUpperCase() + key.slice(1),
			color_hex: meta.color_hex,
			alive: true,
			is_bot: !humanSeats.includes(seat),
			secured_loot: 0,
			total_collected: 0,
			gadgets: [],
			tokens,
		};
	}
	for (const seat of st.active_seats) {
		for (let i = 0; i < (ruleset.starting_gadgets ?? 0); i++) {
			st.players[seat].gadgets.push(ruleset.gadget_pool[rng.int(0, ruleset.gadget_pool.length - 1)]);
		}
	}
	spawnPickups(st, [], rng);
	return st;
}

// --- Actions -----------------------------------------------------------------------------

// {a: "roll"}, {a: "move", index} or {a: "gadget", gadget: {...}}. Illegal actions return no
// events and change nothing.
export function applyAction(st, action, rng) {
	switch (action?.a) {
		case "roll": return rollDice(st, rng);
		case "move": return applyMove(st, action.index ?? -1, rng);
		case "gadget": return applyGadget(st, action.gadget ?? {});
	}
	return [];
}

function bankMultiplier(st) {
	const from = roomConfig(st).double_loot_round ?? 0;
	return from <= 0 || st.round_number < from ? 1 : (ruleset.double_loot_multiplier ?? 2);
}

function rollDice(st, rng) {
	const events = [];
	if (st.phase !== AWAITING_ROLL) return events;
	const seat = currentSeat(st);
	const roll = rng.int(1, 6);
	st.last_dice_roll = roll;
	st.match_version++;
	let forfeited = false;
	if (roll === 6) {
		st.consecutive_sixes++;
		forfeited = st.consecutive_sixes > ruleset.max_consecutive_sixes;
	} else {
		st.consecutive_sixes = 0;
	}
	events.push({ type: "DICE_ROLLED", seat, value: roll, forfeited });
	if (forfeited) {
		st.consecutive_sixes = 0;
		events.push(...endTurn(st, rng));
		return events;
	}
	st.phase = AWAITING_MOVE;
	if (legalMoves(st).length === 0) {
		events.push({ type: "NO_LEGAL_MOVES", seat, roll });
		st.consecutive_sixes = 0;
		events.push(...endTurn(st, rng));
	}
	return events;
}

function capturable(st, attacker, space) {
	if (isSafe(space)) return [];
	const smokeBlocks = ruleset.gadgets.smoke_bomb.blocks_ordinary_capture;
	return tokensAt(st, space)
		.filter((t) => t.seat !== attacker && !(t.smoked_until_owner_turn && smokeBlocks))
		.map((t) => t.id);
}

export function legalMoves(st) {
	const moves = [];
	if (st.phase !== AWAITING_MOVE) return moves;
	const seat = currentSeat(st);
	const roll = st.last_dice_roll;
	const { deploy_tile: deployTile, vault_gate_tile: gate } = seats.get(seat);
	const canDeploy = ruleset.deploy_roll_values.includes(roll)
		|| (onBoardCount(st, seat) === 0 && ruleset.emergency_deploy_values.includes(roll));
	for (const t of st.players[seat].tokens) {
		if (t.space_id === ELIMINATED) continue;
		if (t.space_id === HOME_BASE) {
			if (canDeploy) {
				moves.push({
					type: "deploy", token_id: t.id, path: [deployTile], destination: deployTile, branch_label: "deploy",
					end_spoke_dir: "none", would_capture: capturable(st, seat, deployTile), crosses_vault_gate: false,
				});
			}
			continue;
		}
		for (const p of legalPaths(t.space_id, roll, t.spoke_dir)) {
			moves.push({
				type: "move", token_id: t.id, ...p,
				would_capture: capturable(st, seat, p.destination), crosses_vault_gate: p.path.includes(gate),
			});
		}
	}
	return moves;
}

function applyMove(st, index, rng) {
	const events = [];
	if (st.phase !== AWAITING_MOVE) return events;
	const move = legalMoves(st)[index];
	if (!move) return events;
	const seat = currentSeat(st);
	const token = tokenById(st, move.token_id);
	const from = token.space_id;
	const gate = seats.get(seat).vault_gate_tile;
	token.space_id = move.destination;
	token.spoke_dir = move.end_spoke_dir;
	st.match_version++;
	if (move.type === "deploy") {
		events.push({ type: "TOKEN_DEPLOYED", seat, token_id: token.id, slot: token.slot, destination: move.destination });
	} else {
		events.push({
			type: "TOKEN_MOVED", seat, token_id: token.id, from_space: from, path: move.path, destination: move.destination,
		});
	}

	// 1. Banking: passing or reaching the own hatch
	if (move.path.includes(gate) && token.carried_loot.length > 0) {
		const items = token.carried_loot;
		const doubled = ruleset.double_loot_items;
		let face = 0;
		let coins = 0;
		for (const item of items) {
			face += treasureValue(item);
			coins += treasureValue(item) * (doubled.includes(item) ? bankMultiplier(st) : 1);
			if (item === "royal_treasure") {
				st.grand_heist_state = "secured";
				st.crown_banked_round = st.round_number;
			}
		}
		token.carried_loot = [];
		const player = st.players[seat];
		player.secured_loot += coins;
		events.push({
			type: "LOOT_BANKED", seat, token_id: token.id, space_id: gate, items, coins,
			multiplier: coins > face ? bankMultiplier(st) : 1, new_secured_total: player.secured_loot,
		});
		if (player.secured_loot >= st.banked_coin_win_target) {
			finish(st, events, "banked_coins", seat);
			return events;
		}
	}

	// 2. Catching every rival on the tile
	for (const id of move.would_capture) eliminate(st, id, seat, "capture", events);
	if (checkSurvival(st, events)) return events;

	// 3. and 4. Loot and crates
	pickUpTreasure(st, token, events);
	pickUpGadget(st, seat, token, events);

	// 5. Bonus roll
	const caught = ruleset.bonus_roll_on_capture && move.would_capture.length > 0;
	if ((ruleset.bonus_roll_on_six && st.last_dice_roll === 6) || caught) {
		st.phase = AWAITING_ROLL;
		events.push({ type: "BONUS_ROLL", seat, reason: caught ? "capture" : "rolled_six" });
		return events;
	}
	st.consecutive_sixes = 0;
	events.push(...endTurn(st, rng));
	return events;
}

export function legalGadgetActions(st) {
	const actions = [];
	if (st.phase === MATCH_OVER || st.gadget_used_this_turn) return actions;
	const seat = currentSeat(st);
	const { gadgets, tokens } = st.players[seat];
	const mine = tokens.filter((t) => t.space_id >= 0);
	if (gadgets.length === 0 || mine.length === 0) return actions;
	gadgets.forEach((gadget, slot_index) => {
		if (gadgets.indexOf(gadget) !== slot_index) return;
		const seen = new Set();
		for (const t of mine) {
			if (gadget === "blaster") {
				for (const space of spacesWithin(t.space_id, ruleset.gadgets.blaster.range_steps)) {
					for (const target of tokensAt(st, space)) {
						if (target.seat === seat || target.smoked_until_owner_turn || seen.has(target.id)) continue;
						seen.add(target.id);
						actions.push({ gadget, slot_index, source_token_id: t.id, target_token_id: target.id, target_space_id: space });
					}
				}
			} else if (gadget === "dynamite") {
				for (const space of spacesWithin(t.space_id, ruleset.gadgets.dynamite.range_steps)) {
					if (seen.has(space) || dynamiteAt(st, space)) continue;
					seen.add(space);
					actions.push({ gadget, slot_index, source_token_id: t.id, target_space_id: space });
				}
			} else if (gadget === "smoke_bomb" ? !t.smoked_until_owner_turn : gadget === "shield" && !t.shielded) {
				actions.push({ gadget, slot_index, target_token_id: t.id, target_space_id: t.space_id });
			}
		}
	});
	return actions;
}

function applyGadget(st, action) {
	const events = [];
	if (st.phase === MATCH_OVER || st.gadget_used_this_turn) return events;
	const seat = currentSeat(st);
	const { gadget } = action;
	const held = st.players[seat].gadgets;
	const slot = held.indexOf(gadget);
	if (slot === -1) return events;
	const same = (a, b) => (a ?? -1) === (b ?? -1);
	const legal = legalGadgetActions(st).some((a) => a.gadget === gadget
		&& same(a.target_token_id, action.target_token_id) && same(a.target_space_id, action.target_space_id));
	if (!legal) return events;
	held.splice(slot, 1);
	st.gadget_used_this_turn = true;
	st.match_version++;
	if (gadget === "dynamite") {
		const fuse = ruleset.gadgets.dynamite.detonate_after_turns;
		const space_id = action.target_space_id;
		const id = st.next_dynamite_id++;
		st.dynamites.push({ id, owner_seat: seat, space_id, turns_remaining: fuse, armed: false });
		events.push({ type: "DYNAMITE_PLACED", seat, dynamite_id: id, space_id, turns_remaining: fuse });
		return events;
	}
	const target = tokenById(st, action.target_token_id);
	if (gadget === "blaster") {
		events.push({
			type: "BLASTER_FIRED", seat, source_token_id: action.source_token_id ?? -1, target_token_id: target.id,
			target_space_id: target.space_id,
		});
		if (target.shielded) {
			breakShield(target, "blaster", events);
		} else {
			eliminate(st, target.id, seat, "blaster", events);
			checkSurvival(st, events);
		}
	} else if (gadget === "smoke_bomb") {
		target.smoked_until_owner_turn = true;
		events.push({ type: "SMOKE_ACTIVATED", seat, token_id: target.id, space_id: target.space_id });
	} else if (gadget === "shield") {
		target.shielded = true;
		events.push({ type: "SHIELD_ACTIVATED", seat, token_id: target.id, space_id: target.space_id });
	}
	return events;
}

// --- What happens next -------------------------------------------------------------------

function breakShield(token, cause, events) {
	token.shielded = false;
	events.push({ type: "SHIELD_BLOCKED", token_id: token.id, seat: token.seat, space_id: token.space_id, blocked_cause: cause });
}

function eliminate(st, id, attacker, cause, events) {
	const victim = tokenById(st, id);
	const space = victim.space_id;
	const dropped = victim.carried_loot;
	Object.assign(victim, {
		space_id: ELIMINATED, spoke_dir: "none", carried_loot: [], shielded: false, smoked_until_owner_turn: false,
	});
	events.push({
		type: "TOKEN_ELIMINATED", attacker_seat: attacker, victim_seat: victim.seat, victim_token_id: id, space_id: space, cause,
	});
	if (dropped.length > 0 && nodes.has(space)) {
		(st.board_treasures[space] ??= []).push(...dropped);
		if (dropped.includes("royal_treasure")) st.grand_heist_state = "active";
		events.push({ type: "LOOT_DROPPED", space_id: space, items: dropped });
	}
	const player = st.players[victim.seat];
	if (player.alive && aliveCount(st, victim.seat) === 0) {
		player.alive = false;
		events.push({ type: "PLAYER_ELIMINATED", seat: victim.seat });
	}
}

function pickUpTreasure(st, token, events) {
	const space = token.space_id;
	const pile = st.board_treasures[space];
	if (!pile?.length || token.carried_loot.length >= ruleset.token_carry_limit) return;
	pile.sort((a, b) => treasureValue(b) - treasureValue(a));
	const picked = pile.splice(0, ruleset.token_carry_limit - token.carried_loot.length);
	token.carried_loot.push(...picked);
	if (picked.includes("royal_treasure")) st.grand_heist_state = "claimed";
	if (pile.length === 0) delete st.board_treasures[space];
	for (const item of picked) st.players[token.seat].total_collected += treasureValue(item);
	events.push({ type: "TREASURE_PICKED", seat: token.seat, token_id: token.id, space_id: space, items: picked });
}

function pickUpGadget(st, seat, token, events) {
	const gadget = st.board_gadgets[token.space_id];
	const held = st.players[seat].gadgets;
	if (gadget === undefined || held.length >= ruleset.player_gadget_limit) return;
	delete st.board_gadgets[token.space_id];
	held.push(gadget);
	events.push({ type: "GADGET_PICKED", seat, token_id: token.id, space_id: token.space_id, gadget });
}

function endTurn(st, rng) {
	const events = [];
	const ending = currentSeat(st);

	// 1. Dynamite arms when the turn of the crew that placed it ends, and goes off after the next turn
	const remaining = [];
	for (const d of st.dynamites) {
		if (!d.armed) {
			if (d.owner_seat === ending) d.armed = true;
			remaining.push(d);
			continue;
		}
		d.turns_remaining--;
		if (d.turns_remaining > 0) {
			remaining.push(d);
			continue;
		}
		events.push({ type: "DYNAMITE_DETONATED", dynamite_id: d.id, owner_seat: d.owner_seat, space_id: d.space_id });
		for (const t of tokensAt(st, d.space_id)) {
			if (t.shielded) breakShield(t, "dynamite", events);
			else eliminate(st, t.id, d.owner_seat, "dynamite", events);
		}
	}
	st.dynamites = remaining;
	if (checkSurvival(st, events)) return events;

	// 2. Next living crew
	const n = st.active_seats.length;
	let wrapped = false;
	for (let step = 1; step <= n; step++) {
		const next = (st.current_seat_index + step) % n;
		if (next <= st.current_seat_index) wrapped = true;
		if (st.players[st.active_seats[next]].alive) {
			st.current_seat_index = next;
			break;
		}
	}
	if (wrapped) {
		st.round_number++;
		if (st.round_number > st.max_rounds) {
			resolveRoundCap(st, events);
			return events;
		}
		newRound(st, events, rng);
	}

	// 3. Its smoke clears, and a crew with nobody on the street pays
	const seat = currentSeat(st);
	const player = st.players[seat];
	st.gadget_used_this_turn = false;
	for (const t of player.tokens) t.smoked_until_owner_turn = false;
	const lost = Math.min(player.secured_loot, ruleset.zero_board_upkeep_penalty);
	if (onBoardCount(st, seat) === 0 && aliveCount(st, seat) > 0 && lost > 0) {
		player.secured_loot -= lost;
		events.push({ type: "UPKEEP_PENALTY", seat, coins_lost: lost });
	}
	st.phase = AWAITING_ROLL;
	events.push({ type: "TURN_STARTED", seat, round: st.round_number });
	return events;
}

function newRound(st, events, rng) {
	const cfg = roomConfig(st);
	const opens = cfg.grand_heist_open_round;
	const returnAfter = cfg.crown_return_rounds ?? 0;
	if (st.grand_heist_state === "secured" && returnAfter > 0 && st.round_number >= st.crown_banked_round + returnAfter) {
		st.grand_heist_state = "countdown";
	}
	if ((cfg.double_loot_round ?? 0) === st.round_number) {
		events.push({ type: "DOUBLE_LOOT_STARTED", multiplier: bankMultiplier(st) });
	}
	if (st.grand_heist_state === "inactive" && st.round_number >= cfg.grand_heist_announce_round) {
		st.grand_heist_state = "countdown";
		events.push({ type: "GRAND_HEIST_ANNOUNCED", opens_on_round: opens, rounds_left: Math.max(0, opens - st.round_number) });
	}
	if (st.grand_heist_state === "countdown" && st.round_number >= opens) {
		st.grand_heist_state = "active";
		const pile = (st.board_treasures[CENTER] ??= []);
		if (!pile.includes("royal_treasure")) {
			pile.push("royal_treasure");
			events.push({ type: "TREASURE_SPAWNED", space_id: CENTER, item: "royal_treasure" });
		}
		events.push({ type: "GRAND_HEIST_OPENED", space_id: CENTER });
	}
	spawnPickups(st, events, rng);
}

function spawnPickups(st, events, rng) {
	const cfg = roomConfig(st);
	for (const [kind, max] of [["gold_bag", cfg.max_board_gold], ["diamond_chest", cfg.max_board_diamond]]) {
		let count = Object.values(st.board_treasures).flat().filter((item) => item === kind).length;
		for (const space of board.spawns[kind]) {
			if (count >= max) break;
			if (st.board_treasures[space] || tokensAt(st, space).length > 0) continue;
			st.board_treasures[space] = [kind];
			count++;
			events.push({ type: "TREASURE_SPAWNED", space_id: space, item: kind });
		}
	}
	for (const space of board.spawns.gadget_crate) {
		if (Object.keys(st.board_gadgets).length >= cfg.max_board_gadgets) break;
		if (st.board_gadgets[space] !== undefined || tokensAt(st, space).length > 0) continue;
		st.board_gadgets[space] = ruleset.gadget_pool[rng.int(0, ruleset.gadget_pool.length - 1)];
	}
}

function finish(st, events, reason, winner) {
	st.phase = MATCH_OVER;
	st.end_reason = reason;
	st.winner_seat = winner;
	st.is_draw = winner === -1;
	events.push({ type: "MATCH_ENDED", winner_seat: winner, is_draw: st.is_draw, reason });
}

function checkSurvival(st, events) {
	const living = st.active_seats.filter((seat) => st.players[seat].alive);
	if (living.length > 1) return false;
	finish(st, events, "survival", living[0] ?? -1);
	return true;
}

function resolveRoundCap(st, events) {
	const key = (seat) => [st.players[seat].secured_loot, aliveCount(st, seat), st.players[seat].total_collected];
	const compare = (a, b) => key(a).map((v, i) => v - key(b)[i]).find((d) => d !== 0) ?? 0;
	const order = [...st.active_seats].sort((a, b) => compare(b, a));
	finish(st, events, "round_cap", compare(order[0], order[1]) === 0 ? -1 : order[0]);
}

// --- Bots --------------------------------------------------------------------------------

export const PERSONAS = {
	sid: { name: "Sneaky Sid", risk: 2.2, capture: 0.7, loot: 0.9, bank: 1.5, crown: 0.6, stalk: 0, gadget: 0 },
	greta: { name: "Greedy Greta", risk: 0.5, capture: 0.8, loot: 1.8, bank: 0.9, crown: 1.6, stalk: 0, gadget: 0 },
	hank: { name: "Hunter Hank", risk: 0.7, capture: 1.8, loot: 0.8, bank: 0.9, crown: 0.8, stalk: 14, gadget: -12 },
};
const BALANCED = { risk: 1, capture: 1, loot: 1, bank: 1, crown: 1, stalk: 0, gadget: 0 };
const NORMAL = { noise: 24, blunder: 0.04 };
const worth = (items) => items.reduce((sum, item) => sum + treasureValue(item), 0);
const enemyWithin = (st, seat, space, steps) =>
	spacesWithin(space, steps).some((s) => tokensAt(st, s).some((t) => t.seat !== seat));

export function chooseGadget(st, persona = "") {
	const habit = PERSONAS[persona] ?? BALANCED;
	const seat = currentSeat(st);
	let best = null;
	let bestScore = 25 + habit.gadget; // below this a gadget would be wasted
	for (const act of legalGadgetActions(st)) {
		let score = 0;
		if (act.gadget === "dynamite") {
			const enemies = tokensAt(st, act.target_space_id).filter((t) => t.seat !== seat).length;
			if (enemies > 0) score = 62 * enemies;
			else if (act.target_space_id === CENTER && st.grand_heist_state === "active") score = 40;
		} else {
			const token = tokenById(st, act.target_token_id);
			const loot = token.carried_loot;
			if (act.gadget === "blaster") {
				score = token.shielded ? 35 : 70;
				for (const item of loot) score += treasureValue(item) * 0.8;
			} else if (act.gadget === "smoke_bomb") {
				if (loot.length > 0 && enemyWithin(st, seat, token.space_id, 5)) score = 45 + worth(loot) * 0.6;
			} else if (loot.length > 0) {
				score = 48 + loot.length * 15;
			}
		}
		if (score > bestScore) {
			bestScore = score;
			best = act;
		}
	}
	return best;
}

// Plays like the game's "normal" bot. With rng null it plays its best move.
export function chooseMove(st, rng = null, persona = "") {
	const legal = legalMoves(st);
	if (legal.length <= 1) return legal.length - 1;
	if (rng && rng.float() < NORMAL.blunder) return rng.int(0, legal.length - 1);
	const habit = PERSONAS[persona] ?? BALANCED;
	const seat = currentSeat(st);
	const gate = seats.get(seat).vault_gate_tile;
	const heistOpen = st.grand_heist_state === "active";
	const crownOnVault = heistOpen && Boolean(st.board_treasures[CENTER]?.includes("royal_treasure"));
	const threatened = threatenedSpaces(st, seat);
	let best = 0;
	let bestScore = -100000;
	legal.forEach((move, i) => {
		const token = tokenById(st, move.token_id);
		const loot = token.carried_loot;
		const dest = move.destination;
		let score = 0;
		if (move.crosses_vault_gate && loot.length > 0) score += (90 + worth(loot) * 2) * habit.bank;
		for (const id of move.would_capture) {
			score += 95 * habit.capture;
			for (const item of tokenById(st, id).carried_loot) score += treasureValue(item) * 0.9;
		}
		if (loot.length < 2) for (const item of st.board_treasures[dest] ?? []) score += treasureValue(item) * 1.4 * habit.loot;
		if (st.players[seat].gadgets.length < 2 && st.board_gadgets[dest] !== undefined) score += 48;
		if (move.type === "deploy") score += onBoardCount(st, seat) < 2 ? 55 : 30;
		if (dynamiteAt(st, dest) && !token.shielded) score -= 120;
		if (loot.length > 0 && threatened.has(dest) && !move.crosses_vault_gate) score -= (20 + worth(loot) * 0.5) * habit.risk;
		if (crownOnVault && dest !== CENTER) {
			score += crownCoverage(st, seat, token.id, dest, move.end_spoke_dir) * 14 * habit.crown;
		}
		if (habit.stalk > 0 && loot.length === 0 && enemyWithin(st, seat, dest, 5)) score += habit.stalk;
		if (loot.length > 0) score += Math.max(0, 30 - distance(dest, gate) * 2.5);
		else if (heistOpen && !crownOnVault) score += Math.max(0, 24 - distance(dest, CENTER) * 2.5);
		if (rng) score += rng.float() * NORMAL.noise;
		if (score > bestScore) {
			bestScore = score;
			best = i;
		}
	});
	return best;
}

// On how many die faces could one of my free-handed thieves stop exactly on the crown next turn?
function crownCoverage(st, seat, movedId, movedDest, movedDir) {
	const faces = new Set();
	for (const t of st.players[seat].tokens) {
		if (t.carried_loot.length >= 2) continue;
		const space = t.id === movedId ? movedDest : t.space_id;
		const dir = t.id === movedId ? movedDir : t.spoke_dir;
		if (space < 0 || space === CENTER) continue;
		for (let roll = 1; roll <= 6; roll++) {
			if (!faces.has(roll) && legalPaths(space, roll, dir).some((p) => p.destination === CENTER)) faces.add(roll);
		}
	}
	return faces.size;
}

// Tiles where a rival could catch someone with its next roll
function threatenedSpaces(st, seat) {
	const out = new Set();
	for (const t of allTokens(st)) {
		if (t.seat === seat || t.space_id < 0) continue;
		for (let roll = 1; roll <= 6; roll++) {
			for (const p of legalPaths(t.space_id, roll, t.spoke_dir)) if (!isSafe(p.destination)) out.add(p.destination);
		}
	}
	return out;
}
