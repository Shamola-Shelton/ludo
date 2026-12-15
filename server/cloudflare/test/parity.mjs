// Plays matches recorded from the game (client/tools/record_rules.gd) through src/rules.js and
// compares every state, event, legal move and bot decision.
// node test/parity.mjs <recording.jsonl>
// The server doesn't play Master Heist yet. A recording of it is compared with the same rules in
// tools/route_rules.mjs, the copy that was simulated before the mode was built.
import assert from "node:assert/strict";
import { createReadStream } from "node:fs";
import { createInterface } from "node:readline";
import * as real from "../src/rules.js";
import { writeRouteRules } from "../tools/route_rules.mjs";

// Godot's RandomNumberGenerator (PCG32), so both sides roll the same dice.
const M64 = (1n << 64n) - 1n;
class GodotRng {
	constructor(seed) {
		this.state = 0n;
		this.inc = ((1442695040888963407n << 1n) | 1n) & M64;
		this.next();
		this.state = (this.state + BigInt(seed)) & M64;
		this.next();
	}
	next() {
		const old = this.state;
		this.state = (old * 6364136223846793005n + this.inc) & M64;
		const x = Number((((old >> 18n) ^ old) >> 27n) & 0xffffffffn);
		const rot = Number(old >> 59n);
		return ((x >>> rot) | (x << (-rot & 31))) >>> 0;
	}
	int(from, to) {
		if (from === to) return from;
		const bound = to - from + 1;
		const threshold = (2 ** 32 - bound) % bound;
		for (;;) {
			const r = this.next();
			if (r >= threshold) return from + (r % bound);
		}
	}
}

const plain = (value) => JSON.parse(JSON.stringify(value));
let state, rng, rules = real;
let [matches, steps] = [0, 0];
for await (const line of createInterface({ input: createReadStream(process.argv[2]) })) {
	const rec = JSON.parse(line);
	if (rec.seed) {
		if (rec.master && rules === real) {
			rules = await import(writeRouteRules());
			Object.assign(rules.route, { plan: true, tour: true });
			for (const cfg of Object.values(rules.ruleset.room_configs)) cfg.max_rounds += 8;
		}
		rng = new GodotRng(rec.seed);
		state = rules.createMatch(rec.size, rec.humans, rng);
		if (rec.master) for (const t of rules.allTokens(state)) t.tour = 0;
		matches++;
	} else {
		const where = `match ${matches}, step ${steps}`;
		assert.deepEqual(plain(rules.legalMoves(state)), rec.legal, `legal moves: ${where}`);
		assert.deepEqual(plain(rules.legalGadgetActions(state)), rec.gadgets, `gadgets: ${where}`);
		for (const [persona, [gadget, move]] of Object.entries(rec.bots)) {
			assert.deepEqual(plain(rules.chooseGadget(state, persona) ?? {}), gadget, `bot gadget ${persona}: ${where}`);
			assert.equal(rules.chooseMove(state, null, persona), move, `bot move ${persona}: ${where}`);
		}
		assert.deepEqual(plain(rules.applyAction(state, rec.action, rng)), rec.events, `events: ${where}`);
		steps++;
	}
	// The game numbers the hatches by crew, route_rules.mjs by their place on the board
	if (rules !== real) for (const p of Object.values(rec.state.players)) for (const t of p.tokens) t.tour = (t.tour & 16) | ((t.tour & 15) >> 1) | ((t.tour & 1) << 3);
	assert.deepEqual(plain(state), rec.state, `state: match ${matches}, step ${steps}`);
}
assert.ok(matches > 0, "the recording is empty");
console.log(`[OK] parity: ${matches} matches, ${steps} steps, no difference`);
