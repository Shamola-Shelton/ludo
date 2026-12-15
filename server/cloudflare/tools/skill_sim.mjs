// How much does skill matter? Players of different strength meet, and we count who wins
// and how matches end.   node tools/skill_sim.mjs [share of the full run, default 1] [duel | routes]
// With `duel`, the 1v1 rule changes in DUELS are compared instead. With `routes`, the ideas about
// lanes and the way home in ROUTES (explained in route_rules.mjs).
//
// random   any legal move, no gadgets
// beginner banks, catches or picks something up when one roll does it, else any move; no gadgets
// normal   the game's normal bot            best   the same bot without its mistakes
// expert   tries every move and gadget in imagined futures (its own dice, not the real ones)
import { Worker, isMainThread, parentPort } from "node:worker_threads";
import { availableParallelism } from "node:os";
import { writeRouteRules } from "./route_rules.mjs";

const MODE = process.argv[3] ?? "";
if (isMainThread && MODE === "routes") writeRouteRules();
const rules = await import(MODE === "routes" ? new URL("../../../build/route_rules.mjs", import.meta.url).href : "../src/rules.js");
const { AWAITING_ROLL, MATCH_OVER, ruleset } = rules;
const WORTH = ruleset.treasure_values;
const FUTURES = 10;   // imagined futures per choice
const AHEAD = 10;     // turns each one looks ahead

function dice(seed) {   // mulberry32
	let a = seed >>> 0;
	const float = () => {
		a = (a + 0x6d2b79f5) | 0;
		let t = Math.imul(a ^ (a >>> 15), 1 | a);
		t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
		return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
	};
	return { float, int: (from, to) => from + Math.floor(float() * (to - from + 1)) };
}

function beginner(st, rng) {
	const legal = rules.legalMoves(st);
	const tokens = new Map(rules.allTokens(st).map((t) => [t.id, t]));
	const gain = (m) => {
		const loot = tokens.get(m.token_id).carried_loot;
		if (m.crosses_vault_gate && loot.length) return 3;
		if (m.would_capture.length) return 2;
		return loot.length < 2 && st.board_treasures[m.destination]?.length ? 1 : 0;
	};
	const top = Math.max(...legal.map(gain));
	const good = legal.flatMap((m, i) => (gain(m) === top ? [i] : []));
	return good[rng.int(0, good.length - 1)];
}

// What a seat holds, against its strongest rival. A finished match outweighs everything.
function standing(st, seat) {
	if (st.phase === MATCH_OVER) return st.is_draw ? 0 : st.winner_seat === seat ? 300 : -300;
	const value = (s) => {
		let v = st.players[s].secured_loot + st.players[s].gadgets.length * 4;
		for (const t of st.players[s].tokens) {
			if (t.space_id === -2) continue;
			v += t.space_id >= 0 ? 12 : 8;
			for (const item of t.carried_loot) v += WORTH[item] * 0.55;
		}
		return v;
	};
	return value(seat) - Math.max(...st.active_seats.filter((s) => s !== seat).map(value));
}

function expert(st, rng) {
	const seat = rules.currentSeat(st);
	const rolling = st.phase === AWAITING_ROLL;
	const options = rolling ? [{ a: "roll" }] : rules.legalMoves(st).map((_m, index) => ({ a: "move", index }));
	if (!st.gadget_used_this_turn) for (const gadget of rules.legalGadgetActions(st)) options.push({ a: "gadget", gadget });
	if (options.length === 1) return options[0];
	const seeds = Array.from({ length: FUTURES }, () => rng.int(1, 2 ** 31));
	const text = JSON.stringify(st);
	let best = options[0], bestScore = -Infinity;
	for (const option of options) {
		let score = 0;
		for (const seed of seeds) {
			const future = JSON.parse(text);
			const chance = dice(seed);
			rules.applyAction(future, option, chance);
			for (let turns = 0, last = -1; future.phase !== MATCH_OVER && turns < AHEAD;) {
				if (rules.currentSeat(future) !== last) { last = rules.currentSeat(future); turns++; }
				rules.applyAction(future, future.phase === AWAITING_ROLL ? { a: "roll" } : { a: "move", index: rules.chooseMove(future) }, chance);
			}
			score += standing(future, seat);
		}
		if (score > bestScore) { bestScore = score; best = option; }
	}
	return best;
}

function act(kind, st, rng) {
	if (kind === "expert") return expert(st, rng);
	if (kind === "normal" || kind === "best") {
		const gadget = st.gadget_used_this_turn ? null : rules.chooseGadget(st);
		if (gadget) return { a: "gadget", gadget };
	}
	if (st.phase === AWAITING_ROLL) return { a: "roll" };
	if (kind === "random") return { a: "move", index: rng.int(0, rules.legalMoves(st).length - 1) };
	if (kind === "beginner") return { a: "move", index: beginner(st, rng) };
	return { a: "move", index: rules.chooseMove(st, kind === "normal" ? rng : null) };
}

