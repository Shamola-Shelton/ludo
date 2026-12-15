// Plays matches recorded from the game (client/tools/record_rules.gd) through src/rules.js and
// compares every state, event, legal move and bot decision.
// node test/parity.mjs <recording.jsonl>
import assert from "node:assert/strict";
import { createReadStream } from "node:fs";
import { createInterface } from "node:readline";
import * as rules from "../src/rules.js";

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
let state, rng;
let [matches, steps] = [0, 0];
for await (const line of createInterface({ input: createReadStream(process.argv[2]) })) {
	const rec = JSON.parse(line);
	if (rec.seed) {
		rng = new GodotRng(rec.seed);
		state = rules.createMatch(rec.size, rec.humans, rng);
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
	assert.deepEqual(plain(state), rec.state, `state: match ${matches}, step ${steps}`);
}
assert.ok(matches > 0, "the recording is empty");
console.log(`[OK] parity: ${matches} matches, ${steps} steps, no difference`);