// `kinds[0]` is the player we follow; seats rotate from match to match.
function play(kinds, no) {
	const size = kinds.length;
	const real = dice(no * 7919 + size), own = dice(no * 104729 + 13);
	const st = rules.createMatch(size, [], real);
	const followed = st.active_seats[no % size];
	let crown = -1;
	const kindOf = Object.fromEntries(st.active_seats.map((s, i) => [s, kinds[(i - (no % size) + size) % size]]));
	let leader = -1, changes = 0, half = -1, holder = -1, steals = 0, taken = 0, carried = -1, turns = 0, choices = 0;
	for (let n = 0; st.phase !== MATCH_OVER && n < 5000; n++) {
		const action = act(kindOf[rules.currentSeat(st)], st, own);
		const before = st.match_version, phase = st.phase;
		const options = phase === AWAITING_ROLL ? 0 : rules.legalMoves(st).length;
		const mover = rules.currentSeat(st), heist = st.grand_heist_state;
		rules.applyAction(st, action, real);
		if (st.match_version === before && st.phase === phase) throw new Error("move refused: " + JSON.stringify(action));
		if (phase !== AWAITING_ROLL && action.a === "move") { turns++; if (options > 1) choices++; }
		const king = st.phase === MATCH_OVER ? undefined : rules.allTokens(st).find((t) => t.carried_loot.includes("royal_treasure"));
		if (king && king.seat !== holder) { if (holder === -1) taken = st.round_number; else steals++; holder = king.seat; }
		if (heist !== "secured" && st.grand_heist_state === "secured" && carried === -1) carried = st.round_number - taken;
		if (heist !== "secured" && st.grand_heist_state === "secured") crown = mover;
		const banked = st.active_seats.map((s) => [st.players[s].secured_loot, s]).sort((a, b) => b[0] - a[0]);
		if (banked[0][0] > banked[1][0] && banked[0][1] !== leader) { if (leader !== -1) changes++; leader = banked[0][1]; }
		if (half === -1 && st.round_number > st.max_rounds / 2) half = banked[0][0] > banked[1][0] ? banked[0][1] : -2;
	}
	const top = st.active_seats.map((s) => st.players[s].secured_loot).sort((a, b) => b - a);
	return { steals, taken: taken > 0, carried, choices: choices / Math.max(1, turns), crown: crown !== -1 && crown === st.winner_seat, first: st.winner_seat === st.active_seats[0], won: !st.is_draw && st.winner_seat === followed, end: st.is_draw ? "draw" : st.end_reason, rounds: Math.min(st.round_number, st.max_rounds),
		changes, comeback: half >= 0 ? (half !== st.winner_seat ? 1 : 0) : null, top: top[0], margin: top[0] - top[1] };
}

const share = Number(process.argv[2] ?? 1);
const four = (a, b) => [a, b, b, b];
const DUELS = {
	"current": {},
	"target 110 (1.5.0)": { banked_coin_win_target: 110 },
	"double loot from 8": { double_loot_round: 8 },
	"double loot from 6": { double_loot_round: 6 },
	"target 90": { banked_coin_win_target: 90 },
	"3 gadgets": { max_board_gadgets: 3 },
	"4 gadgets": { max_board_gadgets: 4 },
	"double 8, 3 gadgets": { double_loot_round: 8, max_board_gadgets: 3 },
	"double 8, 4 gadgets": { double_loot_round: 8, max_board_gadgets: 4 },
	"double 8, target 100": { double_loot_round: 8, banked_coin_win_target: 100 },
	"double 8, target 130": { double_loot_round: 8, banked_coin_win_target: 130 },
	"double 6, target 130": { double_loot_round: 6, banked_coin_win_target: 130 },
	// `crown` is what the crown is worth. Only this tool can change it for one kind of match.
	"crown 70": { crown: 70 },
	"crown 50": { crown: 50 },
	"crown 70, target 90": { crown: 70, banked_coin_win_target: 90 },
	"crown 50, target 90": { crown: 50, banked_coin_win_target: 90 },
	"crown 50, 90, double 8": { crown: 50, banked_coin_win_target: 90, double_loot_round: 8 },
	"crown 60, 100, double 8": { crown: 60, banked_coin_win_target: 100, double_loot_round: 8 },
};
const ROUTES = {
	"current, real bots": {},
	"current": { plan: true },
	"crown run": { plan: true, crown: true },
	// `early`: the crown appears that many rounds sooner. `rounds`: extra rounds.
	"crown run, 2 earlier": { plan: true, crown: true, early: 2 },
	"crown run, +4 rounds": { plan: true, crown: true, rounds: 4 },
	"moving gates (3 rounds)": { plan: true, gates: 3 },
	"both": { plan: true, crown: true, gates: 3 },
	"full tour": { plan: true, tour: true },
	"full tour, +8 rounds": { plan: true, tour: true, rounds: 8 },
};
const PAIRS = MODE === "routes" ? Object.entries(ROUTES).flatMap(([name, change]) => [
	[["normal", "normal"], 2000, name, change], [["normal", "beginner"], 1000, name, change],
	[four("normal", "normal"), 1000, name, change], [four("normal", "beginner"), 1000, name, change],
	...(["current", "crown run", "both"].includes(name) ? [[["expert", "normal"], 600, name, change]] : [])]) : MODE === "duel" ? Object.entries(DUELS).flatMap(([name, change]) => [
	[["normal", "normal"], 2000, name, change], [["normal", "beginner"], 1000, name, change]]).concat([[four("normal", "normal"), 1000, "current 4P"]]) : [
	[["normal", "random"], 1000], [["normal", "beginner"], 1000], [["beginner", "random"], 1000], [["best", "normal"], 2000],
	[["expert", "normal"], 400], [["expert", "beginner"], 200], [["normal", "normal"], 2000], [["beginner", "beginner"], 1000],
	[four("random", "normal"), 1000], [four("beginner", "normal"), 1000], [four("normal", "beginner"), 1000],
	[four("expert", "normal"), 200], [four("normal", "normal"), 1000], [four("beginner", "beginner"), 1000],
];

if (isMainThread) {
	const jobs = PAIRS.flatMap(([kinds, n], pair) => Array.from({ length: Math.ceil(n * share) }, (_x, no) => ({ pair, no: no + 1 })))
		.sort((a, b) => a.no - b.no);
	const results = PAIRS.map(() => []);
	const t0 = Date.now();
	await Promise.all(Array.from({ length: Math.max(1, availableParallelism() - 1) }, () => new Promise((done, fail) => {
		const w = new Worker(new URL(import.meta.url), { argv: process.argv.slice(2) });
		const next = () => { const job = jobs.pop(); if (job) w.postMessage(job); else { w.terminate(); done(); } };
		w.on("message", (r) => { results[r.pair].push(r); next(); });
		w.on("error", fail);
		next();
	})));
	const mean = (list) => list.reduce((a, b) => a + b, 0) / Math.max(1, list.length);
	for (const [i, [kinds, , name = ""]] of PAIRS.entries()) {
		const r = results[i], p = mean(r.map((x) => +x.won));
		const pct = (test) => (100 * mean(r.map((x) => +test(x)))).toFixed(1) + "%";
		const back = r.filter((x) => x.comeback !== null);
		console.log(name.padEnd(name ? 24 : 0), `${kinds.length}P ${kinds[0]} v ${kinds[1]}`.padEnd(24), `n=${r.length}`.padEnd(7),
			`wins ${(100 * p).toFixed(1)}% +-${(196 * Math.sqrt(p * (1 - p) / r.length)).toFixed(1)}`.padEnd(20),
			`target ${pct((x) => x.end === "banked_coins")} cap ${pct((x) => x.end === "round_cap")} last crew ${pct((x) => x.end === "survival")} draw ${pct((x) => x.end === "draw")}`,
			`| rounds ${mean(r.map((x) => x.rounds)).toFixed(1)} lead changes ${mean(r.map((x) => x.changes)).toFixed(1)} halfway leader loses ${(100 * mean(back.map((x) => x.comeback))).toFixed(0)}%`,
			`| at cap ${mean(r.filter((x) => x.end === "round_cap").map((x) => x.top)).toFixed(0)} first mover ${pct((x) => x.first)} winner banked crown ${pct((x) => x.crown)}`,
			`| crown taken ${pct((x) => x.taken)} changes hands ${pct((x) => x.steals > 0)} banked ${pct((x) => x.carried >= 0)} after ${mean(r.filter((x) => x.carried >= 0).map((x) => x.carried)).toFixed(1)} rounds | real choice ${(100 * mean(r.map((x) => x.choices))).toFixed(0)}%`);
	}
	console.log(`${((Date.now() - t0) / 1000).toFixed(0)} s`);
} else {
	const duel = { ...ruleset.room_configs[2] }, all = { ...ruleset.room_configs[4] };
	parentPort.on("message", ({ pair, no }) => {
		if (MODE === "routes") {
			const { rounds = 0, early = 0, ...change } = PAIRS[pair][3];
			for (const key in rules.route) delete rules.route[key];
			Object.assign(rules.route, change);
			for (const [size, cfg] of [[2, duel], [4, all]]) {
				ruleset.room_configs[size] = { ...cfg, max_rounds: cfg.max_rounds + rounds,
					grand_heist_announce_round: cfg.grand_heist_announce_round - early, grand_heist_open_round: cfg.grand_heist_open_round - early };
			}
			return parentPort.postMessage({ pair, ...play(PAIRS[pair][0], no) });
		}
		WORTH.royal_treasure = PAIRS[pair][3]?.crown ?? 100;
		ruleset.room_configs[2] = { ...duel, ...PAIRS[pair][3] };
		parentPort.postMessage({ pair, ...play(PAIRS[pair][0], no) });
	});
}
